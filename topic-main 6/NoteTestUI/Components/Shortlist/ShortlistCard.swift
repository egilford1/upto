import SwiftUI

struct ShortlistedStoryCard: View {
    let entry: NoteEntry
    var onRemove: () -> Void

    private var contactTrimmed: String {
        entry.contactName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var collectionTrimmed: String {
        entry.collectionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var body: some View {
        HStack(spacing: 15) {
            // Image on the left
            if let urlString = entry.photoURL, let url = URL(string: urlString) {
                ZStack(alignment: .topLeading) {
                    LocalCachedImage(url: url) { image in
                        image.resizable()
                    } placeholder: {
                        Color.gray
                    }
                    .frame(width: 134, height: 80)
                    .cornerRadius(8)
                    .clipped()

                    if !contactTrimmed.isEmpty || !collectionTrimmed.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            if !contactTrimmed.isEmpty {
                                ContactInitialsBadge(name: contactTrimmed, size: 24)
                            }
                            if !collectionTrimmed.isEmpty {
                                CollectionIconBadge(size: 24)
                            }
                        }
                        .padding(6)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    }
                }
            } else {
                ZStack(alignment: .topLeading) {
                    Color.gray
                        .frame(width: 100, height: 82)
                        .cornerRadius(8)

                    if !contactTrimmed.isEmpty || !collectionTrimmed.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            if !contactTrimmed.isEmpty {
                                ContactInitialsBadge(name: contactTrimmed, size: 24)
                            }
                            if !collectionTrimmed.isEmpty {
                                CollectionIconBadge(size: 24)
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
                // Add more text views as needed
            }

            Spacer()
        }
//        .padding([.top, .bottom], 10) // Adjust the padding as needed
        .frame(maxWidth: .infinity)
        .background(Color.white)
        .cornerRadius(15)
        .shadow(radius: 3)
        // Swipe action for deletion
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: onRemove) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
