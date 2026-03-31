import Foundation
import UIKit

private enum SerperAPI {
    static let apiKey = "0bea5cf7eb17dcebcc4619b8286aa115176857db"
    static let imagesURL = URL(string: "https://google.serper.dev/images")!
    static let autocompleteURL = URL(string: "https://google.serper.dev/autocomplete")!
}

struct ImageSearchResponse: Codable {
    var images: [ImageResult]
}

struct ImageResult: Codable {
    var imageUrl: String
}

private struct SerperAutocompleteResponse: Codable {
    var suggestions: [SerperAutocompleteItem]?
}

private struct SerperAutocompleteItem: Codable {
    var value: String
}

private struct SerperAutocompleteRequestBody: Encodable {
    var q: String
}

class ImageSearchViewModel: NSObject, ObservableObject, URLSessionDelegate {
    @Published var imageResults: [String] = []
    @Published var autocompleteSuggestions: [String] = []
    @Published var isImageSearchLoading: Bool = false

    private var suggestionRequestTask: Task<Void, Never>?
    /// Bumped on each new autocomplete request so late network responses cannot overwrite newer results.
    private var autocompleteRequestToken: Int = 0

    func clearAutocompleteSuggestions() {
        suggestionRequestTask?.cancel()
        suggestionRequestTask = nil
        autocompleteRequestToken += 1
        autocompleteSuggestions = []
    }

    /// Debounced Serper autocomplete; keeps existing suggestions until a **current** response replaces them (no flicker).
    func requestAutocompleteSuggestions(for rawQuery: String) {
        suggestionRequestTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            autocompleteRequestToken += 1
            autocompleteSuggestions = []
            return
        }
        autocompleteRequestToken += 1
        let token = autocompleteRequestToken
        suggestionRequestTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            await self.performAutocompleteFetch(query: trimmed, token: token)
        }
    }

    private func performAutocompleteFetch(query: String, token: Int) async {
        guard let body = try? JSONEncoder().encode(SerperAutocompleteRequestBody(q: query)) else { return }
        var request = URLRequest(url: SerperAPI.autocompleteURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.addValue(SerperAPI.apiKey, forHTTPHeaderField: "X-API-KEY")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return
            }
            let decoded = try JSONDecoder().decode(SerperAutocompleteResponse.self, from: data)
            let raw = (decoded.suggestions ?? []).map(\.value).filter { !$0.isEmpty }
            var seen = Set<String>()
            let values = Array(raw.filter { seen.insert($0).inserted }.prefix(3))
            await MainActor.run {
                guard token == self.autocompleteRequestToken else { return }
                self.autocompleteSuggestions = values
            }
        } catch {
            await MainActor.run {
                guard token == self.autocompleteRequestToken else { return }
            }
        }
    }

    func fetchImageData(query: String) {
        clearAutocompleteSuggestions()
        DispatchQueue.main.async {
            self.isImageSearchLoading = true
            self.imageResults = []
        }

        struct SerperImageRequestBody: Encodable { let q: String }
        guard let postData = try? JSONEncoder().encode(SerperImageRequestBody(q: query)) else {
            DispatchQueue.main.async { self.isImageSearchLoading = false }
            return
        }

        var request = URLRequest(url: SerperAPI.imagesURL, timeoutInterval: Double.infinity)
        request.addValue(SerperAPI.apiKey, forHTTPHeaderField: "X-API-KEY")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = postData

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error: \(error.localizedDescription)")
                    self.isImageSearchLoading = false
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    print("Error: No HTTP response")
                    self.isImageSearchLoading = false
                    return
                }
                if httpResponse.statusCode == 403 {
                    print("Error: 403 Forbidden")
                    self.isImageSearchLoading = false
                    return
                }
                guard let data = data else {
                    print("Error: No data received")
                    self.isImageSearchLoading = false
                    return
                }

                let decoder = JSONDecoder()
                do {
                    let searchResponse = try decoder.decode(ImageSearchResponse.self, from: data)
                    let urls = self.normalizeImageURLs(searchResponse.images.map { $0.imageUrl })
                    Task {
                        let validated = await self.validateImageURLs(urls)
                        // If every host fails our probe (403, odd MIME, etc.), still show Serper URLs so the sheet isn’t empty.
                        let fallback = urls.map(\.absoluteString)
                        let toShow = validated.isEmpty ? Array(fallback.prefix(20)) : validated
                        await MainActor.run {
                            self.imageResults = toShow
                            self.isImageSearchLoading = false
                        }
                    }
                } catch {
                    print("Error: Unable to parse JSON - \(error.localizedDescription)")
                    self.isImageSearchLoading = false
                }
            }
        }.resume()
    }

    // URLSessionDelegate method to handle SSL pinning or custom certificate handling
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // Print challenge details for debugging
        print("Received challenge: \(challenge.protectionSpace.authenticationMethod)")
        
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            if let serverTrust = challenge.protectionSpace.serverTrust {
                let credential = URLCredential(trust: serverTrust)
                completionHandler(.useCredential, credential)
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    private func normalizeImageURLs(_ raw: [String]) -> [URL] {
        var seen = Set<String>()
        var output: [URL] = []
        for value in raw {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? trimmed
            guard
                  let url = URL(string: encoded),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            let lower = url.absoluteString.lowercased()
            if lower.contains(".svg") { continue }
            if seen.insert(lower).inserted {
                output.append(url)
            }
        }
        return output
    }

    private func validateImageURLs(_ urls: [URL]) async -> [String] {
        let candidates = Array(urls.prefix(30))
        let verified = await withTaskGroup(of: (Int, String?).self, returning: [String].self) { group in
            for (index, url) in candidates.enumerated() {
                group.addTask {
                    let ok = await self.isRenderableImageURL(url)
                    return (index, ok ? url.absoluteString : nil)
                }
            }
            var temp: [(Int, String)] = []
            for await (index, value) in group {
                if let value {
                    temp.append((index, value))
                }
            }
            return temp.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        return Array(verified.prefix(20))
    }

    private func isRenderableImageURL(_ url: URL) async -> Bool {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode < 400 else {
                return false
            }
            let mime = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
            if mime.contains("svg") { return false }
            if !mime.isEmpty, !mime.hasPrefix("image/") { return false }
            return UIImage(data: data) != nil
        } catch {
            return false
        }
    }

    // MARK: - Skip auto-save (no @Published side effects)

    /// Same single-line collapse as `ImageSearchSheet` uses for the initial query.
    static func imageSearchQueryFromNoteText(_ noteText: String) -> String {
        let collapsed = noteText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.count > 200 {
            return String(collapsed.prefix(200))
        }
        return collapsed
    }

    /// Serper image search + validation; does not mutate `imageResults` / loading state (for background save).
    func fetchValidatedImageURLs(forSearchQuery searchQuery: String, maxCount: Int = 6) async -> [String] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        struct Body: Encodable { let q: String }
        guard let bodyData = try? JSONEncoder().encode(Body(q: trimmed)) else { return [] }

        var request = URLRequest(url: SerperAPI.imagesURL, timeoutInterval: 45)
        request.addValue(SerperAPI.apiKey, forHTTPHeaderField: "X-API-KEY")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }
            let searchResponse = try JSONDecoder().decode(ImageSearchResponse.self, from: data)
            let urls = normalizeImageURLs(searchResponse.images.map(\.imageUrl))
            let validated = await validateImageURLs(urls)
            return Array(validated.prefix(maxCount))
        } catch {
            return []
        }
    }
}
