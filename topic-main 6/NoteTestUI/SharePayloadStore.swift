import Foundation

struct SharePayload: Equatable, Codable {
    let title: String
    let url: String?
    let imageUrl: String?
    let sourceApp: String?
}

final class SharePayloadStore: ObservableObject {
    static let shared = SharePayloadStore()
    static let appGroupID = "group.com.conversationnotes.topic"
    private static let payloadKey = "upto.share.payload"

    @Published var payload: SharePayload?

    init() {
        loadPersistedPayload()
    }

    func handleIncomingURL(_ url: URL) {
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

    private func isAppShareURL(_ url: URL) -> Bool {
        url.scheme == "conversationnotes" && url.host == "add"
    }

    private func isUniversalAddURL(_ url: URL) -> Bool {
        url.host == "conversationnotes-e34b2.web.app" && url.path == "/add"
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
