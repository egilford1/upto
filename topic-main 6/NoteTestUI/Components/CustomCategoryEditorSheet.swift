import SwiftUI

struct CustomCategoryEditorSheet: View {
    let recentNames: [String]
    let reserved: [String]
    let onSave: (String) -> Void
    /// Clear the stored custom category when this recent name is removed (sheet stays open).
    var onRemoveRecent: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""
    @State private var validationError: String?

    private var sanitizedQuery: String {
        CategoryStore.sanitizeCustomCategoryInput(query)
    }

    private var normalizedQuery: String {
        sanitizedQuery.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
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

    private func commit(name: String) {
        let err = CategoryStore.validateCustomCategory(name, reserved: reserved)
        if let err {
            validationError = err
            return
        }
        let finalName = CategoryStore.sanitizeCustomCategoryInput(name)
        validationError = nil
        onSave(finalName)
        dismiss()
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.gray)
                        TextField("Search or type a category", text: $query)
                            .textInputAutocapitalization(.words)
                            .disableAutocorrection(true)
                            .onChange(of: query) { newValue in
                                let next = CategoryStore.sanitizeCustomCategoryInput(newValue)
                                if next != newValue {
                                    query = next
                                }
                                validationError = nil
                            }
                    }
                    .padding(.vertical, 6)
                }

                if let validationError, !validationError.isEmpty {
                    Section {
                        Text(validationError)
                            .font(.system(size: 13))
                            .foregroundColor(.red)
                    }
                }

                if !sanitizedQuery.isEmpty && !exactMatchExists {
                    Section {
                        Button {
                            commit(name: sanitizedQuery)
                        } label: {
                            HStack(spacing: 10) {
                                CategoryIconBadge(size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Use “\(sanitizedQuery)”")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.black)
                                    Text("New category")
                                        .font(.system(size: 12))
                                        .foregroundColor(.gray)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section(header: Text(recentNames.isEmpty ? "No custom category yet" : "Recent")) {
                    ForEach(filteredRecentNames, id: \.self) { name in
                        recentRow(name: name)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add category")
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
            CategoryIconBadge(size: 28)
            Text(name)
                .foregroundColor(.black)
            Spacer()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            commit(name: name)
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
