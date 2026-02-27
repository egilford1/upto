import SwiftUI
import LinkPresentation
import UIKit

final class LinkMetadataLoader: ObservableObject {
    @Published var title: String?
    @Published var image: UIImage?
    @Published var host: String?

    private let url: URL
    private var provider: LPMetadataProvider?

    init(url: URL) {
        self.url = url
        self.host = url.host
        fetch()
    }

    func fetch() {
        let provider = LPMetadataProvider()
        self.provider = provider
        provider.startFetchingMetadata(for: url) { metadata, _ in
            DispatchQueue.main.async {
                self.title = metadata?.title
                self.host = metadata?.url?.host ?? self.url.host
            }

            let imageProvider = metadata?.imageProvider ?? metadata?.iconProvider
            guard let imageProvider = imageProvider else { return }
            self.loadImage(from: imageProvider)
        }
    }

    private func loadImage(from itemProvider: NSItemProvider) {
        if itemProvider.canLoadObject(ofClass: UIImage.self) {
            itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                DispatchQueue.main.async {
                    self.image = object as? UIImage
                }
            }
        }
    }
}

struct LinkPreviewCard: View {
    let link: NoteLink

    var body: some View {
        if let url = URL(string: link.url) {
            Link(destination: url) {
                LinkPreviewContent(url: url, fallbackTitle: link.title)
            }
            .buttonStyle(.plain)
        } else {
            Text(link.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.black)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                .shadow(color: Color.black.opacity(0.1), radius: 3, x: 1, y: 1)
        }
    }
}

struct LinkPreviewContent: View {
    @StateObject private var loader: LinkMetadataLoader
    private let fallbackTitle: String

    init(url: URL, fallbackTitle: String) {
        _loader = StateObject(wrappedValue: LinkMetadataLoader(url: url))
        self.fallbackTitle = fallbackTitle
    }

    var body: some View {
        HStack(spacing: 12) {
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 54)
                    .clipped()
                    .cornerRadius(10)
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: 54, height: 54)
                    .overlay(
                        Image(systemName: "link")
                            .foregroundColor(.gray)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black)
                    .lineLimit(2)
                if let host = loader.host {
                    Text(host)
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
        .shadow(color: Color.black.opacity(0.1), radius: 3, x: 1, y: 1)
    }

    private var displayTitle: String {
        if let title = loader.title, !title.isEmpty {
            return title
        }
        if !fallbackTitle.isEmpty {
            return fallbackTitle
        }
        return "Link"
    }
}

struct LinkPreviewList: View {
    let links: [NoteLink]

    var body: some View {
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Links")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black)
                ForEach(links) { link in
                    LinkPreviewCard(link: link)
                }
            }
            .padding(.horizontal)
        }
    }
}
