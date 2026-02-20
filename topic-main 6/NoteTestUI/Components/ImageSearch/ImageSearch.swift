import Foundation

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
                    self.imageResults = searchResponse.images.map { $0.imageUrl }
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
}
