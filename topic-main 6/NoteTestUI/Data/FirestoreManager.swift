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

extension Notification.Name {
    /// Posted after a note is written so `Collections/{uid}/Name/*` can include the new note ID (e.g. skip-queue saves without `FirestoreManager` in scope).
    static let uptoNoteWriteShouldSyncSavedCollection = Notification.Name("uptoNoteWriteShouldSyncSavedCollection")
}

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

    /// `Collections/{userId}/Name/{collectionName}` — user-created saved groups (replaces legacy `ShortList`).
    private func userSavedCollectionNameQuery(_ userId: String) -> CollectionReference {
        db.collection("Collections").document(userId).collection("Name")
    }

    private func legacyShortListNameQuery(_ userId: String) -> CollectionReference {
        db.collection("ShortList").document(userId).collection("Name")
    }
    
    @Published var autoSemanticClusters: [UptoCluster] = []
    private var clustersListener: ListenerRegistration?
    private var listeningClustersUserId: String?
    
    @Published var confirmedClusters: [UptoCluster] = []
    private var confirmedClustersListener: ListenerRegistration?
    private var listeningConfirmedClustersUserId: String?

    private var savedCollectionSyncObserver: NSObjectProtocol?

    init() {
        self.userHasEntries = UserDefaults.standard.bool(forKey: "userHasEntries")
        savedCollectionSyncObserver = NotificationCenter.default.addObserver(
            forName: .uptoNoteWriteShouldSyncSavedCollection,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard
                let self,
                let uid = note.userInfo?["userId"] as? String,
                let coll = note.userInfo?["collectionName"] as? String,
                let nid = note.userInfo?["noteId"] as? String
            else { return }
            self.ensureNoteInUserSavedCollection(userId: uid, collectionName: coll, noteId: nid)
        }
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
              
              self.fetchUserSavedCollections(for: userId)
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
    
    /// Loads saved user collections from `Collections`, merged with legacy `ShortList` (same doc IDs: `Collections` wins on conflict).
    func fetchUserSavedCollections(for userId: String, completion: (() -> Void)? = nil) {
        showProgress = true
        let primary = userSavedCollectionNameQuery(userId)
        let legacy = legacyShortListNameQuery(userId)

        primary.getDocuments { colSnap, _ in
            legacy.getDocuments { legSnap, _ in
                DispatchQueue.main.async {
                    self.showProgress = false
                    var byDocId: [String: QueryDocumentSnapshot] = [:]
                    for d in legSnap?.documents ?? [] {
                        byDocId[d.documentID] = d
                    }
                    for d in colSnap?.documents ?? [] {
                        byDocId[d.documentID] = d
                    }
                    var folders: [ShortListItem] = byDocId.values.compactMap { doc in
                        try? doc.data(as: ShortListItem.self)
                    }
                    folders.sort { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
                    self.allFolders = folders
                    self.hydrateSavedCollectionEntries()
                    self.reconcileSavedCollectionNamesOnNoteDocuments()
                    completion?()
                }
            }
        }
    }

    private func hydrateSavedCollectionEntries() {
        var next = allFolders
        for index in next.indices {
            var folder = next[index]
            var built: [NoteEntry] = []
            folder.noteIds?.forEach { id in
                if let note = getEntry(id: id) {
                    built.append(note)
                }
            }
            folder.entries = built
            next[index] = folder
        }
        allFolders = next
    }

    // MARK: - Saved collections ↔ note documents (`collectionNames` + legacy `collectionName`)

    /// Writes merged membership from the current in-memory note (never drops other collection titles).
    private func persistSavedCollectionTitlesOnNoteDocuments(
        noteIds: [String],
        titlesForId: (String) -> [String],
        completion: (() -> Void)? = nil
    ) {
        let unique = Array(Set(noteIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }
        let titlesById = Dictionary(uniqueKeysWithValues: unique.map { ($0, titlesForId($0)) })
        persistSavedCollectionTitlesChunk(
            uniqueIds: unique,
            titlesById: titlesById,
            startIndex: 0,
            completion: completion
        )
    }

    private func persistSavedCollectionTitlesChunk(
        uniqueIds: [String],
        titlesById: [String: [String]],
        startIndex: Int,
        completion: (() -> Void)?
    ) {
        let coll = db.collection("yourCollection")
        let chunk = 450
        let end = min(startIndex + chunk, uniqueIds.count)
        let slice = Array(uniqueIds[startIndex..<end])
        let batch = db.batch()
        for id in slice {
            let ref = coll.document(id)
            let titles = titlesById[id] ?? []
            if titles.isEmpty {
                batch.updateData([
                    "collectionNames": FieldValue.delete(),
                    "collectionName": FieldValue.delete(),
                ], forDocument: ref)
            } else {
                var payload: [String: Any] = ["collectionNames": titles]
                payload["collectionName"] = titles[0]
                batch.setData(payload, forDocument: ref, merge: true)
            }
        }
        batch.commit { _ in
            if end < uniqueIds.count {
                self.persistSavedCollectionTitlesChunk(
                    uniqueIds: uniqueIds,
                    titlesById: titlesById,
                    startIndex: end,
                    completion: completion
                )
            } else {
                DispatchQueue.main.async { completion?() }
            }
        }
    }

    private func addSavedCollectionTagToNoteDocuments(collectionName: String, noteIds: [String], completion: (() -> Void)? = nil) {
        let trimmed = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }
        let unique = Array(Set(noteIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }
        addSavedCollectionTagChunk(trimmedCollection: trimmed, uniqueIds: unique, startIndex: 0, completion: completion)
    }

    private func addSavedCollectionTagChunk(
        trimmedCollection: String,
        uniqueIds: [String],
        startIndex: Int,
        completion: (() -> Void)?
    ) {
        let coll = db.collection("yourCollection")
        let chunk = 450
        let end = min(startIndex + chunk, uniqueIds.count)
        let slice = Array(uniqueIds[startIndex..<end])
        let batch = db.batch()
        for id in slice {
            let ref = coll.document(id)
            if let before = self.getEntry(id: id) {
                var titles = before.resolvedSavedCollectionTitles()
                if !titles.contains(where: { NoteEntry.normalizedSavedCollectionKey($0) == NoteEntry.normalizedSavedCollectionKey(trimmedCollection) }) {
                    titles.append(trimmedCollection)
                }
                var payload: [String: Any] = ["collectionNames": titles]
                payload["collectionName"] = titles[0]
                batch.setData(payload, forDocument: ref, merge: true)
            } else {
                batch.updateData(["collectionNames": FieldValue.arrayUnion([trimmedCollection])], forDocument: ref)
            }
        }
        batch.commit { _ in
            if end < uniqueIds.count {
                self.addSavedCollectionTagChunk(
                    trimmedCollection: trimmedCollection,
                    uniqueIds: uniqueIds,
                    startIndex: end,
                    completion: completion
                )
            } else {
                DispatchQueue.main.async { completion?() }
            }
        }
    }

    private func removeSavedCollectionTagFromNoteDocuments(collectionName: String, noteIds: [String], completion: (() -> Void)? = nil) {
        let trimmed = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }
        let unique = Array(Set(noteIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }

        persistSavedCollectionTitlesOnNoteDocuments(noteIds: unique, titlesForId: { id in
            guard let before = self.getEntry(id: id) else { return [] }
            return before.resolvedSavedCollectionTitles().filter {
                NoteEntry.normalizedSavedCollectionKey($0) != NoteEntry.normalizedSavedCollectionKey(trimmed)
            }
        }, completion: completion)
    }

    private func renameSavedCollectionTagOnNoteDocuments(from oldName: String, to newName: String, noteIds: [String], completion: (() -> Void)? = nil) {
        let o = oldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !o.isEmpty, !n.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }
        let unique = Array(Set(noteIds.filter { !$0.isEmpty }))
        guard !unique.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }

        persistSavedCollectionTitlesOnNoteDocuments(noteIds: unique, titlesForId: { id in
            guard let before = self.getEntry(id: id) else { return [n] }
            var t = before.resolvedSavedCollectionTitles().filter {
                NoteEntry.normalizedSavedCollectionKey($0) != NoteEntry.normalizedSavedCollectionKey(o)
            }
            if !t.contains(where: { NoteEntry.normalizedSavedCollectionKey($0) == NoteEntry.normalizedSavedCollectionKey(n) }) {
                t.append(n)
            }
            return t
        }, completion: completion)
    }

    /// Older data only had `Collections/.../noteIds` or a lone `collectionName` string.
    private func reconcileSavedCollectionNamesOnNoteDocuments() {
        for folder in allFolders {
            let title = folder.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else { continue }
            let ids = folder.noteIds ?? folder.entries?.compactMap(\.id) ?? []
            let key = NoteEntry.normalizedSavedCollectionKey(title)
            let needsTag = ids.filter { id in
                guard let e = getEntry(id: id) else { return false }
                return !e.resolvedSavedCollectionTitles().contains {
                    NoteEntry.normalizedSavedCollectionKey($0) == key
                }
            }
            if !needsTag.isEmpty {
                addSavedCollectionTagToNoteDocuments(collectionName: title, noteIds: needsTag, completion: nil)
            }
        }
    }

    /// Notes for a saved collection, ordered by `noteIds` when present, then sorted per View-tab preference.
    func resolvedOrderedNotes(for folder: ShortListItem, sortMode: ViewNotesSortOption) -> [NoteEntry] {
        let base: [NoteEntry]
        if let ids = folder.noteIds, !ids.isEmpty {
            base = ids.compactMap { getEntry(id: $0) }
        } else {
            base = folder.entries ?? []
        }
        return sortedNoteEntries(base, mode: sortMode)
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
            let ids = currentFolder?.noteIds ?? currentFolder?.entries?.compactMap(\.id) ?? []
            removeUserCollectionDocument(name: name, userId: userId)
            let data:[String:Any] = ["noteIds": ids,"createdAt": FieldValue.serverTimestamp()]
            userSavedCollectionNameQuery(userId).document(newName).setData(data, merge: true) { err in
                if err == nil {
                    self.legacyShortListNameQuery(self.userId).document(newName).delete()
                    self.renameSavedCollectionTagOnNoteDocuments(from: name, to: newName, noteIds: ids) {
                        self.fetchUserSavedCollections(for: self.userId)
                    }
                } else {
                    self.fetchUserSavedCollections(for: self.userId)
                }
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
            userSavedCollectionNameQuery(userId).document(name).setData(data, merge: true) { err in
                if err == nil {
                    self.legacyShortListNameQuery(userId).document(name).delete()
                    self.addSavedCollectionTagToNoteDocuments(collectionName: name, noteIds: ids) {
                        self.fetchUserSavedCollections(for: userId)
                    }
                } else {
                    self.fetchUserSavedCollections(for: userId)
                }
            }
            return ""
        } else {
            return "Folder with the same name already exist"
        }
    }

    /// Upserts `Collections/{userId}/Name/{collectionName}` so the collections tab carousels include this note (matches `createShortList` / `appendEntriesToShortList` storage).
    func ensureNoteInUserSavedCollection(userId: String, collectionName: String, noteId: String) {
        let trimmed = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !noteId.isEmpty else { return }

        let ref = userSavedCollectionNameQuery(userId).document(trimmed)
        ref.getDocument { snapshot, error in
            if error != nil { return }

            if snapshot?.exists == true {
                ref.updateData(["noteIds": FieldValue.arrayUnion([noteId])]) { err in
                    if err == nil {
                        self.legacyShortListNameQuery(userId).document(trimmed).delete()
                        self.addSavedCollectionTagToNoteDocuments(collectionName: trimmed, noteIds: [noteId]) {
                            DispatchQueue.main.async {
                                self.fetchUserSavedCollections(for: userId)
                            }
                        }
                    } else {
                        DispatchQueue.main.async {
                            self.fetchUserSavedCollections(for: userId)
                        }
                    }
                }
            } else {
                let data: [String: Any] = [
                    "noteIds": [noteId],
                    "createdAt": FieldValue.serverTimestamp()
                ]
                ref.setData(data, merge: true) { err in
                    if err == nil {
                        self.legacyShortListNameQuery(userId).document(trimmed).delete()
                        self.addSavedCollectionTagToNoteDocuments(collectionName: trimmed, noteIds: [noteId]) {
                            DispatchQueue.main.async {
                                self.fetchUserSavedCollections(for: userId)
                            }
                        }
                    } else {
                        DispatchQueue.main.async {
                            self.fetchUserSavedCollections(for: userId)
                        }
                    }
                }
            }
        }
    }

    /// Adds all note IDs to `Collections/{userId}/Name/{collectionName}` in one pass (used after importing a shared collection batch).
    func ensureNotesInUserSavedCollection(
        userId: String,
        collectionName: String,
        noteIds: [String],
        completion: (() -> Void)? = nil
    ) {
        let trimmed = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let unique = Array(Set(noteIds.filter { !$0.isEmpty }))
        guard !trimmed.isEmpty, !unique.isEmpty else {
            DispatchQueue.main.async { completion?() }
            return
        }

        let finish: () -> Void = {
            self.fetchUserSavedCollections(for: userId) {
                completion?()
            }
        }

        let ref = userSavedCollectionNameQuery(userId).document(trimmed)
        ref.getDocument { snapshot, error in
            if error != nil {
                DispatchQueue.main.async(execute: finish)
                return
            }

            if snapshot?.exists == true {
                ref.updateData(["noteIds": FieldValue.arrayUnion(unique)]) { err in
                    if err == nil {
                        self.legacyShortListNameQuery(userId).document(trimmed).delete()
                        self.addSavedCollectionTagToNoteDocuments(collectionName: trimmed, noteIds: unique) {
                            DispatchQueue.main.async(execute: finish)
                        }
                    } else {
                        DispatchQueue.main.async(execute: finish)
                    }
                }
            } else {
                let data: [String: Any] = [
                    "noteIds": unique,
                    "createdAt": FieldValue.serverTimestamp(),
                ]
                ref.setData(data, merge: true) { err in
                    if err == nil {
                        self.legacyShortListNameQuery(userId).document(trimmed).delete()
                        self.addSavedCollectionTagToNoteDocuments(collectionName: trimmed, noteIds: unique) {
                            DispatchQueue.main.async(execute: finish)
                        }
                    } else {
                        DispatchQueue.main.async(execute: finish)
                    }
                }
            }
        }
    }

    /// Same UserDefaults list the Add tab `CollectionPickerSheet` uses (`recentCollections.{uid}`).
    func recordRecentCollectionPickerName(_ name: String) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let key = "recentCollections.\(uid)"
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        let normalizedSelected = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        list.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalizedSelected
        }
        list.insert(trimmed, at: 0)
        if list.count > 25 {
            list = Array(list.prefix(25))
        }
        UserDefaults.standard.set(list, forKey: key)
    }

    /// Removes one name from the Add-tab recent collections list (`recentCollections.{uid}`).
    func removeRecentCollectionPickerName(_ name: String) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let key = "recentCollections.\(uid)"
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        let normalized = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        list.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalized
        }
        UserDefaults.standard.set(list, forKey: key)
    }

    /// Deletes a user-saved collection document and strips that tag from member notes (notes are kept).
    func deleteUserSavedCollectionNamed(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        removeRecentCollectionPickerName(t)
        updateIdsFromShortList(name: t, ids: [], note: nil, isAdd: false)
    }

    /// Deletes a note document and removes its id from any `Collections/{uid}/Name/*` membership.
    func deleteNoteEntry(_ entry: NoteEntry) {
        guard let id = entry.id, !id.isEmpty else { return }
        let foldersSnapshot = allFolders
        let entrySnapshot = entry

        // Optimistic: assign a new `entries` array so `@Published` fires immediately (in-place `removeAll` may not).
        // Carousels reflow as soon as the delete animation finishes, not when the snapshot listener catches up.
        let applyOptimistic: () -> Void = { [weak self] in
            guard let self else { return }
            let before = self.entries
            let filtered = before.filter { $0.id != id }
            guard filtered.count < before.count else { return }
            self.entries = filtered
        }
        if Thread.isMainThread {
            applyOptimistic()
        } else {
            DispatchQueue.main.async(execute: applyOptimistic)
        }

        db.collection("yourCollection").document(id).delete { [weak self] err in
            guard let self else { return }
            if err != nil {
                print("deleteNoteEntry: \(err!.localizedDescription)")
                DispatchQueue.main.async {
                    if !self.entries.contains(where: { $0.id == id }) {
                        var next = self.entries
                        next.append(entrySnapshot)
                        next.sort { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
                        self.entries = next
                    }
                }
                return
            }
            DispatchQueue.main.async {
                self.shortlist.removeAll { $0.id == id }
            }
            self.pruneNoteIdFromSavedCollectionDocuments(noteId: id, foldersSnapshot: foldersSnapshot) {
                DispatchQueue.main.async {
                    self.fetchUserSavedCollections(for: self.userId)
                }
            }
        }
    }

    private func pruneNoteIdFromSavedCollectionDocuments(noteId: String, foldersSnapshot: [ShortListItem], completion: @escaping () -> Void) {
        let affected = foldersSnapshot.filter { folder in
            let ids = folder.noteIds ?? folder.entries?.compactMap(\.id) ?? []
            return ids.contains(noteId)
        }
        guard !affected.isEmpty else {
            completion()
            return
        }
        let group = DispatchGroup()
        for folder in affected {
            let name = folder.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { continue }
            let prev = folder.noteIds ?? folder.entries?.compactMap(\.id) ?? []
            let newIds = prev.filter { $0 != noteId }
            group.enter()
            if newIds.isEmpty {
                removeUserCollectionDocument(name: name, userId: userId)
                removeRecentCollectionPickerName(name)
                DispatchQueue.main.async {
                    self.allFolders.removeAll { $0.id == name }
                }
                group.leave()
            } else {
                userSavedCollectionNameQuery(userId).document(name).updateData(["noteIds": newIds]) { err in
                    if err == nil {
                        self.legacyShortListNameQuery(self.userId).document(name).delete()
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main, execute: completion)
    }
    
    func removeUserCollectionDocument(name: String, userId: String) {
        userSavedCollectionNameQuery(userId).document(name).delete()
        legacyShortListNameQuery(userId).document(name).delete()
    }
    
    /// Merges the given entries' note IDs into an existing saved collection document.
    func appendEntriesToShortList(collectionName: String, entriesToAdd: [NoteEntry]) -> String {
        guard let folder = allFolders.first(where: { $0.id == collectionName }) else {
            return "Collection not found"
        }
        let beforeIds = Set(folder.noteIds ?? folder.entries?.compactMap(\.id) ?? [])
        var existingIds = beforeIds
        for entry in entriesToAdd {
            if let id = entry.id { existingIds.insert(id) }
        }
        let merged = Array(existingIds)
        let newlyTagged = merged.filter { !beforeIds.contains($0) }
        let data: [String: Any] = ["noteIds": merged]
        userSavedCollectionNameQuery(userId).document(collectionName).updateData(data) { err in
            if err == nil {
                self.legacyShortListNameQuery(self.userId).document(collectionName).delete()
                if newlyTagged.isEmpty {
                    self.fetchUserSavedCollections(for: self.userId)
                } else {
                    self.addSavedCollectionTagToNoteDocuments(collectionName: collectionName, noteIds: newlyTagged) {
                        self.fetchUserSavedCollections(for: self.userId)
                    }
                }
            } else {
                self.fetchUserSavedCollections(for: self.userId)
            }
        }
        return ""
    }
    
    func updateIdsFromShortList(name:String,ids:[String],note:NoteEntry?,isAdd:Bool = false) {
        if ids.isEmpty {
            let droppedIds = allFolders.first(where: { $0.id == name })?.noteIds
                ?? allFolders.first(where: { $0.id == name })?.entries?.compactMap(\.id)
                ?? []
            removeUserCollectionDocument(name: name, userId: userId)
            if let index = allFolders.firstIndex(where: {$0.id == name}) {
                allFolders.remove(at: index)
            }
            removeSavedCollectionTagFromNoteDocuments(collectionName: name, noteIds: droppedIds) {
                self.fetchUserSavedCollections(for: self.userId)
            }
        } else {
            let previous = Set(
                allFolders.first(where: { $0.id == name })?.noteIds
                    ?? allFolders.first(where: { $0.id == name })?.entries?.compactMap(\.id)
                    ?? []
            )
            let newSet = Set(ids)
            let removed = Array(previous.subtracting(newSet))
            let added = Array(newSet.subtracting(previous))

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
            userSavedCollectionNameQuery(userId).document(name).updateData(data) { err in
                if err == nil {
                    self.legacyShortListNameQuery(self.userId).document(name).delete()
                    let finish = { self.fetchUserSavedCollections(for: self.userId) }
                    if !removed.isEmpty {
                        self.removeSavedCollectionTagFromNoteDocuments(collectionName: name, noteIds: removed) {
                            if !added.isEmpty {
                                self.addSavedCollectionTagToNoteDocuments(collectionName: name, noteIds: added, completion: finish)
                            } else {
                                finish()
                            }
                        }
                    } else if !added.isEmpty {
                        self.addSavedCollectionTagToNoteDocuments(collectionName: name, noteIds: added, completion: finish)
                    } else {
                        finish()
                    }
                } else {
                    self.fetchUserSavedCollections(for: self.userId)
                }
            }
        }
      
    }
    
    func removeAll() {
        
    }
    
    /// Loads a single note by document ID (e.g. from a shared `/shared/:id` universal link).
    func fetchNoteByDocumentId(_ noteId: String, completion: @escaping (Result<NoteEntry, Error>) -> Void) {
        db.collection("yourCollection").document(noteId).getDocument { snapshot, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let snapshot = snapshot, snapshot.exists else {
                completion(.failure(NSError(
                    domain: "Upto.Firestore",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: "Note not found"]
                )))
                return
            }
            do {
                var entry = try snapshot.data(as: NoteEntry.self)
                if entry.id == nil {
                    entry.id = snapshot.documentID
                }
                completion(.success(entry))
            } catch {
                completion(.failure(error))
            }
        }
    }

    func getEntry(id:String) -> NoteEntry? {
        return self.entries.first(where: {$0.id == id})
    }

    // MARK: - Shared note import

    /// Decoded payload from the `shareNotePage` Cloud Function (?format=json).
    struct SharedNotePayload: Decodable {
        let noteId: String
        let field1: String
        let field1RichText: String?
        let selectedButton: String
        let timeFrame: String
        let photoURL: String?
        let linkURL: String?
        let links: [SharedNoteLink]?
        let linkTitle: String?
        let linkDescription: String?
        let senderUserId: String?

        struct SharedNoteLink: Decodable {
            let id: String
            let url: String
            let title: String

            private enum CodingKeys: String, CodingKey {
                case id, url, title
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                if let s = try? c.decode(String.self, forKey: .id) {
                    id = s
                } else if let n = try? c.decode(Int.self, forKey: .id) {
                    id = String(n)
                } else {
                    id = ""
                }
                url = (try? c.decode(String.self, forKey: .url)) ?? ""
                title = (try? c.decode(String.self, forKey: .title)) ?? ""
            }
        }

        private enum CodingKeys: String, CodingKey {
            case noteId, field1, field1RichText, selectedButton, timeFrame, photoURL, linkURL, links, linkTitle,
                 linkDescription, senderUserId
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            noteId = try c.decode(String.self, forKey: .noteId)
            field1 = (try? c.decode(String.self, forKey: .field1)) ?? ""
            field1RichText = try c.decodeIfPresent(String.self, forKey: .field1RichText)
            selectedButton = (try? c.decode(String.self, forKey: .selectedButton)) ?? "Story"
            timeFrame = (try? c.decode(String.self, forKey: .timeFrame)) ?? "1d"
            photoURL = try Self.decodeTrimmedURL(from: c, forKey: .photoURL)
            linkURL = try Self.decodeTrimmedURL(from: c, forKey: .linkURL)
            links = try c.decodeIfPresent([SharedNoteLink].self, forKey: .links)
            linkTitle = try c.decodeIfPresent(String.self, forKey: .linkTitle)
            linkDescription = try c.decodeIfPresent(String.self, forKey: .linkDescription)
            senderUserId = try c.decodeIfPresent(String.self, forKey: .senderUserId)
        }

        init(
            noteId: String,
            field1: String,
            field1RichText: String?,
            selectedButton: String,
            timeFrame: String,
            photoURL: String?,
            linkURL: String?,
            links: [SharedNoteLink]?,
            linkTitle: String?,
            linkDescription: String?,
            senderUserId: String?
        ) {
            self.noteId = noteId
            self.field1 = field1
            self.field1RichText = field1RichText
            self.selectedButton = selectedButton
            self.timeFrame = timeFrame
            self.photoURL = photoURL
            self.linkURL = linkURL
            self.links = links
            self.linkTitle = linkTitle
            self.linkDescription = linkDescription
            self.senderUserId = senderUserId
        }

        private static func decodeTrimmedURL(from c: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) throws -> String? {
            if let s = try c.decodeIfPresent(String.self, forKey: key) {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? nil : t
            }
            return nil
        }
    }

    struct SharedCollectionPayload: Decodable {
        let shareId: String
        let title: String
        let notes: [SharedNotePayload]
    }

    /// Creates a server-readable bundle for `shareNotePage` collection URLs. Caller opens WhatsApp with the returned `shareId`.
    func publishSharedCollectionBundle(title: String, noteIds: [String], completion: @escaping (Result<String, Error>) -> Void) {
        guard let uid = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: -1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        let unique = Array(Set(noteIds.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }))
        guard !unique.isEmpty else {
            completion(.failure(NSError(domain: "Upto", code: -2, userInfo: [NSLocalizedDescriptionKey: "Nothing to share"])))
            return
        }
        let shareId = UUID().uuidString
        let data: [String: Any] = [
            "ownerUserId": uid,
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "noteIds": unique,
            "createdAt": FieldValue.serverTimestamp(),
        ]
        db.collection("sharedCollectionBundles").document(shareId).setData(data) { error in
            if let error = error {
                completion(.failure(error))
            } else {
                completion(.success(shareId))
            }
        }
    }

    func fetchSharedNoteFromServer(_ noteId: String, completion: @escaping (Result<SharedNotePayload, Error>) -> Void) {
        let encoded = noteId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? noteId
        let urlString = "https://\(SharePayloadStore.shareWebHost)/shared/\(encoded)?format=json"
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "Upto", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid share URL"])))
            return
        }

        URLSession.shared.dataTask(with: url) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let data = data,
                  let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                completion(.failure(NSError(domain: "Upto", code: 404, userInfo: [NSLocalizedDescriptionKey: "Shared note not found"])))
                return
            }
            let mime = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
            let looksJson = mime.contains("json") || (String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespaces).first == "{")
            if !looksJson {
                completion(.failure(NSError(
                    domain: "Upto",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Couldn’t load this shared note. Try again after updating the app or contact support."]
                )))
                return
            }
            do {
                let payload = try JSONDecoder().decode(SharedNotePayload.self, from: data)
                completion(.success(payload))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    func fetchSharedCollectionFromServer(_ shareId: String, completion: @escaping (Result<SharedCollectionPayload, Error>) -> Void) {
        let encoded = shareId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? shareId
        let urlString = "https://\(SharePayloadStore.shareWebHost)/shared/collection/\(encoded)?format=json"
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "Upto", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid share URL"])))
            return
        }

        URLSession.shared.dataTask(with: url) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let data = data,
                  let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                completion(.failure(NSError(domain: "Upto", code: 404, userInfo: [NSLocalizedDescriptionKey: "Shared collection not found"])))
                return
            }
            do {
                let payload = try JSONDecoder().decode(SharedCollectionPayload.self, from: data)
                completion(.success(payload))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    func saveImportedNote(
        from payload: SharedNotePayload,
        contactName: String,
        collectionName: String? = nil,
        onDocumentCreated: ((String) -> Void)? = nil,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let uid = Auth.auth().currentUser?.uid else {
            completion(.failure(NSError(domain: "Upto", code: -1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }

        var data: [String: Any] = [
            "userId": uid,
            "field1": payload.field1,
            "selectedButton": payload.selectedButton,
            "timeFrame": payload.timeFrame,
            "createdAt": FieldValue.serverTimestamp(),
            "sharedFromNoteId": payload.noteId,
        ]
        let trimmedContact = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContact.isEmpty {
            data["contactName"] = trimmedContact
            data["contactNames"] = [trimmedContact]
        }
        let trimmedCollection = collectionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedCollection.isEmpty {
            data["collectionName"] = trimmedCollection
            data["collectionNames"] = [trimmedCollection]
        }
        if let photo = payload.photoURL {
            data["photoURL"] = photo
            data["photoURLs"] = [photo]
        }
        if let richText = payload.field1RichText { data["field1RichText"] = richText }
        if let linkURL = payload.linkURL { data["linkURL"] = linkURL }
        if let linkTitle = payload.linkTitle { data["linkTitle"] = linkTitle }
        if let linkDesc = payload.linkDescription { data["linkDescription"] = linkDesc }
        if let senderUid = payload.senderUserId { data["sharedFromUserId"] = senderUid }
        if let links = payload.links, !links.isEmpty {
            data["links"] = links.map { ["id": $0.id, "url": $0.url, "title": $0.title] }
        }

        // Explicit document ID so `documentID` is reliable for saved-collection sync (import batches).
        let docRef = db.collection("yourCollection").document()
        let newId = docRef.documentID
        docRef.setData(data) { error in
            if let error = error {
                completion(.failure(error))
            } else {
                onDocumentCreated?(newId)
                completion(.success(()))
            }
        }
    }

    deinit {
        if let savedCollectionSyncObserver {
            NotificationCenter.default.removeObserver(savedCollectionSyncObserver)
        }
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
    /// People on the moment; legacy `contactName` is merged on read (first / single).
    var contactNames: [String]? = nil
    var collectionName: String? = nil
    /// Saved user collections this note belongs to (View can show one stack per title). Legacy `collectionName` is merged on read.
    var collectionNames: [String]? = nil
    var selectedButton: String
    var timeFrame: String
    var photoURL: String?
    /// Additional / ordered photos; legacy `photoURL` is merged on read (typically first / cover).
    var photoURLs: [String]? = nil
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

    // Shared/imported note provenance
    var sharedFromUserId: String?
    var sharedFromNoteId: String?

    var isImportedSharedNote: Bool {
        sharedFromUserId != nil || sharedFromNoteId != nil
    }

    /// Merges `photoURLs` and legacy `photoURL` (deduped by normalized URL string, order preserved).
    func resolvedPhotoURLs() -> [String] {
        var raw: [String] = []
        if let arr = photoURLs {
            for s in arr {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { raw.append(t) }
            }
        }
        if let s = photoURL {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { raw.append(t) }
        }
        var seen = Set<String>()
        var out: [String] = []
        for t in raw {
            let k = NoteEntry.normalizedPhotoURLKey(t)
            if seen.insert(k).inserted {
                out.append(t)
            }
        }
        return out
    }

    static func normalizedPhotoURLKey(_ urlString: String) -> String {
        urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Firestore may store `contactNames` (array) and/or legacy `contactName` (string). Never drop either on read.
    func resolvedContactNames() -> [String] {
        var raw: [String] = []
        if let arr = contactNames {
            for s in arr {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { raw.append(t) }
            }
        }
        if let s = contactName {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { raw.append(t) }
        }
        var seen = Set<String>()
        var out: [String] = []
        for t in raw {
            let k = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if seen.insert(k).inserted {
                out.append(t)
            }
        }
        return out
    }

    /// Firestore may store `collectionNames` (array) and/or legacy `collectionName` (string). Never drop either on read.
    func resolvedSavedCollectionTitles() -> [String] {
        var raw: [String] = []
        if let arr = collectionNames {
            for s in arr {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { raw.append(t) }
            }
        }
        if let s = collectionName {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { raw.append(t) }
        }
        var seen = Set<String>()
        var out: [String] = []
        for t in raw {
            let k = NoteEntry.normalizedSavedCollectionKey(t)
            if seen.insert(k).inserted {
                out.append(t)
            }
        }
        return out
    }

    static func normalizedSavedCollectionKey(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }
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
