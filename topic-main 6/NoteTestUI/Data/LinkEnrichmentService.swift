import Foundation
import LinkPresentation
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

actor LinkEnrichmentService {
    static let shared = LinkEnrichmentService()

    private var inFlight: Set<String> = []

    func enqueueEnrichmentIfNeeded(entries: [NoteEntry], userId: String) {
        for entry in entries {
            enqueueEnrichmentIfNeeded(entry: entry, userId: userId)
        }
    }

    func enqueueEnrichmentIfNeeded(entry: NoteEntry, userId: String) {
        guard let docId = entry.id else { return }
        guard let urlString = entry.linkURL ?? entry.links?.first?.url else { return }
        guard shouldEnrich(entry: entry) else { return }
        guard !inFlight.contains(docId) else { return }
        inFlight.insert(docId)

        Task {
            defer { Task { await self.markFinished(docId) } }
            await self.enrichDocument(documentId: docId, userId: userId, existing: entry, urlString: urlString)
        }
    }

    private func markFinished(_ docId: String) {
        inFlight.remove(docId)
    }

    private func shouldEnrich(entry: NoteEntry) -> Bool {
        let hasLink = (entry.linkURL != nil) || ((entry.links?.isEmpty == false))
        if !hasLink { return false }

        let missingTitle = entry.linkTitle == nil || entry.linkTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
        let missingDescription = entry.linkDescription == nil || entry.linkDescription?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
        let missingImage = entry.photoURL == nil || entry.photoURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
        let needsField1Upgrade = isGenericTitle(entry.field1)

        if entry.linkEnrichedAt != nil, !missingTitle, !missingDescription, !missingImage, !needsField1Upgrade {
            return false
        }
        return missingTitle || missingDescription || missingImage || needsField1Upgrade
    }

    private func isGenericTitle(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty || trimmed == "link" || trimmed == "shared item"
    }

    private func enrichDocument(documentId: String, userId: String, existing: NoteEntry, urlString: String) async {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }

        async let metadataResult = fetchLinkMetadata(url: url)
        async let descriptionResult = (existing.linkDescription == nil || existing.linkDescription?.isEmpty == true) ? fetchOpenGraphDescription(url: url) : nil

        let meta = await metadataResult
        let description = await descriptionResult ?? existing.linkDescription

        var updates: [String: Any] = [:]

        if let title = meta.title, !title.isEmpty {
            if existing.linkTitle == nil || existing.linkTitle?.isEmpty == true {
                updates["linkTitle"] = title
            }
            if isGenericTitle(existing.field1) {
                updates["field1"] = title
            }
        }

        if let description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if existing.linkDescription == nil || existing.linkDescription?.isEmpty == true {
                updates["linkDescription"] = description
            }
        }

        if (existing.photoURL == nil || existing.photoURL?.isEmpty == true), let imageData = meta.jpegData {
            if let downloadURL = await uploadPreviewImage(imageData: imageData, userId: userId, documentId: documentId) {
                updates["photoURL"] = downloadURL
            }
        }

        if updates.isEmpty {
            return
        }
        updates["linkEnrichedAt"] = FieldValue.serverTimestamp()

        let db = Firestore.firestore()
        do {
            try await db.collection("yourCollection").document(documentId).updateData(updates)
        } catch {
            // Non-fatal; we'll try again later.
        }
    }

    private struct LinkMetadataResult {
        var title: String?
        var jpegData: Data?
    }

    private func fetchLinkMetadata(url: URL) async -> LinkMetadataResult {
        await withCheckedContinuation { continuation in
            let provider = LPMetadataProvider()
            provider.startFetchingMetadata(for: url) { metadata, _ in
                let title = metadata?.title
                let imageProvider = metadata?.imageProvider ?? metadata?.iconProvider
                guard let imageProvider else {
                    continuation.resume(returning: LinkMetadataResult(title: title, jpegData: nil))
                    return
                }
                if imageProvider.canLoadObject(ofClass: UIImage.self) {
                    imageProvider.loadObject(ofClass: UIImage.self) { object, _ in
                        let image = object as? UIImage
                        let data = image?.jpegData(compressionQuality: 0.85)
                        continuation.resume(returning: LinkMetadataResult(title: title, jpegData: data))
                    }
                } else {
                    continuation.resume(returning: LinkMetadataResult(title: title, jpegData: nil))
                }
            }
        }
    }

    private func fetchOpenGraphDescription(url: URL) async -> String? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("text/html,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
            let limited = data.prefix(512_000)
            guard let html = String(data: limited, encoding: .utf8) ?? String(data: limited, encoding: .isoLatin1) else {
                return nil
            }
            return parseDescriptionFromHTML(html)
        } catch {
            return nil
        }
    }

    private func parseDescriptionFromHTML(_ html: String) -> String? {
        let keys = [
            ("property", "og:description"),
            ("name", "twitter:description"),
            ("name", "description")
        ]

        for (attr, value) in keys {
            if let content = metaContent(in: html, attribute: attr, value: value) {
                let cleaned = cleanHTMLAttributeValue(content)
                if !cleaned.isEmpty {
                    return cleaned
                }
            }
        }
        return nil
    }

    private func metaContent(in html: String, attribute: String, value: String) -> String? {
        let needle1 = "\(attribute)=\"\(value)\""
        let needle2 = "\(attribute)='\(value)'"
        guard let range = html.range(of: needle1, options: [.caseInsensitive]) ?? html.range(of: needle2, options: [.caseInsensitive]) else {
            return nil
        }

        // Find the surrounding <meta ...> tag.
        let start = html[..<range.lowerBound].range(of: "<meta", options: [.backwards, .caseInsensitive])?.lowerBound
        let end = html[range.lowerBound...].range(of: ">", options: [.caseInsensitive])?.upperBound
        guard let start, let end else { return nil }
        let tag = String(html[start..<end])

        // Extract content="..."
        let patterns = [
            "content\\s*=\\s*\"([^\"]+)\"",
            "content\\s*=\\s*'([^']+)'"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let nsTag = tag as NSString
                let match = regex.firstMatch(in: tag, options: [], range: NSRange(location: 0, length: nsTag.length))
                if let match, match.numberOfRanges >= 2 {
                    return nsTag.substring(with: match.range(at: 1))
                }
            }
        }
        return nil
    }

    private func cleanHTMLAttributeValue(_ value: String) -> String {
        var cleaned = value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count > 500 {
            cleaned = String(cleaned.prefix(500)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned
    }

    private func uploadPreviewImage(imageData: Data, userId: String, documentId: String) async -> String? {
        let storageRef = Storage.storage().reference()
        let path = "link-previews/\(userId)/\(documentId).jpg"
        let ref = storageRef.child(path)

        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"

        do {
            _ = try await ref.putDataAsync(imageData, metadata: metadata)
            let url = try await ref.downloadURL()
            return url.absoluteString
        } catch {
            return nil
        }
    }
}

private extension StorageReference {
    func putDataAsync(_ data: Data, metadata: StorageMetadata?) async throws -> StorageMetadata {
        try await withCheckedThrowingContinuation { continuation in
            putData(data, metadata: metadata) { metadata, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let metadata {
                    continuation.resume(returning: metadata)
                } else {
                    continuation.resume(throwing: NSError(domain: "Upto.Storage", code: -1))
                }
            }
        }
    }
}
