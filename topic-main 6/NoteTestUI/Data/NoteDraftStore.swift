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
    /// Header "Add" (or switching back from Drafts) should match tapping the typing placeholder: focus composer and show full entry UI.
    static let addComposerEngageRequested = Notification.Name("addComposerEngageRequested")
}

struct NoteDraft: Codable, Identifiable, Equatable {
    /// Caps for the Add composer (photos, people, collections). Keep in sync with UI affordances.
    enum ComposerLimits {
        static let maxPhotos = 3
        static let maxContacts = 10
        static let maxCollections = 5
    }

    var id: UUID
    var userId: String
    var updatedAt: TimeInterval
    var textEntry: String
    var richTextDataBase64: String?
    var manualLinks: [NoteLink]
    var detectedLinks: [NoteLink]
    var selectedButton: String
    /// 1…7; persisted as `interestingForScore`. Older drafts may store legacy 1–10 (8–10 remap) or `selectedTimeFrameIndex` (0…2).
    var interestingForScore: Int
    /// True after the user has set entry rating on the bar at least once; absent in older drafts → treated as `true` when decoding.
    var entryRatingUserCommitted: Bool
    var remoteImageUrls: [String]
    var localPhotoDataBase64List: [String]
    /// People attached to the draft / moment (deduped order preserved).
    var contactNames: [String]
    var collectionNames: [String]
    /// When present, this draft represents edits to an existing note document.
    var sourceNoteId: String?

    enum CodingKeys: String, CodingKey {
        case id, userId, updatedAt, textEntry, richTextDataBase64, manualLinks, detectedLinks, selectedButton
        case interestingForScore
        case entryRatingUserCommitted
        case selectedTimeFrameIndex
        case selectedImageUrl, photoDataBase64, remoteImageUrls, localPhotoDataBase64List
        case contactName, contactNames, collectionName, collectionNames
        case sourceNoteId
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
        entryRatingUserCommitted: Bool = false,
        remoteImageUrls: [String],
        localPhotoDataBase64List: [String],
        contactNames: [String],
        collectionNames: [String],
        sourceNoteId: String?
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
        self.entryRatingUserCommitted = entryRatingUserCommitted
        self.remoteImageUrls = NoteDraft.normalizedPhotoURLs(remoteImageUrls)
        self.localPhotoDataBase64List = localPhotoDataBase64List
        self.contactNames = NoteDraft.normalizedContactNames(contactNames)
        self.collectionNames = NoteDraft.normalizedCollectionTitles(collectionNames)
        self.sourceNoteId = sourceNoteId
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
            interestingForScore = [1, 4, 7][min(max(leg, 0), 2)]
        } else {
            interestingForScore = 4
        }
        entryRatingUserCommitted = (try c.decodeIfPresent(Bool.self, forKey: .entryRatingUserCommitted)) ?? true
        if let arr = try c.decodeIfPresent([String].self, forKey: .remoteImageUrls) {
            remoteImageUrls = NoteDraft.normalizedPhotoURLs(arr)
        } else if let single = try c.decodeIfPresent(String.self, forKey: .selectedImageUrl) {
            let t = single.trimmingCharacters(in: .whitespacesAndNewlines)
            remoteImageUrls = t.isEmpty ? [] : [t]
        } else {
            remoteImageUrls = []
        }
        if let arr = try c.decodeIfPresent([String].self, forKey: .localPhotoDataBase64List) {
            localPhotoDataBase64List = arr
        } else if let single = try c.decodeIfPresent(String.self, forKey: .photoDataBase64) {
            localPhotoDataBase64List = single.isEmpty ? [] : [single]
        } else {
            localPhotoDataBase64List = []
        }
        if let arr = try c.decodeIfPresent([String].self, forKey: .contactNames) {
            contactNames = NoteDraft.normalizedContactNames(arr)
        } else if let single = try c.decodeIfPresent(String.self, forKey: .contactName) {
            let t = single.trimmingCharacters(in: .whitespacesAndNewlines)
            contactNames = t.isEmpty ? [] : [t]
        } else {
            contactNames = []
        }
        if let arr = try c.decodeIfPresent([String].self, forKey: .collectionNames) {
            collectionNames = NoteDraft.normalizedCollectionTitles(arr)
        } else if let single = try c.decodeIfPresent(String.self, forKey: .collectionName) {
            let t = single.trimmingCharacters(in: .whitespacesAndNewlines)
            collectionNames = t.isEmpty ? [] : [t]
        } else {
            collectionNames = []
        }
        sourceNoteId = try c.decodeIfPresent(String.self, forKey: .sourceNoteId)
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
        try c.encode(entryRatingUserCommitted, forKey: .entryRatingUserCommitted)
        try c.encode(remoteImageUrls, forKey: .remoteImageUrls)
        if let first = remoteImageUrls.first {
            try c.encode(first, forKey: .selectedImageUrl)
        }
        try c.encode(localPhotoDataBase64List, forKey: .localPhotoDataBase64List)
        if let firstB64 = localPhotoDataBase64List.first {
            try c.encode(firstB64, forKey: .photoDataBase64)
        }
        try c.encode(contactNames, forKey: .contactNames)
        if let first = contactNames.first {
            try c.encode(first, forKey: .contactName)
        }
        try c.encode(collectionNames, forKey: .collectionNames)
        if let first = collectionNames.first {
            try c.encode(first, forKey: .collectionName)
        }
        try c.encodeIfPresent(sourceNoteId, forKey: .sourceNoteId)
    }
}

extension NoteDraft {
    static func normalizedContactNames(_ raw: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for s in raw {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let k = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            guard seen.insert(k).inserted else { continue }
            out.append(t)
        }
        return out
    }

    /// Dedupes saved-collection titles the same way as `NoteEntry.resolvedSavedCollectionTitles()`.
    static func normalizedPhotoURLs(_ raw: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for s in raw {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let k = NoteEntry.normalizedPhotoURLKey(t)
            guard seen.insert(k).inserted else { continue }
            out.append(t)
        }
        return out
    }

    static func normalizedCollectionTitles(_ raw: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for s in raw {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let k = NoteEntry.normalizedSavedCollectionKey(t)
            guard seen.insert(k).inserted else { continue }
            out.append(t)
        }
        return out
    }

    /// Aligns with Add composer “worth saving” so empty rows do not keep the Drafts tab visible.
    var hasListableContent: Bool {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return true }
        if !localPhotoDataBase64List.filter({ !$0.isEmpty && Data(base64Encoded: $0) != nil }).isEmpty { return true }
        if !NoteDraft.normalizedPhotoURLs(remoteImageUrls).isEmpty { return true }
        if !manualLinks.isEmpty || !detectedLinks.isEmpty { return true }
        if !contactNames.filter({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }).isEmpty { return true }
        if !NoteDraft.normalizedCollectionTitles(collectionNames).isEmpty { return true }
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

    /// Creates or updates a local draft initialized from an existing note so Add can reopen it in edit mode.
    @discardableResult
    func upsertEditDraft(from note: NoteEntry) -> NoteDraft? {
        guard let noteId = note.id?.trimmingCharacters(in: .whitespacesAndNewlines), !noteId.isEmpty else {
            return nil
        }
        let ownerId = currentOwnerIdForDisplay()
        let existingId = allDrafts.first(where: {
            $0.userId == ownerId && $0.sourceNoteId == noteId
        })?.id
        let draftId = existingId ?? UUID()
        let text = NoteDetailView.plainText(from: note.field1RichText) ?? note.field1
        let mergedLinks: [NoteLink] = {
            if let links = note.links, !links.isEmpty { return links }
            if let linkURL = note.linkURL?.trimmingCharacters(in: .whitespacesAndNewlines), !linkURL.isEmpty {
                return [NoteLink(id: linkURL, url: linkURL, title: note.linkTitle ?? "Link")]
            }
            return []
        }()

        let photoURLs = Array(note.resolvedPhotoURLs().prefix(NoteDraft.ComposerLimits.maxPhotos))
        let draft = NoteDraft(
            id: draftId,
            userId: ownerId,
            updatedAt: Date().timeIntervalSince1970,
            textEntry: text,
            richTextDataBase64: note.field1RichText,
            manualLinks: mergedLinks,
            detectedLinks: [],
            selectedButton: note.selectedButton,
            interestingForScore: 4,
            entryRatingUserCommitted: true,
            remoteImageUrls: photoURLs,
            localPhotoDataBase64List: [],
            contactNames: Array(note.resolvedContactNames().prefix(NoteDraft.ComposerLimits.maxContacts)),
            collectionNames: Array(note.resolvedSavedCollectionTitles().prefix(NoteDraft.ComposerLimits.maxCollections)),
            sourceNoteId: noteId
        )
        upsert(draft)
        return draft
    }

    var hasDrafts: Bool {
        !drafts.isEmpty
    }
}
