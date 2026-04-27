
import SwiftUI
import UIKit
import Foundation
import Firebase
import FirebaseStorage
import PhotosUI

struct NoteDetailView: View {
    var isShortListItem = false
    @State var title: String = ""
    let entry: NoteEntry
    var onEditRequested: ((NoteEntry) -> Void)? = nil
    @Environment(\.presentationMode) var presentationMode
    @State private var offset = CGFloat.zero
    @State private var showingEditView = false
    @State private var showingDeleteAlert = false
    @State private var isEditing = false
    @State private var editedTitle: String
    @State private var editedCategory: String
    @State private var selectedConfirmedClusterId: String?
    @State private var showNameChange = false
    @AppStorage(CategoryStore.customCategoryDefaultsKey) private var customCategoryName: String = ""
    private var categories: [String] { CategoryStore.addCategories(custom: customCategoryName) }
    private var recentCustomCategoryNamesForPicker: [String] {
        guard let name = CategoryStore.customCategoryDisplayName(from: customCategoryName), !name.isEmpty else {
            return []
        }
        return [name]
    }
    @State private var showCustomCategorySheet: Bool = false

    // Image editing state
    @State private var currentPhotoURL: String?
    @State private var showImageActionButtons = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var showImageSearchSheet = false
    @State private var selectedImageUrl: String?

    @EnvironmentObject var vm: FirestoreManager
    @State var errorMessage: AppError? = nil

    private var detailContactNames: [String] {
        entry.resolvedContactNames()
    }

    private var detailContactLine: String {
        detailContactNames.joined(separator: ", ")
    }

    private var detailCollectionTitles: [String] {
        entry.resolvedSavedCollectionTitles()
    }

    private var detailCollectionLine: String {
        detailCollectionTitles.joined(separator: ", ")
    }

    private var detailCollectionIconVariant: CollectionIconBadge.Variant {
        let titles = detailCollectionTitles
        guard !titles.isEmpty else { return .singleCard }
        if titles.count > 1 { return .multipleCards }
        var sizesByNormTitle: [String: Int] = [:]
        for folder in vm.allFolders {
            let raw = folder.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty else { continue }
            let key = NoteEntry.normalizedSavedCollectionKey(raw)
            let noteCount = Set(folder.noteIds ?? folder.entries?.compactMap(\.id) ?? []).count
            sizesByNormTitle[key] = max(sizesByNormTitle[key] ?? 0, noteCount)
        }
        for raw in titles {
            let key = NoteEntry.normalizedSavedCollectionKey(raw)
            if (sizesByNormTitle[key] ?? 0) > 1 {
                return .multipleCards
            }
        }
        return .singleCard
    }

    private var isSharedNote: Bool {
        entry.sharedFromUserId != nil || entry.sharedFromNoteId != nil
    }

    private func removeStoredCustomCategoryInDetail(named name: String) {
        let sanitized = CategoryStore.sanitizeCustomCategoryInput(name)
        guard !sanitized.isEmpty else { return }
        guard let stored = CategoryStore.customCategoryDisplayName(from: customCategoryName),
              CategoryStore.normalizedKey(stored) == CategoryStore.normalizedKey(sanitized) else {
            return
        }
        customCategoryName = ""
        let newCats = CategoryStore.addCategories(custom: customCategoryName)
        if !newCats.contains(editedCategory) {
            editedCategory = newCats.first ?? "Story"
        }
    }

    init(
        isShortListItem: Bool = false,
        title: String = "",
        entry: NoteEntry,
        onEditRequested: ((NoteEntry) -> Void)? = nil
    ) {
        self.isShortListItem = isShortListItem
        self.title = title
        self.entry = entry
        self.onEditRequested = onEditRequested
        let plainTitle = NoteDetailView.plainText(from: entry.field1RichText) ?? entry.field1
        self._editedTitle = State(initialValue: plainTitle)
        self._editedCategory = State(initialValue: entry.selectedButton)
        self._currentPhotoURL = State(initialValue: entry.resolvedPhotoURLs().first)
        self._selectedConfirmedClusterId = State(initialValue: entry.confirmedClusterId)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        Button(action: {
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.black)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Back")
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)

                    if let urlString = currentPhotoURL, let url = URL(string: urlString) {
                        ZStack(alignment: .bottomTrailing) {
                            LocalCachedImage(url: url) { image in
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

                            if !detailContactNames.isEmpty || !detailCollectionTitles.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    if !detailContactNames.isEmpty {
                                        HStack(spacing: -8) {
                                            ForEach(Array(detailContactNames.prefix(4)), id: \.self) { name in
                                                if isSharedNote {
                                                    SharedByInitialsBadge(name: name, size: 34)
                                                } else {
                                                    ContactInitialsBadge(name: name, size: 34)
                                                }
                                            }
                                        }
                                        if detailContactNames.count > 4 {
                                            Text("+\(detailContactNames.count - 4)")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    if !detailCollectionTitles.isEmpty {
                                        CollectionIconBadge(size: 34, variant: detailCollectionIconVariant)
                                    }
                                }
                                .padding(.leading, 28)
                                .padding(.top, 20)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                            }

                            if isEditing {
                                Button(action: {
                                    withAnimation {
                                        showImageActionButtons.toggle()
                                    }
                                }) {
                                    Image(systemName: "pencil.circle.fill")
                                        .font(.system(size: 30))
                                        .foregroundColor(.black)
                                        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                                        .background(Color.white.opacity(0.9))
                                        .clipShape(Circle())
                                }
                                .overlay(alignment: .top) {
                                    if showImageActionButtons {
                                        VStack(spacing: 10) {
                                            MiniFloatingButton(icon: "wand.and.stars") {
                                                selectedImageUrl = nil
                                                showImageSearchSheet = true
                                            }
                                            MiniFloatingButton(icon: "photo") {
                                                showPhotoPicker = true
                                            }
                                        }
                                        // Place the entire (2-button) stack above the pen.
                                        // Mini button diameter is ~38pt; stack height ≈ 38*2 + 10 spacing = 86.
                                        // Add ~10pt breathing room between the stack and the pen.
                                        .offset(y: -96)
                                    }
                                }
                                .padding(.trailing, 22) // keep pen in same place
                                .padding(.bottom, 30)
                            }
                        }
                    } else {
                        if !detailContactNames.isEmpty || !detailCollectionTitles.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                if !detailContactNames.isEmpty {
                                    HStack(alignment: .center, spacing: 10) {
                                        HStack(spacing: -8) {
                                            ForEach(Array(detailContactNames.prefix(4)), id: \.self) { name in
                                                if isSharedNote {
                                                    SharedByInitialsBadge(name: name, size: 34)
                                                } else {
                                                    ContactInitialsBadge(name: name, size: 34)
                                                }
                                            }
                                        }
                                        Text(detailContactLine)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.black)
                                            .lineLimit(2)
                                        Spacer()
                                    }
                                }
                                if !detailCollectionTitles.isEmpty {
                                    HStack {
                                        CollectionIconBadge(size: 34, variant: detailCollectionIconVariant)
                                        Text(detailCollectionLine)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.black)
                                            .lineLimit(2)
                                        Spacer()
                                    }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    if isEditing {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(categories, id: \.self) { category in
                                    Button(action: {
                                        editedCategory = category
                                    }) {
                                        Text(category)
                                            .font(.system(size: 12))
                                            .foregroundColor(editedCategory == category ? .white : .black)
                                            .padding(.vertical, 8)
                                            .padding(.horizontal, 14)
                                            .background(editedCategory == category ? Color.black : Color.white)
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(Color.black, lineWidth: 1))
                                    }
                                }
                                
                                Button(action: {
                                    showCustomCategorySheet = true
                                }) {
                                    Text("+ Category")
                                        .font(.system(size: 12))
                                        .foregroundColor(.black)
                                        .padding(.vertical, 8)
                                        .padding(.horizontal, 14)
                                        .background(Color.white)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(Color.black, lineWidth: 1))
                                }
                            }
                            .padding(.horizontal)
                        }
                        .sheet(isPresented: $showCustomCategorySheet) {
                            CustomCategoryEditorSheet(
                                recentNames: recentCustomCategoryNamesForPicker,
                                reserved: CategoryStore.customCategoryReservedNames,
                                onSave: { name in
                                    customCategoryName = name
                                    editedCategory = name
                                },
                                onRemoveRecent: { removeStoredCustomCategoryInDetail(named: $0) }
                            )
                        }

                        TextEditor(text: $editedTitle)
                            .font(.system(size: 14))
                            .padding()
                            .frame(maxWidth: .infinity, minHeight: 200, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).stroke(Color.gray, lineWidth: 1))
                        
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Confirmed cluster")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.black)
                            
                            Menu {
                                Button("None") {
                                    selectedConfirmedClusterId = nil
                                }
                                
                                if !vm.confirmedClusters.isEmpty {
                                    ForEach(vm.confirmedClusters, id: \.id) { cluster in
                                        Button(cluster.label ?? "Untitled") {
                                            selectedConfirmedClusterId = cluster.id
                                        }
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(
                                        vm.confirmedClusters.first(where: { $0.id == selectedConfirmedClusterId })?.label
                                        ?? "None"
                                    )
                                    .foregroundColor(.black)
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .foregroundColor(.gray)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.6), lineWidth: 1))
                            }
                            
                            if selectedConfirmedClusterId != nil {
                                Text("This note will be anchored and won't move automatically.")
                                    .font(.system(size: 12))
                                    .foregroundColor(.gray)
                            }
                        }
                        .padding(.horizontal)
                    } else {
                        Group {
                            if let attributed = NoteDetailView.attributedText(from: entry.field1RichText) {
                                Text(attributed)
                            } else {
                                let attributed = (try? AttributedString(markdown: editedTitle)) ?? AttributedString(editedTitle)
                                Text(attributed)
                            }
                        }
                        .font(.system(size: 16))
                        .padding(.horizontal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let description = entry.linkDescription,
                       !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(description)
                            .font(.system(size: 14))
                            .foregroundColor(.gray)
                            .padding(.horizontal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    LinkPreviewList(links: resolvedLinks)
                        .padding(.top, 8)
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

            // Photo picker sheet
            .sheet(isPresented: $showPhotoPicker) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    Text("Open Photos")
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.black)
                        .cornerRadius(30)
                        .shadow(radius: 5)
                        .padding(3)
                }
            }
            .onChange(of: selectedPhotoItem) { newItem in
                Task {
                    guard let newItem = newItem else { return }
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await MainActor.run {
                            self.photoData = data
                            self.showPhotoPicker = false
                            replacePhotoWithLocalData()
                        }
                    }
                }
            }

            // Image search ("wand") sheet
            .sheet(isPresented: $showImageSearchSheet, onDismiss: {
                if let url = selectedImageUrl {
                    replacePhotoWithRemoteURL(url)
                }
            }) {
                ImageSearchSheet(
                    textEntry: editedTitle,
                    selectedImageUrl: $selectedImageUrl,
                    showSheet: $showImageSearchSheet
                )
            }

            // Floating Icons (Edit, Share, Delete)
            HStack(spacing: 30) {
                FloatingButton(icon: isEditing ? "checkmark.circle" : "pencil.circle") {
                    if let onEditRequested {
                        onEditRequested(entry)
                    } else {
                        if isEditing {
                            saveChanges()
                        }
                        isEditing.toggle()
                    }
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
    }

    private var resolvedLinks: [NoteLink] {
        if let links = entry.links, !links.isEmpty {
            return links
        }
        if let linkURL = entry.linkURL {
            return [NoteLink(id: linkURL, url: linkURL, title: "Link")]
        }
        if let linkURL = extractFirstLink(from: editedTitle) {
            return [NoteLink(id: linkURL, url: linkURL, title: "Link")]
        }
        return []
    }

    func saveChanges() {
        let db = Firestore.firestore()
        if let entryId = entry.id {
            var updates: [String: Any] = [
                "field1": editedTitle,
                "selectedButton": editedCategory
            ]
            updates["field1RichText"] = FieldValue.delete()
            
            if let confirmedId = selectedConfirmedClusterId, !confirmedId.isEmpty {
                updates["manuallyAssigned"] = true
                updates["confirmedClusterId"] = confirmedId
                updates["autoSemanticClusterId"] = FieldValue.delete()
                updates["autoSemanticScore"] = FieldValue.delete()
            } else {
                // Return to the automatic clustering pool.
                updates["manuallyAssigned"] = false
                updates["confirmedClusterId"] = FieldValue.delete()
            }

            db.collection("yourCollection").document(entryId).updateData(updates) { error in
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

    private func replacePhotoWithLocalData() {
        guard let data = photoData else { return }
        uploadDetailPhoto(data) { result in
            switch result {
            case .success(let url):
                updateEntryPhotoURL(url.absoluteString)
            case .failure(let error):
                print("Error uploading new photo: \(error)")
            }
        }
    }

    private func replacePhotoWithRemoteURL(_ rawURL: String) {
        guard let remoteURL = normalizedRemoteImageURL(from: rawURL) else {
            // Fall back to using the raw URL directly
            updateEntryPhotoURL(rawURL)
            return
        }

        var request = URLRequest(
            url: remoteURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error = error {
                print("Error fetching remote image: \(error)")
                DispatchQueue.main.async {
                    self.updateEntryPhotoURL(remoteURL.absoluteString)
                }
                return
            }
            guard
                let data,
                let image = UIImage(data: data),
                let jpeg = image.jpegData(compressionQuality: 0.85)
            else {
                DispatchQueue.main.async {
                    self.updateEntryPhotoURL(remoteURL.absoluteString)
                }
                return
            }

            self.uploadDetailPhoto(jpeg) { result in
                switch result {
                case .success(let uploadedURL):
                    self.updateEntryPhotoURL(uploadedURL.absoluteString)
                case .failure:
                    self.updateEntryPhotoURL(remoteURL.absoluteString)
                }
            }
        }.resume()
    }

    private func normalizedRemoteImageURL(from rawURL: String) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            return URL(string: encoded)
        }
        return nil
    }

    private func uploadDetailPhoto(_ photoData: Data, completion: @escaping (Result<URL, Error>) -> Void) {
        let storageRef = Storage.storage().reference()
        let photoRef = storageRef.child("photos/\(UUID().uuidString).jpg")

        photoRef.putData(photoData, metadata: nil) { _, error in
            if let error = error {
                completion(.failure(error))
                return
            }

            photoRef.downloadURL { url, error in
                if let error = error {
                    completion(.failure(error))
                } else if let url = url {
                    completion(.success(url))
                }
            }
        }
    }

    private func updateEntryPhotoURL(_ url: String?) {
        guard let entryId = entry.id else {
            print("Error: entry.id is nil")
            return
        }

        let db = Firestore.firestore()
        var updates: [String: Any] = [:]
        if let url = url {
            updates["photoURL"] = url
            updates["photoURLs"] = [url]
        } else {
            updates["photoURL"] = FieldValue.delete()
            updates["photoURLs"] = FieldValue.delete()
        }

        db.collection("yourCollection").document(entryId).updateData(updates) { error in
            if let error = error {
                print("Error updating photoURL: \(error)")
            } else {
                print("photoURL successfully updated")
            }
        }

        currentPhotoURL = url
    }

    func extractFirstLink(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }

        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = detector.firstMatch(in: trimmed, options: [], range: range),
              let urlRange = Range(match.range, in: trimmed) else {
            return nil
        }

        return String(trimmed[urlRange])
    }

    static func attributedText(from base64: String?) -> AttributedString? {
        guard let base64 = base64,
              let data = Data(base64Encoded: base64),
              let nsAttr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
              ) else {
            return nil
        }
        return AttributedString(nsAttr)
    }
    
    static func plainText(from base64: String?) -> String? {
        guard let base64 = base64,
              let data = Data(base64Encoded: base64),
              let nsAttr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
              ) else {
            return nil
        }
        return nsAttr.string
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
        guard let entryId = entry.id else {
            print("Error: Cannot share without entry id.")
            return
        }

        let pathEncoded = entryId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? entryId
        let shareURL = "https://\(SharePayloadStore.shareWebHost)/shared/\(pathEncoded)"

        // WhatsApp must receive the real URL to fetch the preview (image + title). The title appears
        // once there via og:title; repeating it here duplicates what you see in the chat.
        let message = shareURL

        SharePayloadStore.openWhatsApp(message: message)
    }
    
}

// Floating Button Component
struct FloatingButton: View {
    var icon: String
    /// SF Symbol point size (default matches original 30pt look).
    var iconSize: CGFloat = 30
    /// Padding around the icon inside the circle.
    var contentPadding: CGFloat = 16
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
                .foregroundColor(.black)
                .padding(contentPadding)
                .background(Color.white.opacity(0.9))
                .clipShape(Circle())
                .shadow(radius: 5)
        }
    }
}

struct MiniFloatingButton: View {
    var icon: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(.black)
                .padding(10)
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


