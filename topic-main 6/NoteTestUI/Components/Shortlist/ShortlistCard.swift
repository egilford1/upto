import SwiftUI

struct ShortlistedStoryCard: View {
    let entry: NoteEntry
    var onRemove: () -> Void

    private var contactNamesForDisplay: [String] {
        entry.resolvedContactNames()
    }

    private var collectionTitlesForDisplay: [String] {
        entry.resolvedSavedCollectionTitles()
    }

    private var collectionBadgeVariant: CollectionIconBadge.Variant {
        if collectionTitlesForDisplay.count > 1 { return .multipleCards }
        return .singleCard
    }

    var body: some View {
        let photoURLs = entry.resolvedPhotoURLs()
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 15) {
                // Image on the left
                if let urlString = photoURLs.first, let url = URL(string: urlString) {
                    ZStack(alignment: .topLeading) {
                        LocalCachedImage(url: url) { image in
                            image.resizable()
                        } placeholder: {
                            Color.gray
                        }
                        .frame(width: 134, height: 80)
                        .cornerRadius(8)
                        .clipped()

                        if !contactNamesForDisplay.isEmpty || !collectionTitlesForDisplay.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if !contactNamesForDisplay.isEmpty {
                                    HStack(spacing: -5) {
                                        ForEach(Array(contactNamesForDisplay.prefix(3)), id: \.self) { name in
                                            ContactInitialsBadge(name: name, size: 24)
                                        }
                                    }
                                }
                                if !collectionTitlesForDisplay.isEmpty {
                                    CollectionIconBadge(size: 24, variant: collectionBadgeVariant)
                                }
                            }
                            .padding(6)
                            .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if photoURLs.count > 1 {
                            Text("+\(photoURLs.count - 1)")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.55)))
                                .padding(4)
                        }
                    }
                } else {
                    ZStack(alignment: .topLeading) {
                        Color.gray
                            .frame(width: 100, height: 82)
                            .cornerRadius(8)

                        if !contactNamesForDisplay.isEmpty || !collectionTitlesForDisplay.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if !contactNamesForDisplay.isEmpty {
                                    HStack(spacing: -5) {
                                        ForEach(Array(contactNamesForDisplay.prefix(3)), id: \.self) { name in
                                            ContactInitialsBadge(name: name, size: 24)
                                        }
                                    }
                                }
                                if !collectionTitlesForDisplay.isEmpty {
                                    CollectionIconBadge(size: 24, variant: collectionBadgeVariant)
                                }
                            }
                            .padding(6)
                            .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                        }
                    }
                }

                // Text on the right of the image
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.field1) // Title
                        .font(.headline)
                        .foregroundColor(.primary)
                        .lineLimit(2) // Limit to 1 line
                        .truncationMode(.tail) // Truncate at the end
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .cornerRadius(15)
            .shadow(radius: 3)

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.black.opacity(0.8))
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.9))
                    )
                    .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 1)
                    .padding(6)
            }
            .buttonStyle(.plain)
        }
        // Swipe action for deletion
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: onRemove) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
