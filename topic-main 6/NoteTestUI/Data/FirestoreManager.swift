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
