import Foundation

enum CategoryStore {
    static let customCategoryDefaultsKey = "customCategoryName"
    
    static let baseAddCategories: [String] = ["Story", "To Do", "Idea", "Media", "Games", "Admin"]
    static let baseViewCategories: [String] = ["Story", "To Do", "Idea", "Media", "Games", "Admin", "Other"]
    
    static func sanitizeCustomCategoryInput(_ raw: String) -> String {
        let allowedScalars = raw.unicodeScalars.filter { scalar in
            CharacterSet.letters.contains(scalar) || scalar == " "
        }
        let filtered = String(String.UnicodeScalarView(allowedScalars))
        let collapsed = filtered
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(collapsed.prefix(12))
    }
    
    static func normalizedKey(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    static func containsCategory(_ value: String, in list: [String]) -> Bool {
        let key = normalizedKey(value)
        return list.contains { normalizedKey($0) == key }
    }
    
    /// Returns a user-facing custom category name if one is stored and valid.
    static func customCategoryDisplayName(from stored: String) -> String? {
        let sanitized = sanitizeCustomCategoryInput(stored)
        return sanitized.isEmpty ? nil : sanitized
    }
    
    /// Validates a proposed custom category; returns an error message if invalid.
    static func validateCustomCategory(_ proposedRaw: String, reserved: [String]) -> String? {
        let sanitized = sanitizeCustomCategoryInput(proposedRaw)
        if sanitized.isEmpty {
            return "Please enter a name (max 12 letters)."
        }
        if containsCategory(sanitized, in: reserved) {
            return "That category already exists."
        }
        return nil
    }
    
    /// View-tab categories, with the custom category (if any) inserted before "Other".
    static func viewCategories(custom storedCustom: String) -> [String] {
        guard let custom = customCategoryDisplayName(from: storedCustom) else {
            return baseViewCategories
        }
        if containsCategory(custom, in: baseViewCategories) {
            return baseViewCategories
        }
        var result: [String] = []
        for item in baseViewCategories {
            if normalizedKey(item) == normalizedKey("Other") {
                result.append(custom)
            }
            result.append(item)
        }
        if !result.contains(where: { normalizedKey($0) == normalizedKey(custom) }) {
            result.insert(custom, at: max(0, result.count - 1))
        }
        return result
    }
    
    /// Add-tab categories, with the custom category appended (if any).
    static func addCategories(custom storedCustom: String) -> [String] {
        guard let custom = customCategoryDisplayName(from: storedCustom) else {
            return baseAddCategories
        }
        if containsCategory(custom, in: baseAddCategories) {
            return baseAddCategories
        }
        return baseAddCategories + [custom]
    }
}

