import SwiftUI

struct CustomCategoryEditorSheet: View {
    let reserved: [String]
    let onSave: (String) -> Void
    
    @State private var draft: String
    @State private var error: String?
    
    @Environment(\.dismiss) private var dismiss
    
    init(existingName: String, reserved: [String], onSave: @escaping (String) -> Void) {
        self.reserved = reserved
        self.onSave = onSave
        _draft = State(initialValue: CategoryStore.sanitizeCustomCategoryInput(existingName))
    }
    
    private var sanitized: String {
        CategoryStore.sanitizeCustomCategoryInput(draft)
    }
    
    private var canSave: Bool {
        CategoryStore.validateCustomCategory(draft, reserved: reserved) == nil
    }
    
    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Create your own category (max 12 letters).")
                    .font(.system(size: 14))
                    .foregroundColor(.black.opacity(0.7))
                
                TextField("e.g. Travel", text: $draft)
                    .textInputAutocapitalization(.words)
                    .disableAutocorrection(true)
                    .onChange(of: draft) { newValue in
                        let next = CategoryStore.sanitizeCustomCategoryInput(newValue)
                        if next != newValue {
                            draft = next
                        }
                        error = CategoryStore.validateCustomCategory(next, reserved: reserved)
                    }
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                HStack {
                    Text("\(sanitized.count)/12")
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                    Spacer()
                }
                
                if let error, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                }
                
                Spacer()
            }
            .padding()
            .navigationTitle("Custom category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        let err = CategoryStore.validateCustomCategory(draft, reserved: reserved)
                        if let err {
                            error = err
                            return
                        }
                        let finalName = CategoryStore.sanitizeCustomCategoryInput(draft)
                        onSave(finalName)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .onAppear {
            error = CategoryStore.validateCustomCategory(draft, reserved: reserved)
        }
    }
}

