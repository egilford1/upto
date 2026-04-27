import SwiftUI
import Foundation
import UIKit
import AudioToolbox
import CoreLocation
import Firebase
import FirebaseAuth
import FirebaseStorage
import PhotosUI
import FirebaseFirestore

fileprivate enum CategoryPillHaptics {
    private static let impact = UIImpactFeedbackGenerator(style: .heavy)

    static func tap() {
        impact.prepare()
        impact.impactOccurred()
    }
}

fileprivate enum InterestingForCollapseMode {
    case manual
    case selectedRating
}

fileprivate struct IdentifiedLocalPhoto: Identifiable, Equatable {
    let id: UUID
    var data: Data
}

/// Captured composer state so a note can finish saving after the Add UI is cleared.
fileprivate struct PendingNoteSave {
    let interestingForScore: Int
    let finalText: String
    let selectedButton: String
    let links: [NoteLink]
    let richTextData: Data?
    let contactNames: [String]
    let collectionNames: [String]
    let location: CLLocation?
    let activeDraftId: UUID?
    let sourceNoteId: String?

    func buildFirestoreData(photoURLs: [String], userId: String, isMergeUpdate: Bool) -> [String: Any] {
        let selectedTimeFrameForStorage = InterestingForStorage.timeFrame(for: interestingForScore)

        var data: [String: Any] = [
            "userId": userId,
            "field1": finalText,
            "selectedButton": selectedButton,
            "timeFrame": selectedTimeFrameForStorage,
            "createdAt": FieldValue.serverTimestamp()
        ]

        let photos = Array(NoteDraft.normalizedPhotoURLs(photoURLs).prefix(NoteDraft.ComposerLimits.maxPhotos))
        if photos.isEmpty {
            if isMergeUpdate {
                data["photoURL"] = FieldValue.delete()
                data["photoURLs"] = FieldValue.delete()
            }
        } else {
            data["photoURLs"] = photos
            data["photoURL"] = photos[0]
        }
        if !links.isEmpty {
            data["links"] = links.map { ["id": $0.id, "url": $0.url, "title": $0.title] }
            data["linkURL"] = links.first?.url
        }
        if let richTextData = richTextData {
            data["field1RichText"] = richTextData.base64EncodedString()
        }
        let people = Array(NoteDraft.normalizedContactNames(contactNames).prefix(NoteDraft.ComposerLimits.maxContacts))
        if people.isEmpty {
            if isMergeUpdate {
                data["contactName"] = FieldValue.delete()
                data["contactNames"] = FieldValue.delete()
            }
        } else {
            data["contactNames"] = people
            data["contactName"] = people[0]
        }
        let cols = Array(NoteDraft.normalizedCollectionTitles(collectionNames).prefix(NoteDraft.ComposerLimits.maxCollections))
        if cols.isEmpty {
            if isMergeUpdate {
                data["collectionName"] = FieldValue.delete()
                data["collectionNames"] = FieldValue.delete()
            }
        } else {
            data["collectionNames"] = cols
            data["collectionName"] = cols[0]
        }
        if let location = location {
            data["location"] = GeoPoint(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude
            )
            data["locationAccuracyM"] = location.horizontalAccuracy
            data["locationRecordedAt"] = Timestamp(date: location.timestamp)
        }
        return data
    }
}

/// Lets horizontal `ScrollView` draw pill stroke outside its bounds (iOS 17+); avoids top caps being visually clipped.
private struct CategoryPillsHorizontalScrollClipModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.scrollClipDisabled(true)
        } else {
            content
        }
    }
}

struct AddView: View {
    private struct ComposerSnapshot: Equatable {
        var textEntry: String
        var richTextDataBase64: String?
        var manualLinks: [NoteLink]
        var detectedLinks: [NoteLink]
        var selectedButton: String
        var interestingForScore: Int
        var remoteImageUrls: [String]
        var localPhotoByteCounts: [Int]
        var contactNames: [String]
        var collectionNames: [String]
    }
    /// ~0.5s on / ~0.5s off, matching the usual UIKit text insertion-point blink rhythm.
    private static let placeholderCaretBlinkHalfPeriod: TimeInterval = 0.5

    /// Bottom of rating chart → top of category pills (`InterestingForScorePicker` only).
    private static let ratingLinesToCategoryPillsGap: CGFloat = 4
    /// Space under the pill strip so the 2pt capsule stroke isn’t eaten by the accessory/toolbar band. UIScrollView still applies its own keyboard inset — this is only the intentional strip margin.
    private static let categoryPillsToAccessorySpacing: CGFloat = 4
    /// Keep all attachment chips the same visual height as the person chip.
    private static let attachmentChipHeight: CGFloat = 44
    /// Push attachment chips lower so the editor gets a bit more vertical room.
    private static let attachmentStripVerticalOffset: CGFloat = 12

    @AppStorage(CategoryStore.customCategoryDefaultsKey) private var customCategoryName: String = ""
    private var categoryButtons: [String] { CategoryStore.addCategories(custom: customCategoryName) }
    /// Single saved custom name for the picker “Recent” section (same pattern as contact/collection sheets).
    private var recentCustomCategoryNamesForPicker: [String] {
        guard let name = CategoryStore.customCategoryDisplayName(from: customCategoryName), !name.isEmpty else {
            return []
        }
        return [name]
    }

    /// Collection picker: all saved collections (`allFolders`) plus UserDefaults “recent” names, deduped (recents first, then A→Z).
    private var collectionPickerDisplayNames: [String] {
        let fromFirestore = firestoreManager.allFolders.compactMap(\.id)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        var ordered: [String] = []
        func appendUnique(_ raw: String) {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            let key = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            guard !seen.contains(key) else { return }
            seen.insert(key)
            ordered.append(t)
        }
        for n in recentCollectionNames {
            appendUnique(n)
        }
        for n in fromFirestore.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }) {
            appendUnique(n)
        }
        return ordered
    }
    @State private var showCustomCategorySheet: Bool = false
    
    @State private var fetchedImageUrls: [String] = [] // Add this to store image URLs
    @Binding var selectedTab: Tab
    @Binding var selectedAppTab: AppTab
    @Binding var hasCompletedOnboarding: Bool
    @Binding var showOnboarding: Bool
    @Binding var openDraftRequestId: UUID?
    @StateObject var viewModel = ImageSearchViewModel()
    @EnvironmentObject var sharePayload: SharePayloadStore
    @EnvironmentObject var draftStore: NoteDraftStore
    @EnvironmentObject private var firestoreManager: FirestoreManager
    @StateObject private var locationService = LocationService()
    
    @State private var selectedButton: String = ""
    @State private var isCategoryPickerExpanded: Bool = true
    @State private var isInterestingForExpanded: Bool = true
    @State private var interestingForCollapseMode: InterestingForCollapseMode = .manual
    /// Set when the user finishes a touch on the entry-rating bar (or restored from a draft that stored it).
    @State private var hasUserCommittedEntryRating: Bool = false
    @State private var textEntry: String = ""
    @State private var placeholderText: String = ""
    @State private var selectedRange: NSRange = NSRange(location: 0, length: 0)
    @State private var richTextData: Data?
    @State private var links: [NoteLink] = []
    @State private var manualLinks: [NoteLink] = []
    @State private var linkAction: LinkAction?
    @State private var linkRemovalAction: LinkRemovalAction?
    @State private var linkEditorContext: LinkEditorContext?
    @State private var ignoredLinkURLs: Set<String> = []

    @State private var interestingForScore: Int = 4
    @State private var showPhotoPicker: Bool = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var composerRemoteImageUrls: [String] = []
    @State private var composerLocalPhotos: [IdentifiedLocalPhoto] = []
    /// Image search sheet working set (merged into `composerRemoteImageUrls` on Add).
    @State private var imageSearchWorkingUrls: [String] = []
    
    @State private var isTextEditorFocused: Bool = false
    /// True after the user opens the composer; kept across transient `UITextView` focus loss (tab bar reveal, layout) so the full UI does not snap back to the idle placeholder screen.
    @State private var isAddComposerEngaged: Bool = false
    //added1
    @State private var keyboardHeight: CGFloat = 0
    
    @State private var showingImageFetchInfo = false
    @State private var showingCustomAlert = false
    
    @State private var showFirstTimeInfo = false
    @AppStorage("firstTimeClicked") private var firstTimeClicked = true  // Assuming true until the button is clicked
    
//    @State private var showAlert = false
//    @State private var alertMessage = ""
    
    @State private var showInputWarningSheet = false
    @State private var inputWarningMessage = "Add a note with an image before saving."
    
//    @Binding var notesAddedCount: Int
    
    @Binding var notesAddedCount: Int  // <-- Add this binding
    @Binding var revealAppTabBar: Bool
    /// Keeps the Add tab header Done control in sync with whether there is note text (same rule as the old keyboard Done).
    @Binding var headerDoneButtonEnabled: Bool
    @Binding var headerDoneButtonTitle: String
    var onSwitchToAllNotes: () -> Void = {}
    /// Fires after a **new** note is written; starts the “saved to View” card flight. Merge updates and background-only saves do not call this.
    var onNoteSavedToViewTabFlight: (NoteEntry, CGRect, UIImage?) -> Void = { _, _, _ in }

    @State private var showImageCarousel = false  // This will control the visibility of the image carousel
    
    
    @State private var isLoading = false
    @State private var uploadSuccess = false
    
    @State private var isRotating = false // State for rotation animation
    
    @State private var addTabFlightOriginFrame: CGRect = .zero
    
    @State private var showImageSearchSheet = false
    /// `"Back"` when opened from the wand; `"Skip"` when opened from Done while the note still needs an image.
    @State private var imageSearchDismissWithoutImageTitle = "Back"
    /// After Done opens image search, show `InputWarningSheet` on dismiss if the note is still invalid (avoids two sheets at once).
    @State private var pendingInputWarningAfterImageSearchDismiss = false
    /// Matches `PendingSkipNoteJob.id` while a skip-triggered auto-save is in flight (clears composer when that job succeeds).
    @State private var pendingSkipAutoSaveJobId: UUID?
    /// Composer snapshot when the user taps Skip on the Done → image sheet (for View-tab flight when the job finishes).
    @State private var pendingSkipFlightSnapshot: PendingNoteSave?
    /// `addTabFlightOriginFrame` at Skip tap; used when the async save completes (live frame may be stale by then).
    @State private var pendingSkipFlightStartRect: CGRect = .zero
    /// Local file draft row being edited (nil = new note not yet checkpointed to disk).
    @State private var activeDraftId: UUID?
    @State private var sourceNoteIdForUpdate: String?
    /// Baseline used to detect whether an edit-mode composer has changed since it was opened.
    @State private var editModeBaselineSnapshot: ComposerSnapshot?
    
    @State private var selectedContactNames: [String] = []
    @State private var showContactPickerSheet: Bool = false
    @State private var recentContactNames: [String] = []

    private var normalizedComposerContactNames: [String] {
        NoteDraft.normalizedContactNames(selectedContactNames)
    }

    private var hasComposerContactSelection: Bool {
        !normalizedComposerContactNames.isEmpty
    }

    @State private var selectedCollectionNames: [String] = []

    private var normalizedComposerCollectionTitles: [String] {
        NoteDraft.normalizedCollectionTitles(selectedCollectionNames)
    }

    private var hasComposerCollectionSelection: Bool {
        !normalizedComposerCollectionTitles.isEmpty
    }

    private var normalizedComposerRemoteImageUrls: [String] {
        NoteDraft.normalizedPhotoURLs(composerRemoteImageUrls)
    }

    private var hasComposerPhotoSelection: Bool {
        !composerLocalPhotos.isEmpty || !normalizedComposerRemoteImageUrls.isEmpty
    }

    @State private var showCollectionPickerSheet: Bool = false
    @State private var recentCollectionNames: [String] = []

    @State private var fullPlaceholderText: [String] = [
        "Log an interesting moment.",
        "Something you've:",
        "Done.",
        "Heard.",
        "Read.",
        "Want to do."
    ]
    @State private var currentPart = 0
    /// Was 6 chars/sec; ~1.75× faster → ~10.5 chars/sec (between 1.5× and 2×).
    @State private var typingInterval = 1.0 / 10.5
    @State private var typingTimer: Timer?
    @State private var placeholderPauseTicksRemaining = 0
    /// Launch / idle: no keyboard, no note body — hide categories, interesting-for, and media so the screen is mostly white (header + typing placeholder only).
    private var isAddComposerMinimalSurface: Bool {
        !isAddComposerEngaged
            && !isTextEditorFocused
            && textEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && allLinks.isEmpty
            && !hasComposerPhotoSelection
            && !hasComposerContactSelection
            && !hasComposerCollectionSelection
            && !showImageCarousel
    }

    private var hasComposerAttachments: Bool {
        !allLinks.isEmpty
            || hasComposerPhotoSelection
            || hasComposerContactSelection
            || hasComposerCollectionSelection
    }

    private var isPlaceholderVisibleAndActive: Bool {
        selectedTab == .add
            && selectedAppTab == .add
            && textEntry.isEmpty
            && !isTextEditorFocused
    }

    private func placeholderPauseTickCount(afterSeconds duration: TimeInterval) -> Int {
        max(1, Int(round(duration / typingInterval)))
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { _ in
                addScrollableNoteComposer(geometry: geometry)
            }
            .background(
                GeometryReader { g in
                    Color.clear.preference(
                        key: AddComposerContentFrameKey.self,
                        value: g.frame(in: .named(AddTabContentCoordinateSpace.name))
                    )
                }
            )
        }
        .onPreferenceChange(AddComposerContentFrameKey.self) { addTabFlightOriginFrame = $0 }
    }

    private func composerAttachmentLinkLabel(_ link: NoteLink) -> String {
        let t = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return String(t.prefix(22)) }
        if let host = URL(string: link.url)?.host { return String(host.prefix(22)) }
        return "Link"
    }

    private func removeComposerAttachmentLink(_ link: NoteLink) {
        if manualLinks.contains(where: { $0.id == link.id }) {
            manualLinks.removeAll { $0.id == link.id }
            return
        }
        if links.contains(where: { $0.id == link.id }) {
            ignoredLinkURLs.insert(link.url)
            linkRemovalAction = LinkRemovalAction(id: UUID(), url: link.url, title: link.title)
        }
    }

    @ViewBuilder
    private func addComposerAttachmentStrip() -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(normalizedComposerContactNames.enumerated()), id: \.offset) { _, contactName in
                    attachmentStripChip {
                        HStack(spacing: 8) {
                            ContactInitialsBadge(name: contactName, size: 28)
                            Text(contactName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.black)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    } onRemove: {
                        removeComposerContact(named: contactName)
                    }
                }

                ForEach(Array(normalizedComposerCollectionTitles.enumerated()), id: \.offset) { _, collectionTitle in
                    attachmentStripChip {
                        HStack(spacing: 8) {
                            CollectionIconBadge(size: 28)
                                .frame(width: 28, height: 28)
                            Text(collectionTitle)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.black)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    } onRemove: {
                        removeComposerCollection(named: collectionTitle)
                    }
                }

                ForEach(allLinks) { link in
                    attachmentStripChip {
                        HStack(spacing: 8) {
                            Image(systemName: "link")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.gray)
                                .frame(width: 28, height: 28)
                            Text(composerAttachmentLinkLabel(link))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.black)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    } onRemove: {
                        removeComposerAttachmentLink(link)
                    }
                }

                ForEach(composerLocalPhotos) { slot in
                    if let uiImage = UIImage(data: slot.data) {
                        attachmentStripChip {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } onRemove: {
                            composerLocalPhotos.removeAll { $0.id == slot.id }
                        }
                    }
                }

                ForEach(normalizedComposerRemoteImageUrls, id: \.self) { imageUrl in
                    if let url = URL(string: imageUrl) {
                        attachmentStripChip {
                            LocalCachedImage(url: url) { image in
                                image.resizable()
                                    .scaledToFill()
                                    .frame(width: 28, height: 28)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            } placeholder: {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.gray.opacity(0.25))
                                    .frame(width: 28, height: 28)
                            }
                        } onRemove: {
                            removeComposerRemoteImage(urlString: imageUrl)
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.leading, 16)
            .padding(.trailing, 16)
        }
    }

    private func attachmentStripChip<Content: View>(
        @ViewBuilder content: () -> Content,
        onRemove: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 0) {
            content()
                .padding(.leading, 10)
                .padding(.vertical, 8)
                .padding(.trailing, 4)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(Color.gray.opacity(0.75))
                    .font(.system(size: 18))
            }
            .padding(.trailing, 8)
        }
        .frame(maxWidth: 220)
        .frame(minHeight: Self.attachmentChipHeight)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.08), radius: 2, x: 0, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.black.opacity(0.12), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func addComposerCategoryPicker() -> some View {
        if !isAddComposerMinimalSurface {
            VStack(alignment: .leading, spacing: 10) {
                if isCategoryPickerExpanded {
                    ZStack(alignment: .leading) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                            ForEach(categoryButtons, id: \.self) { buttonTitle in
                                Text(buttonTitle)
                                    .font(.system(size: 10))
                                    .foregroundColor(.black)
                                    .padding(.vertical, 7)
                                    .padding(.horizontal, 18)
                                    .background(Color.white)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.black.opacity(0.12), lineWidth: 1)
                                    )
                                    .premiumPillDropShadow(darkFill: false)
                                .contentShape(Rectangle())
                                .padding(.vertical, 10)
                                .padding(.horizontal, 3)
                                .highPriorityGesture(
                                    TapGesture().onEnded {
                                        CategoryPillHaptics.tap()
                                        selectedButton = buttonTitle
                                        isCategoryPickerExpanded = false
                                    }
                                )
                            }

                            Text("+")
                                .font(.system(size: 10))
                                .foregroundColor(.black)
                                .padding(.vertical, 7)
                                .frame(width: 32, height: 32)
                                .background(Color.white)
                                .clipShape(Circle())
                                .overlay(
                                    Circle()
                                        .stroke(Color.black.opacity(0.12), lineWidth: 1)
                                )
                            .premiumPillDropShadow(darkFill: false)
                            .contentShape(Rectangle())
                            .padding(.vertical, 10)
                            .padding(.horizontal, 3)
                            .highPriorityGesture(
                                TapGesture().onEnded {
                                    CategoryPillHaptics.tap()
                                    showCustomCategorySheet = true
                                }
                            )
                        }
                        .padding(.leading, 34)
                        .compositingGroup()
                        .mask(
                            HStack(spacing: 0) {
                                LinearGradient(
                                    gradient: Gradient(stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: .black, location: 1.0)
                                    ]),
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: 36)
                                Color.black
                            }
                        )
                        .clipped()
                        }

                        // Hard-hide anything left of the chevron, then softly fade into content.
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(Color.white)
                                .frame(width: 30)
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        gradient: Gradient(stops: [
                                            .init(color: .white, location: 0.0),
                                            .init(color: .white.opacity(0), location: 1.0)
                                        ]),
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 14)
                        }
                        .allowsHitTesting(false)
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Circle()
                            .fill(Color.black)
                            .frame(width: 24, height: 24)
                            .overlay(
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                            )
                            .contentShape(Rectangle())
                            .highPriorityGesture(
                                TapGesture().onEnded {
                                    CategoryPillHaptics.tap()
                                    isCategoryPickerExpanded = false
                                }
                            )
                    }
                    .frame(height: 44, alignment: .center)
                    .padding(.horizontal)
                } else {
                    ZStack(alignment: .leading) {
                        HStack(spacing: 6) {
                            if !selectedButton.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(selectedButton)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.black)
                            }
                        }
                        .padding(.leading, 34)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 24, height: 24, alignment: .center)
                    }
                    .foregroundColor(.black)
                    .frame(height: 44, alignment: .center)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        CategoryPillHaptics.tap()
                        selectedButton = ""
                        isCategoryPickerExpanded = true
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.top, 12)
            .padding(.bottom, Self.categoryPillsToAccessorySpacing + 4)
            .id("topCategoryPicker")
        }
    }

    @ViewBuilder
    private func addComposerInterestingForRating() -> some View {
        if !isAddComposerMinimalSurface {
            if isInterestingForExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 6) {
                        let interestingForAffordanceGrey = Color(red: 0.78, green: 0.80, blue: 0.84)
                        Text("ENTRY RATING")
                            .font(.system(size: 11, weight: .semibold))
                            .kerning(0.08 * 11)
                            .foregroundColor(Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255))
                            .textCase(.uppercase)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(interestingForAffordanceGrey)
                            .frame(minWidth: 28, minHeight: 32, alignment: .leading)
                            .contentShape(Rectangle())
                            .highPriorityGesture(
                                TapGesture().onEnded {
                                    CategoryPillHaptics.tap()
                                    interestingForCollapseMode = .manual
                                    isInterestingForExpanded = false
                                }
                            )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    InterestingForScorePicker(
                        selectedScore: $interestingForScore,
                        showsHeader: false,
                        leadingAlignInset: 0,
                        onUserInteracted: {
                            hasUserCommittedEntryRating = true
                            syncHeaderDoneButtonEnabled()
                        },
                        onSelectionEnded: { _ in
                            interestingForCollapseMode = .selectedRating
                            isInterestingForExpanded = false
                        }
                    )
                }
                .padding(.horizontal)
                .padding(.top, hasComposerAttachments ? 18 : 26)
                .padding(.bottom, max(0, Self.ratingLinesToCategoryPillsGap - 8))
            } else {
                HStack(spacing: 6) {
                    let interestingForAffordanceGrey = Color(red: 0.78, green: 0.80, blue: 0.84)
                    if interestingForCollapseMode == .selectedRating {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.black)
                        Text("\(min(max(interestingForScore, 1), InterestingForStorage.ratingCount)) - \(InterestingForDescriptors.descriptor(for: interestingForScore))")
                            .font(.system(size: 13, weight: .bold))
                    } else {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(interestingForAffordanceGrey)
                        Text("Entry rating:")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(Color(red: 0.58, green: 0.64, blue: 0.72))
                    }
                }
                .foregroundColor(.black)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 34, alignment: .center)
                .contentShape(Rectangle())
                .onTapGesture {
                    CategoryPillHaptics.tap()
                    isInterestingForExpanded = true
                }
                .padding(.horizontal)
                .padding(.top, hasComposerAttachments ? 8 : 16)
                .padding(.bottom, Self.ratingLinesToCategoryPillsGap + 6)
            }
        }
    }

    @ViewBuilder
    private func addComposerZStack(geometry: GeometryProxy) -> some View {
        ZStack {
            VStack(spacing: 0) {
                        addComposerCategoryPicker()
                        
                        // Overlay TextEditor with a Text view for placeholder
                        ZStack(alignment: .topLeading) {
                            
                            
                            
                            if isPlaceholderVisibleAndActive {
                                let placeholderColor = Color(red: 0.43, green: 0.42, blue: 0.41)
                                HStack(alignment: .top, spacing: 1) {
                                    TimelineView(.periodic(from: Date.now, by: Self.placeholderCaretBlinkHalfPeriod)) { context in
                                        let phase = Int(floor(context.date.timeIntervalSinceReferenceDate / Self.placeholderCaretBlinkHalfPeriod)) % 2
                                        Rectangle()
                                            .fill(placeholderColor)
                                            .frame(width: 2, height: 18)
                                            .opacity(phase == 0 ? 1 : 0)
                                            .animation(nil, value: phase)
                                    }
                                    Text(placeholderText)
                                        .foregroundColor(placeholderColor)
                                        .font(.system(size: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular, design: .serif).monospaced())
                                        .tracking(0.3)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(minHeight: 194, maxHeight: .infinity, alignment: .topLeading)
                                .padding(.horizontal, 34)
                                .padding(.vertical, 20)
                                .padding(.top, 8) // Align with the top of the text editor
                                .transition(.opacity)
                                .allowsHitTesting(false)
                                .zIndex(1)
                                .onAppear {
                                    startTyping()
                                }

                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        selectedRange = NSRange(location: 0, length: 0)
                                        isTextEditorFocused = true
                                    }
                            }
                            
                        
                            VStack(spacing: 12) {
                                BulletTextView(
                                    text: $textEntry,
                                    selectedRange: $selectedRange,
                                    isFocused: $isTextEditorFocused,
                                    richTextData: $richTextData,
                                    links: $links,
                                    linkAction: $linkAction,
                                    linkRemovalAction: $linkRemovalAction,
                                    hasPhotoAttachment: hasComposerPhotoSelection,
                                    hasContactAttachment: hasComposerContactSelection,
                                    hasCollectionAttachment: hasComposerCollectionSelection,
                                    actions: BulletTextView.AccessoryActions(
                                        onPhoto: { handlePhotoPickerTap() },
                                        onWand: { handleImageSearchTap() },
                                        onClearComposer: { handleClearComposerTap() },
                                        onContact: { handleContactTap() },
                                        onCollection: { handleCollectionTap() },
                                        onLink: { selectedText, range in
                                            handleLinkToolbarTap(selectedText: selectedText, range: range)
                                        },
                                        onDetectedLink: { url, range in
                                            handleDetectedLink(url: url, range: range)
                                        }
                                    )
                                )
                                .onTapGesture {
                                    isTextEditorFocused = true
                                }
                                .frame(minHeight: 200, maxHeight: .infinity)
                                .frame(maxWidth: .infinity)
                            }
                            .background(Color.white)
                            .border(Color.clear, width: 0)
                            .cornerRadius(8)
                            .zIndex(0)
                            Spacer()
                        }
                        .padding(.top, -6)
                        .overlay(alignment: .bottom) {
                            if !isAddComposerMinimalSurface, hasComposerAttachments {
                                addComposerAttachmentStrip()
                                    .offset(y: Self.attachmentStripVerticalOffset)
                            }
                        }
                        
                        
                        
                        
                        
                        // Image Carousel
                        if !isAddComposerMinimalSurface, showImageCarousel {
                            VStack(alignment: .trailing) {
                                Button(action: {
                                    showImageCarousel = false  // Hide the carousel
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.gray)
                                        .font(.title)
                                        .padding(.trailing, 20)
                                        .padding(.top, 5)
                                }
                                
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
                                        ForEach(viewModel.imageResults, id: \.self) { imageUrl in
                                            LocalCachedImage(url: URL(string: imageUrl)) { image in
                                                image.resizable()
                                            } placeholder: {
                                                Color.gray
                                            }
                                            .frame(width: 100, height: 100)
                                            .cornerRadius(10)
                                            .overlay(
                                                ZStack {
                                                    if composerRemoteImageUrls.contains(where: {
                                                        NoteEntry.normalizedPhotoURLKey($0) == NoteEntry.normalizedPhotoURLKey(imageUrl)
                                                    }) {
                                                        Image(systemName: "checkmark.circle.fill")
                                                            .foregroundColor(.black)
                                                            .font(.system(size: 25))
                                                            .background(Color.white.opacity(1))
                                                            .clipShape(Circle())
                                                            .padding(5)
                                                    }
                                                },
                                                alignment: .bottomTrailing
                                            )
                                            .onTapGesture {
                                                toggleComposerRemoteImageSearchResult(imageUrl)
                                            }
                                        }
                                    }
                                }
                            }
                            .zIndex(1)  // Ensure it is above other content
                        }

                        addComposerInterestingForRating()
                    }
                    .gesture(
                        DragGesture().onEnded { value in
                            if value.translation.width < -100 {
                                onSwitchToAllNotes()
                            }
                        }
                    )
                    .frame(minHeight: geometry.size.height)
                    if isLoading {
                        Color.black.opacity(0) // Add a semi-transparent background to highlight the overlay
                            .edgesIgnoringSafeArea(.all)
                        overlayView()
                    }
                }
    }

    @ViewBuilder
    private func addScrollableNoteComposer(geometry: GeometryProxy) -> some View {
        ScrollView {
            addComposerZStack(geometry: geometry)
        }
//            .onAppear {
//                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
//                    self.isTextEditorFocused = false
//                }
//                NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { notification in
//                    if let keyboardSize = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue {
//                        withAnimation {
//                            keyboardHeight = keyboardSize.height
//                        }
//                    }
//                }
//                NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
//                    withAnimation {
//                        keyboardHeight = 0
//                    }
//                }
//            }
            .sheet(isPresented: $showPhotoPicker, onDismiss: {
                isTextEditorFocused = true // Refocus the text editor when the sheet is dismissed
                print("texteditortrue1")
            }) {
                PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: NoteDraft.ComposerLimits.maxPhotos, matching: .images, photoLibrary: .shared()) {
                    Text("Open Photos")
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.black)
                        .cornerRadius(30)
                        .shadow(radius: 5)
                        .padding(3)
                }
            }
            .onChange(of: selectedPhotoItems) { items in
                guard !items.isEmpty else { return }
                Task {
                    for item in items {
                        guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                        await MainActor.run {
                            appendLocalPhotoIfRoom(data)
                        }
                    }
                    await MainActor.run {
                        selectedPhotoItems = []
                        isTextEditorFocused = true
                        showPhotoPicker = false
                    }
                }
            }
            .sheet(isPresented: $showFirstTimeInfo, onDismiss: { isTextEditorFocused = true }) {
                OnboardingInfoSheet(showFirstTimeInfo: $showFirstTimeInfo)
            }
            .sheet(isPresented: $showImageSearchSheet, onDismiss: {
                var willShowInputWarning = false
                if pendingInputWarningAfterImageSearchDismiss {
                    pendingInputWarningAfterImageSearchDismiss = false
                    let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
                    let hasImage = hasComposerPhotoSelection
                    if trimmed.isEmpty || !hasImage {
                        inputWarningMessage = trimmed.isEmpty
                            ? "Please add some text to your note."
                            : "Please select an image for your note."
                        showInputWarningSheet = true
                        willShowInputWarning = true
                    }
                }
                // Wand / image search clears focus before presenting; without this, categories + ratings
                // stay visible (non-minimal surface) while the keyboard and accessory toolbar stay hidden.
                if !willShowInputWarning {
                    isTextEditorFocused = true
                }
            }) {
                ImageSearchSheet(
                    textEntry: textEntry,
                    selectedImageUrls: $imageSearchWorkingUrls,
                    showSheet: $showImageSearchSheet,
                    dismissWithoutImageTitle: imageSearchDismissWithoutImageTitle,
                    maxMultiSelections: remainingComposerPhotoSlotsForSearch,
                    onCommitSearchSelection: { mergeImageSearchWorkingIntoComposer() },
                    onSkipAutoSave: { handleSkipAutoSaveAfterSkipTap() },
                    onConfirmImageSaveNote: imageSearchDismissWithoutImageTitle == "Skip"
                        ? { addNoteFromImageSearchConfirmInBackground() }
                        : nil,
                    onLocalPhotoPicked: { pickedData in
                        appendLocalPhotoIfRoom(pickedData)
                        selectedPhotoItems = []
                    }
                )
                .id(imageSearchDismissWithoutImageTitle)
            }
            .onChange(of: showImageSearchSheet) { isPresented in
                if isPresented {
                    imageSearchWorkingUrls = []
                }
            }
            .sheet(isPresented: $showInputWarningSheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                InputWarningSheet(message: inputWarningMessage, isPresented: $showInputWarningSheet)
            }
            .sheet(isPresented: $showContactPickerSheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                ContactPickerSheet(
                    recentNames: recentContactNames,
                    onSelect: nil,
                    onCommitMulti: { names in
                        selectedContactNames = names
                        for trimmed in names {
                            let normalizedSelected = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                            recentContactNames.removeAll { existing in
                                existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalizedSelected
                            }
                            recentContactNames.insert(trimmed, at: 0)
                        }
                        if recentContactNames.count > 25 {
                            recentContactNames = Array(recentContactNames.prefix(25))
                        }
                        persistRecentContactNames()
                    },
                    initialMultiSelection: selectedContactNames,
                    onRemoveRecent: { removeRecentContactName($0) },
                    navigationTitle: "Add people"
                )
            }
            .sheet(isPresented: $showCollectionPickerSheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                CollectionPickerSheet(
                    recentNames: collectionPickerDisplayNames,
                    onSelect: nil,
                    onCommitMulti: { titles in
                        selectedCollectionNames = titles
                        for t in titles {
                            firestoreManager.recordRecentCollectionPickerName(t)
                        }
                        loadRecentCollectionNames()
                    },
                    initialMultiSelection: selectedCollectionNames,
                    onRemoveRecent: { removeRecentCollectionName($0) },
                    navigationTitle: "Add collections"
                )
            }
            .sheet(isPresented: $showCustomCategorySheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                CustomCategoryEditorSheet(
                    recentNames: recentCustomCategoryNamesForPicker,
                    reserved: CategoryStore.customCategoryReservedNames,
                    onSave: { name in
                        customCategoryName = name
                        selectedButton = name
                        isCategoryPickerExpanded = false
                    },
                    onRemoveRecent: { removeStoredCustomCategoryFromComposer(named: $0) }
                )
            }
            .sheet(item: $linkEditorContext, onDismiss: {
                // Interactive dismiss (e.g. swipe) does not run onCancel/onSave; restore composer keyboard.
                isTextEditorFocused = true
            }) { context in
                LinkEditorSheet(context: context, onCancel: {
                    if let url = context.url, !url.isEmpty, context.isURLReadOnly {
                        ignoredLinkURLs.insert(url)
                    }
                    linkEditorContext = nil
                    isTextEditorFocused = true
                }, onSave: { title, url in
                    let normalized = normalizeURL(url)
                    let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let normalized, !finalTitle.isEmpty else {
                        if let normalized {
                            addManualLink(url: normalized, title: "")
                        }
                        linkEditorContext = nil
                        isTextEditorFocused = true
                        return
                    }
                    let safeLocation = max(0, min(context.range.location, (textEntry as NSString).length))
                    if !context.isURLReadOnly && context.shouldReplaceText {
                        let nsText = textEntry as NSString
                        textEntry = nsText.replacingCharacters(in: NSRange(location: safeLocation, length: 0), with: finalTitle)
                        selectedRange = NSRange(location: safeLocation + finalTitle.count, length: 0)
                        linkAction = LinkAction(
                            id: UUID(),
                            url: normalized,
                            title: finalTitle,
                            range: NSRange(location: safeLocation, length: finalTitle.count),
                            shouldReplaceText: false
                        )
                    } else {
                        linkAction = LinkAction(
                            id: UUID(),
                            url: normalized,
                            title: finalTitle,
                            range: context.range,
                            shouldReplaceText: context.shouldReplaceText
                        )
                    }
                    linkEditorContext = nil
                    isTextEditorFocused = true
                })
            }
            .onAppear {
                applySharePayloadIfNeeded()
                loadRecentContactNames()
                loadRecentCollectionNames()
                if let uid = Auth.auth().currentUser?.uid {
                    firestoreManager.fetchUserSavedCollections(for: uid)
                }
                locationService.requestWhenInUseIfNeeded()
                SkipNoteAutoSaveService.shared.resumeProcessingIfNeeded()
                draftStore.reloadFromDisk()
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: openDraftRequestId) { newId in
                guard let id = newId else { return }
                if id == activeDraftId {
                    openDraftRequestId = nil
                    return
                }
                persistComposerAsDraftIfNeeded()
                loadDraftFromStore(id: id)
                openDraftRequestId = nil
            }
            .onChange(of: isTextEditorFocused) { focused in
                if focused {
                    isAddComposerEngaged = true
                    stopTypingAnimation()
                } else if isPlaceholderVisibleAndActive {
                    startTyping()
                }
            }
            .onChange(of: textEntry) { _ in
                syncHeaderDoneButtonEnabled()
                if textEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if isPlaceholderVisibleAndActive {
                        startTyping()
                    }
                } else {
                    stopTypingAnimation()
                }
            }
            .onChange(of: richTextData) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: selectedButton) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: interestingForScore) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: composerRemoteImageUrls) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: composerLocalPhotos) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: selectedContactNames) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: selectedCollectionNames) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: manualLinks) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onChange(of: links) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onReceive(NotificationCenter.default.publisher(for: .addComposerHeaderDoneRequested)) { _ in
                handleDoneTap()
            }
            .onReceive(NotificationCenter.default.publisher(for: .addComposerEngageRequested)) { _ in
                guard selectedTab == .add else { return }
                selectedRange = NSRange(location: 0, length: 0)
                isTextEditorFocused = true
            }
            .onChange(of: selectedTab) { newTab in
                if newTab != .add {
                    isTextEditorFocused = false
                    isAddComposerEngaged = false
                    stopTypingAnimation()
                } else if hasDraftableComposerContent() {
                    // Leaving Add clears `isAddComposerEngaged` but in-memory composer state can remain
                    // while other tabs use opacity/hit-testing — bring keyboard + toolbar back with the draft.
                    isAddComposerEngaged = true
                    isTextEditorFocused = true
                } else if isPlaceholderVisibleAndActive {
                    startTyping()
                }
            }
            .onChange(of: selectedAppTab) { newTab in
                if newTab == .add {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isAddComposerEngaged = true
                        isTextEditorFocused = true
                    }
                } else {
                    isTextEditorFocused = false
                    stopTypingAnimation()
                }
            }
            .onDisappear {
                stopTypingAnimation()
            }
            .onReceive(NotificationCenter.default.publisher(for: .persistAddComposerDraftIfNeeded)) { _ in
                persistComposerAsDraftIfNeeded()
            }
            .onChange(of: sharePayload.payload) { _ in
                applySharePayloadIfNeeded()
            }
            // Keep the root tab bar hidden for the first tap into the empty composer.
            // Revealing it on `keyboardDidShow` was causing the initial Add UI to flash
            // open, then collapse back to the minimal placeholder state.
            .onChange(of: isAddComposerMinimalSurface) { minimal in
                guard selectedTab == .add else { return }
                if minimal {
                    revealAppTabBar = false
                } else if !isTextEditorFocused {
                    revealAppTabBar = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .skipNoteAutoSaveDidSucceed)) { note in
                guard let idString = note.userInfo?["jobId"] as? String,
                      let jobId = UUID(uuidString: idString) else { return }
                guard pendingSkipAutoSaveJobId == jobId else { return }
                let docId = note.userInfo?["documentId"] as? String
                let skipPhotoSingle = note.userInfo?["photoURL"] as? String
                let skipPhotoURLs: [String] = skipPhotoSingle.map { [$0] } ?? []
                pendingSkipAutoSaveJobId = nil
                notesAddedCount += 1
                UserDefaults.standard.set(true, forKey: "userHasEntries")
                if let snap = pendingSkipFlightSnapshot, let docId {
                    let entry = makeNoteEntryForViewTabFlight(
                        documentId: docId,
                        snapshot: snap,
                        photoURLs: skipPhotoURLs
                    )
                    let flightRect = pendingSkipFlightStartRect == .zero ? addTabFlightOriginFrame : pendingSkipFlightStartRect
                    onNoteSavedToViewTabFlight(entry, flightRect, nil)
                }
                pendingSkipFlightSnapshot = nil
                pendingSkipFlightStartRect = .zero
                isAddComposerEngaged = false
                if let aid = activeDraftId {
                    draftStore.remove(id: aid)
                }
                activeDraftId = nil
                textEntry = ""
                richTextData = nil
                links = []
                manualLinks = []
                linkRemovalAction = nil
                composerLocalPhotos = []
                composerRemoteImageUrls = []
                imageSearchWorkingUrls = []
                selectedContactNames = []
                selectedCollectionNames = []
                viewModel.imageResults = []
                AudioServicesPlaySystemSound(1057)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            .onReceive(NotificationCenter.default.publisher(for: .skipNoteAutoSaveDidFail)) { note in
                guard let idString = note.userInfo?["jobId"] as? String,
                      let jobId = UUID(uuidString: idString) else { return }
                guard pendingSkipAutoSaveJobId == jobId else { return }
                pendingSkipAutoSaveJobId = nil
                pendingSkipFlightSnapshot = nil
                pendingSkipFlightStartRect = .zero
                print("skipNoteAutoSaveDidFail jobId=\(jobId) — not showing error UI")
            }
        .padding(0)
    }

    struct InputWarningSheet: View {
        let message: String
        @Binding var isPresented: Bool

        var body: some View {
                Text(message)
                    .padding()
                    .font(.system(size:28))
                        .padding()

                    Spacer()
        
            Image("wand") // Replace "yourImageName" with your actual image name in the assets
                .resizable()
                .scaledToFit()
                .frame(height: 400) // Set the frame as needed
//                            Text("Here's how to use this powerful tool to enhance your workflows.")
//                                .padding()
            Spacer()
            
                Button("OK") {
                    isPresented = false
                }
                .padding(.vertical, 20) // Adds vertical padding
                .padding(.horizontal, 100) // Adds more horizontal padding to increase width
                .foregroundColor(.white)
                .background(Color.black)
                .clipShape(Capsule())
         
                Spacer()
        }
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    func uploadPhoto(_ photoData: Data, showsProgress: Bool = true, completion: @escaping (Result<URL, Error>) -> Void) {
        print("upload started")
        if showsProgress {
            isLoading = true
            uploadSuccess = false

            let timeoutInterval = 30.0

            DispatchQueue.main.asyncAfter(deadline: .now() + timeoutInterval) {
                if !uploadSuccess {
                    print("upload timeout hit — dismissing spinner without error UI")
                    isLoading = false
                    isRotating = false
                }
            }
        }

        let storageRef = Storage.storage().reference()
        let photoRef = storageRef.child("photos/\(UUID().uuidString).jpg")

        photoRef.putData(photoData, metadata: nil) { metadata, error in
            if let error = error {
                print("upload error: \(error.localizedDescription)")
                if showsProgress {
                    DispatchQueue.main.async {
                        isLoading = false
                        isRotating = false
                    }
                }
                completion(.failure(error))
                return
            }

            photoRef.downloadURL { url, error in
                if let error = error {
                    print("downloadURL error: \(error.localizedDescription)")
                    if showsProgress {
                        DispatchQueue.main.async {
                            isLoading = false
                            isRotating = false
                        }
                    }
                    completion(.failure(error))
                } else if let url = url {
                    print("upload success)")
                    if showsProgress {
                        DispatchQueue.main.async {
                            uploadSuccess = true
                            isLoading = false
                        }
                    }
                    completion(.success(url))
                }
            }
        }
    }
            
    struct CustomAlertView: View {
        var title: String
        var message: String
        var onDismiss: () -> Void

        var body: some View {
            VStack(spacing: 20) {
                Text(title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                Button("OK") {
                    onDismiss()
                }
                .padding()
                .background(Color.blue)
                .foregroundColor(.white)
                .clipShape(Capsule())
            }
            .padding()
            .frame(width: 300, height: 200)
            .background(Color.white)
            .cornerRadius(15)
            .shadow(radius: 10)
        }
    }
    
    private static let maxComposerPhotoDraftBytesTotal = 12_000_000
    private static let maxSingleLocalPhotoBytes = 12_000_000
    private static var maxComposerPhotoCount: Int { NoteDraft.ComposerLimits.maxPhotos }
    private static var maxComposerContactCount: Int { NoteDraft.ComposerLimits.maxContacts }
    private static var maxComposerCollectionCount: Int { NoteDraft.ComposerLimits.maxCollections }

    private func totalComposerPhotoSlotsUsed() -> Int {
        composerLocalPhotos.count + NoteDraft.normalizedPhotoURLs(composerRemoteImageUrls).count
    }

    /// Slots left for image search / share while the sheet is open (excludes `imageSearchWorkingUrls`).
    private var remainingComposerPhotoSlotsForSearch: Int {
        max(0, Self.maxComposerPhotoCount - composerLocalPhotos.count - normalizedComposerRemoteImageUrls.count)
    }

    private func appendLocalPhotoIfRoom(_ data: Data) {
        guard data.count <= Self.maxSingleLocalPhotoBytes, !data.isEmpty else { return }
        guard totalComposerPhotoSlotsUsed() < Self.maxComposerPhotoCount else { return }
        let current = composerLocalPhotos.reduce(0) { $0 + $1.data.count }
        guard current + data.count <= Self.maxComposerPhotoDraftBytesTotal else { return }
        composerLocalPhotos.append(IdentifiedLocalPhoto(id: UUID(), data: data))
    }

    private func mergeImageSearchWorkingIntoComposer() {
        let merged = NoteDraft.normalizedPhotoURLs(composerRemoteImageUrls + imageSearchWorkingUrls)
        let remoteSlots = max(0, Self.maxComposerPhotoCount - composerLocalPhotos.count)
        composerRemoteImageUrls = Array(merged.prefix(remoteSlots))
    }

    private func removeComposerRemoteImage(urlString: String) {
        let key = NoteEntry.normalizedPhotoURLKey(urlString)
        composerRemoteImageUrls.removeAll { NoteEntry.normalizedPhotoURLKey($0) == key }
    }

    private func toggleComposerRemoteImageSearchResult(_ raw: String) {
        let key = NoteEntry.normalizedPhotoURLKey(raw)
        if let idx = composerRemoteImageUrls.firstIndex(where: { NoteEntry.normalizedPhotoURLKey($0) == key }) {
            composerRemoteImageUrls.remove(at: idx)
        } else {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            guard totalComposerPhotoSlotsUsed() < Self.maxComposerPhotoCount else { return }
            composerRemoteImageUrls.append(t)
        }
    }

    /// Download third-party image (when possible) and re-upload to Firebase; otherwise returns a usable URL string.
    private func mirrorRemoteImageURLForNote(
        from rawURL: String,
        showsProgress: Bool,
        completion: @escaping (String) -> Void
    ) {
        guard let remoteURL = normalizedRemoteImageURL(from: rawURL) else {
            completion(rawURL.trimmingCharacters(in: .whitespacesAndNewlines))
            return
        }

        var request = URLRequest(url: remoteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, _, error in
            guard error == nil,
                  let data,
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.85) else {
                DispatchQueue.main.async {
                    completion(remoteURL.absoluteString)
                }
                return
            }

            DispatchQueue.main.async {
                self.uploadPhoto(jpeg, showsProgress: showsProgress) { result in
                    switch result {
                    case .success(let uploadedURL):
                        completion(uploadedURL.absoluteString)
                    case .failure:
                        completion(remoteURL.absoluteString)
                    }
                }
            }
        }.resume()
    }

    private func resolvePhotoPipeline(
        remotes: [String],
        locals: [Data],
        remoteIndex: Int,
        localIndex: Int,
        accumulated: [String],
        user: User,
        pendingSnapshot: PendingNoteSave?,
        isBackgroundSave: Bool,
        firstUploadYet: Bool
    ) {
        if remoteIndex < remotes.count {
            let raw = remotes[remoteIndex]
            let showProgress = !isBackgroundSave && firstUploadYet
            mirrorRemoteImageURLForNote(from: raw, showsProgress: showProgress) { resolved in
                self.resolvePhotoPipeline(
                    remotes: remotes,
                    locals: locals,
                    remoteIndex: remoteIndex + 1,
                    localIndex: localIndex,
                    accumulated: accumulated + [resolved],
                    user: user,
                    pendingSnapshot: pendingSnapshot,
                    isBackgroundSave: isBackgroundSave,
                    firstUploadYet: false
                )
            }
            return
        }
        if localIndex < locals.count {
            let data = locals[localIndex]
            let showProgress = !isBackgroundSave && firstUploadYet
            uploadPhoto(data, showsProgress: showProgress) { result in
                let extra: [String]
                switch result {
                case .success(let url):
                    extra = [url.absoluteString]
                case .failure:
                    extra = []
                }
                self.resolvePhotoPipeline(
                    remotes: remotes,
                    locals: locals,
                    remoteIndex: remoteIndex,
                    localIndex: localIndex + 1,
                    accumulated: accumulated + extra,
                    user: user,
                    pendingSnapshot: pendingSnapshot,
                    isBackgroundSave: isBackgroundSave,
                    firstUploadYet: false
                )
            }
            return
        }
        let finalURLs = NoteDraft.normalizedPhotoURLs(accumulated)
        saveDataToFirestore(photoURLs: finalURLs, user: user, pendingSnapshot: pendingSnapshot, isBackgroundSave: isBackgroundSave)
        if !isBackgroundSave {
            isTextEditorFocused = true
        }
        viewModel.imageResults = []
    }

    private func finalizeComposerPhotosAndSave(
        user: User,
        pendingSnapshot: PendingNoteSave? = nil,
        isBackgroundSave: Bool = false,
        capturedRemotes: [String]? = nil,
        capturedLocals: [Data]? = nil
    ) {
        let remotes = capturedRemotes ?? normalizedComposerRemoteImageUrls
        let locals = capturedLocals ?? composerLocalPhotos.map(\.data)
        resolvePhotoPipeline(
            remotes: remotes,
            locals: locals,
            remoteIndex: 0,
            localIndex: 0,
            accumulated: [],
            user: user,
            pendingSnapshot: pendingSnapshot,
            isBackgroundSave: isBackgroundSave,
            firstUploadYet: true
        )
    }

    func addDataToFirestore() {
        guard let user = Auth.auth().currentUser else {
            print("No authenticated user found")
            return
        }
        let snapshot = makePendingNoteSaveFromComposer()
        finalizeComposerPhotosAndSave(user: user, pendingSnapshot: snapshot, isBackgroundSave: false)
    }

    private func makePendingNoteSaveFromComposer() -> PendingNoteSave {
        let cleanedText = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalText = cleanedText.isEmpty && !allLinks.isEmpty ? "Link" : cleanedText
        return PendingNoteSave(
            interestingForScore: interestingForScore,
            finalText: finalText,
            selectedButton: selectedButton,
            links: allLinks,
            richTextData: richTextData,
            contactNames: normalizedComposerContactNames,
            collectionNames: normalizedComposerCollectionTitles,
            location: locationService.lastLocation,
            activeDraftId: activeDraftId,
            sourceNoteId: sourceNoteIdForUpdate
        )
    }

    private func normalizeOptionalText(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func currentComposerSnapshot() -> ComposerSnapshot {
        ComposerSnapshot(
            textEntry: textEntry,
            richTextDataBase64: richTextData?.base64EncodedString(),
            manualLinks: manualLinks,
            detectedLinks: links,
            selectedButton: selectedButton,
            interestingForScore: interestingForScore,
            remoteImageUrls: normalizedComposerRemoteImageUrls,
            localPhotoByteCounts: composerLocalPhotos.map(\.data.count),
            contactNames: normalizedComposerContactNames,
            collectionNames: normalizedComposerCollectionTitles
        )
    }

    private var isEditMode: Bool {
        normalizeOptionalText(sourceNoteIdForUpdate) != nil
    }

    private var hasEditModeChanges: Bool {
        guard isEditMode else { return true }
        guard let baseline = editModeBaselineSnapshot else { return true }
        return currentComposerSnapshot() != baseline
    }

    private var hasComposerCategory: Bool {
        !selectedButton.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Done → image search → Add: save continues off-screen; composer resets immediately for the next note.
    private func addNoteFromImageSearchConfirmInBackground() {
        guard let user = Auth.auth().currentUser else { return }
        mergeImageSearchWorkingIntoComposer()
        let remotes = normalizedComposerRemoteImageUrls
        let locals = composerLocalPhotos.map(\.data)
        guard !remotes.isEmpty || !locals.isEmpty else { return }

        pendingInputWarningAfterImageSearchDismiss = false
        let snapshot = makePendingNoteSaveFromComposer()

        textEntry = ""
        richTextData = nil
        links = []
        manualLinks = []
        linkRemovalAction = nil
        composerLocalPhotos = []
        composerRemoteImageUrls = []
        imageSearchWorkingUrls = []
        selectedContactNames = []
        selectedCollectionNames = []
        activeDraftId = nil
        sourceNoteIdForUpdate = nil
        editModeBaselineSnapshot = nil
        viewModel.imageResults = []
        isTextEditorFocused = true
        hasUserCommittedEntryRating = false

        finalizeComposerPhotosAndSave(
            user: user,
            pendingSnapshot: snapshot,
            isBackgroundSave: true,
            capturedRemotes: remotes,
            capturedLocals: locals
        )
    }

    private func normalizedRemoteImageURL(from rawURL: String) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
            return URL(string: encoded)
        }
        return nil
    }
    
    func extractKeywords(from text: String) -> [String] {
        let words = text.split { !$0.isLetter } // Split by non-letter characters
        let stopwords = ["and", "the", "is", "in", "at", "which"] // Example stopwords
        let filteredWords = words.filter { !stopwords.contains($0.lowercased()) }
        return filteredWords.map { String($0) }
    }
    
    func overlayView() -> some View {
        VStack(spacing: 20) { // Adjust spacing between circle and text
            ZStack {
                Circle()
                    .stroke(Color.black, lineWidth: 20) // Make the circle thicker and black
                    .frame(width: 50, height: 50) // Adjust the size of the circle
                    .overlay(
                        Circle()
                            .trim(from: 0, to: 1)
                            .stroke(
                                LinearGradient(
                                    gradient: Gradient(colors: [Color.black, Color.white]),
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                style: StrokeStyle(lineWidth: 20)
                            )
                    )
                    .rotationEffect(.degrees(isRotating ? 360 : 0)) // Add rotation effect
                    .animation(Animation.linear(duration: 1).repeatForever(autoreverses: false), value: isRotating) // Continuous rotation
                    .onAppear {
                        self.isRotating = true
                    }
            }
            .padding(.top, 30) // Add padding to the top to ensure even spacing
        }
        .frame(width: 150, height: 150)
        .background(Color.clear)
        .cornerRadius(20)
        .shadow(radius: 10)
    }

    func startTyping() {
        guard isPlaceholderVisibleAndActive else {
            stopTypingAnimation()
            return
        }
        stopTypingAnimation()
        let timer = Timer(timeInterval: typingInterval, repeats: true) { timer in
            guard isPlaceholderVisibleAndActive else {
                timer.invalidate()
                typingTimer = nil
                return
            }
            if placeholderPauseTicksRemaining > 0 {
                placeholderPauseTicksRemaining -= 1
                return
            }
            if currentPart < fullPlaceholderText.count {
                let part = fullPlaceholderText[currentPart]
                if placeholderText.count < part.count {
                    let nextIndex = part.index(part.startIndex, offsetBy: placeholderText.count + 1)
                    placeholderText = String(part[..<nextIndex])
                } else {
                    // Hold after each phrase: longer lines ~0.7s, short lines ~0.4s.
                    let completedIndex = currentPart
                    let hold: TimeInterval = completedIndex <= 1 ? 0.7 : 0.4
                    placeholderPauseTicksRemaining = placeholderPauseTickCount(afterSeconds: hold)
                    placeholderText = ""
                    currentPart += 1
                }
            } else {
                currentPart = 0
                placeholderPauseTicksRemaining = placeholderPauseTickCount(afterSeconds: 0.4)
            }
        }
        timer.tolerance = 0
        RunLoop.main.add(timer, forMode: .common)
        typingTimer = timer
    }

    private func stopTypingAnimation() {
        typingTimer?.invalidate()
        typingTimer = nil
    }

    
    
    func insertBulletAtCursor() {
        let bullet = "• "
        let nsText = textEntry as NSString
        let safeLocation = min(max(selectedRange.location, 0), nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
        let lineText = nsText.substring(with: lineRange)
        let bulletPrefixes = ["• ", "- ", "* ", "•", "-", "*"]
        
        if bulletPrefixes.contains(where: { lineText.hasPrefix($0) }) {
            isTextEditorFocused = true
            return
        }
        
        textEntry = nsText.replacingCharacters(in: NSRange(location: lineRange.location, length: 0), with: bullet)
        selectedRange = NSRange(location: lineRange.location + bullet.count, length: 0)
        isTextEditorFocused = true
    }
    

    func handlePhotoPickerTap() {
        isTextEditorFocused = false
        showPhotoPicker = true
    }
    
    func handleImageSearchTap() {
        if firstTimeClicked && !textEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            isTextEditorFocused = false
            showFirstTimeInfo = true
            firstTimeClicked = false
            return
        }
        if firstTimeClicked {
            firstTimeClicked = false
        }
        isTextEditorFocused = false
        imageSearchDismissWithoutImageTitle = "Back"
        showImageSearchSheet = true
    }
    
    func handleLinkToolbarTap(selectedText: String, range: NSRange) {
        let trimmedSelection = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSelection = !trimmedSelection.isEmpty && range.length > 0
        let context = LinkEditorContext(
            range: range,
            title: hasSelection ? trimmedSelection : "",
            url: nil,
            isTitleEditable: !hasSelection,
            isURLReadOnly: false,
            shouldReplaceText: !hasSelection
        )
        linkEditorContext = context
        isTextEditorFocused = false
    }
    
    func handleDetectedLink(url: String, range: NSRange) {
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedURL.isEmpty { return }
        if ignoredLinkURLs.contains(trimmedURL) { return }
        if linkEditorContext != nil { return }
        if allLinks.contains(where: { $0.url == trimmedURL }) { return }
        
        let context = LinkEditorContext(
            range: range,
            title: "",
            url: trimmedURL,
            isTitleEditable: true,
            isURLReadOnly: true,
            shouldReplaceText: true
        )
        linkEditorContext = context
        isTextEditorFocused = false
    }
    
    func normalizeURL(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if let url = URL(string: trimmed), url.scheme != nil {
            return url.absoluteString
        }
        let withScheme = "https://\(trimmed)"
        return URL(string: withScheme)?.absoluteString
    }

    func addManualLink(url: String, title: String) {
        if allLinks.contains(where: { $0.url == url && $0.title == title }) {
            return
        }
        manualLinks.append(NoteLink(id: UUID().uuidString, url: url, title: title))
    }

    func applySharePayloadIfNeeded() {
        guard let payload = sharePayload.payload else {
            return
        }

        let trimmedTitle = payload.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            if textEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                textEntry = trimmedTitle
            } else if !textEntry.contains(trimmedTitle) {
                let separator = textEntry.hasSuffix("\n") ? "" : "\n"
                textEntry = textEntry + separator + trimmedTitle
            }
        }

        if let link = payload.url, let normalized = normalizeURL(link) {
            addManualLink(url: normalized, title: trimmedTitle)
        }

        if let imageUrl = payload.imageUrl, !imageUrl.isEmpty {
            let trimmed = imageUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let key = NoteEntry.normalizedPhotoURLKey(trimmed)
                let isDup = composerRemoteImageUrls.contains(where: { NoteEntry.normalizedPhotoURLKey($0) == key })
                if !isDup, totalComposerPhotoSlotsUsed() < Self.maxComposerPhotoCount {
                    composerRemoteImageUrls.append(trimmed)
                }
            }
        }

        isTextEditorFocused = true
        sharePayload.clearPayload()
    }
    
    private func skipAutoSaveLocationSnapshot() -> SkipNoteLocationSnapshot? {
        guard let loc = locationService.lastLocation else { return nil }
        return SkipNoteLocationSnapshot(
            latitude: loc.coordinate.latitude,
            longitude: loc.coordinate.longitude,
            accuracy: loc.horizontalAccuracy,
            recordedAt: loc.timestamp.timeIntervalSince1970
        )
    }

    /// Skip on the Done → image search sheet: queue save with auto-picked image (or text-only if that fails).
    private func handleSkipAutoSaveAfterSkipTap() {
        guard let user = Auth.auth().currentUser else { return }
        pendingSkipFlightSnapshot = makePendingNoteSaveFromComposer()
        pendingSkipFlightStartRect = addTabFlightOriginFrame
        pendingInputWarningAfterImageSearchDismiss = false
        let job = PendingSkipNoteJob(
            id: UUID(),
            userId: user.uid,
            textEntry: textEntry,
            richTextDataBase64: richTextData?.base64EncodedString(),
            links: allLinks,
            selectedButton: selectedButton,
            interestingForScore: interestingForScore,
            contactNames: normalizedComposerContactNames,
            collectionNames: normalizedComposerCollectionTitles,
            location: skipAutoSaveLocationSnapshot()
        )
        pendingSkipAutoSaveJobId = job.id
        SkipNoteAutoSaveService.shared.enqueue(job)
    }

    /// Idle “first open” Add surface: minimal chrome, placeholder line animation, category/rating in default state, no engagement.
    private func applyFirstEntryAddComposerState() {
        isTextEditorFocused = false
        stopTypingAnimation()
        currentPart = 0
        placeholderText = ""
        placeholderPauseTicksRemaining = 0
        textEntry = ""
        richTextData = nil
        links = []
        manualLinks = []
        linkAction = nil
        linkRemovalAction = nil
        linkEditorContext = nil
        ignoredLinkURLs = []
        composerLocalPhotos = []
        composerRemoteImageUrls = []
        imageSearchWorkingUrls = []
        selectedPhotoItems = []
        selectedContactNames = []
        selectedCollectionNames = []
        selectedButton = ""
        isCategoryPickerExpanded = true
        isInterestingForExpanded = true
        interestingForCollapseMode = .manual
        interestingForScore = 4
        hasUserCommittedEntryRating = false
        sourceNoteIdForUpdate = nil
        editModeBaselineSnapshot = nil
        showImageCarousel = false
        viewModel.imageResults = []
        selectedRange = NSRange(location: 0, length: 0)
        isAddComposerEngaged = false
        pendingInputWarningAfterImageSearchDismiss = false
        imageSearchDismissWithoutImageTitle = "Back"
        syncHeaderDoneButtonEnabled()
        persistComposerAsDraftIfNeeded()
        startTyping()
        // `onChange(isAddComposerMinimalSurface)` hides the root tab bar on minimal; on the first-entry surface
        // we want Add / View / Collections visible so the user can start again or go to View.
        DispatchQueue.main.async {
            revealAppTabBar = true
        }
    }

    /// Keyboard accessory ✕: return to the idle Add surface (placeholder typing, tab bar hidden until next tap), clearing note text and metadata.
    func handleClearComposerTap() {
        applyFirstEntryAddComposerState()
    }

    private func syncHeaderDoneButtonEnabled() {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasText = !trimmed.isEmpty
        let categoryOk = hasComposerCategory
        let entryRatingOk = hasUserCommittedEntryRating
        if isEditMode {
            headerDoneButtonTitle = "Update"
            headerDoneButtonEnabled = hasText && hasEditModeChanges && categoryOk && entryRatingOk
        } else {
            headerDoneButtonTitle = "Done"
            headerDoneButtonEnabled = hasText && categoryOk && entryRatingOk
        }
    }

    func handleDoneTap() {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if !hasComposerCategory {
                inputWarningMessage = "Please choose a category."
                showInputWarningSheet = true
                return
            }
            if !hasUserCommittedEntryRating {
                inputWarningMessage = "Please set an entry rating."
                showInputWarningSheet = true
                return
            }
        }
        let hasImage = hasComposerPhotoSelection
        if trimmed.isEmpty || !hasImage {
            if trimmed.isEmpty {
                inputWarningMessage = "Please add some text to your note."
                showInputWarningSheet = true
            } else {
                // Has text but no image — image search with Skip; image warning after dismiss if still no image.
                inputWarningMessage = "Please select an image for your note."
                if firstTimeClicked {
                    firstTimeClicked = false
                }
                isTextEditorFocused = false
                pendingInputWarningAfterImageSearchDismiss = true
                imageSearchDismissWithoutImageTitle = "Skip"
                showImageSearchSheet = true
            }
            print("did not pass done conditions")
        } else {
            addDataToFirestore()
            print("adding note entry")
        }
    }
    
    func handleContactTap() {
        isTextEditorFocused = false
        showContactPickerSheet = true
    }

    func handleCollectionTap() {
        isTextEditorFocused = false
        loadRecentCollectionNames()
        if let uid = Auth.auth().currentUser?.uid {
            firestoreManager.fetchUserSavedCollections(for: uid)
        }
        showCollectionPickerSheet = true
    }

    var allLinks: [NoteLink] {
        var seen = Set<String>()
        var combined: [NoteLink] = []
        for link in manualLinks + links {
            let key = "\(link.url)|\(link.title)"
            if seen.insert(key).inserted {
                combined.append(link)
            }
        }
        return combined
    }

    private func flightPrefetchedCoverImage() -> UIImage? {
        for slot in composerLocalPhotos {
            if let im = UIImage(data: slot.data) { return im }
        }
        return nil
    }

    private func prefetchFlightCoverIfNeeded(photoURLStrings: [String]) {
        let normalized = NoteDraft.normalizedPhotoURLs(photoURLStrings)
        guard let raw = normalized.first, !raw.isEmpty, let u = ImageLocalStore.urlFromPhotoString(raw) else { return }
        ImageLocalStore.shared.prefetch(urls: [u])
    }

    private func makeNoteEntryForViewTabFlight(
        documentId: String,
        snapshot: PendingNoteSave,
        photoURLs: [String]
    ) -> NoteEntry {
        let photos = Array(NoteDraft.normalizedPhotoURLs(photoURLs).prefix(NoteDraft.ComposerLimits.maxPhotos))
        let timeFrame = InterestingForStorage.timeFrame(for: snapshot.interestingForScore)
        let people = Array(NoteDraft.normalizedContactNames(snapshot.contactNames).prefix(NoteDraft.ComposerLimits.maxContacts))
        let cols = Array(NoteDraft.normalizedCollectionTitles(snapshot.collectionNames).prefix(NoteDraft.ComposerLimits.maxCollections))
        return NoteEntry(
            id: documentId,
            field1: snapshot.finalText,
            field1RichText: snapshot.richTextData.map { $0.base64EncodedString() },
            contactName: people.first,
            contactNames: people.isEmpty ? nil : people,
            collectionName: cols.first,
            collectionNames: cols.isEmpty ? nil : cols,
            selectedButton: snapshot.selectedButton,
            timeFrame: timeFrame,
            photoURL: photos.first,
            photoURLs: photos.isEmpty ? nil : photos,
            linkURL: snapshot.links.first?.url,
            links: snapshot.links.isEmpty ? nil : snapshot.links,
            linkTitle: snapshot.links.first?.title,
            linkDescription: nil,
            linkEnrichedAt: nil,
            createdAt: Timestamp(date: Date())
        )
    }

    fileprivate func saveDataToFirestore(
        photoURLs: [String],
        user: User,
        pendingSnapshot: PendingNoteSave? = nil,
        isBackgroundSave: Bool = false
    ) {
        let snapshot = pendingSnapshot ?? makePendingNoteSaveFromComposer()
        let db = Firestore.firestore()
        let trimmedSourceId = snapshot.sourceNoteId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isMergeUpdate = !trimmedSourceId.isEmpty
        var data = snapshot.buildFirestoreData(photoURLs: photoURLs, userId: user.uid, isMergeUpdate: isMergeUpdate)

        if !isBackgroundSave {
            isLoading = true
            uploadSuccess = false

            let timeoutInterval = 15.0

            DispatchQueue.main.asyncAfter(deadline: .now() + timeoutInterval) {
                if !uploadSuccess {
                    // Firestore timeout: no UI; foreground save already handles errors via console only.
                }
            }
        }

        let noteRef = db.collection("yourCollection").document()
        if !trimmedSourceId.isEmpty {
            let sourceNoteId = trimmedSourceId
            data.removeValue(forKey: "createdAt")
            db.collection("yourCollection").document(sourceNoteId).setData(data, merge: true) { error in
                DispatchQueue.main.async {
                    if let error = error {
                        print("Error updating document: \(error) — not showing error UI")
                        if !isBackgroundSave {
                            isLoading = false
                        }
                        isRotating = false
                    } else {
                        for coll in NoteDraft.normalizedCollectionTitles(snapshot.collectionNames) {
                            firestoreManager.ensureNoteInUserSavedCollection(
                                userId: user.uid,
                                collectionName: coll,
                                noteId: sourceNoteId
                            )
                        }
                        if let aid = snapshot.activeDraftId {
                            draftStore.remove(id: aid)
                        }
                        activeDraftId = nil
                        applyFirstEntryAddComposerState()
                        uploadSuccess = true
                        isLoading = false
                        isRotating = false
                    }
                }
            }
            return
        }

        noteRef.setData(data) { error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error adding document: \(error) — not showing error UI")
                    if !isBackgroundSave {
                        isLoading = false
                    }
                    isRotating = false
                } else {
                    print("Document added successfully")
                    for coll in NoteDraft.normalizedCollectionTitles(snapshot.collectionNames) {
                        firestoreManager.ensureNoteInUserSavedCollection(
                            userId: user.uid,
                            collectionName: coll,
                            noteId: noteRef.documentID
                        )
                    }
                    if let aid = snapshot.activeDraftId {
                        draftStore.remove(id: aid)
                    }
                    if isBackgroundSave {
                        notesAddedCount += 1
                        UserDefaults.standard.set(true, forKey: "userHasEntries")
                        let entry = makeNoteEntryForViewTabFlight(
                            documentId: noteRef.documentID,
                            snapshot: snapshot,
                            photoURLs: photoURLs
                        )
                        prefetchFlightCoverIfNeeded(photoURLStrings: photoURLs)
                        onNoteSavedToViewTabFlight(entry, addTabFlightOriginFrame, flightPrefetchedCoverImage())
                    } else {
                        let entry = makeNoteEntryForViewTabFlight(
                            documentId: noteRef.documentID,
                            snapshot: snapshot,
                            photoURLs: photoURLs
                        )
                        prefetchFlightCoverIfNeeded(photoURLStrings: photoURLs)
                        onNoteSavedToViewTabFlight(entry, addTabFlightOriginFrame, flightPrefetchedCoverImage())
                        activeDraftId = nil
                        applyFirstEntryAddComposerState()
                        notesAddedCount += 1
                        UserDefaults.standard.set(true, forKey: "userHasEntries")
                        uploadSuccess = true
                        isLoading = false
                    }
                    isRotating = false
                }
            }
        }
    }
    func extractLinkAndCleanText(from text: String) -> (String, String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return (trimmed, nil)
        }

        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let match = detector.firstMatch(in: trimmed, options: [], range: range),
              let urlRange = Range(match.range, in: trimmed) else {
            return (trimmed, nil)
        }

        let urlString = String(trimmed[urlRange])
        var cleaned = trimmed
        cleaned.removeSubrange(urlRange)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned, urlString)
    }
    
    private func recentContactsDefaultsKey(userId: String) -> String {
        "recentContacts.\(userId)"
    }

    private func recentCollectionsDefaultsKey(userId: String) -> String {
        "recentCollections.\(userId)"
    }
    
    private func loadRecentContactNames() {
        guard let userId = Auth.auth().currentUser?.uid else { return }
        recentContactNames = UserDefaults.standard.stringArray(forKey: recentContactsDefaultsKey(userId: userId)) ?? []
    }

    private func loadRecentCollectionNames() {
        guard let userId = Auth.auth().currentUser?.uid else { return }
        recentCollectionNames = UserDefaults.standard.stringArray(forKey: recentCollectionsDefaultsKey(userId: userId)) ?? []
    }
    
    private func persistRecentContactNames() {
        guard let userId = Auth.auth().currentUser?.uid else { return }
        UserDefaults.standard.set(recentContactNames, forKey: recentContactsDefaultsKey(userId: userId))
    }

    private func persistRecentCollectionNames() {
        guard let userId = Auth.auth().currentUser?.uid else { return }
        UserDefaults.standard.set(recentCollectionNames, forKey: recentCollectionsDefaultsKey(userId: userId))
    }
    
    private func removeComposerContact(named name: String) {
        let normalized = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        selectedContactNames.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalized
        }
    }

    private func removeComposerCollection(named title: String) {
        let key = NoteEntry.normalizedSavedCollectionKey(title)
        selectedCollectionNames.removeAll { NoteEntry.normalizedSavedCollectionKey($0) == key }
    }

    private func removeRecentContactName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        recentContactNames.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalized
        }
        persistRecentContactNames()
    }

    private func removeRecentCollectionName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        recentCollectionNames.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalized
        }
        persistRecentCollectionNames()
    }

    private func removeStoredCustomCategoryFromComposer(named name: String) {
        let sanitized = CategoryStore.sanitizeCustomCategoryInput(name)
        guard !sanitized.isEmpty else { return }
        guard let stored = CategoryStore.customCategoryDisplayName(from: customCategoryName),
              CategoryStore.normalizedKey(stored) == CategoryStore.normalizedKey(sanitized) else {
            return
        }
        customCategoryName = ""
        let buttons = CategoryStore.addCategories(custom: customCategoryName)
        if !buttons.contains(selectedButton) {
            selectedButton = ""
            isCategoryPickerExpanded = true
        }
    }

    private func hasDraftableComposerContent() -> Bool {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return true }
        if hasComposerPhotoSelection { return true }
        if !manualLinks.isEmpty || !links.isEmpty { return true }
        if hasComposerContactSelection { return true }
        if hasComposerCollectionSelection { return true }
        return false
    }

    /// Persists the Add composer as a local draft (background, tab switch via opening another draft, etc.).
    private func persistComposerAsDraftIfNeeded() {
        if pendingSkipAutoSaveJobId != nil { return }
        if isLoading { return }
        let uid = Auth.auth().currentUser?.uid ?? NoteDraftStore.anonymousDraftsUserId

        if !hasDraftableComposerContent() {
            if let aid = activeDraftId {
                draftStore.remove(id: aid)
                activeDraftId = nil
            }
            sourceNoteIdForUpdate = nil
            editModeBaselineSnapshot = nil
            syncHeaderDoneButtonEnabled()
            return
        }

        let draftId = activeDraftId ?? UUID()
        let maxP = Self.maxComposerPhotoCount
        var localB64: [String] = []
        var runningBytes = 0
        for slot in composerLocalPhotos {
            guard localB64.count < maxP else { break }
            guard slot.data.count <= Self.maxSingleLocalPhotoBytes else { continue }
            let next = runningBytes + slot.data.count
            guard next <= Self.maxComposerPhotoDraftBytesTotal else { break }
            localB64.append(slot.data.base64EncodedString())
            runningBytes = next
        }
        let remoteCap = max(0, maxP - localB64.count)
        let remoteForDraft = Array(normalizedComposerRemoteImageUrls.prefix(remoteCap))

        let draft = NoteDraft(
            id: draftId,
            userId: uid,
            updatedAt: Date().timeIntervalSince1970,
            textEntry: textEntry,
            richTextDataBase64: richTextData?.base64EncodedString(),
            manualLinks: manualLinks,
            detectedLinks: links,
            selectedButton: selectedButton,
            interestingForScore: interestingForScore,
            entryRatingUserCommitted: hasUserCommittedEntryRating,
            remoteImageUrls: remoteForDraft,
            localPhotoDataBase64List: localB64,
            contactNames: Array(normalizedComposerContactNames.prefix(Self.maxComposerContactCount)),
            collectionNames: Array(normalizedComposerCollectionTitles.prefix(Self.maxComposerCollectionCount)),
            sourceNoteId: sourceNoteIdForUpdate
        )
        draftStore.upsert(draft)
        activeDraftId = draftId
    }

    private func loadDraftFromStore(id: UUID) {
        guard let d = draftStore.draft(id: id) else { return }
        textEntry = d.textEntry
        richTextData = d.richTextDataBase64.flatMap { Data(base64Encoded: $0) }
        manualLinks = d.manualLinks
        links = d.detectedLinks
        selectedButton = d.selectedButton
        isCategoryPickerExpanded = d.selectedButton.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        isInterestingForExpanded = true
        interestingForCollapseMode = .manual
        interestingForScore = d.interestingForScore
        hasUserCommittedEntryRating = d.entryRatingUserCommitted

        let maxP = Self.maxComposerPhotoCount
        var localPhotos: [IdentifiedLocalPhoto] = []
        var runningBytes = 0
        for b64 in d.localPhotoDataBase64List {
            guard localPhotos.count < maxP else { break }
            guard let data = Data(base64Encoded: b64), !data.isEmpty else { continue }
            guard data.count <= Self.maxSingleLocalPhotoBytes else { continue }
            let next = runningBytes + data.count
            guard next <= Self.maxComposerPhotoDraftBytesTotal else { break }
            localPhotos.append(IdentifiedLocalPhoto(id: UUID(), data: data))
            runningBytes = next
        }
        composerLocalPhotos = localPhotos
        let remoteSlots = max(0, maxP - localPhotos.count)
        composerRemoteImageUrls = Array(NoteDraft.normalizedPhotoURLs(d.remoteImageUrls).prefix(remoteSlots))
        imageSearchWorkingUrls = []

        selectedContactNames = Array(NoteDraft.normalizedContactNames(d.contactNames).prefix(Self.maxComposerContactCount))
        selectedCollectionNames = Array(NoteDraft.normalizedCollectionTitles(d.collectionNames).prefix(Self.maxComposerCollectionCount))
        sourceNoteIdForUpdate = d.sourceNoteId
        activeDraftId = d.id
        ignoredLinkURLs = []
        linkAction = nil
        linkRemovalAction = nil
        linkEditorContext = nil
        viewModel.imageResults = []
        showImageCarousel = false
        isAddComposerEngaged = true
        isTextEditorFocused = true
        if sourceNoteIdForUpdate != nil {
            editModeBaselineSnapshot = currentComposerSnapshot()
        } else {
            editModeBaselineSnapshot = nil
        }
        syncHeaderDoneButtonEnabled()
    }
   
}

struct LinkAction: Equatable {
    let id: UUID
    let url: String
    let title: String
    let range: NSRange
    let shouldReplaceText: Bool
}

/// Strips link attributes from the composer text view (`BulletTextView` coordinator).
struct LinkRemovalAction: Equatable {
    let id: UUID
    let url: String
    let title: String
}

struct LinkEditorContext: Identifiable {
    let id = UUID()
    let range: NSRange
    let title: String
    let url: String?
    let isTitleEditable: Bool
    let isURLReadOnly: Bool
    let shouldReplaceText: Bool
}

struct LinkEditorSheet: View {
    let context: LinkEditorContext
    let onCancel: () -> Void
    let onSave: (String, String) -> Void

    @State private var title: String
    @State private var url: String
    @State private var errorMessage: String?

    init(context: LinkEditorContext, onCancel: @escaping () -> Void, onSave: @escaping (String, String) -> Void) {
        self.context = context
        self.onCancel = onCancel
        self.onSave = onSave
        _title = State(initialValue: context.title)
        _url = State(initialValue: context.url ?? "")
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                if context.isTitleEditable {
                    Text("Link title")
                        .font(.system(size: 14, weight: .semibold))
                    TextField("Add a title", text: $title)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                } else if !title.isEmpty {
                    Text("Link title")
                        .font(.system(size: 14, weight: .semibold))
                    Text(title)
                        .font(.system(size: 14))
                        .foregroundColor(.black)
                }

                Text("Link URL")
                    .font(.system(size: 14, weight: .semibold))
                if context.isURLReadOnly {
                    Text(url)
                        .font(.system(size: 14))
                        .foregroundColor(.gray)
                } else {
                    TextField("https://", text: $url)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }

                if let errorMessage = errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                }

                Spacer()
            }
            .padding()
            .navigationBarTitle("Add Link", displayMode: .inline)
            .navigationBarItems(
                leading: Button("Cancel", action: onCancel),
                trailing: Button("Save") {
                    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedURL.isEmpty else {
                        errorMessage = "Please add a link URL."
                        return
                    }
                    onSave(trimmedTitle, trimmedURL)
                }
            )
        }
    }
}

struct BulletTextView: UIViewRepresentable {
    struct AccessoryActions {
        var onPhoto: () -> Void
        var onWand: () -> Void
        /// Trailing ✕ on the main accessory bar: dismiss keyboard and reset the composer to the idle Add state.
        var onClearComposer: () -> Void
        var onContact: () -> Void
        var onCollection: () -> Void
        var onLink: (_ selectedText: String, _ range: NSRange) -> Void
        var onDetectedLink: (_ url: String, _ range: NSRange) -> Void
    }
    
    @Binding var text: String
    @Binding var selectedRange: NSRange
    @Binding var isFocused: Bool
    @Binding var richTextData: Data?
    @Binding var links: [NoteLink]
    @Binding var linkAction: LinkAction?
    @Binding var linkRemovalAction: LinkRemovalAction?
    var hasPhotoAttachment: Bool = false
    var hasContactAttachment: Bool = false
    var hasCollectionAttachment: Bool = false
    var actions: AccessoryActions
    
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.isScrollEnabled = true
        textView.backgroundColor = .clear
        textView.isOpaque = false
        textView.textColor = .black
        textView.font = UIFont.preferredFont(forTextStyle: .body)
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .sentences
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 16, bottom: 20, right: 34)
        textView.textContainer.lineFragmentPadding = 0
        textView.typingAttributes = Coordinator.baseTypingAttributes()
        textView.linkTextAttributes = [
            .foregroundColor: UIColor.systemBlue
        ]
        textView.text = text
        textView.inputAccessoryView = context.coordinator.makeAccessoryView()
        context.coordinator.textView = textView
        return textView
    }
    
    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.actions = actions
        context.coordinator.updatePrimaryToolbarSelectionStates()
        if uiView.text != text {
            uiView.attributedText = NSAttributedString(
                string: text,
                attributes: Coordinator.baseTypingAttributes()
            )
        }
        
        if let linkAction = linkAction, linkAction.id != context.coordinator.lastAppliedLinkActionId {
            context.coordinator.applyLinkAction(linkAction)
            context.coordinator.lastAppliedLinkActionId = linkAction.id
            DispatchQueue.main.async {
                self.linkAction = nil
            }
        }

        if let removal = linkRemovalAction, removal.id != context.coordinator.lastAppliedLinkRemovalId {
            context.coordinator.applyLinkRemoval(removal)
            context.coordinator.lastAppliedLinkRemovalId = removal.id
            DispatchQueue.main.async {
                self.linkRemovalAction = nil
            }
        }
        
        if uiView.selectedRange != selectedRange {
            uiView.selectedRange = selectedRange
        }
        
        if isFocused {
            if !uiView.isFirstResponder {
                DispatchQueue.main.async {
                    uiView.becomeFirstResponder()
                }
            }
        } else         if uiView.isFirstResponder {
            context.coordinator.intentionalResignPending = true
            uiView.resignFirstResponder()
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self, actions: actions)
    }
    
    class Coordinator: NSObject, UITextViewDelegate {
        var parent: BulletTextView
        var actions: AccessoryActions
        /// Set only when `updateUIView` calls `resignFirstResponder()` so `textViewDidEndEditing` can sync SwiftUI. Other ends (tab bar, layout) re-focus if SwiftUI still wants the keyboard.
        var intentionalResignPending = false
        weak var textView: UITextView?
        private var lastText: String = ""
        private var isApplyingAutoBullet = false
        private var isApplyingLink = false
        private var isApplyingAutoCapitalization = false
        var lastAppliedLinkActionId: UUID?
        var lastAppliedLinkRemovalId: UUID?
        private var lastSelectionRange = NSRange(location: 0, length: 0)
        private var isFormattingToolbar = false
        /// Formatting mode for new text at cursor (used when no selection).
        private var pendingHeading = false
        private var pendingBold = false
        private var pendingItalic = false
        private var headingItem: UIBarButtonItem?
        private var boldButton: UIButton?
        private var italicButton: UIButton?
        private var photoItem: UIBarButtonItem?
        private var contactItem: UIBarButtonItem?
        private var collectionItem: UIBarButtonItem?
        
        init(_ parent: BulletTextView, actions: AccessoryActions) {
            self.parent = parent
            self.actions = actions
        }
        
        func makeAccessoryView() -> UIView {
            return buildToolbar(isFormatting: false)
        }

        private func buildToolbar(isFormatting: Bool) -> UIToolbar {
            let toolbar = UIToolbar()
            toolbar.sizeToFit()
            
            let spacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
            let exitFormattingItem = UIBarButtonItem(
                image: UIImage(systemName: "checkmark.circle.fill"),
                style: .done,
                target: self,
                action: #selector(closeFormattingTapped)
            )
            
            if isFormatting {
                let closeItem = UIBarButtonItem(
                    image: UIImage(systemName: "xmark.circle"),
                    style: .plain,
                    target: self,
                    action: #selector(closeFormattingTapped)
                )
                let headingItem = UIBarButtonItem(
                    image: UIImage(systemName: "textformat.size"),
                    style: .plain,
                    target: self,
                    action: #selector(headingTapped)
                )
                self.headingItem = headingItem
                let boldButton = makeToolbarButton(imageName: "bold", action: #selector(boldTapped))
                self.boldButton = boldButton
                let boldItem = UIBarButtonItem(customView: boldButton)
                let italicButton = makeToolbarButton(imageName: "italic", action: #selector(italicTapped))
                self.italicButton = italicButton
                let italicItem = UIBarButtonItem(customView: italicButton)
                let indentItem = UIBarButtonItem(
                    image: UIImage(systemName: "increase.indent"),
                    style: .plain,
                    target: self,
                    action: #selector(indentTapped)
                )
                let outdentItem = UIBarButtonItem(
                    image: UIImage(systemName: "decrease.indent"),
                    style: .plain,
                    target: self,
                    action: #selector(outdentTapped)
                )
                let bulletItem = UIBarButtonItem(
                    image: UIImage(systemName: "list.bullet"),
                    style: .plain,
                    target: self,
                    action: #selector(bulletTapped)
                )
                let linkItem = UIBarButtonItem(
                    image: UIImage(systemName: "link"),
                    style: .plain,
                    target: self,
                    action: #selector(linkTapped)
                )
                toolbar.items = [
                    closeItem,
                    headingItem,
                    boldItem,
                    italicItem,
                    indentItem,
                    outdentItem,
                    bulletItem,
                    linkItem,
                    spacer,
                    exitFormattingItem
                ]
                updateHeadingButtonState()
                updateTextStyleButtonStates()
            } else {
                let photoItem = UIBarButtonItem(
                    image: makeSelectionAwareToolbarImage(
                        base: UIImage(systemName: "photo"),
                        isSelected: parent.hasPhotoAttachment
                    ),
                    style: .plain,
                    target: self,
                    action: #selector(photoTapped)
                )
                self.photoItem = photoItem
                let contactItem = UIBarButtonItem(
                    image: makeSelectionAwareToolbarImage(
                        base: UIImage(systemName: "person.crop.circle"),
                        isSelected: parent.hasContactAttachment
                    ),
                    style: .plain,
                    target: self,
                    action: #selector(contactTapped)
                )
                self.contactItem = contactItem
                let collectionItem = UIBarButtonItem(
                    image: makeSelectionAwareToolbarImage(
                        base: CollectionStackCardsGlyph.barButtonImage(pointSize: 22) ?? UIImage(systemName: "rectangle.stack"),
                        isSelected: parent.hasCollectionAttachment
                    ),
                    style: .plain,
                    target: self,
                    action: #selector(collectionTapped)
                )
                self.collectionItem = collectionItem
                let formattingItem = UIBarButtonItem(
                    image: UIImage(systemName: "textformat.size"),
                    style: .plain,
                    target: self,
                    action: #selector(formattingTapped)
                )
                let clearComposerItem = UIBarButtonItem(
                    image: UIImage(systemName: "xmark"),
                    style: .plain,
                    target: self,
                    action: #selector(clearComposerTapped)
                )
                toolbar.items = [
                    photoItem,
                    contactItem,
                    collectionItem,
                    formattingItem,
                    spacer,
                    clearComposerItem
                ]
            }
            
            return toolbar
        }

        private func setToolbarMode(isFormatting: Bool) {
            isFormattingToolbar = isFormatting
            guard let textView = textView else { return }
            textView.inputAccessoryView = buildToolbar(isFormatting: isFormatting)
            textView.reloadInputViews()
        }

        func updatePrimaryToolbarSelectionStates() {
            guard !isFormattingToolbar else { return }
            photoItem?.image = makeSelectionAwareToolbarImage(
                base: UIImage(systemName: "photo"),
                isSelected: parent.hasPhotoAttachment
            )
            contactItem?.image = makeSelectionAwareToolbarImage(
                base: UIImage(systemName: "person.crop.circle"),
                isSelected: parent.hasContactAttachment
            )
            collectionItem?.image = makeSelectionAwareToolbarImage(
                base: CollectionStackCardsGlyph.barButtonImage(pointSize: 22) ?? UIImage(systemName: "rectangle.stack"),
                isSelected: parent.hasCollectionAttachment
            )
        }

        private func makeSelectionAwareToolbarImage(base: UIImage?, isSelected: Bool) -> UIImage? {
            guard isSelected, let base else { return base }
            let pointSize = max(base.size.width, base.size.height)
            let badgeConfig = UIImage.SymbolConfiguration(pointSize: max(9, pointSize * 0.40), weight: .black)
            guard let checkGlyph = UIImage(systemName: "checkmark", withConfiguration: badgeConfig)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) else {
                return base
            }
            let canvasSize = CGSize(width: max(base.size.width, 24), height: max(base.size.height, 24))
            let renderer = UIGraphicsImageRenderer(size: canvasSize)
            return renderer.image { _ in
                let baseOrigin = CGPoint(
                    x: (canvasSize.width - base.size.width) / 2,
                    y: (canvasSize.height - base.size.height) / 2
                )
                base.draw(in: CGRect(origin: baseOrigin, size: base.size))
                let badgeSize = CGSize(width: max(11, pointSize * 0.48), height: max(11, pointSize * 0.48))
                let badgeOrigin = CGPoint(
                    x: max(0, baseOrigin.x - badgeSize.width * 0.20),
                    y: min(canvasSize.height - badgeSize.height, baseOrigin.y + base.size.height - badgeSize.height * 0.75)
                )
                let badgeRect = CGRect(origin: badgeOrigin, size: badgeSize)

                UIColor.black.setFill()
                UIBezierPath(ovalIn: badgeRect).fill()
                UIColor.black.setStroke()
                let ring = UIBezierPath(ovalIn: badgeRect.insetBy(dx: 0.5, dy: 0.5))
                ring.lineWidth = 1.2
                ring.stroke()

                let checkSize = checkGlyph.size
                let checkRect = CGRect(
                    x: badgeRect.midX - checkSize.width / 2,
                    y: badgeRect.midY - checkSize.height / 2,
                    width: checkSize.width,
                    height: checkSize.height
                )
                checkGlyph.draw(in: checkRect)
            }.withRenderingMode(.alwaysOriginal)
        }
        
        @objc private func photoTapped() {
            actions.onWand()
        }
        
        @objc private func headingTapped() {
            toggleHeadingFormat()
            updateHeadingButtonState()
        }

        @objc private func indentTapped() {
            indentCurrentLine()
        }
        
        @objc private func outdentTapped() {
            outdentCurrentLine()
        }
        
        @objc private func bulletTapped() {
            insertBulletOnCurrentLine()
        }

        @objc private func italicTapped() {
            toggleItalicFormat()
            updateTextStyleButtonStates()
        }

        @objc private func boldTapped() {
            toggleBoldFormat()
            updateTextStyleButtonStates()
        }

        @objc private func formattingTapped() {
            setToolbarMode(isFormatting: true)
        }

        @objc private func closeFormattingTapped() {
            setToolbarMode(isFormatting: false)
        }
        
        @objc private func linkTapped() {
            guard let textView = textView else { return }
            let range = lastSelectionRange
            let safeLocation = max(0, min(range.location, (textView.text as NSString).length))
            let safeLength = max(0, min(range.length, (textView.text as NSString).length - safeLocation))
            let safeRange = NSRange(location: safeLocation, length: safeLength)
            let selectedText = (textView.text as NSString).substring(with: safeRange)
            actions.onLink(selectedText, safeRange)
        }
        
        @objc private func wandTapped() {
            actions.onWand()
        }
        
        @objc private func contactTapped() {
            actions.onContact()
        }

        @objc private func collectionTapped() {
            actions.onCollection()
        }

        @objc private func clearComposerTapped() {
            actions.onClearComposer()
        }
        
        func textViewDidBeginEditing(_ textView: UITextView) {
            intentionalResignPending = false
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if intentionalResignPending {
                intentionalResignPending = false
                if parent.isFocused {
                    parent.isFocused = false
                }
                return
            }
            guard parent.isFocused else { return }
            DispatchQueue.main.async { [weak self, weak tv = textView] in
                guard let self, let tv, self.parent.isFocused, !tv.isFirstResponder else { return }
                tv.becomeFirstResponder()
            }
        }
        
        func textViewDidChange(_ textView: UITextView) {
            if !isApplyingAutoBullet && !isApplyingLink {
                handleAutoBulletIfNeeded(in: textView)
            }
            if !isApplyingAutoCapitalization {
                applyBulletAutoCapitalizationIfNeeded(in: textView)
            }
            parent.text = textView.text
            parent.selectedRange = textView.selectedRange
            syncRichTextDataIfNeeded(from: textView)
            updateLinksList(from: textView.attributedText)
            updateTypingAttributesIfNeeded(in: textView)
            if !isApplyingLink {
                detectUnlinkedURL(in: textView)
            }
            lastText = textView.text
        }
        
        func textViewDidChangeSelection(_ textView: UITextView) {
            parent.selectedRange = textView.selectedRange
            lastSelectionRange = textView.selectedRange
            updateTypingAttributesIfNeeded(in: textView)
            updateHeadingButtonState()
            updateTextStyleButtonStates()
        }
        
        static func baseTypingAttributes() -> [NSAttributedString.Key: Any] {
            [
                .font: UIFont.preferredFont(forTextStyle: .body),
                .foregroundColor: UIColor.black
            ]
        }
        
        private func headingFont() -> UIFont {
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            return UIFont.systemFont(ofSize: baseFont.pointSize * 1.3, weight: .semibold)
        }
        
        func syncRichTextDataIfNeeded(from textView: UITextView) {
            guard let data = try? textView.attributedText.data(
                from: NSRange(location: 0, length: textView.attributedText.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            ) else {
                return
            }
            if parent.richTextData != data {
                parent.richTextData = data
            }
        }

        func applyLinkAction(_ action: LinkAction) {
            guard let textView = textView, let url = URL(string: action.url) else { return }
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let safeLocation = max(0, min(action.range.location, mutable.length))
            let safeLength = max(0, min(action.range.length, mutable.length - safeLocation))
            let safeRange = NSRange(location: safeLocation, length: safeLength)

            let linkAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.preferredFont(forTextStyle: .body),
                .foregroundColor: UIColor.systemBlue,
                .link: url
            ]

            isApplyingLink = true
            if action.shouldReplaceText {
                let linkText = NSAttributedString(string: action.title, attributes: linkAttributes)
                mutable.replaceCharacters(in: safeRange, with: linkText)
                textView.attributedText = mutable
                textView.selectedRange = NSRange(location: safeRange.location + linkText.length, length: 0)
            } else if safeRange.length > 0 {
                mutable.addAttributes(linkAttributes, range: safeRange)
                textView.attributedText = mutable
                textView.selectedRange = NSRange(location: safeRange.location + safeRange.length, length: 0)
            }
            textView.typingAttributes = Coordinator.baseTypingAttributes()
            isApplyingLink = false
            textViewDidChange(textView)
        }

        func applyLinkRemoval(_ action: LinkRemovalAction) {
            guard let textView = textView else { return }
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let fullRange = NSRange(location: 0, length: mutable.length)
            var targetRange: NSRange?
            mutable.enumerateAttribute(.link, in: fullRange, options: []) { value, range, stop in
                let urlString: String?
                if let url = value as? URL {
                    urlString = url.absoluteString
                } else if let string = value as? String {
                    urlString = string
                } else {
                    urlString = nil
                }
                guard let urlString, urlString == action.url else { return }
                let sliceTitle = mutable.attributedSubstring(from: range).string
                if sliceTitle == action.title {
                    targetRange = range
                    stop.pointee = true
                }
            }
            guard let range = targetRange else { return }
            isApplyingLink = true
            let bodyFont = UIFont.preferredFont(forTextStyle: .body)
            mutable.removeAttribute(.link, range: range)
            mutable.addAttributes([
                .foregroundColor: UIColor.black,
                .font: bodyFont
            ], range: range)
            textView.attributedText = mutable
            textView.typingAttributes = Coordinator.baseTypingAttributes()
            isApplyingLink = false
            textViewDidChange(textView)
        }

        private func updateLinksList(from attributedText: NSAttributedString) {
            var detected: [NoteLink] = []
            let fullRange = NSRange(location: 0, length: attributedText.length)
            attributedText.enumerateAttribute(.link, in: fullRange, options: []) { value, range, _ in
                let urlString: String?
                if let url = value as? URL {
                    urlString = url.absoluteString
                } else if let string = value as? String {
                    urlString = string
                } else {
                    urlString = nil
                }
                guard let urlString, !urlString.isEmpty else { return }
                let title = attributedText.attributedSubstring(from: range).string
                let id = "\(urlString)|\(title)"
                detected.append(NoteLink(id: id, url: urlString, title: title))
            }
            if parent.links != detected {
                parent.links = detected
            }
        }

        private func detectUnlinkedURL(in textView: UITextView) {
            let text = textView.text ?? ""
            guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
                return
            }
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, options: [], range: range) {
                guard let urlRange = Range(match.range, in: text) else { continue }
                if textView.attributedText.attribute(.link, at: match.range.location, effectiveRange: nil) == nil {
                    let urlString = String(text[urlRange])
                    actions.onDetectedLink(urlString, match.range)
                    break
                }
            }
        }

        private func updateTypingAttributesIfNeeded(in textView: UITextView) {
            guard textView.selectedRange.length == 0 else { return }
            let length = textView.attributedText.length
            guard length > 0 else {
                applyPendingTypingAttributes(to: textView)
                return
            }
            let location = min(textView.selectedRange.location, length)
            let forwardIndex = min(location, max(length - 1, 0))
            let backwardIndex = max(location - 1, 0)
            let hasLinkAtForward = textView.attributedText.attribute(.link, at: forwardIndex, effectiveRange: nil) != nil
            let hasLinkAtBackward = textView.attributedText.attribute(.link, at: backwardIndex, effectiveRange: nil) != nil
            if hasLinkAtForward || hasLinkAtBackward {
                return
            }
            applyPendingTypingAttributes(to: textView)
        }

        private func composedTypingFont() -> UIFont {
            let base = pendingHeading ? headingFont() : UIFont.preferredFont(forTextStyle: .body)
            var font = base
            if pendingBold {
                font = fontByTogglingTrait(baseFont: font, trait: .traitBold, enable: true)
            }
            if pendingItalic {
                font = fontByTogglingTrait(baseFont: font, trait: .traitItalic, enable: true)
            }
            return font
        }

        private func applyPendingTypingAttributes(to textView: UITextView) {
            var attrs = Coordinator.baseTypingAttributes()
            attrs[.font] = composedTypingFont()
            textView.typingAttributes = attrs
        }
        
        private func toggleHeadingFormat() {
            guard let textView = textView else { return }
            if textView.selectedRange.length == 0 {
                pendingHeading.toggle()
                applyPendingTypingAttributes(to: textView)
                updateHeadingButtonState()
                updateTextStyleButtonStates()
                return
            }
            guard textView.attributedText.length > 0 else {
                applyPendingTypingAttributes(to: textView)
                return
            }
            let range = textView.selectedRange
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let headingFont = headingFont()
            let currentFont = mutable.attribute(.font, at: max(range.location, 0), effectiveRange: nil) as? UIFont
            let isHeading = (currentFont?.pointSize ?? baseFont.pointSize) > baseFont.pointSize + 0.1
            
            let newFont = isHeading ? baseFont : headingFont
            mutable.addAttributes([.font: newFont], range: range)
            pendingHeading = !isHeading
            
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            applyPendingTypingAttributes(to: textView)
            textViewDidChange(textView)
        }

        private func applyBodyFormat() {
            guard let textView = textView else { return }
            guard textView.attributedText.length > 0 else {
                textView.typingAttributes = Coordinator.baseTypingAttributes()
                return
            }
            let range = currentLineRange(in: textView)
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            mutable.addAttributes([.font: baseFont], range: range)
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            textView.typingAttributes = Coordinator.baseTypingAttributes()
            textViewDidChange(textView)
        }

        private func toggleItalicFormat() {
            guard let textView = textView else { return }
            if textView.selectedRange.length == 0 {
                pendingItalic.toggle()
                applyPendingTypingAttributes(to: textView)
                updateHeadingButtonState()
                updateTextStyleButtonStates()
                return
            }
            guard textView.attributedText.length > 0 else {
                applyPendingTypingAttributes(to: textView)
                return
            }
            let range = textView.selectedRange
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = mutable.attribute(.font, at: max(range.location, 0), effectiveRange: nil) as? UIFont ?? baseFont
            let hasItalic = currentFont.fontDescriptor.symbolicTraits.contains(.traitItalic)
            let newFont: UIFont
            if hasItalic {
                newFont = UIFont.systemFont(ofSize: baseFont.pointSize)
            } else {
                let italicDescriptor = baseFont.fontDescriptor.withSymbolicTraits(.traitItalic) ?? baseFont.fontDescriptor
                newFont = UIFont(descriptor: italicDescriptor, size: baseFont.pointSize)
            }
            mutable.addAttributes([.font: newFont], range: range)
            pendingItalic = !hasItalic
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            applyPendingTypingAttributes(to: textView)
            textViewDidChange(textView)
        }

        private func toggleBoldFormat() {
            guard let textView = textView else { return }
            if textView.selectedRange.length == 0 {
                pendingBold.toggle()
                applyPendingTypingAttributes(to: textView)
                updateHeadingButtonState()
                updateTextStyleButtonStates()
                return
            }
            guard textView.attributedText.length > 0 else {
                applyPendingTypingAttributes(to: textView)
                return
            }
            let range = textView.selectedRange
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = mutable.attribute(.font, at: max(range.location, 0), effectiveRange: nil) as? UIFont ?? baseFont
            let hasBold = currentFont.fontDescriptor.symbolicTraits.contains(.traitBold)
            let newFont = fontByTogglingTrait(baseFont: currentFont, trait: .traitBold, enable: !hasBold)
            mutable.addAttributes([.font: newFont], range: range)
            pendingBold = !hasBold
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            applyPendingTypingAttributes(to: textView)
            textViewDidChange(textView)
        }
        
        private func insertBulletOnCurrentLine() {
            guard let textView = textView else { return }
            let nsText = textView.text as NSString
            let safeLocation = min(max(textView.selectedRange.location, 0), nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
            let lineText = nsText.substring(with: lineRange)
            let (leadingWhitespace, trimmedLine) = splitLeadingWhitespace(in: lineText)
            
            if lineStartsWithBullet(trimmedLine) {
                return
            }

            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let insertAttr = bulletPrefixAttributedString(leadingWhitespace: leadingWhitespace)
            mutable.insert(insertAttr, at: lineRange.location)
            let selection = NSRange(location: lineRange.location + insertAttr.length, length: 0)
            textView.attributedText = mutable
            textView.selectedRange = selection
            textViewDidChange(textView)
        }
        
        private func indentCurrentLine() {
            guard let textView = textView else { return }
            let indent = "  "
            let nsText = textView.text as NSString
            let safeLocation = min(max(textView.selectedRange.location, 0), nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: safeLocation, length: 0))

            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let insertAttr = NSAttributedString(string: indent, attributes: Coordinator.baseTypingAttributes())
            mutable.insert(insertAttr, at: lineRange.location)
            let updatedLineRange = NSRange(location: lineRange.location, length: lineRange.length + indent.count)
            updateBulletSymbolIfNeeded(in: updatedLineRange, mutable: mutable)
            textView.attributedText = mutable
            textView.selectedRange = NSRange(location: textView.selectedRange.location + indent.count, length: 0)
            textViewDidChange(textView)
        }
        
        private func outdentCurrentLine() {
            guard let textView = textView else { return }
            let nsText = textView.text as NSString
            let safeLocation = min(max(textView.selectedRange.location, 0), nsText.length)
            let lineRange = nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
            let lineText = nsText.substring(with: lineRange)
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            
            if lineText.hasPrefix("  ") {
                mutable.deleteCharacters(in: NSRange(location: lineRange.location, length: 2))
                textView.selectedRange = NSRange(location: max(textView.selectedRange.location - 2, lineRange.location), length: 0)
            } else if lineText.hasPrefix("\t") {
                mutable.deleteCharacters(in: NSRange(location: lineRange.location, length: 1))
                textView.selectedRange = NSRange(location: max(textView.selectedRange.location - 1, lineRange.location), length: 0)
            } else if lineText.hasPrefix(" ") {
                mutable.deleteCharacters(in: NSRange(location: lineRange.location, length: 1))
                textView.selectedRange = NSRange(location: max(textView.selectedRange.location - 1, lineRange.location), length: 0)
            }
            let updatedLineRange = currentLineRange(in: textView)
            updateBulletSymbolIfNeeded(in: updatedLineRange, mutable: mutable)
            textView.attributedText = mutable
            textViewDidChange(textView)
        }
        
        private func currentLineRange(in textView: UITextView) -> NSRange {
            let nsText = textView.text as NSString
            let safeLocation = min(max(textView.selectedRange.location, 0), nsText.length)
            return nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
        }

        private func selectionOrCurrentLineRange(in textView: UITextView) -> NSRange {
            if textView.selectedRange.length > 0 {
                return textView.selectedRange
            }
            return currentLineRange(in: textView)
        }

        private func fontByTogglingTrait(baseFont: UIFont, trait: UIFontDescriptor.SymbolicTraits, enable: Bool) -> UIFont {
            var traits = baseFont.fontDescriptor.symbolicTraits
            if enable {
                traits.insert(trait)
            } else {
                traits.remove(trait)
            }
            let descriptor = baseFont.fontDescriptor.withSymbolicTraits(traits) ?? baseFont.fontDescriptor
            return UIFont(descriptor: descriptor, size: baseFont.pointSize)
        }

        private func updateHeadingButtonState() {
            guard isFormattingToolbar, let textView = textView else { return }
            guard let headingItem = headingItem else { return }
            let isHeading = isHeadingAtCursor(in: textView)
            let weight: UIImage.SymbolWeight = isHeading ? .bold : .regular
            let config = UIImage.SymbolConfiguration(weight: weight)
            headingItem.image = UIImage(systemName: "textformat.size", withConfiguration: config)
        }

        private func updateTextStyleButtonStates() {
            guard isFormattingToolbar, let textView = textView else { return }
            if let boldButton = boldButton {
                updateToolbarButton(boldButton, isSelected: isBoldAtCursor(in: textView))
            }
            if let italicButton = italicButton {
                updateToolbarButton(italicButton, isSelected: isItalicAtCursor(in: textView))
            }
        }

        private func makeToolbarButton(imageName: String, action: Selector) -> UIButton {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: imageName), for: .normal)
            button.tintColor = .gray
            button.addTarget(self, action: action, for: .touchUpInside)
            button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
            button.layer.cornerRadius = 8
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0
            button.layer.shadowRadius = 4
            button.layer.shadowOffset = CGSize(width: 0, height: 2)
            return button
        }

        private func updateToolbarButton(_ button: UIButton, isSelected: Bool) {
            if isSelected {
                button.tintColor = .black
                button.backgroundColor = UIColor.black.withAlphaComponent(0.12)
                button.layer.shadowOpacity = 0.25
            } else {
                button.tintColor = .gray
                button.backgroundColor = .clear
                button.layer.shadowOpacity = 0
            }
        }

        private func isBoldAtCursor(in textView: UITextView) -> Bool {
            if textView.selectedRange.length == 0,
               let typingFont = textView.typingAttributes[.font] as? UIFont {
                return typingFont.fontDescriptor.symbolicTraits.contains(.traitBold)
            }
            let length = textView.attributedText.length
            guard length > 0 else { return false }
            let location = min(max(textView.selectedRange.location, 0), length - 1)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = textView.attributedText.attribute(.font, at: location, effectiveRange: nil) as? UIFont ?? baseFont
            return currentFont.fontDescriptor.symbolicTraits.contains(.traitBold)
        }

        private func isItalicAtCursor(in textView: UITextView) -> Bool {
            if textView.selectedRange.length == 0,
               let typingFont = textView.typingAttributes[.font] as? UIFont {
                return typingFont.fontDescriptor.symbolicTraits.contains(.traitItalic)
            }
            let length = textView.attributedText.length
            guard length > 0 else { return false }
            let location = min(max(textView.selectedRange.location, 0), length - 1)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = textView.attributedText.attribute(.font, at: location, effectiveRange: nil) as? UIFont ?? baseFont
            return currentFont.fontDescriptor.symbolicTraits.contains(.traitItalic)
        }

        private func isHeadingAtCursor(in textView: UITextView) -> Bool {
            if textView.selectedRange.length == 0,
               let typingFont = textView.typingAttributes[.font] as? UIFont {
                return typingFont.pointSize > UIFont.preferredFont(forTextStyle: .body).pointSize + 0.1
            }
            let length = textView.attributedText.length
            guard length > 0 else { return false }
            let location = min(max(textView.selectedRange.location, 0), length - 1)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = textView.attributedText.attribute(.font, at: location, effectiveRange: nil) as? UIFont ?? baseFont
            return currentFont.pointSize > baseFont.pointSize + 0.1
        }

        private func handleAutoBulletIfNeeded(in textView: UITextView) {
            let newValue = textView.text ?? ""
            if newValue.isEmpty || newValue.count <= lastText.count {
                return
            }
            if !newValue.hasSuffix("\n") {
                return
            }
            
            let nsText = newValue as NSString
            let cursorLocation = textView.selectedRange.location
            if cursorLocation == 0 || cursorLocation > nsText.length {
                return
            }
            if nsText.character(at: cursorLocation - 1) != 10 {
                return
            }
            
            let previousLineLocation = max(cursorLocation - 2, 0)
            let previousLineRange = nsText.lineRange(for: NSRange(location: previousLineLocation, length: 0))
            let previousLine = nsText.substring(with: previousLineRange)
            let (leadingWhitespace, trimmedPreviousLine) = splitLeadingWhitespace(in: previousLine)
            guard lineStartsWithBullet(trimmedPreviousLine) else {
                return
            }
            let trimmedBulletOnly = trimmedPreviousLine
                .replacingOccurrences(of: "•", with: "")
                .replacingOccurrences(of: "◦", with: "")
                .replacingOccurrences(of: "▪", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "*", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let isEmptyBulletLine = trimmedBulletOnly.isEmpty
            
            isApplyingAutoBullet = true
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            if isEmptyBulletLine {
                let removalRange = NSRange(location: previousLineRange.location, length: cursorLocation - previousLineRange.location)
                if removalRange.length > 0, removalRange.location + removalRange.length <= mutable.length {
                    mutable.deleteCharacters(in: removalRange)
                    let previousLevel = bulletIndentLevel(from: leadingWhitespace)
                    let newIndent = outdentWhitespace(leadingWhitespace)
                    if !newIndent.isEmpty || previousLevel > 0 {
                        let indentForInsert = newIndent.isEmpty ? "" : newIndent
                        let insertAttr = bulletPrefixAttributedString(leadingWhitespace: indentForInsert)
                        mutable.insert(insertAttr, at: previousLineRange.location)
                        textView.attributedText = mutable
                        textView.selectedRange = NSRange(location: previousLineRange.location + insertAttr.length, length: 0)
                    } else {
                        textView.attributedText = mutable
                        textView.selectedRange = NSRange(location: previousLineRange.location, length: 0)
                    }
                }
            } else {
                let insertAttr = bulletPrefixAttributedString(leadingWhitespace: leadingWhitespace)
                mutable.insert(insertAttr, at: cursorLocation)
                textView.attributedText = mutable
                textView.selectedRange = NSRange(location: cursorLocation + insertAttr.length, length: 0)
            }
            isApplyingAutoBullet = false
        }

        private func splitLeadingWhitespace(in line: String) -> (String, String) {
            let whitespace = line.prefix { $0 == " " || $0 == "\t" }
            let trimmed = String(line.dropFirst(whitespace.count))
            return (String(whitespace), trimmed)
        }

        private func lineStartsWithBullet(_ trimmedLine: String) -> Bool {
            let bulletPrefixes = ["•", "◦", "▪", "-", "*"]
            return bulletPrefixes.contains { trimmedLine.hasPrefix($0) }
        }

        private func bulletPrefixAttributedString(leadingWhitespace: String) -> NSAttributedString {
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let level = bulletIndentLevel(from: leadingWhitespace)
            let bulletSymbol = bulletSymbolForLevel(level)
            let bulletFont = bulletFontForLevel(level, baseFont: baseFont)
            let indentAttr = NSAttributedString(
                string: leadingWhitespace,
                attributes: Coordinator.baseTypingAttributes()
            )
            let bulletAttr = NSAttributedString(
                string: bulletSymbol,
                attributes: [
                    .font: bulletFont,
                    .foregroundColor: UIColor.black
                ]
            )
            let spaceAttr = NSAttributedString(
                string: " ",
                attributes: Coordinator.baseTypingAttributes()
            )
            let result = NSMutableAttributedString()
            result.append(indentAttr)
            result.append(bulletAttr)
            result.append(spaceAttr)
            return result
        }

        private func bulletIndentLevel(from leadingWhitespace: String) -> Int {
            var level = 0
            var spaceCount = 0
            for char in leadingWhitespace {
                if char == "\t" {
                    level += 1
                    spaceCount = 0
                } else if char == " " {
                    spaceCount += 1
                    if spaceCount == 2 {
                        level += 1
                        spaceCount = 0
                    }
                }
            }
            return level
        }

        private func outdentWhitespace(_ leadingWhitespace: String) -> String {
            if leadingWhitespace.hasSuffix("\t") {
                return String(leadingWhitespace.dropLast(1))
            }
            if leadingWhitespace.hasSuffix("  ") {
                return String(leadingWhitespace.dropLast(2))
            }
            if leadingWhitespace.hasSuffix(" ") {
                return String(leadingWhitespace.dropLast(1))
            }
            return ""
        }

        private func bulletSymbolForLevel(_ level: Int) -> String {
            switch level {
            case 0:
                return "•"
            case 1:
                return "◦"
            default:
                return "▪"
            }
        }

        private func bulletFontForLevel(_ level: Int, baseFont: UIFont) -> UIFont {
            let bulletScale: CGFloat
            let bulletWeight: UIFont.Weight
            if level == 0 {
                bulletScale = 1.2
                bulletWeight = .black
            } else if level == 1 {
                bulletScale = 1.5
                bulletWeight = .regular
            } else {
                bulletScale = 0.5
                bulletWeight = .regular
            }
            return UIFont.systemFont(ofSize: baseFont.pointSize * bulletScale, weight: bulletWeight)
        }

        private func updateBulletSymbolIfNeeded(in lineRange: NSRange, mutable: NSMutableAttributedString) {
            guard lineRange.location + lineRange.length <= mutable.length else { return }
            let lineText = mutable.attributedSubstring(from: lineRange).string
            let (leadingWhitespace, trimmedLine) = splitLeadingWhitespace(in: lineText)
            guard lineStartsWithBullet(trimmedLine) else { return }
            
            let level = bulletIndentLevel(from: leadingWhitespace)
            let symbol = bulletSymbolForLevel(level)
            let bulletIndexInLine = leadingWhitespace.count
            let bulletLocation = lineRange.location + bulletIndexInLine
            guard bulletLocation < mutable.length else { return }
            
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let bulletFont = bulletFontForLevel(level, baseFont: baseFont)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: bulletFont,
                .foregroundColor: UIColor.black
            ]
            mutable.replaceCharacters(in: NSRange(location: bulletLocation, length: 1), with: symbol)
            mutable.setAttributes(attributes, range: NSRange(location: bulletLocation, length: 1))
        }

        private func applyBulletAutoCapitalizationIfNeeded(in textView: UITextView) {
            guard let currentLineRange = currentLineRangeSafely(in: textView) else { return }
            let lineText = textView.attributedText.attributedSubstring(from: currentLineRange).string
            let (leadingWhitespace, trimmedLine) = splitLeadingWhitespace(in: lineText)
            guard lineStartsWithBullet(trimmedLine) else { return }
            let bulletIndexInLine = leadingWhitespace.count
            let startIndex = lineText.index(lineText.startIndex, offsetBy: bulletIndexInLine, limitedBy: lineText.endIndex)
            guard let bulletCharIndex = startIndex else { return }
            let afterBulletIndex = lineText.index(after: bulletCharIndex)
            guard afterBulletIndex < lineText.endIndex else { return }
            let firstTextIndex = lineText.index(after: afterBulletIndex)
            guard firstTextIndex < lineText.endIndex else { return }
            let firstChar = lineText[firstTextIndex]
            guard firstChar.isLetter && firstChar.isLowercase else { return }
            
            let locationInLine = lineText.distance(from: lineText.startIndex, to: firstTextIndex)
            let targetLocation = currentLineRange.location + locationInLine
            guard targetLocation < textView.attributedText.length else { return }
            
            let uppercaseChar = String(firstChar).uppercased()
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let attributes = mutable.attributes(at: targetLocation, effectiveRange: nil)
            
            isApplyingAutoCapitalization = true
            mutable.replaceCharacters(in: NSRange(location: targetLocation, length: 1), with: uppercaseChar)
            mutable.setAttributes(attributes, range: NSRange(location: targetLocation, length: 1))
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            isApplyingAutoCapitalization = false
        }

        private func currentLineRangeSafely(in textView: UITextView) -> NSRange? {
            let nsText = textView.text as NSString
            let length = nsText.length
            if length == 0 { return nil }
            let safeLocation = min(max(textView.selectedRange.location, 0), length - 1)
            return nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
        }
    }
}
