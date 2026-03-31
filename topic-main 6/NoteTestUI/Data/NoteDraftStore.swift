//
//  NoteDraftStore.swift
//  Upto
//
//  Local drafts for the Add composer: persisted when the app backgrounds, restored from the Drafts tab.
//

import Foundation
import FirebaseAuth

extension Notification.Name {
    /// AddView listens and persists the current composer as a draft when appropriate.
    static let persistAddComposerDraftIfNeeded = Notification.Name("persistAddComposerDraftIfNeeded")
    /// Posted when the Add tab header Done control is tapped; AddView runs the same save flow as the former keyboard Done.
    static let addComposerHeaderDoneRequested = Notification.Name("addComposerHeaderDoneRequested")
}

struct NoteDraft: Codable, Identifiable, Equatable {
    var id: UUID
    var userId: String
    var updatedAt: TimeInterval
    var textEntry: String
    var richTextDataBase64: String?
    var manualLinks: [NoteLink]
    var detectedLinks: [NoteLink]
    var selectedButton: String
    /// 1…5; persisted as `interestingForScore`. Older drafts may store legacy 6…10 or `selectedTimeFrameIndex` (0…2).
    var interestingForScore: Int
    var selectedImageUrl: String?
    var photoDataBase64: String?
    var contactName: String?
    var collectionName: String?

    enum CodingKeys: String, CodingKey {
        case id, userId, updatedAt, textEntry, richTextDataBase64, manualLinks, detectedLinks, selectedButton
        case interestingForScore
        case selectedTimeFrameIndex
        case selectedImageUrl, photoDataBase64, contactName, collectionName
    }

    init(
        id: UUID,
        userId: String,
        updatedAt: TimeInterval,
        textEntry: String,
        richTextDataBase64: String?,
        manualLinks: [NoteLink],
        detectedLinks: [NoteLink],
        selectedButton: String,
        interestingForScore: Int,
        selectedImageUrl: String?,
        photoDataBase64: String?,
        contactName: String?,
        collectionName: String?
    ) {
        self.id = id
        self.userId = userId
        self.updatedAt = updatedAt
        self.textEntry = textEntry
        self.richTextDataBase64 = richTextDataBase64
        self.manualLinks = manualLinks
        self.detectedLinks = detectedLinks
        self.selectedButton = selectedButton
        self.interestingForScore = min(max(interestingForScore, 1), InterestingForStorage.ratingCount)
        self.selectedImageUrl = selectedImageUrl
        self.photoDataBase64 = photoDataBase64
        self.contactName = contactName
        self.collectionName = collectionName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        userId = try c.decode(String.self, forKey: .userId)
        updatedAt = try c.decode(TimeInterval.self, forKey: .updatedAt)
        textEntry = try c.decode(String.self, forKey: .textEntry)
        richTextDataBase64 = try c.decodeIfPresent(String.self, forKey: .richTextDataBase64)
        manualLinks = try c.decode([NoteLink].self, forKey: .manualLinks)
        detectedLinks = try c.decode([NoteLink].self, forKey: .detectedLinks)
        selectedButton = try c.decode(String.self, forKey: .selectedButton)
        if let s = try c.decodeIfPresent(Int.self, forKey: .interestingForScore) {
            interestingForScore = InterestingForStorage.normalizedStoredScore(s)
        } else if let leg = try c.decodeIfPresent(Int.self, forKey: .selectedTimeFrameIndex) {
            interestingForScore = [1, 3, 5][min(max(leg, 0), 2)]
        } else {
            interestingForScore = 3
        }
        selectedImageUrl = try c.decodeIfPresent(String.self, forKey: .selectedImageUrl)
        photoDataBase64 = try c.decodeIfPresent(String.self, forKey: .photoDataBase64)
        contactName = try c.decodeIfPresent(String.self, forKey: .contactName)
        collectionName = try c.decodeIfPresent(String.self, forKey: .collectionName)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(userId, forKey: .userId)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(textEntry, forKey: .textEntry)
        try c.encodeIfPresent(richTextDataBase64, forKey: .richTextDataBase64)
        try c.encode(manualLinks, forKey: .manualLinks)
        try c.encode(detectedLinks, forKey: .detectedLinks)
        try c.encode(selectedButton, forKey: .selectedButton)
        try c.encode(interestingForScore, forKey: .interestingForScore)
        try c.encodeIfPresent(selectedImageUrl, forKey: .selectedImageUrl)
        try c.encodeIfPresent(photoDataBase64, forKey: .photoDataBase64)
        try c.encodeIfPresent(contactName, forKey: .contactName)
        try c.encodeIfPresent(collectionName, forKey: .collectionName)
    }
}

extension NoteDraft {
    /// Aligns with Add composer “worth saving” so empty rows do not keep the Drafts tab visible.
    var hasListableContent: Bool {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return true }
        if let b64 = photoDataBase64, !b64.isEmpty, Data(base64Encoded: b64) != nil { return true }
        if let url = selectedImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty { return true }
        if !manualLinks.isEmpty || !detectedLinks.isEmpty { return true }
        if let c = contactName?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty { return true }
        if let coll = collectionName?.trimmingCharacters(in: .whitespacesAndNewlines), !coll.isEmpty { return true }
        return false
    }
}

@MainActor
final class NoteDraftStore: ObservableObject {
    static let shared = NoteDraftStore()

    /// Drafts created while signed out (Firebase `currentUser` is nil) use this owner id so they still list and persist.
    static let anonymousDraftsUserId = "__upto_local_drafts__"

    @Published private(set) var drafts: [NoteDraft] = []

    private static let fileName = "note_drafts.json"

    private var allDrafts: [NoteDraft] = []

    private var authListener: AuthStateDidChangeListenerHandle?

    private init() {
        reloadFromDisk()
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                self?.handleAuthChange(user: user)
            }
        }
    }

    private func currentOwnerIdForDisplay() -> String {
        Auth.auth().currentUser?.uid ?? Self.anonymousDraftsUserId
    }

    private func handleAuthChange(user: User?) {
        if let uid = user?.uid {
            var migrated = false
            for i in allDrafts.indices where allDrafts[i].userId == Self.anonymousDraftsUserId {
                allDrafts[i].userId = uid
                migrated = true
            }
            if migrated {
                writeAllToDisk()
            }
        }
        refreshDisplayedDrafts()
    }

    private static var draftsFileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = dir.appendingPathComponent("Upto", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder.appendingPathComponent(fileName)
    }

    private static func readAllDrafts() -> [NoteDraft] {
        let url = draftsFileURL
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([NoteDraft].self, from: data)) ?? []
    }

    private func writeAllToDisk() {
        let url = Self.draftsFileURL
        guard let data = try? JSONEncoder().encode(allDrafts) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    func reloadFromDisk() {
        var loaded = Self.readAllDrafts()
        let nonempty = loaded.filter(\.hasListableContent)
        if nonempty.count != loaded.count {
            loaded = nonempty
            allDrafts = loaded
            writeAllToDisk()
        } else {
            allDrafts = loaded
        }
        refreshDisplayedDrafts()
    }

    private func refreshDisplayedDrafts() {
        let owner = currentOwnerIdForDisplay()
        drafts = allDrafts
            .filter { $0.userId == owner }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func draft(id: UUID) -> NoteDraft? {
        allDrafts.first { $0.id == id }
    }

    func upsert(_ draft: NoteDraft) {
        if let idx = allDrafts.firstIndex(where: { $0.id == draft.id }) {
            allDrafts[idx] = draft
        } else {
            allDrafts.append(draft)
        }
        writeAllToDisk()
        refreshDisplayedDrafts()
    }

    func remove(id: UUID) {
        allDrafts.removeAll { $0.id == id }
        writeAllToDisk()
        refreshDisplayedDrafts()
    }

    var hasDrafts: Bool {
        !drafts.isEmpty
    }
}
