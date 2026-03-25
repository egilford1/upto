//
//  FirestoreManager.swift
//  NoteTestUI
//
//  Created by Elliot Gilford on 20/12/2023.
//

import FirebaseFirestore
import FirebaseFirestoreSwift
import Combine
import FirebaseAuth

class FirestoreManager: ObservableObject {
    
    @Published var shortlist: [NoteEntry] = []
    
    @Published var entries = [NoteEntry]() {
        didSet {
            if !entries.isEmpty {
                userHasEntries = true
            }
        }
    }
    
    @Published var showProgress = false

    /// Persisted flag — once true, stays true. Lets the UI skip
    /// placeholder cards immediately on launch for returning users.
    @Published var userHasEntries: Bool {
        didSet {
            if userHasEntries {
                UserDefaults.standard.set(true, forKey: "userHasEntries")
            }
        }
    }

    private var db = Firestore.firestore()
    private var entriesListener: ListenerRegistration?
    private var listeningUserId: String?

    @Published var allFolders:[ShortListItem] = []
    
    @Published var autoSemanticClusters: [UptoCluster] = []
    private var clustersListener: ListenerRegistration?
    private var listeningClustersUserId: String?
    
    @Published var confirmedClusters: [UptoCluster] = []
    private var confirmedClustersListener: ListenerRegistration?
    private var listeningConfirmedClustersUserId: String?

    init() {
        self.userHasEntries = UserDefaults.standard.bool(forKey: "userHasEntries")
    }
    
    var userId:String {
        return Auth.auth().currentUser?.uid ?? "aa"
    }
    
    func fetchData(for userId: String) {
        if listeningUserId == userId, entriesListener != nil {
            return
        }
        entriesListener?.remove()
        listeningUserId = userId
        showProgress = true
        entriesListener = db.collection("yourCollection")
          .whereField("userId", isEqualTo: userId)
          .addSnapshotListener { querySnapshot, error in
              self.showProgress = false
              guard let documents = querySnapshot?.documents else {
                  print("No documentsin yourCollection: \(error?.localizedDescription ?? "")")
                  return
              }
              self.entries = documents.compactMap { document in
                  try? document.data(as: NoteEntry.self)
              }
              
              Task { await LinkEnrichmentService.shared.enqueueEnrichmentIfNeeded(entries: self.entries, userId: userId) }
              
              self.fetchShortListDataStart(for: userId)
              self.listenToAutoSemanticClusters(for: userId)
              self.listenToConfirmedClusters(for: userId)
          }
    }
    
    func listenToAutoSemanticClusters(for userId: String) {
        if listeningClustersUserId == userId, clustersListener != nil {
            return
        }
        clustersListener?.remove()
        listeningClustersUserId = userId
        
        clustersListener = db
            .collection("users")
            .document(userId)
            .collection("clusters")
            .whereField("type", isEqualTo: "auto_semantic")
            .whereField("status", isEqualTo: "active")
            .order(by: "lastNoteAt", descending: true)
            .addSnapshotListener { snapshot, error in
                guard let documents = snapshot?.documents else {
                    print("No documents in users/\(userId)/clusters: \(error?.localizedDescription ?? "")")
                    return
                }
                self.autoSemanticClusters = documents.compactMap { doc in
                    try? doc.data(as: UptoCluster.self)
                }
            }
    }
    
    func listenToConfirmedClusters(for userId: String) {
        if listeningConfirmedClustersUserId == userId, confirmedClustersListener != nil {
            return
        }
        confirmedClustersListener?.remove()
        listeningConfirmedClustersUserId = userId
        
        confirmedClustersListener = db
            .collection("users")
            .document(userId)
            .collection("clusters")
            .whereField("type", isEqualTo: "confirmed")
            .whereField("status", isEqualTo: "active")
            .order(by: "lastNoteAt", descending: true)
            .addSnapshotListener { snapshot, error in
                guard let documents = snapshot?.documents else {
                    print("No documents in users/\(userId)/clusters (confirmed): \(error?.localizedDescription ?? "")")
                    return
                }
                self.confirmedClusters = documents.compactMap { doc in
                    try? doc.data(as: UptoCluster.self)
                }
            }
    }
    
    func confirmAutoCluster(
        sourceCluster: UptoCluster,
        notes: [NoteEntry],
        name: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let userId = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])))
            return
        }
        
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.failure(NSError(domain: "Upto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Name required."])))
            return
        }
        
        let clusterRef = db.collection("users").document(userId).collection("clusters").document()
        let noteIds = notes.compactMap { $0.id }
        let lastNoteAt = notes.map { $0.createdAt }.max(by: { $0.dateValue() < $1.dateValue() })
        
        var clusterData: [String: Any] = [
            "type": "confirmed",
            "status": "active",
            "label": trimmed,
            "noteCount": noteIds.count,
            "noteOrder": noteIds,
            "updatedAt": FieldValue.serverTimestamp(),
            "createdAt": FieldValue.serverTimestamp(),
            "sourceAutoClusterId": sourceCluster.id as Any
        ]
        if let lastNoteAt = lastNoteAt {
            clusterData["lastNoteAt"] = lastNoteAt
        }
        
        clusterRef.setData(clusterData, merge: true) { err in
            if let err = err {
                completion(.failure(err))
                return
            }
            
            let chunks = stride(from: 0, to: noteIds.count, by: 450).map { start in
                Array(noteIds[start..<min(start + 450, noteIds.count)])
            }
            
            func commitChunk(_ idx: Int) {
                if idx >= chunks.count {
                    completion(.success(clusterRef.documentID))
                    return
                }
                
                let batch = self.db.batch()
                for nid in chunks[idx] {
                    let noteRef = self.db.collection("yourCollection").document(nid)
                    batch.setData(
                        [
                            "manuallyAssigned": true,
                            "confirmedClusterId": clusterRef.documentID,
                            "autoSemanticClusterId": FieldValue.delete(),
                            "autoSemanticScore": FieldValue.delete()
                        ],
                        forDocument: noteRef,
                        merge: true
                    )
                }
                batch.commit { batchErr in
                    if let batchErr = batchErr {
                        completion(.failure(batchErr))
                        return
                    }
                    commitChunk(idx + 1)
                }
            }
            
            commitChunk(0)
        }
    }
    
    func renameCollection(
        cluster: UptoCluster,
        newLabel: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let userId = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])))
            return
        }
        guard let clusterId = cluster.id, !clusterId.isEmpty else {
            completion(.failure(NSError(domain: "Upto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing cluster id."])))
            return
        }
        
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.failure(NSError(domain: "Upto", code: 3, userInfo: [NSLocalizedDescriptionKey: "Name required."])))
            return
        }
        
        db.collection("users")
            .document(userId)
            .collection("clusters")
            .document(clusterId)
            .setData(
                [
                    "label": trimmed,
                    "updatedAt": FieldValue.serverTimestamp()
                ],
                merge: true
            ) { err in
                if let err = err {
                    completion(.failure(err))
                } else {
                    completion(.success(()))
                }
            }
    }
    
    func deleteCollection(
        cluster: UptoCluster,
        notes: [NoteEntry],
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let userId = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])))
            return
        }
        guard let clusterId = cluster.id, !clusterId.isEmpty else {
            completion(.failure(NSError(domain: "Upto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing cluster id."])))
            return
        }
        
        let noteIds = notes.compactMap { $0.id }
        let chunks = stride(from: 0, to: noteIds.count, by: 450).map { start in
            Array(noteIds[start..<min(start + 450, noteIds.count)])
        }
        
        let isConfirmed = (cluster.type == "confirmed")
        let notesField: String = isConfirmed ? "confirmedClusterId" : "autoSemanticClusterId"
        
        func commitChunk(_ idx: Int) {
            if idx >= chunks.count {
                // Delete cluster document last.
                self.db
                    .collection("users")
                    .document(userId)
                    .collection("clusters")
                    .document(clusterId)
                    .delete { err in
                        if let err = err {
                            completion(.failure(err))
                        } else {
                            completion(.success(()))
                        }
                    }
                return
            }
            
            let batch = self.db.batch()
            for nid in chunks[idx] {
                let noteRef = self.db.collection("yourCollection").document(nid)
                if isConfirmed {
                    batch.setData(
                        [
                            notesField: FieldValue.delete(),
                            "manuallyAssigned": FieldValue.delete()
                        ],
                        forDocument: noteRef,
                        merge: true
                    )
                } else {
                    batch.setData(
                        [
                            notesField: FieldValue.delete(),
                            "autoSemanticScore": FieldValue.delete()
                        ],
                        forDocument: noteRef,
                        merge: true
                    )
                }
            }
            batch.commit { err in
                if let err = err {
                    completion(.failure(err))
                    return
                }
                commitChunk(idx + 1)
            }
        }
        
        commitChunk(0)
    }

    func updateCollectionOrder(
        cluster: UptoCluster,
        orderedNoteIds: [String],
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let userId = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])))
            return
        }
        guard let clusterId = cluster.id, !clusterId.isEmpty else {
            completion(.failure(NSError(domain: "Upto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing cluster id."])))
            return
        }
        db.collection("users")
            .document(userId)
            .collection("clusters")
            .document(clusterId)
            .setData(
                [
                    "noteOrder": orderedNoteIds,
                    "updatedAt": FieldValue.serverTimestamp()
                ],
                merge: true
            ) { err in
                if let err = err {
                    completion(.failure(err))
                } else {
                    completion(.success(()))
                }
            }
    }
    
    func mergeConfirmedClusters(
        targetClusterId: String,
        sourceClusterId: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let userId = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])))
            return
        }
        
        let notesQuery = db
            .collection("yourCollection")
            .whereField("userId", isEqualTo: userId)
            .whereField("confirmedClusterId", isEqualTo: sourceClusterId)
        
        notesQuery.getDocuments { snapshot, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            let docs = snapshot?.documents ?? []
            
            let chunks = stride(from: 0, to: docs.count, by: 450).map { start in
                Array(docs[start..<min(start + 450, docs.count)])
            }
            
            func commitChunk(_ idx: Int) {
                if idx >= chunks.count {
                    // Archive/delete the source cluster document last.
                    self.db
                        .collection("users")
                        .document(userId)
                        .collection("clusters")
                        .document(sourceClusterId)
                        .delete { deleteErr in
                            if let deleteErr = deleteErr {
                                completion(.failure(deleteErr))
                            } else {
                                completion(.success(()))
                            }
                        }
                    return
                }
                
                let batch = self.db.batch()
                for doc in chunks[idx] {
                    batch.setData(
                        [
                            "confirmedClusterId": targetClusterId,
                            "manuallyAssigned": true
                        ],
                        forDocument: doc.reference,
                        merge: true
                    )
                }
                batch.commit { batchErr in
                    if let batchErr = batchErr {
                        completion(.failure(batchErr))
                        return
                    }
                    commitChunk(idx + 1)
                }
            }
            
            commitChunk(0)
        }
    }
    
    func fetchShortListDataStart(for userId: String) {
        showProgress = true
        db.collection("ShortList").document(userId).collection("Name")
            .getDocuments { querySnapshot, error in
              self.showProgress = false
              guard let documents = querySnapshot?.documents else {
                  print("No documentsin yourCollection: \(error?.localizedDescription ?? "")")
                  return
              }
              print(documents.map({$0.documentID}))
             
              self.allFolders = documents.compactMap { document in
                  try? document.data(as: ShortListItem.self)
              }
              self.allFolders.enumerated().forEach { index,folder in
                  folder.noteIds?.forEach({ id in
                      if let note = self.getEntry(id: id) {
                        if self.allFolders[index].entries == nil {
                            self.allFolders[index].entries = []
                        }
                          self.allFolders[index].entries?.append(note)
                      }
                  })
              }
                
          }
    }
    
    func fetchShortListData(for userId: String) {
//        db.collection("ShortList").document(userId).collection("Name")
//          .addSnapshotListener { querySnapshot, error in
//              guard let documents = querySnapshot?.documents else {
//                  print("No documentsin yourCollection: \(error?.localizedDescription ?? "")")
//                  return
//              }
//              print(documents.map({$0.documentID}))
//             
//              self.allFolders = documents.compactMap { document in
//                  try? document.data(as: ShortListItem.self)
//              }
//              self.allFolders.enumerated().forEach { index,folder in
//                  folder.noteIds?.forEach({ id in
//                      if let note = self.getEntry(id: id) {
//                        if self.allFolders[index].entries == nil {
//                            self.allFolders[index].entries = []
//                        }
//                          self.allFolders[index].entries?.append(note)
//                      }
//                  })
//              }
//              print(self.allFolders.count, "*****")
//          }
    }
    
    
    func nameChangeOfFolder(name:String,newName:String) -> String? {
        let xids = allFolders.map { $0.id ?? "" }
        if !xids.contains(newName) {
            let currentFolder = allFolders.first(where: {$0.id == name})
            let ids = currentFolder?.entries?.compactMap({$0.id}) ?? []
            removeShortListDocument(name: name, userId: userId)
            let data:[String:Any] = ["noteIds": ids,"createdAt": FieldValue.serverTimestamp()]
            db.collection("ShortList").document(userId).collection("Name").document(newName).setData(data,merge: true) { error in
                self.fetchShortListDataStart(for: self.userId)
            }
            return nil
        } else {
            return "Folder with the same name already exist"
        }
    }
    
    func createShortList(name:String,ids:[String], userId: String) -> String {
        let xids = allFolders.map { $0.id ?? "" }
        if !xids.contains(name) {
            let data:[String:Any] = ["noteIds": ids,"createdAt": FieldValue.serverTimestamp()]
            db.collection("ShortList").document(userId).collection("Name").document(name).setData(data,merge: true) { error in
                self.fetchShortListDataStart(for: userId)
            }
            return ""
        } else {
            return "Folder with the same name already exist"
        }
    }
    
    func removeShortListDocument(name:String,userId: String) {
        db.collection("ShortList").document(userId).collection("Name").document(name).delete()
    }
    
    func updateIdsFromShortList(name:String,ids:[String],note:NoteEntry?,isAdd:Bool = false) {
        if ids.isEmpty {
            db.collection("ShortList").document(userId).collection("Name").document(name).delete()
            if let index = allFolders.firstIndex(where: {$0.id == name}) {
                allFolders.remove(at: index)
            }
        } else {
            if let index = allFolders.firstIndex(where: {$0.id == name}),
               let note = note {
                if isAdd {
                    if self.allFolders[index].entries == nil {
                        self.allFolders[index].entries = []
                    }
                    allFolders[index].entries?.append(note)
                } else {
                    if let index = self.allFolders[index].entries?.firstIndex(where: {$0.id == note.id}) {
                        self.allFolders[index].entries?.remove(at: index)
                    }
                }
              
            }
            let data:[String:Any] = ["noteIds": ids]
            db.collection("ShortList").document(userId).collection("Name").document(name).updateData(data)
        }
      
    }
    
    func removeAll() {
        
    }
    
    func getEntry(id:String) -> NoteEntry? {
        return self.entries.first(where: {$0.id == id})
    }

    deinit {
        entriesListener?.remove()
        clustersListener?.remove()
        confirmedClustersListener?.remove()
    }
}


struct NoteEntry: Codable, Identifiable, Equatable {
    @DocumentID var id: String?
    var field1: String
    var field1RichText: String?
    var contactName: String? = nil
    var selectedButton: String
    var timeFrame: String
    var photoURL: String?
    var linkURL: String?
    var links: [NoteLink]?
    var linkTitle: String?
    var linkDescription: String?
    var linkEnrichedAt: Timestamp?
    var createdAt: Timestamp

    // Optional location metadata (if present on the note doc)
    var location: GeoPoint? = nil
    var locationAccuracyM: Double? = nil
    var locationRecordedAt: Timestamp? = nil
    
    // LLM/clustering fields (optional for backwards compatibility)
    var autoSemanticClusterId: String?
    var autoSemanticScore: Double?
    var clusterVersion: Int?
    var manuallyAssigned: Bool?
    var confirmedClusterId: String?
}

struct UptoCluster: Codable, Identifiable, Equatable {
    @DocumentID var id: String?
    var type: String
    var status: String
    var label: String?
    var summary: String?
    var noteCount: Int?
    var lastNoteAt: Timestamp?
    var clusterVersion: Int?
    var sourceAutoClusterId: String?
    var dedupSuggestion: DedupSuggestion?
    var noteOrder: [String]?
    var updatedAt: Timestamp?
    var createdAt: Timestamp?
}

struct DedupSuggestion: Codable, Equatable {
    var otherClusterId: String
    var otherLabel: String?
    var similarity: Double
    var createdAt: Timestamp?
}

struct NoteLink: Codable, Identifiable, Equatable {
    var id: String
    var url: String
    var title: String
}


struct ShortListItem:Codable,Identifiable,Equatable {
    @DocumentID var id: String?
    var noteIds:[String]?
    var createdAt: Timestamp
    var entries:[NoteEntry]? = []
}
