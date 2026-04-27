import SwiftUI
import UIKit
import FirebaseAuth

private struct CollectionImportItem: Identifiable {
    var id: String { payload.noteId }
    var payload: FirestoreManager.SharedNotePayload
    var isSelected: Bool
}

/// Sits where the heart is on `StoryCard`; same on/off footprint; 44×44 minimum hit target.
private struct CollectionCardSelectionControl: View {
    let isSelected: Bool
    let action: () -> Void
    private let glyphSize: CGFloat = 22

    var body: some View {
        Button(action: action) {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(Color.black)
                        .frame(width: glyphSize, height: glyphSize)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                } else {
                    Circle()
                        .strokeBorder(Color.gray.opacity(0.75), lineWidth: 2)
                        .background(Circle().fill(Color.white.opacity(0.95)))
                        .frame(width: glyphSize, height: glyphSize)
                }
            }
            .frame(width: glyphSize, height: glyphSize)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SharedCollectionPreviewView: View {
    let shareId: String
    /// When non-nil (root overlay), closing calls this instead of `dismiss()`.
    var onDismiss: (() -> Void)?

    @EnvironmentObject var firestoreManager: FirestoreManager
    @Environment(\.dismiss) private var dismiss

    @State private var collectionTitle: String = ""
    @State private var items: [CollectionImportItem] = []
    @State private var loadError: String?
    @State private var isLoading = true
    @State private var isSaving = false

    @State private var showContactPicker = false
    @State private var recentContactNames: [String] = []

    @State private var detailItemId: String?
    @State private var showCollectionRename = false
    @State private var collectionRenameDraft: String = ""

    init(shareId: String, onDismiss: (() -> Void)? = nil) {
        self.shareId = shareId
        self.onDismiss = onDismiss
    }

    private var totalCount: Int { items.count }
    private var selectedCount: Int { items.filter(\.isSelected).count }

    var body: some View {
        ZStack(alignment: .bottom) {
            if isLoading {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Loading shared collection…")
                        .font(.system(size: 14))
                        .foregroundColor(.gray)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
            } else if let error = loadError {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 36))
                        .foregroundColor(.gray)
                    Text(error)
                        .font(.system(size: 14))
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                    Button("Dismiss") { close() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.black)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
            } else {
                mainContent
            }
        }
        .background(Color.white)
        .onAppear {
            resignFirstResponderFromBackgroundFields()
            loadCollection()
        }
        .sheet(isPresented: Binding(
            get: { detailItemId != nil },
            set: { if !$0 { detailItemId = nil } }
        )) {
            if let id = detailItemId, let idx = items.firstIndex(where: { $0.payload.noteId == id }) {
                SharedCollectionNoteDetailSheet(item: $items[idx])
            }
        }
        .sheet(isPresented: $showCollectionRename) {
            NavigationStack {
                Form {
                    TextField("Collection name", text: $collectionRenameDraft)
                        .textInputAutocapitalization(.words)
                }
                .navigationTitle("Rename collection")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showCollectionRename = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let t = collectionRenameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !t.isEmpty { collectionTitle = t }
                            showCollectionRename = false
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: showCollectionRename) { show in
            if show {
                collectionRenameDraft = collectionTitle
            }
        }
        .sheet(isPresented: $showContactPicker) {
            ContactPickerSheet(
                recentNames: recentContactNames,
                onSelect: { name in
                    saveSelected(contactName: name)
                },
                navigationTitle: "Tag who shared these notes",
                leadingToolbarTitle: "Back",
                showsSkip: true,
                onSkip: {
                    saveSelected(contactName: "")
                }
            )
        }
    }

    private var mainContent: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 8) {
                            CollectionStackCardsGlyph(symbolSize: 17, style: .layeredSurface)
                                .opacity(0.6)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Shared collection")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.black.opacity(0.7))
                                Text(collectionTitle)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(.black)
                                Text("\(selectedCount)/\(totalCount) selected")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.gray)
                            }
                            Spacer(minLength: 0)
                            Button(action: close) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(.black)
                                    .frame(minWidth: 44, minHeight: 44, alignment: .topTrailing)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Close")
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 28)

                        if items.isEmpty {
                            Color.clear
                                .frame(height: 18)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 10) {
                                    ForEach(Array(items.indices), id: \.self) { idx in
                                        sharedCollectionCarouselCard(item: $items[idx])
                                    }
                                }
                                .padding(.horizontal)
                                .padding(.vertical, 14)
                            }
                            .frame(minHeight: 210, alignment: .center)
                        }
                    }
                    .padding(.bottom, 170)
                }
            }

            // Primary action matches profile-style black buttons; edit/delete stay as floating circles below.
            VStack(spacing: 24) {
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        guard selectedCount > 0, !isSaving else { return }
                        showContactPicker = true
                    } label: {
                        Text("Add Collection")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 18)
                            .background(Color.black)
                            .cornerRadius(30)
                    }
                    .opacity(selectedCount > 0 && !isSaving ? 1 : 0.45)
                    .disabled(selectedCount == 0 || isSaving)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 30) {
                    FloatingButton(icon: "pencil.circle", iconSize: 26, contentPadding: 12) {
                        showCollectionRename = true
                    }

                    FloatingButton(icon: "trash.circle", iconSize: 26, contentPadding: 12) {
                        close()
                    }
                }
            }
            .padding(.bottom, 20)
            .background(Color.clear)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    /// Mirrors `StoryCard` layout: image + title + bottom row; selection control replaces the heart (same slot, default on).
    private func sharedCollectionCarouselCard(item: Binding<CollectionImportItem>) -> some View {
        let binding = item
        let isOn = binding.wrappedValue.isSelected
        let payload = binding.wrappedValue.payload
        let noteId = payload.noteId

        return VStack(spacing: 10) {
            Group {
                if let urlString = payload.photoURL, let url = URL(string: urlString) {
                    LocalCachedImage(url: url) { image in
                        image.resizable()
                    } placeholder: {
                        Color.gray
                    }
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 134, height: 80)
                    .clipped()
                    .cornerRadius(15)
                } else {
                    Color.gray
                        .frame(width: 134, height: 80)
                        .cornerRadius(15)
                }

                Text(payload.field1)
                    .font(Font.custom("Urbanist", size: 14).weight(.bold))
                    .lineLimit(2)
                    .foregroundColor(.black)
                    .padding(.horizontal)
                    .multilineTextAlignment(.leading)
                    .frame(width: 134, height: 40, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                detailItemId = noteId
            }

            HStack {
                Spacer()
                CollectionCardSelectionControl(isSelected: isOn) {
                    binding.wrappedValue.isSelected.toggle()
                }
                .padding(.trailing, 5)
            }
            .padding(.bottom, 5)
            .frame(width: 134)
        }
        .background(Color.white)
        .cornerRadius(15)
        .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
        .frame(width: 134)
    }

    private func close() {
        if let onDismiss {
            onDismiss()
        } else {
            dismiss()
        }
    }

    /// Shared collection opens as an overlay while Add tab fields may still be first responder.
    private func resignFirstResponderFromBackgroundFields() {
        DispatchQueue.main.async {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    private func loadCollection() {
        loadRecentContacts()
        firestoreManager.fetchSharedCollectionFromServer(shareId) { result in
            DispatchQueue.main.async {
                isLoading = false
                switch result {
                case .success(let payload):
                    collectionTitle = payload.title
                    items = payload.notes.map {
                        CollectionImportItem(payload: $0, isSelected: true)
                    }
                    let sharedPrefetch = payload.notes.prefix(50).compactMap { note -> URL? in
                        guard let s = note.photoURL?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
                        return URL(string: s)
                    }
                    ImageLocalStore.shared.prefetch(urls: Array(sharedPrefetch))
                case .failure(let err):
                    loadError = err.localizedDescription
                }
            }
        }
    }

    private func saveSelected(contactName: String) {
        addRecentContact(contactName)

        let coll = collectionTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        let toSave = items.filter(\.isSelected).map(\.payload)
        guard !toSave.isEmpty else { return }

        isSaving = true
        saveImportedNotesSequentially(
            notePayloads: toSave,
            contactName: contactName,
            collectionName: coll,
            index: 0,
            importedNoteIds: []
        )
    }

    private func saveImportedNotesSequentially(
        notePayloads: [FirestoreManager.SharedNotePayload],
        contactName: String,
        collectionName: String,
        index: Int,
        importedNoteIds: [String]
    ) {
        if index >= notePayloads.count {
            DispatchQueue.main.async {
                isSaving = false
                let coll = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !coll.isEmpty, !importedNoteIds.isEmpty else {
                    close()
                    return
                }
                firestoreManager.recordRecentCollectionPickerName(coll)
                firestoreManager.ensureNotesInUserSavedCollection(
                    userId: firestoreManager.userId,
                    collectionName: coll,
                    noteIds: importedNoteIds
                ) {
                    // Refetch + hydrate completed; dismiss so Collections tab shows the new carousel.
                    close()
                }
            }
            return
        }

        var ids = importedNoteIds
        firestoreManager.saveImportedNote(
            from: notePayloads[index],
            contactName: contactName,
            collectionName: collectionName.isEmpty ? nil : collectionName,
            onDocumentCreated: { noteId in
                ids.append(noteId)
            }
        ) { result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    saveImportedNotesSequentially(
                        notePayloads: notePayloads,
                        contactName: contactName,
                        collectionName: collectionName,
                        index: index + 1,
                        importedNoteIds: ids
                    )
                case .failure(let err):
                    isSaving = false
                    loadError = err.localizedDescription
                }
            }
        }
    }

    private func recentContactsKey() -> String? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return "recentContacts.\(uid)"
    }

    private func loadRecentContacts() {
        guard let key = recentContactsKey() else { return }
        recentContactNames = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    private func addRecentContact(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let normalized = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            recentContactNames.removeAll { existing in
                existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalized
            }
            recentContactNames.insert(name, at: 0)
            if recentContactNames.count > 50 { recentContactNames = Array(recentContactNames.prefix(50)) }
            if let key = recentContactsKey() {
                UserDefaults.standard.set(recentContactNames, forKey: key)
            }
        }
    }
}

// MARK: - Per-note detail (edit in flow)

private struct SharedCollectionNoteDetailSheet: View {
    @Binding var item: CollectionImportItem
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var editedTitle: String = ""

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 20) {
                        if let urlString = item.payload.photoURL, let url = URL(string: urlString) {
                            LocalCachedImage(url: url) { image in
                                image.resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: 320)
                                    .clipped()
                                    .cornerRadius(24)
                                    .padding(.horizontal)
                                    .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
                            } placeholder: {
                                Color.gray.frame(height: 320)
                                    .cornerRadius(24)
                                    .padding(.horizontal)
                            }
                        }

                        if isEditing {
                            TextEditor(text: $editedTitle)
                                .font(.system(size: 14))
                                .padding()
                                .frame(maxWidth: .infinity, minHeight: 200, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10).stroke(Color.gray, lineWidth: 1))
                                .padding(.horizontal)
                        } else {
                            Text(item.payload.field1)
                                .font(.system(size: 16))
                                .padding(.horizontal)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if let description = item.payload.linkDescription,
                           !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(description)
                                .font(.system(size: 14))
                                .foregroundColor(.gray)
                                .padding(.horizontal)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.bottom, 88)
                }

                VStack(spacing: 0) {
                    Divider()
                    HStack(spacing: 30) {
                        FloatingButton(icon: isEditing ? "checkmark.circle" : "pencil.circle") {
                            if isEditing {
                                applyEditedTitle()
                                isEditing = false
                            } else {
                                editedTitle = item.payload.field1
                                isEditing = true
                            }
                        }

                        FloatingButton(icon: "xmark.circle") {
                            if isEditing {
                                isEditing = false
                            }
                            applyEditedTitle()
                            dismiss()
                        }
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(.ultraThinMaterial)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        if isEditing {
                            applyEditedTitle()
                            isEditing = false
                        } else {
                            applyEditedTitle()
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                editedTitle = item.payload.field1
            }
        }
    }

    private func applyEditedTitle() {
        let trimmed = editedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextTitle = trimmed.isEmpty ? item.payload.field1 : trimmed
        let p = item.payload
        let rich: String? = (nextTitle == p.field1) ? p.field1RichText : nil
        item.payload = FirestoreManager.SharedNotePayload(
            noteId: p.noteId,
            field1: nextTitle,
            field1RichText: rich,
            selectedButton: p.selectedButton,
            timeFrame: p.timeFrame,
            photoURL: p.photoURL,
            linkURL: p.linkURL,
            links: p.links,
            linkTitle: p.linkTitle,
            linkDescription: p.linkDescription,
            senderUserId: p.senderUserId
        )
    }
}
