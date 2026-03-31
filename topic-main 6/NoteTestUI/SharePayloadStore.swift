import Foundation
import UIKit

struct SharePayload: Equatable, Codable {
    let title: String
    let url: String?
    let imageUrl: String?
    let sourceApp: String?
}

final class SharePayloadStore: ObservableObject {
    static let shared = SharePayloadStore()
    static let appGroupID = "group.com.conversationnotes.topic"
    /// Host for universal links + rich preview pages (Firebase Hosting).
    static let shareWebHost = "conversationnotes-e34b2.web.app"
    private static let payloadKey = "upto.share.payload"

    @Published var payload: SharePayload?
    /// Set when opening `https://<shareWebHost>/shared/:noteId` (e.g. from WhatsApp universal link).
    @Published var pendingSharedNoteId: String?
    /// Set when opening `https://<shareWebHost>/shared/collection/:shareId`.
    @Published var pendingSharedCollectionId: String?

    init() {
        loadPersistedPayload()
    }

    func handleIncomingURL(_ url: URL) {
        if let shareId = sharedCollectionShareId(from: url) {
            DispatchQueue.main.async {
                self.pendingSharedCollectionId = shareId
            }
            return
        }

        if let id = sharedNoteId(from: url) {
            DispatchQueue.main.async {
                self.pendingSharedNoteId = id
            }
            return
        }

        if isAppShareURL(url) {
            if let payload = payload(from: url) {
                setPayload(payload)
            }
            return
        }

        if isUniversalAddURL(url) {
            if let payload = payload(from: url) {
                setPayload(payload)
            }
            return
        }
    }

    func loadPersistedPayload() {
        guard payload == nil else { return }
        guard let defaults = UserDefaults(suiteName: Self.appGroupID),
              let data = defaults.data(forKey: Self.payloadKey),
              let decoded = try? JSONDecoder().decode(SharePayload.self, from: data) else {
            return
        }
        setPayload(decoded)
    }

    func persistPayloadToAppGroup(_ payload: SharePayload) {
        guard let defaults = UserDefaults(suiteName: Self.appGroupID),
              let data = try? JSONEncoder().encode(payload) else {
            return
        }
        defaults.set(data, forKey: Self.payloadKey)
    }

    func clearPayload() {
        if let defaults = UserDefaults(suiteName: Self.appGroupID) {
            defaults.removeObject(forKey: Self.payloadKey)
        }
        DispatchQueue.main.async {
            self.payload = nil
        }
    }

    private func setPayload(_ payload: SharePayload) {
        DispatchQueue.main.async {
            self.payload = payload
        }
    }

    func clearPendingSharedNoteId() {
        pendingSharedNoteId = nil
    }

    func clearPendingSharedCollectionId() {
        pendingSharedCollectionId = nil
    }

    /// Opens WhatsApp with `message` as the prefilled text (typically a `https://…` share URL).
    static func openWhatsApp(message: String) {
        guard let encoded = message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let whatsappURL = URL(string: "whatsapp://send?text=\(encoded)"),
              UIApplication.shared.canOpenURL(whatsappURL) else {
            return
        }
        UIApplication.shared.open(whatsappURL)
    }

    private func sharedCollectionShareId(from url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        guard host == Self.shareWebHost || host == "www.\(Self.shareWebHost)" else {
            return nil
        }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 3,
              parts[0] == "shared",
              parts[1] == "collection" else {
            return nil
        }
        let raw = parts[2]
        if raw.isEmpty { return nil }
        return raw.removingPercentEncoding ?? raw
    }

    private func sharedNoteId(from url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        guard host == Self.shareWebHost || host == "www.\(Self.shareWebHost)" else {
            return nil
        }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.first == "shared", parts.count == 2 else {
            return nil
        }
        let raw = parts[1]
        if raw.isEmpty || raw == "collection" { return nil }
        return raw.removingPercentEncoding ?? raw
    }

    private func isAppShareURL(_ url: URL) -> Bool {
        url.scheme == "conversationnotes" && url.host == "add"
    }

    private func isUniversalAddURL(_ url: URL) -> Bool {
        url.host == Self.shareWebHost && url.path == "/add"
    }

    private func payload(from url: URL) -> SharePayload? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let title = components.queryItems?.first(where: { $0.name == "title" })?.value ?? ""
        let link = components.queryItems?.first(where: { $0.name == "url" })?.value
        let imageUrl = components.queryItems?.first(where: { $0.name == "imageUrl" })?.value
        let source = components.queryItems?.first(where: { $0.name == "source" })?.value

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty && link == nil && imageUrl == nil {
            return nil
        }

        return SharePayload(title: trimmedTitle, url: link, imageUrl: imageUrl, sourceApp: source)
    }
}
