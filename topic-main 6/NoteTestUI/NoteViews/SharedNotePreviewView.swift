import SwiftUI
import FirebaseAuth

struct SharedNotePreviewView: View {
    let noteId: String
    @EnvironmentObject var firestoreManager: FirestoreManager
    @Environment(\.dismiss) private var dismiss

    @State private var payload: FirestoreManager.SharedNotePayload?
    @State private var loadError: String?
    @State private var isLoading = true

    @State private var isEditing = false
    @State private var editedTitle: String = ""
    @State private var isSaving = false

    @State private var showContactPicker = false
    @State private var recentContactNames: [String] = []

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Loading shared note…")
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
                        Button("Dismiss") { dismiss() }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.black)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white)
                } else if let payload = payload {
                    noteContent(payload)
                }
            }
            .background(Color.white)
            .navigationTitle("Shared note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.white, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.black)
                }
            }
        }
        .onAppear(perform: loadNote)
        .sheet(isPresented: $showContactPicker) {
            ContactPickerSheet(
                recentNames: recentContactNames,
                onSelect: { name in
                    saveNote(contactName: name)
                },
                navigationTitle: "Tag who shared the note",
                leadingToolbarTitle: "Back",
                showsSkip: true,
                onSkip: {
                    importSharedNoteWithoutContact()
                }
            )
        }
    }

    @ViewBuilder
    private func noteContent(_ payload: FirestoreManager.SharedNotePayload) -> some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 20) {
                    if let urlString = payload.photoURL, let url = URL(string: urlString) {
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
                    }

                    if isEditing {
                        TextEditor(text: $editedTitle)
                            .font(.system(size: 14))
                            .padding()
                            .frame(maxWidth: .infinity, minHeight: 200, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).stroke(Color.gray, lineWidth: 1))
                            .padding(.horizontal)
                    } else {
                        Text(payload.field1)
                            .font(.system(size: 16))
                            .padding(.horizontal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let description = payload.linkDescription,
                       !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(description)
                            .font(.system(size: 14))
                            .foregroundColor(.gray)
                            .padding(.horizontal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 80)
            }

            // Floating icons — same layout as `CardDetails` (edit · dismiss · confirm).
            HStack(spacing: 30) {
                FloatingButton(icon: isEditing ? "checkmark.circle" : "pencil.circle") {
                    isEditing.toggle()
                }

                FloatingButton(icon: "xmark.circle") {
                    dismiss()
                }

                FloatingButton(icon: "checkmark.circle") {
                    if isEditing {
                        isEditing = false
                    }
                    showContactPicker = true
                }
            }
            .padding(.bottom, 20)
            .background(Color.clear)
        }
    }

    private func loadNote() {
        loadRecentContacts()
        firestoreManager.fetchSharedNoteFromServer(noteId) { result in
            DispatchQueue.main.async {
                isLoading = false
                switch result {
                case .success(let p):
                    payload = p
                    editedTitle = p.field1
                case .failure(let err):
                    loadError = err.localizedDescription
                }
            }
        }
    }

    private func finalizedPayload() -> FirestoreManager.SharedNotePayload? {
        guard let p = payload else { return nil }
        return FirestoreManager.SharedNotePayload(
            noteId: p.noteId,
            field1: editedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? p.field1 : editedTitle,
            field1RichText: isEditing ? nil : p.field1RichText,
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

    private func saveNote(contactName: String) {
        guard let finalPayload = finalizedPayload() else { return }
        isSaving = true

        let trimmed = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        addRecentContact(trimmed)

        firestoreManager.saveImportedNote(from: finalPayload, contactName: trimmed) { result in
            DispatchQueue.main.async {
                isSaving = false
                switch result {
                case .success:
                    dismiss()
                case .failure(let err):
                    loadError = err.localizedDescription
                }
            }
        }
    }

    private func importSharedNoteWithoutContact() {
        guard let finalPayload = finalizedPayload() else { return }
        isSaving = true
        firestoreManager.saveImportedNote(from: finalPayload, contactName: "") { result in
            DispatchQueue.main.async {
                isSaving = false
                switch result {
                case .success:
                    dismiss()
                case .failure(let err):
                    loadError = err.localizedDescription
                }
            }
        }
    }

    // MARK: - Recent contacts (mirrors AddView pattern)

    private func recentContactsKey() -> String? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        return "recentContacts.\(uid)"
    }

    private func loadRecentContacts() {
        guard let key = recentContactsKey() else { return }
        recentContactNames = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    private func addRecentContact(_ name: String) {
        let normalized = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        recentContactNames.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalized
        }
        recentContactNames.insert(name, at: 0)
        if recentContactNames.count > 50 { recentContactNames = Array(recentContactNames.prefix(50)) }
        guard let key = recentContactsKey() else { return }
        UserDefaults.standard.set(recentContactNames, forKey: key)
    }
}
