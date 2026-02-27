import Foundation
import UIKit

struct ImageSearchResponse: Codable {
    var images: [ImageResult]
}

struct ImageResult: Codable {
    var imageUrl: String
}

class ImageSearchViewModel: NSObject, ObservableObject, URLSessionDelegate {
    @Published var imageResults: [String] = []

    func fetchImageData(query: String) {
        let parameters = "{\"q\":\"\(query)\"}"
        guard let postData = parameters.data(using: .utf8) else { return }

        var request = URLRequest(url: URL(string: "https://google.serper.dev/images")!, timeoutInterval: Double.infinity)
        request.addValue("0bea5cf7eb17dcebcc4619b8286aa115176857db", forHTTPHeaderField: "X-API-KEY")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = postData

        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        session.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error: \(error.localizedDescription)")
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    print("Error: No HTTP response")
                    return
                }
                if httpResponse.statusCode == 403 {
                    print("Error: 403 Forbidden")
                    return
                }
                guard let data = data else {
                    print("Error: No data received")
                    return
                }

                let decoder = JSONDecoder()
                do {
                    let searchResponse = try decoder.decode(ImageSearchResponse.self, from: data)
                    let urls = self.normalizeImageURLs(searchResponse.images.map { $0.imageUrl })
                    Task {
                        let validated = await self.validateImageURLs(urls)
                        await MainActor.run {
                            self.imageResults = validated
                        }
                    }
                } catch {
                    print("Error: Unable to parse JSON - \(error.localizedDescription)")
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
}
