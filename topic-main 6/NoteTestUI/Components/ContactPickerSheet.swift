import SwiftUI

struct ContactPickerSheet: View {
    let recentNames: [String]
    /// Single-tap pick (import flows, dismiss per tap when `dismissesOnSelect`).
    var onSelect: ((String) -> Void)?
    /// When set, rows toggle with a checkmark; **Done** applies the full selection. `onSelect` is ignored.
    var onCommitMulti: (([String]) -> Void)?
    var initialMultiSelection: [String] = []
    /// Remove this name from the persisted “recent” list only (does not change the current note selection).
    var onRemoveRecent: ((String) -> Void)? = nil
    var navigationTitle: String = "Add contact"
    /// When false, each pick calls `onSelect` and the sheet stays open until the user taps Done (legacy single-add mode).
    var dismissesOnSelect: Bool = true
    /// Leading bar button (e.g. "Back" for shared-note import, "Cancel" elsewhere).
    var leadingToolbarTitle: String = "Cancel"
    /// When true, shows a trailing Skip control; `onSkip` runs after the sheet dismisses.
    var showsSkip: Bool = false
    var onSkip: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""
    @State private var stagedContactNames: [String] = []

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

    private func contactKey(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private func isStaged(_ name: String) -> Bool {
        let k = contactKey(name)
        return stagedContactNames.contains { contactKey($0) == k }
    }

    private func toggleStaged(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let k = contactKey(trimmed)
        if let idx = stagedContactNames.firstIndex(where: { contactKey($0) == k }) {
            stagedContactNames.remove(at: idx)
        } else {
            let normalized = NoteDraft.normalizedContactNames(stagedContactNames)
            guard normalized.count < NoteDraft.ComposerLimits.maxContacts else { return }
            stagedContactNames.append(trimmed)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.gray)
                        TextField("Search or type a name", text: $query)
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
                                ContactInitialsBadge(name: trimmedQuery, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Use “\(trimmedQuery)”")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.black)
                                    Text("Add new contact")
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

                Section(header: Text(recentNames.isEmpty ? "No recent contacts yet" : "Recent")) {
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
                    Button(leadingToolbarTitle) { dismiss() }
                }
                if usesMultiCommit {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let out = Array(
                                NoteDraft.normalizedContactNames(stagedContactNames)
                                    .prefix(NoteDraft.ComposerLimits.maxContacts)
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
                if showsSkip {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Skip") {
                            dismiss()
                            DispatchQueue.main.async {
                                onSkip?()
                            }
                        }
                    }
                }
            }
            .onAppear {
                if usesMultiCommit {
                    stagedContactNames = NoteDraft.normalizedContactNames(initialMultiSelection)
                }
            }
        }
    }

    @ViewBuilder
    private func recentRow(name: String) -> some View {
        let base = HStack(spacing: 10) {
            ContactInitialsBadge(name: name, size: 28)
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
