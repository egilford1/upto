//
//  SkipNoteAutoSaveService.swift
//  Upto
//
//  Persists and processes "Skip" image-search saves: pick a relevant image, upload, Firestore;
//  on any image failure, save without photo. Queue survives app termination until write succeeds.
//

import Foundation
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

extension Notification.Name {
    /// Posted on main when a queued skip-save writes to Firestore successfully. `userInfo["jobId"]` is `UUID`.
    static let skipNoteAutoSaveDidSucceed = Notification.Name("skipNoteAutoSaveDidSucceed")
    /// Posted when Firestore write fails (job left at head of queue for retry). `userInfo["jobId"]` is `UUID`.
    static let skipNoteAutoSaveDidFail = Notification.Name("skipNoteAutoSaveDidFail")
}

struct SkipNoteLocationSnapshot: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var recordedAt: TimeInterval
}

struct PendingSkipNoteJob: Codable, Equatable {
    var id: UUID
    var userId: String
    var textEntry: String
    var richTextDataBase64: String?
    var links: [NoteLink]
    var selectedButton: String
    var interestingForScore: Int
    var contactNames: [String]
    var collectionNames: [String]
    var location: SkipNoteLocationSnapshot?

    enum CodingKeys: String, CodingKey {
        case id, userId, textEntry, richTextDataBase64, links, selectedButton
        case interestingForScore
        case selectedTimeFrameIndex
        case contactName, contactNames, collectionName, collectionNames, location
    }

    init(
        id: UUID,
        userId: String,
        textEntry: String,
        richTextDataBase64: String?,
        links: [NoteLink],
        selectedButton: String,
        interestingForScore: Int,
        contactNames: [String],
        collectionNames: [String],
        location: SkipNoteLocationSnapshot?
    ) {
        self.id = id
        self.userId = userId
        self.textEntry = textEntry
        self.richTextDataBase64 = richTextDataBase64
        self.links = links
        self.selectedButton = selectedButton
        self.interestingForScore = min(max(interestingForScore, 1), InterestingForStorage.ratingCount)
        self.contactNames = NoteDraft.normalizedContactNames(contactNames)
        self.collectionNames = NoteDraft.normalizedCollectionTitles(collectionNames)
        self.location = location
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        userId = try c.decode(String.self, forKey: .userId)
        textEntry = try c.decode(String.self, forKey: .textEntry)
        richTextDataBase64 = try c.decodeIfPresent(String.self, forKey: .richTextDataBase64)
        links = try c.decode([NoteLink].self, forKey: .links)
        selectedButton = try c.decode(String.self, forKey: .selectedButton)
        if let s = try c.decodeIfPresent(Int.self, forKey: .interestingForScore) {
            interestingForScore = InterestingForStorage.normalizedStoredScore(s)
        } else if let leg = try c.decodeIfPresent(Int.self, forKey: .selectedTimeFrameIndex) {
            interestingForScore = [1, 4, 7][min(max(leg, 0), 2)]
        } else {
            interestingForScore = 4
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
        location = try c.decodeIfPresent(SkipNoteLocationSnapshot.self, forKey: .location)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(userId, forKey: .userId)
        try c.encode(textEntry, forKey: .textEntry)
        try c.encodeIfPresent(richTextDataBase64, forKey: .richTextDataBase64)
        try c.encode(links, forKey: .links)
        try c.encode(selectedButton, forKey: .selectedButton)
        try c.encode(interestingForScore, forKey: .interestingForScore)
        try c.encode(contactNames, forKey: .contactNames)
        if let first = contactNames.first {
            try c.encode(first, forKey: .contactName)
        }
        try c.encode(collectionNames, forKey: .collectionNames)
        if let first = collectionNames.first {
            try c.encode(first, forKey: .collectionName)
        }
        try c.encodeIfPresent(location, forKey: .location)
    }
}

@MainActor
final class SkipNoteAutoSaveService {
    static let shared = SkipNoteAutoSaveService()

    private static let queueFileName = "pending_skip_note_jobs.json"

    private var processing = false

    private init() {}

    private static var queueFileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = dir.appendingPathComponent("Upto", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder.appendingPathComponent(queueFileName)
    }

    private static func readQueue() -> [PendingSkipNoteJob] {
        let url = queueFileURL
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([PendingSkipNoteJob].self, from: data)) ?? []
    }

    private static func writeQueue(_ jobs: [PendingSkipNoteJob]) {
        let url = queueFileURL
        guard let data = try? JSONEncoder().encode(jobs) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    /// Call on launch / foreground to retry any persisted jobs.
    func resumeProcessingIfNeeded() {
        Task { await processQueue() }
    }

    func enqueue(_ job: PendingSkipNoteJob) {
        var q = Self.readQueue()
        q.append(job)
        Self.writeQueue(q)
        Task { await processQueue() }
    }

    func processQueue() async {
        guard !processing else { return }
        processing = true
        defer { processing = false }

        while true {
            var q = Self.readQueue()
            guard !q.isEmpty else { break }
            let job = q[0]

            guard let currentUid = Auth.auth().currentUser?.uid else {
                break
            }
            if job.userId != currentUid {
                break
            }

            let result = await perform(job: job)
            if result.ok {
                q.removeFirst()
                Self.writeQueue(q)
                var info: [String: Any] = ["jobId": job.id.uuidString]
                if let docId = result.documentId {
                    info["documentId"] = docId
                }
                if let url = result.photoURLs.first {
                    info["photoURL"] = url
                }
                NotificationCenter.default.post(
                    name: .skipNoteAutoSaveDidSucceed,
                    object: nil,
                    userInfo: info
                )
            } else {
                NotificationCenter.default.post(
                    name: .skipNoteAutoSaveDidFail,
                    object: nil,
                    userInfo: ["jobId": job.id.uuidString]
                )
                break
            }
        }
    }

    private struct SkipSaveResult {
        var ok: Bool
        var documentId: String?
        var photoURLs: [String]
    }

    private func perform(job: PendingSkipNoteJob) async -> SkipSaveResult {
        let queries = Self.searchQueries(forNoteText: job.textEntry)
        let engine = ImageSearchViewModel()
        var candidateURLs: [String] = []
        for q in queries {
            let batch = await engine.fetchValidatedImageURLs(forSearchQuery: q, maxCount: 6)
            candidateURLs.append(contentsOf: batch)
            if candidateURLs.count >= 3 { break }
        }
        var seen = Set<String>()
        candidateURLs = candidateURLs.filter { seen.insert($0.lowercased()).inserted }

        var photoURL: String?
        for raw in candidateURLs.prefix(5) {
            if let url = await Self.mirrorOrUseRemoteImageURL(raw) {
                photoURL = url
                break
            }
        }

        return await saveToFirestore(job: job, photoURL: photoURL)
    }

    private static func searchQueries(forNoteText text: String) -> [String] {
        var out: [String] = []
        let primary = ImageSearchViewModel.imageSearchQueryFromNoteText(text)
        if !primary.isEmpty {
            out.append(primary)
        }
        let words = text.split { !$0.isLetter }
        let stopwords: Set<String> = ["and", "the", "is", "in", "at", "which", "a", "an", "to", "of", "for", "on", "with"]
        let filtered = words
            .map { String($0).lowercased() }
            .filter { $0.count > 1 && !stopwords.contains($0) }
        let joined = filtered.prefix(6).joined(separator: " ")
        if !joined.isEmpty, joined.caseInsensitiveCompare(primary) != .orderedSame {
            out.append(joined)
        }
        return out
    }

    private static func normalizedRemoteImageURL(from rawURL: String) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            return URL(string: encoded)
        }
        return nil
    }

    /// Returns a Firebase Storage URL after upload, or the remote URL string if download/upload fails but URL is usable.
    private static func mirrorOrUseRemoteImageURL(_ rawURL: String) async -> String? {
        guard let remoteURL = normalizedRemoteImageURL(from: rawURL) else {
            return rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : rawURL
        }

        var request = URLRequest(url: remoteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")

        guard
            let (data, _) = try? await URLSession.shared.data(for: request),
            let image = UIImage(data: data),
            let jpeg = image.jpegData(compressionQuality: 0.85)
        else {
            return remoteURL.absoluteString
        }

        if let uploaded = await uploadJPEGToFirebase(jpeg) {
            return uploaded
        }
        return remoteURL.absoluteString
    }

    private static func uploadJPEGToFirebase(_ jpeg: Data) async -> String? {
        await withCheckedContinuation { cont in
            let ref = Storage.storage().reference().child("photos/\(UUID().uuidString).jpg")
            ref.putData(jpeg, metadata: nil) { _, error in
                if error != nil {
                    cont.resume(returning: nil)
                    return
                }
                ref.downloadURL { url, _ in
                    cont.resume(returning: url?.absoluteString)
                }
            }
        }
    }

    private func saveToFirestore(job: PendingSkipNoteJob, photoURL: String?) async -> SkipSaveResult {
        let timeFrame = InterestingForStorage.timeFrame(for: job.interestingForScore)

        let cleanedText = job.textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalText = cleanedText.isEmpty && !job.links.isEmpty ? "Link" : cleanedText

        var data: [String: Any] = [
            "userId": job.userId,
            "field1": finalText,
            "selectedButton": job.selectedButton,
            "timeFrame": timeFrame,
            "createdAt": FieldValue.serverTimestamp()
        ]

        if let photoURL, !photoURL.isEmpty {
            data["photoURL"] = photoURL
            data["photoURLs"] = [photoURL]
        }
        if !job.links.isEmpty {
            data["links"] = job.links.map { ["id": $0.id, "url": $0.url, "title": $0.title] }
            data["linkURL"] = job.links.first?.url
        }
        if let b64 = job.richTextDataBase64, !b64.isEmpty {
            data["field1RichText"] = b64
        }
        let contactList = NoteDraft.normalizedContactNames(job.contactNames)
        if !contactList.isEmpty {
            data["contactNames"] = contactList
            data["contactName"] = contactList[0]
        }
        let collList = NoteDraft.normalizedCollectionTitles(job.collectionNames)
        if !collList.isEmpty {
            data["collectionNames"] = collList
            data["collectionName"] = collList[0]
        }
        if let loc = job.location {
            data["location"] = GeoPoint(latitude: loc.latitude, longitude: loc.longitude)
            data["locationAccuracyM"] = loc.accuracy
            data["locationRecordedAt"] = Timestamp(date: Date(timeIntervalSince1970: loc.recordedAt))
        }

        let persistedPhotoURLs: [String] = {
            if let photoURL, !photoURL.isEmpty { return [photoURL] }
            return []
        }()

        return await withCheckedContinuation { cont in
            let noteRef = Firestore.firestore().collection("yourCollection").document()
            noteRef.setData(data) { error in
                let ok = error == nil
                if ok {
                    for coll in NoteDraft.normalizedCollectionTitles(job.collectionNames) {
                        NotificationCenter.default.post(
                            name: .uptoNoteWriteShouldSyncSavedCollection,
                            object: nil,
                            userInfo: [
                                "userId": job.userId,
                                "collectionName": coll,
                                "noteId": noteRef.documentID
                            ]
                        )
                    }
                }
                cont.resume(
                    returning: SkipSaveResult(
                        ok: ok,
                        documentId: ok ? noteRef.documentID : nil,
                        photoURLs: persistedPhotoURLs
                    )
                )
            }
        }
    }
}
