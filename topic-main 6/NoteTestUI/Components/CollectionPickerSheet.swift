import SwiftUI

struct CollectionPickerSheet: View {
    let recentNames: [String]
    var onSelect: ((String) -> Void)?
    /// When set, rows toggle with a checkmark; **Done** applies the full selection.
    var onCommitMulti: (([String]) -> Void)?
    var initialMultiSelection: [String] = []
    var onRemoveRecent: ((String) -> Void)? = nil
    var navigationTitle: String = "Add collection"
    /// When false, each pick calls `onSelect` until toolbar Done (legacy).
    var dismissesOnSelect: Bool = true

    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""
    @State private var stagedCollectionTitles: [String] = []

    private var usesMultiCommit: Bool {
        onCommitMulti != nil
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedQuery: String {
        trimmedQuery.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private var filteredRecentNames: [String] {
        let q = normalizedQuery
        if q.isEmpty { return recentNames }
        return recentNames.filter { name in
            let normalized = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return normalized.contains(q)
        }
    }

    private var exactMatchExists: Bool {
        let q = normalizedQuery
        guard !q.isEmpty else { return false }
        return recentNames.contains { name in
            name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == q
        }
    }

    private func isStaged(_ title: String) -> Bool {
        let key = NoteEntry.normalizedSavedCollectionKey(title)
        return stagedCollectionTitles.contains { NoteEntry.normalizedSavedCollectionKey($0) == key }
    }

    private func toggleStaged(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let key = NoteEntry.normalizedSavedCollectionKey(trimmed)
        if let idx = stagedCollectionTitles.firstIndex(where: { NoteEntry.normalizedSavedCollectionKey($0) == key }) {
            stagedCollectionTitles.remove(at: idx)
        } else {
            let normalized = NoteDraft.normalizedCollectionTitles(stagedCollectionTitles)
            guard normalized.count < NoteDraft.ComposerLimits.maxCollections else { return }
            stagedCollectionTitles.append(trimmed)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.gray)
                        TextField("Search or type a collection", text: $query)
                            .textInputAutocapitalization(.words)
                            .disableAutocorrection(true)
                    }
                    .padding(.vertical, 6)
                }

                if !trimmedQuery.isEmpty && !exactMatchExists {
                    Section {
                        Button {
                            if usesMultiCommit {
                                toggleStaged(trimmedQuery)
                            } else {
                                let name = trimmedQuery
                                guard !name.isEmpty else { return }
                                onSelect?(name)
                                if dismissesOnSelect { dismiss() }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                CollectionIconBadge(size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Use “\(trimmedQuery)”")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.black)
                                    Text("New collection")
                                        .font(.system(size: 12))
                                        .foregroundColor(.gray)
                                }
                                Spacer()
                                if usesMultiCommit, isStaged(trimmedQuery) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundColor(.black)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section(header: Text(recentNames.isEmpty ? "No collections yet" : "Your collections")) {
                    ForEach(filteredRecentNames, id: \.self) { name in
                        recentRow(name: name)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if usesMultiCommit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let out = Array(
                                NoteDraft.normalizedCollectionTitles(stagedCollectionTitles)
                                    .prefix(NoteDraft.ComposerLimits.maxCollections)
                            )
                            onCommitMulti?(out)
                            dismiss()
                        }
                    }
                } else if !dismissesOnSelect {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .onAppear {
                if usesMultiCommit {
                    stagedCollectionTitles = NoteDraft.normalizedCollectionTitles(initialMultiSelection)
                }
            }
        }
    }

    @ViewBuilder
    private func recentRow(name: String) -> some View {
        let base = HStack(spacing: 10) {
            CollectionIconBadge(size: 28)
            Text(name)
                .foregroundColor(.black)
            Spacer()
            if usesMultiCommit, isStaged(name) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(.black)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if usesMultiCommit {
                toggleStaged(trimmed)
            } else {
                onSelect?(trimmed)
                if dismissesOnSelect { dismiss() }
            }
        }

        if let onRemoveRecent {
            base.swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    onRemoveRecent(name)
                } label: {
                    Label("Remove", systemImage: "trash")
                }
            }
        } else {
            base
        }
    }
}
