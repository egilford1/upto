import SwiftUI
import FirebaseFirestore

struct StoryCard: View {
    var entry: NoteEntry
    var isFavorited: Bool
    var onFavorite: () -> Void

    private var contactTrimmed: String {
        entry.contactName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var collectionTrimmed: String {
        entry.collectionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var isSharedNote: Bool {
        entry.sharedFromUserId != nil || entry.sharedFromNoteId != nil
    }

    var body: some View {
        VStack(spacing: 10) {
            // Image
            if let urlString = entry.photoURL, let url = URL(string: urlString) {
                ZStack(alignment: .topLeading) {
                    LocalCachedImage(url: url) { image in
                        image.resizable()
                    } placeholder: {
                        Color.gray
                    }
//                AsyncImage(url: url) { image in
//                    image.resizable()
//                } placeholder: {
//                    Color.gray
//                }
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 135, height: 80)
                    .clipped()
                    .cornerRadius(15)

                    if !contactTrimmed.isEmpty || !collectionTrimmed.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            if !contactTrimmed.isEmpty {
                                if isSharedNote {
                                    SharedByInitialsBadge(name: contactTrimmed, size: 26)
                                } else {
                                    ContactInitialsBadge(name: contactTrimmed, size: 26)
                                }
                            }
                            if !collectionTrimmed.isEmpty {
                                CollectionIconBadge(size: 26)
                            }
                        }
                        .padding(6)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    }
                }
            } else {
                ZStack(alignment: .topLeading) {
                    Color.gray
                        .frame(width: 135, height: 80)
                        .cornerRadius(15)

                    if !contactTrimmed.isEmpty || !collectionTrimmed.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            if !contactTrimmed.isEmpty {
                                if isSharedNote {
                                    SharedByInitialsBadge(name: contactTrimmed, size: 26)
                                } else {
                                    ContactInitialsBadge(name: contactTrimmed, size: 26)
                                }
                            }
                            if !collectionTrimmed.isEmpty {
                                CollectionIconBadge(size: 26)
                            }
                        }
                        .padding(6)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    }
                }
            }

            // Title
            Text(entry.field1)
                .font(Font.custom("Urbanist", size: 14).weight(.bold))
                .lineLimit(2)
                .foregroundColor(.black)
                .padding(.horizontal)
                .multilineTextAlignment(.leading) // Explicit text alignment
                .frame(width: 134, height: 40, alignment: .leading)

            // Favorite Icon
            HStack {
                if entry.manuallyAssigned == true {
                    Image(systemName: "anchor.fill")
                        .foregroundColor(.black.opacity(0.65))
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.leading, 8)
                }
                
                Spacer()
                
                Image(systemName: isFavorited ? "heart.fill" : "heart")
                    .foregroundColor(isFavorited ? .black : .gray)
                    .onTapGesture(perform: onFavorite)
                    .padding(.trailing, 5)
            }
            .padding(.bottom, 5)
            .frame(width: 134)
        }
        .background(Color.white)
        .cornerRadius(15)
        .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
        .frame(width: 134, height: 130) // Adjusted height to accommodate the heart icon
        .contentShape(Rectangle())
    }
}

// If you want a preview for StoryCard, make sure to create a dummy NoteEntry
struct StoryCard_Previews: PreviewProvider {
    static var previews: some View {
        StoryCard(entry: NoteEntry(id: "1", field1: "Sample Title", field1RichText: nil, selectedButton: "Story", timeFrame: "1d", photoURL: nil, linkURL: nil, links: nil, linkTitle: nil, linkDescription: nil, linkEnrichedAt: nil, createdAt: Timestamp()), isFavorited: false, onFavorite: {})
    }
}

