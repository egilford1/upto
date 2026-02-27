import SwiftUI

struct ContactPickerSheet: View {
    let recentNames: [String]
    let onSelect: (String) -> Void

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
                        TextField("Search or type a name", text: $query)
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
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section(header: Text(recentNames.isEmpty ? "No recent contacts yet" : "Recent")) {
                    ForEach(filteredRecentNames, id: \.self) { name in
                        Button {
                            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            onSelect(trimmed)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                ContactInitialsBadge(name: name, size: 28)
                                Text(name)
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add contact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

