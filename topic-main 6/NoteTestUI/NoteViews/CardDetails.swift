
import SwiftUI
import Firebase

struct NoteDetailView: View {
    var isShortListItem = false
    @State var title: String = ""
    let entry: NoteEntry
    @Environment(\.presentationMode) var presentationMode
    @State private var offset = CGFloat.zero
    @State private var showingEditView = false
    @State private var showingDeleteAlert = false
    @State private var isEditing = false
    @State private var editedTitle: String
    @State private var showNameChange = false

    @EnvironmentObject var vm: FirestoreManager
    @State var errorMessage: AppError? = nil

    init(isShortListItem: Bool = false, title: String = "", entry: NoteEntry) {
        self.isShortListItem = isShortListItem
        self.title = title
        self.entry = entry
        self._editedTitle = State(initialValue: entry.field1)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 20) {
                    if let urlString = entry.photoURL, let url = URL(string: urlString) {
                        AsyncImage(url: url) { image in
                            image.resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: 350)
                                .clipped()
                                .cornerRadius(30)
                                .padding(.horizontal)
                                .shadow(color: Color.black.opacity(0.15), radius: 4, x: 2, y: 2)
                        } placeholder: {
                            Color.gray.frame(height: 350)
                                .cornerRadius(30)
                                .padding(.horizontal)
                        }
                    }

                    if isEditing {
                        TextEditor(text: $editedTitle)
                            .font(.system(size: 20))
                            .padding()
                            .frame(maxWidth: .infinity, minHeight: 200, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).stroke(Color.gray, lineWidth: 1))
                    } else {
                        Text(editedTitle)
                            .font(.system(size: 22))
                            .padding(.horizontal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.bottom, 80) // Space for floating buttons
            }
            .coordinateSpace(name: "scroll")
            .onPreferenceChange(ViewOffsetKey.self) { offset in
                self.offset = offset
            }
            .gesture(DragGesture().onChanged { gesture in
                if offset <= 0 {
                    let dragOffset = gesture.translation.height
                    if dragOffset > 0 {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            })
            .sheet(isPresented: $showNameChange) {
                AddShortListNameView(text: title, onTapSave: { text in
                    showNameChange.toggle()
                    let error = vm.nameChangeOfFolder(name: title, newName: text)
                    if error != nil {
                        errorMessage = AppError(errorMessage: error ?? "")
                    } else {
                        title = text
                    }
                })
            }
            .sheet(item: $errorMessage, content: { message in
                AppErrorView(errorName: $errorMessage)
            })

            // Floating Icons (Edit, Share, Delete)
            HStack(spacing: 30) {
                FloatingButton(icon: isEditing ? "checkmark.circle" : "pencil.circle") {
                    if isEditing {
                        saveChanges()
                    }
                    isEditing.toggle()
                }

                FloatingButton(icon: "square.and.arrow.up.circle") {
                    shareNoteOnWhatsApp()
                }

                FloatingButton(icon: "trash.circle") {
                    showingDeleteAlert = true
                }
                .alert(isPresented: $showingDeleteAlert) {
                    Alert(
                        title: Text("Delete Entry"),
                        message: Text("Are you sure you want to delete this entry?"),
                        primaryButton: .destructive(Text("Delete")) {
                            deleteEntry(entry)
                        },
                        secondaryButton: .cancel()
                    )
                }
            }
            .padding(.bottom, 20)
            .background(Color.clear)
        }
        .navigationBarHidden(!isShortListItem)
    }

    func saveChanges() {
        let db = Firestore.firestore()
        if let entryId = entry.id {
            db.collection("yourCollection").document(entryId).updateData(["field1": editedTitle]) { error in
                if let error = error {
                    print("Error updating document: \(error)")
                } else {
                    print("Document successfully updated")
                }
            }
        } else {
            print("Error: entry.id is nil")
        }
    }

    func deleteEntry(_ entry: NoteEntry) {
        let db = Firestore.firestore()
        if let entryId = entry.id {
            db.collection("yourCollection").document(entryId).delete { error in
                if let error = error {
                    print("Error deleting document: \(error)")
                } else {
                    print("Document successfully deleted")
                    presentationMode.wrappedValue.dismiss()
                }
            }
        }
    }

//    func shareNoteOnWhatsApp() {
//        guard let imageUrl = entry.photoURL else {
//            print("Error: No image URL found for this note.")
//            return
//        }
//
//        let deepLink = "conversationnotes://add?title=\(editedTitle)&imageUrl=\(imageUrl)"
//        let webLink = "https://conversationnotes-e34b2.web.app?id=\(entry.id ?? "unknown")"
//
//        let message = """
//        📌 *Note: \(editedTitle)*
//
//        \(editedTitle)
//
//        📷 Open in app: [Click Here](\(deepLink))
//        🌐 View on web: [Click Here](\(webLink))
//        """
//
//        let encodedMessage = message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
//        let whatsappURL = URL(string: "whatsapp://send?text=\(encodedMessage)")!
//
//        if UIApplication.shared.canOpenURL(URL(string: "conversationnotes://")!) {
//            UIApplication.shared.open(whatsappURL)
//        } else {
//            if let url = URL(string: webLink) {
//                UIApplication.shared.open(url)
//            } else {
//                print("Invalid web link")
//            }
//        }
//    }
    

//    func shareNoteOnWhatsApp() {
//        guard let imageUrl = entry.photoURL else {
//            print("Error: No image URL found for this note.")
//            return
//        }
//
//        // Encode parameters for deep link
//        guard let encodedTitle = editedTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
//              let encodedImageUrl = imageUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
//            print("Error encoding parameters for deep link")
//            return
//        }
//
//        let deepLink = "conversationnotes://add?title=\(encodedTitle)&imageUrl=\(encodedImageUrl)"
//
//        // Encode entry ID for web link
//        let entryIDEncoded = (entry.id ?? "unknown").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "unknown"
//        let webLink = "https://conversationnotes-e34b2.web.app?id=\(entryIDEncoded)"
//
//        let message = """
//        📌 *Note: \(editedTitle)*
//
//        \(editedTitle)
//
//        🌐 View on web: \(webLink)
//        📷 Open in app: \(deepLink)
//        """
//
//        // Encode message for URL safety
//        guard let encodedMessage = message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
//            print("Error encoding message")
//            return
//        }
//
//        if let whatsappURL = URL(string: "whatsapp://send?text=\(encodedMessage)"),
//           UIApplication.shared.canOpenURL(whatsappURL) {
//            UIApplication.shared.open(whatsappURL)
//        } else {
//            print("WhatsApp is not installed or URL scheme is blocked.")
//        }
//    }
    
    
    func shareNoteOnWhatsApp() {
        guard let imageUrl = entry.photoURL else {
            print("Error: No image URL found for this note.")
            return
        }

        // Encode parameters for deep link
        guard let encodedTitle = editedTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let encodedImageUrl = imageUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) 
              
        else {
            print("Error encoding parameters for deep link")
            return
        }

        
       
        let deepLink = "conversationnotes://add?title=\(encodedTitle)&imageUrl=\(encodedImageUrl)"

        // Encode entry ID for web link
        let entryIDEncoded = (entry.id ?? "unknown").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "unknown"
        let webLink = "https://conversationnotes-e34b2.web.app?id=\(entryIDEncoded)"
       
        // Universal Link (replace with your domain)
               let universalLink = "https://conversationnotes-e34b2.web.app/add?title=\(encodedTitle)&imageUrl=\(encodedImageUrl)&id=\(entryIDEncoded)"
               
        let message = """
        📌 *Note: \(editedTitle)*

        \(editedTitle)

        🌐 View on web: \(webLink)
        📷 Open in app: \(universalLink)
        """

        // Encode message for URL safety
        guard let encodedMessage = message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            print("Error encoding message")
            return
        }

        if let whatsappURL = URL(string: "whatsapp://send?text=\(encodedMessage)"),
           UIApplication.shared.canOpenURL(whatsappURL) {
            UIApplication.shared.open(whatsappURL)
        } else {
            print("WhatsApp is not installed or URL scheme is blocked.")
        }
    }
    
}

// Floating Button Component
struct FloatingButton: View {
    var icon: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 30))
                .foregroundColor(.black)
                .padding()
                .background(Color.white.opacity(0.9))
                .clipShape(Circle())
                .shadow(radius: 5)
        }
    }
}

// Helper to track the offset in the scroll view
struct ViewOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}


