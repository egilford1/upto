import SwiftUI

struct CollectionPickerSheet: View {
    let recentNames: [String]
    let onSelect: (String) -> Void
    var onRemoveRecent: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""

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
                            let name = trimmedQuery
                            guard !name.isEmpty else { return }
                            onSelect(name)
                            dismiss()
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
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section(header: Text(recentNames.isEmpty ? "No collections yet" : "Recent")) {
                    ForEach(filteredRecentNames, id: \.self) { name in
                        recentRow(name: name)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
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
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            onSelect(trimmed)
            dismiss()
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
