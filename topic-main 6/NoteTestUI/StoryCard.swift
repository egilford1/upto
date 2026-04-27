import SwiftUI
import UIKit
import FirebaseFirestore
import Foundation

/// Layout variant for horizontal carousels. Expanded collections use `.compactExpanded` so member cards read as a nested set versus the full-size cover card.
enum StoryCardCarouselLayout: Equatable {
    case full
    case compactExpanded
}

private struct StoryCardCarouselMetrics {
    let cardWidth: CGFloat
    let imageWidth: CGFloat
    let imageHeight: CGFloat
    let titleWidth: CGFloat
    let titleHeight: CGFloat
    let titleFontSize: CGFloat
    let vStackSpacing: CGFloat
    let cardHeight: CGFloat
    let heartIconSize: CGFloat
    let anchorIconSize: CGFloat

    static func metrics(for layout: StoryCardCarouselLayout) -> StoryCardCarouselMetrics {
        switch layout {
        case .full:
            return StoryCardCarouselMetrics(
                cardWidth: 134,
                imageWidth: 135,
                imageHeight: 80,
                titleWidth: 134,
                titleHeight: 40,
                titleFontSize: 14,
                vStackSpacing: 10,
                cardHeight: StoryCard.carouselLayoutHeight,
                heartIconSize: 15,
                anchorIconSize: 12
            )
        case .compactExpanded:
            // Slightly smaller than `.full` (134×156) but larger than the old compact strip so expanded members read clearly.
            return StoryCardCarouselMetrics(
                cardWidth: 131,
                imageWidth: 132,
                imageHeight: 78,
                titleWidth: 131,
                titleHeight: 39,
                titleFontSize: 13.5,
                vStackSpacing: 9,
                cardHeight: 153,
                heartIconSize: 14,
                anchorIconSize: 11.5
            )
        }
    }
}

struct StoryCard: View {
    /// Carousel row height: must fit image + title + footer without center-cropping the rounded card.
    static let carouselLayoutHeight: CGFloat = 156

    var entry: NoteEntry
    var isFavorited: Bool
    var onFavorite: () -> Void
    /// When set (e.g. collection stack), replaces `field1` in the title line only.
    var titleOverride: String? = nil
    /// Horizontal carousel sizing (e.g. smaller cells in an expanded collection row).
    var carouselLayout: StoryCardCarouselLayout = .full
    /// Collection badge rendering (single card vs stacked cards).
    var collectionIconVariant: CollectionIconBadge.Variant = .singleCard
    /// In-memory cover (e.g. flight animation) so the image appears immediately without async load.
    var prefetchedCover: UIImage? = nil

    private var cm: StoryCardCarouselMetrics {
        StoryCardCarouselMetrics.metrics(for: carouselLayout)
    }

    private var displayTitle: String {
        let o = titleOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !o.isEmpty { return o }
        return entry.field1
    }

    private var contactNamesForDisplay: [String] {
        entry.resolvedContactNames()
    }

    private var collectionTitlesForDisplay: [String] {
        entry.resolvedSavedCollectionTitles()
    }

    private var collectionBadgeVariant: CollectionIconBadge.Variant {
        if collectionTitlesForDisplay.count > 1 { return .multipleCards }
        return collectionIconVariant
    }

    private var isSharedNote: Bool {
        entry.sharedFromUserId != nil || entry.sharedFromNoteId != nil
    }

    private var daysAgoText: String {
        let created = entry.createdAt.dateValue()
        let days = max(Calendar.current.dateComponents([.day], from: created, to: Date()).day ?? 0, 0)
        if days == 0 {
            return "Today"
        }
        if days >= 365 {
            return "\(days / 365)y ago"
        }
        if days >= 30 {
            return "\(days / 30)m ago"
        }
        if days >= 7 {
            return "\(days / 7)w ago"
        }
        return "\(days)d ago"
    }

    private var ratingLevel: Int {
        switch entry.timeFrame {
        case "Week":
            return 1
        case "Month":
            return 4
        case "Year":
            return 7
        default:
            return 1
        }
    }

    private var clampedRatingLevel: Int {
        min(max(ratingLevel, 1), 7)
    }

    private var ratingFillRatio: CGFloat {
        CGFloat(clampedRatingLevel) / 7.0
    }

    /// Hairline shorter than before so the rule sits just inside the day label at each end.
    private var ratingRuleWidth: CGFloat { 42 }

    var body: some View {
        let photoURLs = entry.resolvedPhotoURLs()
        VStack(alignment: .leading, spacing: cm.vStackSpacing) {
            // Image
            if let pre = prefetchedCover {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: pre)
                        .resizable()
                        .scaledToFill()
                        .frame(width: cm.imageWidth, height: cm.imageHeight)
                        .clipped()
                        .cornerRadius(15)
                    if !contactNamesForDisplay.isEmpty || !collectionTitlesForDisplay.isEmpty {
                        HStack(alignment: .center, spacing: 4) {
                            if !contactNamesForDisplay.isEmpty {
                                HStack(spacing: -6) {
                                    ForEach(Array(contactNamesForDisplay.prefix(3)), id: \.self) { name in
                                        if isSharedNote {
                                            SharedByInitialsBadge(name: name, size: 26)
                                        } else {
                                            ContactInitialsBadge(name: name, size: 26)
                                        }
                                    }
                                }
                                if contactNamesForDisplay.count > 3 {
                                    Text("+\(contactNamesForDisplay.count - 3)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.black.opacity(0.55)))
                                }
                            }
                            if !collectionTitlesForDisplay.isEmpty {
                                CollectionIconBadge(size: 26, variant: collectionBadgeVariant)
                            }
                        }
                        .padding(6)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if photoURLs.count > 1 {
                        Text("+\(photoURLs.count - 1)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .padding(6)
                    }
                }
            } else if let urlString = photoURLs.first, let url = ImageLocalStore.urlFromPhotoString(urlString) {
                ZStack(alignment: .topLeading) {
                    LocalCachedImage(url: url) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Rectangle()
                            .fill(Color.gray)
                    }
                    .frame(width: cm.imageWidth, height: cm.imageHeight)
                    .clipped()
                    .cornerRadius(15)

                    if !contactNamesForDisplay.isEmpty || !collectionTitlesForDisplay.isEmpty {
                        HStack(alignment: .center, spacing: 4) {
                            if !contactNamesForDisplay.isEmpty {
                                HStack(spacing: -6) {
                                    ForEach(Array(contactNamesForDisplay.prefix(3)), id: \.self) { name in
                                        if isSharedNote {
                                            SharedByInitialsBadge(name: name, size: 26)
                                        } else {
                                            ContactInitialsBadge(name: name, size: 26)
                                        }
                                    }
                                }
                                if contactNamesForDisplay.count > 3 {
                                    Text("+\(contactNamesForDisplay.count - 3)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.black.opacity(0.55)))
                                }
                            }
                            if !collectionTitlesForDisplay.isEmpty {
                                CollectionIconBadge(size: 26, variant: collectionBadgeVariant)
                            }
                        }
                        .padding(6)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if photoURLs.count > 1 {
                        Text("+\(photoURLs.count - 1)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .padding(6)
                    }
                }
            } else {
                ZStack(alignment: .topLeading) {
                    Color.gray
                        .frame(width: cm.imageWidth, height: cm.imageHeight)
                        .cornerRadius(15)

                    if !contactNamesForDisplay.isEmpty || !collectionTitlesForDisplay.isEmpty {
                        HStack(alignment: .center, spacing: 4) {
                            if !contactNamesForDisplay.isEmpty {
                                HStack(spacing: -6) {
                                    ForEach(Array(contactNamesForDisplay.prefix(3)), id: \.self) { name in
                                        if isSharedNote {
                                            SharedByInitialsBadge(name: name, size: 26)
                                        } else {
                                            ContactInitialsBadge(name: name, size: 26)
                                        }
                                    }
                                }
                                if contactNamesForDisplay.count > 3 {
                                    Text("+\(contactNamesForDisplay.count - 3)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.black.opacity(0.55)))
                                }
                            }
                            if !collectionTitlesForDisplay.isEmpty {
                                CollectionIconBadge(size: 26, variant: collectionBadgeVariant)
                            }
                        }
                        .padding(6)
                        .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    }
                }
            }

            // Title
            Text(displayTitle)
                .font(Font.custom("Urbanist", size: cm.titleFontSize).weight(.bold))
                .lineLimit(2)
                .foregroundColor(.black)
                .padding(.horizontal)
                .multilineTextAlignment(.leading) // Explicit text alignment
                .frame(width: cm.titleWidth, height: cm.titleHeight, alignment: .leading)
                .padding(.top, -2)

            // Favorite Icon
            HStack {
                if entry.manuallyAssigned == true {
                    Image(systemName: "anchor.fill")
                        .foregroundColor(.black.opacity(0.65))
                        .font(.system(size: cm.anchorIconSize, weight: .semibold))
                        .padding(.leading, 8)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(daysAgoText)
                        .lineLimit(1)
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.78, green: 0.80, blue: 0.84))
                            .frame(width: ratingRuleWidth, height: 1.2)
                        Capsule(style: .continuous)
                            .fill(Color.black)
                            .frame(width: max(ratingRuleWidth * ratingFillRatio, 1), height: 1.2)
                    }
                }
                .foregroundColor(.black.opacity(0.38))
                .font(.system(size: max(cm.heartIconSize - 4, 9), weight: .medium))
                .padding(.leading, 8)

                Spacer()

                Image(systemName: isFavorited ? "heart.fill" : "heart")
                    .foregroundColor(isFavorited ? .black : .gray)
                    .font(.system(size: cm.heartIconSize))
                    .onTapGesture(perform: onFavorite)
                    .padding(.trailing, 5)
            }
            .padding(.bottom, 5)
            .frame(width: cm.cardWidth)
        }
        .background(Color.white)
        .cornerRadius(15)
        .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
        .frame(width: cm.cardWidth, height: cm.cardHeight, alignment: .top)
        .contentShape(Rectangle())
    }
}

// MARK: - Collection stack (View tab carousel)

private let collectionStackCardWidth: CGFloat = 134
private let collectionStackPeekStep: CGFloat = 5
private let collectionStackMaxBehind: Int = 3

/// Same `StoryCard` size and chrome as a normal note, with extra cards stepped to the **right** behind it (reference UI).
struct CollectionStackCard: View {
    var collectionName: String
    var groupEntries: [NoteEntry]
    var isEntryFavorited: (NoteEntry) -> Bool
    var onFavoriteEntry: (NoteEntry) -> Void
    var onTap: () -> Void
    /// When true, the stack no longer expands on tap (carousel delete mode).
    var blockPrimaryTap: Bool = false

    @State private var behindNotesRevealImages = false

    private var stackCount: Int { groupEntries.count }

    private var primaryEntry: NoteEntry {
        groupEntries[0]
    }

    private var visibleBehindLayers: Int {
        min(max(stackCount - 1, 0), collectionStackMaxBehind)
    }

    private var stackFootprintWidth: CGFloat {
        collectionStackCardWidth + CGFloat(visibleBehindLayers) * collectionStackPeekStep
    }

    /// Stable id for behind slots (order + note ids + photo URLs) so we can reset when the stack changes.
    private var behindLoadSignature: String {
        guard visibleBehindLayers > 0 else { return "" }
        return (0..<visibleBehindLayers).map { j -> String in
            let idx = visibleBehindLayers - j
            guard idx < groupEntries.count else { return "-" }
            let e = groupEntries[idx]
            return "\(e.id ?? "?")|\(e.resolvedPhotoURLs().first ?? "")"
        }.joined(separator: ";")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<visibleBehindLayers, id: \.self) { j in
                behindSlot(j: j)
                    .offset(x: CGFloat(visibleBehindLayers - j) * collectionStackPeekStep)
                    .zIndex(Double(j))
            }
            StoryCard(
                entry: primaryEntry,
                isFavorited: isEntryFavorited(primaryEntry),
                onFavorite: { onFavoriteEntry(primaryEntry) },
                titleOverride: collectionName,
                collectionIconVariant: .multipleCards
            )
            .zIndex(Double(visibleBehindLayers + 1))
        }
        .frame(width: stackFootprintWidth, height: StoryCard.carouselLayoutHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture {
            if blockPrimaryTap { return }
            onTap()
        }
        .accessibilityLabel("\(collectionName), collection, \(stackCount) notes")
        .accessibilityHint("Double tap to expand cards")
        .onAppear(perform: scheduleBehindImageReveal)
        .onChange(of: behindLoadSignature) { _ in
            behindNotesRevealImages = false
            scheduleBehindImageReveal()
        }
    }

    @ViewBuilder
    private func behindSlot(j: Int) -> some View {
        let idx = visibleBehindLayers - j
        Group {
            if behindNotesRevealImages, idx < groupEntries.count {
                StoryCard(
                    entry: groupEntries[idx],
                    isFavorited: isEntryFavorited(groupEntries[idx]),
                    onFavorite: { onFavoriteEntry(groupEntries[idx]) },
                    titleOverride: nil,
                    collectionIconVariant: .multipleCards
                )
            } else {
                blankBehindStackCard
            }
        }
        .frame(width: collectionStackCardWidth, height: StoryCard.carouselLayoutHeight, alignment: .top)
    }

    private func scheduleBehindImageReveal() {
        let layers = visibleBehindLayers
        guard layers > 0 else {
            behindNotesRevealImages = false
            return
        }

        var urls: Set<String> = []
        for j in 0..<layers {
            let idx = layers - j
            guard idx < groupEntries.count else { continue }
            if let raw = groupEntries[idx].resolvedPhotoURLs().first,
               let u = URL(string: raw),
               !raw.isEmpty {
                urls.insert(u.absoluteString)
            }
        }

        if urls.isEmpty {
            DispatchQueue.main.async {
                behindNotesRevealImages = true
            }
            return
        }

        var pending = urls.count
        let sync = NSLock()

        for key in urls {
            guard let url = URL(string: key) else {
                sync.lock()
                pending -= 1
                let done = pending == 0
                sync.unlock()
                if done {
                    DispatchQueue.main.async { behindNotesRevealImages = true }
                }
                continue
            }
            ImageLocalStore.shared.image(for: url) { _ in
                sync.lock()
                pending -= 1
                let done = pending == 0
                sync.unlock()
                if done {
                    DispatchQueue.main.async {
                        behindNotesRevealImages = true
                    }
                }
            }
        }
    }

    /// Plain white filler matching `StoryCard` footprint and shadow (no photo or text).
    private var blankBehindStackCard: some View {
        RoundedRectangle(cornerRadius: 15, style: .continuous)
            .fill(Color.white)
            .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
            .frame(width: collectionStackCardWidth, height: StoryCard.carouselLayoutHeight, alignment: .top)
    }
}

// If you want a preview for StoryCard, make sure to create a dummy NoteEntry
struct StoryCard_Previews: PreviewProvider {
    static var previews: some View {
        StoryCard(entry: NoteEntry(id: "1", field1: "Sample Title", field1RichText: nil, selectedButton: "Story", timeFrame: "1d", photoURL: nil, linkURL: nil, links: nil, linkTitle: nil, linkDescription: nil, linkEnrichedAt: nil, createdAt: Timestamp()), isFavorited: false, onFavorite: {})
    }
}

