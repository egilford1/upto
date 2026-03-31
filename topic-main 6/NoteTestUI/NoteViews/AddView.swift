import SwiftUI
import Foundation
import UIKit
import AudioToolbox
import CoreLocation
import Firebase
import FirebaseAuth
import FirebaseStorage
import PhotosUI

fileprivate enum CategoryPillHaptics {
    private static let impact = UIImpactFeedbackGenerator(style: .light)

    static func tap() {
        impact.prepare()
        impact.impactOccurred()
    }
}

/// Captured composer state so a note can finish saving after the Add UI is cleared.
fileprivate struct PendingNoteSave {
    let interestingForScore: Int
    let finalText: String
    let selectedButton: String
    let links: [NoteLink]
    let richTextData: Data?
    let contactName: String?
    let collectionName: String?
    let location: CLLocation?
    let activeDraftId: UUID?

    func buildFirestoreData(photoURL: String?, userId: String) -> [String: Any] {
        let selectedTimeFrameForStorage = InterestingForStorage.timeFrame(for: interestingForScore)

        var data: [String: Any] = [
            "userId": userId,
            "field1": finalText,
            "selectedButton": selectedButton,
            "timeFrame": selectedTimeFrameForStorage,
            "createdAt": FieldValue.serverTimestamp()
        ]

        if let photoURL = photoURL {
            data["photoURL"] = photoURL
        }
        if !links.isEmpty {
            data["links"] = links.map { ["id": $0.id, "url": $0.url, "title": $0.title] }
            data["linkURL"] = links.first?.url
        }
        if let richTextData = richTextData {
            data["field1RichText"] = richTextData.base64EncodedString()
        }
        if let contactName = contactName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !contactName.isEmpty {
            data["contactName"] = contactName
        }
        if let collectionName = collectionName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !collectionName.isEmpty {
            data["collectionName"] = collectionName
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
    /// ~0.5s on / ~0.5s off, matching the usual UIKit text insertion-point blink rhythm.
    private static let placeholderCaretBlinkHalfPeriod: TimeInterval = 0.5

    /// Bottom of rating chart → top of category pills (`InterestingForScorePicker` only).
    private static let ratingLinesToCategoryPillsGap: CGFloat = 4
    /// Space under the pill strip so the 2pt capsule stroke isn’t eaten by the accessory/toolbar band. UIScrollView still applies its own keyboard inset — this is only the intentional strip margin.
    private static let categoryPillsToAccessorySpacing: CGFloat = 4

    @AppStorage(CategoryStore.customCategoryDefaultsKey) private var customCategoryName: String = ""
    private var categoryButtons: [String] { CategoryStore.addCategories(custom: customCategoryName) }
    /// Single saved custom name for the picker “Recent” section (same pattern as contact/collection sheets).
    private var recentCustomCategoryNamesForPicker: [String] {
        guard let name = CategoryStore.customCategoryDisplayName(from: customCategoryName), !name.isEmpty else {
            return []
        }
        return [name]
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
    
    @State private var selectedButton: String = "Story"
    @State private var textEntry: String = ""
    @State private var placeholderText: String = ""
    @State private var selectedRange: NSRange = NSRange(location: 0, length: 0)
    @State private var richTextData: Data?
    @State private var links: [NoteLink] = []
    @State private var manualLinks: [NoteLink] = []
    @State private var linkAction: LinkAction?
    @State private var linkEditorContext: LinkEditorContext?
    @State private var ignoredLinkURLs: Set<String> = []

    @State private var interestingForScore: Int = 3
    @State private var showPhotoPicker: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImageUrl: String? // Add this to store selected image URL from search
    @State private var photoData: Data?
    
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
    var onSwitchToAllNotes: () -> Void = {}

    @State private var showImageCarousel = false  // This will control the visibility of the image carousel
    
    
    @State private var isLoading = false
    @State private var uploadSuccess = false
    @State private var showError = false
    
    @State private var isRotating = false // State for rotation animation
    
    @State private var showPopAnimation = false
    
    @State private var showImageSearchSheet = false
    /// `"Back"` when opened from the wand; `"Skip"` when opened from Done while the note still needs an image.
    @State private var imageSearchDismissWithoutImageTitle = "Back"
    /// After Done opens image search, show `InputWarningSheet` on dismiss if the note is still invalid (avoids two sheets at once).
    @State private var pendingInputWarningAfterImageSearchDismiss = false
    /// Matches `PendingSkipNoteJob.id` while a skip-triggered auto-save is in flight (clears composer when that job succeeds).
    @State private var pendingSkipAutoSaveJobId: UUID?
    /// Local file draft row being edited (nil = new note not yet checkpointed to disk).
    @State private var activeDraftId: UUID?
    
    @State private var selectedContactName: String? = nil
    @State private var showContactPickerSheet: Bool = false
    @State private var recentContactNames: [String] = []

    @State private var selectedCollectionName: String? = nil
    @State private var showCollectionPickerSheet: Bool = false
    @State private var recentCollectionNames: [String] = []

    @State private var fullPlaceholderText: [String] = [
        "Enter a new conversation topic.   ",
        "Something you’ve recently:    ",
        "Done.       ",
        "Heard.      ",
        "Read.       ",
        "Want to do.      "
    ]
    @State private var currentPart = 0
    @State private var typingInterval = 0.075 // Typing speed
    @State private var typingTimer: Timer?

    /// Launch / idle: no keyboard, no note body — hide categories, interesting-for, and media so the screen is mostly white (header + typing placeholder only).
    private var isAddComposerMinimalSurface: Bool {
        !isAddComposerEngaged
            && !isTextEditorFocused
            && textEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && allLinks.isEmpty
            && photoData == nil
            && selectedImageUrl == nil
            && (selectedContactName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && (selectedCollectionName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            && !showImageCarousel
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { _ in
                addScrollableNoteComposer(geometry: geometry)
            }
        }
    }

    @ViewBuilder
    private func addComposerZStack(geometry: GeometryProxy) -> some View {
        ZStack {
            VStack(spacing: 0) {
                        
                        // Overlay TextEditor with a Text view for placeholder
                        ZStack(alignment: .topLeading) {
                            
                            
                            
                            if textEntry.isEmpty && !isTextEditorFocused {
                                let placeholderColor = Color.gray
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
                                        .font(.body)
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
                                
                                if !allLinks.isEmpty {
                                    LinkPreviewList(links: allLinks)
                                        .padding(.bottom, 8)
                                }
                            }
                            .background(Color.white)
                            .border(Color.clear, width: 0)
                            .cornerRadius(8)
                            .zIndex(0)
                            Spacer()
                        }
                        // Display the image or data here
                        //                        Button("Fetch Image") {
                        //                            viewModel.fetchImageData(query: "apple inc")
                        //                        }
                        //
                        if !isAddComposerMinimalSurface, let photoData = photoData, let uiImage = UIImage(data: photoData) {
                            Spacer()
                                .frame(height: 2)

                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 80, height: 80)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.gray.opacity(0.5), lineWidth: 2)
                                    )

                                Button(action: {
                                    self.photoData = nil
                                    selectedPhotoItem = nil
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 24)
                                        .background(Color.white)
                                        .clipShape(Circle())
                                        .foregroundColor(.black)
                                        .shadow(radius: 2)
                                }
                                .offset(x: 10, y: -10)
                            }
                            .padding()
                        }
                        
                        
                        // Display Selected Image (If Available)
                        if !isAddComposerMinimalSurface, let imageUrl = selectedImageUrl, let url = URL(string: imageUrl) {
                            ZStack(alignment: .topTrailing) { // Aligns "X" button to top-right
                                LocalCachedImage(url: url) { image in
                                    image.resizable()
                                        .scaledToFill()
                                        .frame(width: 80, height: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10)
                                                .stroke(Color.gray.opacity(0.5), lineWidth: 2) // Optional subtle border
                                        )
                                } placeholder: {
                                    Color.gray
                                        .frame(width: 80, height: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                
                                // "X" Button to Remove Image
                                Button(action: {
                                    selectedImageUrl = nil // Remove the image
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 24, height: 24)
                                        .background(Color.white) // Ensures visibility
                                        .clipShape(Circle())
                                        .foregroundColor(.black)
                                        .shadow(radius: 2)
                                }
                                .offset(x: 10, y: -10) // Position slightly outside top-right
                            }
                            .padding()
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
                                                // Conditionally show a tick mark if this image is selected
                                                ZStack {
                                                    if selectedImageUrl == imageUrl {
                                                        // Overlay a tick mark icon
                                                        Image(systemName: "checkmark.circle.fill")
                                                            .foregroundColor(.black) // You can adjust the color
                                                            .font(.system(size: 25)) // Adjust the size as needed
                                                            .background(Color.white.opacity(1))
                                                            .clipShape(Circle())
                                                            .padding(5)
                                                    }
                                                },
                                                alignment: .bottomTrailing // Position the tick mark at the bottom-right corner of the image
                                            )
                                            .onTapGesture {
                                                self.selectedImageUrl = imageUrl
                                            }
                                        }
                                    }
                                }
                            }
                            .zIndex(1)  // Ensure it is above other content
                        }

                        
                        if !isAddComposerMinimalSurface {
                        VStack (alignment: .leading) {
                            if let contactName = selectedContactName,
                               !contactName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                HStack(spacing: 10) {
                                    ContactInitialsBadge(name: contactName, size: 30)
                                    Text(contactName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.black)
                                        .lineLimit(1)
                                    Spacer()
                                    Button(action: {
                                        selectedContactName = nil
                                    }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundColor(.gray)
                                            .font(.system(size: 18))
                                    }
                                }
                                .padding(.horizontal)
                                .padding(.top, 8)
                            }

                            if let collectionName = selectedCollectionName,
                               !collectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                HStack(spacing: 10) {
                                    CollectionIconBadge(size: 30)
                                    Text(collectionName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.black)
                                        .lineLimit(1)
                                    Spacer()
                                    Button(action: {
                                        selectedCollectionName = nil
                                    }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundColor(.gray)
                                            .font(.system(size: 18))
                                    }
                                }
                                .padding(.horizontal)
                                .padding(.top, 8)
                            }
                            
                            InterestingForScorePicker(selectedScore: $interestingForScore)
                                .padding(.horizontal)
                                .padding(.top, 18)
                                .padding(.bottom, Self.ratingLinesToCategoryPillsGap)
                            
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(categoryButtons, id: \.self) { buttonTitle in
                                        Button(action: {
                                            CategoryPillHaptics.tap()
                                            selectedButton = buttonTitle
                                        }) {
                                            Text(buttonTitle)
                                                .font(.system(size: 10))
                                                .foregroundColor(selectedButton == buttonTitle ? .white : .black)
                                                .padding(.vertical, 10)
                                                .padding(.horizontal, 18)
                                                .background(selectedButton == buttonTitle ? Color.black : Color.white)
                                                .clipShape(Capsule())
                                                .overlay(Capsule().stroke(Color.black, lineWidth: 2))
                                        }
                                        .padding(.horizontal, 2)
                                    }
                                    
                                    Button(action: {
                                        CategoryPillHaptics.tap()
                                        showCustomCategorySheet = true
                                    }) {
                                        Text("+ Category")
                                            .font(.system(size: 10))
                                            .foregroundColor(.black)
                                            .padding(.vertical, 10)
                                            .padding(.horizontal, 18)
                                            .background(Color.white)
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(Color.black, lineWidth: 2))
                                    }
                                    .padding(.horizontal, 2)
                                }
                            }
                            .modifier(CategoryPillsHorizontalScrollClipModifier())
                            .padding(.horizontal)
                            .padding(.bottom, Self.categoryPillsToAccessorySpacing)
                            .id("bottom")
                        }
                        }
                    }
                    .gesture(
                        DragGesture().onEnded { value in
                            if value.translation.width < -100 {
                                onSwitchToAllNotes()
                            }
                        }
                    )
                    .frame(minHeight: geometry.size.height)
                    if isLoading || uploadSuccess || showError {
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
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    Text("Open Photos")
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.black)
                        .cornerRadius(30)
                        .shadow(radius: 5)
                        .padding(3)
                }
            }
            .onChange(of: selectedPhotoItem) { newItem in
                Task {
                    guard let newItem = newItem else { return }
                    photoData = try? await newItem.loadTransferable(type: Data.self)
                    isTextEditorFocused = true
                    showPhotoPicker = false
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
                    let hasImage = photoData != nil || selectedImageUrl != nil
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
                    selectedImageUrl: $selectedImageUrl,
                    showSheet: $showImageSearchSheet,
                    dismissWithoutImageTitle: imageSearchDismissWithoutImageTitle,
                    onSkipAutoSave: { handleSkipAutoSaveAfterSkipTap() },
                    onConfirmImageSaveNote: imageSearchDismissWithoutImageTitle == "Skip"
                        ? { addNoteFromImageSearchConfirmInBackground() }
                        : nil
                )
            }
            .sheet(isPresented: $showInputWarningSheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                InputWarningSheet(message: inputWarningMessage, isPresented: $showInputWarningSheet)
            }
            .sheet(isPresented: $showContactPickerSheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                ContactPickerSheet(recentNames: recentContactNames, onSelect: { selectContactName($0) }, onRemoveRecent: { removeRecentContactName($0) })
            }
            .sheet(isPresented: $showCollectionPickerSheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                CollectionPickerSheet(recentNames: recentCollectionNames, onSelect: { selectCollectionName($0) }, onRemoveRecent: { removeRecentCollectionName($0) })
            }
            .sheet(isPresented: $showCustomCategorySheet, onDismiss: {
                isTextEditorFocused = true
            }) {
                CustomCategoryEditorSheet(
                    recentNames: recentCustomCategoryNamesForPicker,
                    reserved: CategoryStore.baseViewCategories,
                    onSave: { name in
                        customCategoryName = name
                        selectedButton = name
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
                    typingTimer?.invalidate()
                    typingTimer = nil
                }
            }
            .onChange(of: textEntry) { _ in
                syncHeaderDoneButtonEnabled()
            }
            .onReceive(NotificationCenter.default.publisher(for: .addComposerHeaderDoneRequested)) { _ in
                handleDoneTap()
            }
            .onChange(of: selectedTab) { newTab in
                if newTab != .add {
                    isTextEditorFocused = false
                    isAddComposerEngaged = false
                } else if hasDraftableComposerContent() {
                    // Leaving Add clears `isAddComposerEngaged` but in-memory composer state can remain
                    // while other tabs use opacity/hit-testing — bring keyboard + toolbar back with the draft.
                    isAddComposerEngaged = true
                    isTextEditorFocused = true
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
                }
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
                notesAddedCount += 1
                UserDefaults.standard.set(true, forKey: "userHasEntries")
                guard pendingSkipAutoSaveJobId == jobId else { return }
                pendingSkipAutoSaveJobId = nil
                isAddComposerEngaged = false
                if let aid = activeDraftId {
                    draftStore.remove(id: aid)
                }
                activeDraftId = nil
                textEntry = ""
                richTextData = nil
                links = []
                manualLinks = []
                photoData = nil
                selectedImageUrl = nil
                selectedContactName = nil
                selectedCollectionName = nil
                viewModel.imageResults = []
                AudioServicesPlaySystemSound(1057)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            .onReceive(NotificationCenter.default.publisher(for: .skipNoteAutoSaveDidFail)) { note in
                guard let idString = note.userInfo?["jobId"] as? String,
                      let jobId = UUID(uuidString: idString) else { return }
                guard pendingSkipAutoSaveJobId == jobId else { return }
                pendingSkipAutoSaveJobId = nil
                showError = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    showError = false
                }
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
            showError = false
            uploadSuccess = false

            let timeoutInterval = 30.0

            DispatchQueue.main.asyncAfter(deadline: .now() + timeoutInterval) {
                if !uploadSuccess {
                    print("upload timeout hit")
                    isLoading = false
                    showError = true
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
                        showError = true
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
                            showError = true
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
    
    func addDataToFirestore() {
        guard let user = Auth.auth().currentUser else {
            print("No authenticated user found")
            return
        }

        // Check if an image URL from the search is selected
        if let selectedImageUrl = selectedImageUrl, !selectedImageUrl.isEmpty {
            persistRemoteImageIfPossible(from: selectedImageUrl, user: user)
        } else if let photoData = photoData {
            uploadPhoto(photoData, showsProgress: true) { result in
                switch result {
                case .success(let url):
                    saveDataToFirestore(photoURL: url.absoluteString, user: user)
                    print("Success adding photo")
                    self.isTextEditorFocused = true

                case .failure(let error):
                    print("Error uploading photo: \(error)")
                }
            }
        } else {
            saveDataToFirestore(photoURL: nil, user: user)
        }
        // Clear the image results to hide the carousel
        viewModel.imageResults = []
    }

    private func persistRemoteImageIfPossible(
        from rawURL: String,
        user: User,
        pendingSnapshot: PendingNoteSave? = nil,
        isBackgroundSave: Bool = false
    ) {
        let showsProgress = !isBackgroundSave
        guard let remoteURL = normalizedRemoteImageURL(from: rawURL) else {
            saveDataToFirestore(photoURL: rawURL, user: user, pendingSnapshot: pendingSnapshot, isBackgroundSave: isBackgroundSave)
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
                    // Fallback to original URL if mirroring fails.
                    saveDataToFirestore(photoURL: remoteURL.absoluteString, user: user, pendingSnapshot: pendingSnapshot, isBackgroundSave: isBackgroundSave)
                }
                return
            }

            DispatchQueue.main.async {
                uploadPhoto(jpeg, showsProgress: showsProgress) { result in
                    switch result {
                    case .success(let uploadedURL):
                        saveDataToFirestore(photoURL: uploadedURL.absoluteString, user: user, pendingSnapshot: pendingSnapshot, isBackgroundSave: isBackgroundSave)
                    case .failure:
                        saveDataToFirestore(photoURL: remoteURL.absoluteString, user: user, pendingSnapshot: pendingSnapshot, isBackgroundSave: isBackgroundSave)
                    }
                }
            }
        }.resume()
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
            contactName: selectedContactName,
            collectionName: selectedCollectionName,
            location: locationService.lastLocation,
            activeDraftId: activeDraftId
        )
    }

    /// Done → image search → Add: save continues off-screen; composer resets immediately for the next note.
    private func addNoteFromImageSearchConfirmInBackground() {
        guard let user = Auth.auth().currentUser else { return }
        let trimmedURL = selectedImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedURL.isEmpty else { return }

        pendingInputWarningAfterImageSearchDismiss = false
        let snapshot = makePendingNoteSaveFromComposer()

        textEntry = ""
        richTextData = nil
        links = []
        manualLinks = []
        photoData = nil
        selectedImageUrl = nil
        selectedContactName = nil
        selectedCollectionName = nil
        activeDraftId = nil
        viewModel.imageResults = []
        isTextEditorFocused = true

        persistRemoteImageIfPossible(from: trimmedURL, user: user, pendingSnapshot: snapshot, isBackgroundSave: true)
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
        Group {
            if isLoading {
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

//                    Text("Uploading...")
//                        .foregroundColor(.black)
//                        .fontWeight(.bold) // Make the text bold
//                        .padding(.bottom, 10) // Add padding to the bottom to ensure even spacing
                }
                .frame(width: 150, height: 150)
            } else if uploadSuccess {
                VStack {
                    Image(systemName: "checkmark.circle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 50, height: 50)
                        .foregroundColor(.black)
                        .scaleEffect(showPopAnimation ? 2 : 1)
                        .animation(.easeIn(duration: 0.4), value: showPopAnimation)
                        .onAppear {
                            showPopAnimation = true
                            AudioServicesPlaySystemSound(1057) // Play completion sound
                            let generator = UINotificationFeedbackGenerator()
                            generator.notificationOccurred(.success) // Haptic feedback
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            showPopAnimation = false
                                    }
                                }
//                    Text("Success!")
//                        .foregroundColor(.black)
//                        .fontWeight(.bold) // Make the text bold

                }
                .padding()
                .onAppear {
                    // Automatically hide the success message after 3 seconds
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        uploadSuccess = false
                    }
                }
            } else if showError {
                VStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 50, height: 50)
                        .foregroundColor(.red)
                    Text("Failed to upload.")
                }
                .padding()
                .onAppear {
                    // Automatically hide the error message after 3 seconds
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        showError = false
                    }
                }
            }
        }
        .frame(width: 150, height: 150)
        .background(Color.clear)
        .cornerRadius(20)
        .shadow(radius: 10)
    }

    func startTyping() {
        typingTimer?.invalidate()
        typingTimer = Timer.scheduledTimer(withTimeInterval: typingInterval, repeats: true) { timer in
            if currentPart < fullPlaceholderText.count {
                let part = fullPlaceholderText[currentPart]
                if placeholderText.count < part.count {
                    let nextIndex = part.index(part.startIndex, offsetBy: placeholderText.count + 1)
                    placeholderText = String(part[..<nextIndex])
                } else {
                    placeholderText = ""
                    currentPart += 1
                }
            } else {
                currentPart = 0
                placeholderText = ""
            }
        }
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
            selectedImageUrl = imageUrl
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
        pendingInputWarningAfterImageSearchDismiss = false
        let job = PendingSkipNoteJob(
            id: UUID(),
            userId: user.uid,
            textEntry: textEntry,
            richTextDataBase64: richTextData?.base64EncodedString(),
            links: allLinks,
            selectedButton: selectedButton,
            interestingForScore: interestingForScore,
            contactName: selectedContactName,
            collectionName: selectedCollectionName,
            location: skipAutoSaveLocationSnapshot()
        )
        pendingSkipAutoSaveJobId = job.id
        showError = false
        SkipNoteAutoSaveService.shared.enqueue(job)
    }

    /// Keyboard accessory ✕: return to the idle Add surface (placeholder typing, tab bar hidden until next tap), clearing note text and metadata.
    func handleClearComposerTap() {
        isTextEditorFocused = false
        typingTimer?.invalidate()
        typingTimer = nil
        currentPart = 0
        placeholderText = ""
        textEntry = ""
        richTextData = nil
        links = []
        manualLinks = []
        linkAction = nil
        linkEditorContext = nil
        ignoredLinkURLs = []
        photoData = nil
        selectedImageUrl = nil
        selectedPhotoItem = nil
        selectedContactName = nil
        selectedCollectionName = nil
        selectedButton = "Story"
        interestingForScore = 3
        showImageCarousel = false
        viewModel.imageResults = []
        selectedRange = NSRange(location: 0, length: 0)
        isAddComposerEngaged = false
        pendingInputWarningAfterImageSearchDismiss = false
        imageSearchDismissWithoutImageTitle = "Back"
        syncHeaderDoneButtonEnabled()
        persistComposerAsDraftIfNeeded()
        startTyping()
        // `onChange(isAddComposerMinimalSurface)` hides the root tab bar on minimal; after an explicit
        // toolbar dismiss we want Add / View / Collections visible again on the launch surface.
        DispatchQueue.main.async {
            revealAppTabBar = true
        }
    }

    private func syncHeaderDoneButtonEnabled() {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        headerDoneButtonEnabled = !trimmed.isEmpty
    }

    func handleDoneTap() {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasImage = photoData != nil || selectedImageUrl != nil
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


    fileprivate func saveDataToFirestore(
        photoURL: String? = nil,
        user: User,
        pendingSnapshot: PendingNoteSave? = nil,
        isBackgroundSave: Bool = false
    ) {
        let snapshot = pendingSnapshot ?? makePendingNoteSaveFromComposer()
        let db = Firestore.firestore()
        var data = snapshot.buildFirestoreData(photoURL: photoURL, userId: user.uid)

        if !isBackgroundSave {
            isLoading = true
            showError = false
            uploadSuccess = false

            let timeoutInterval = 15.0

            DispatchQueue.main.asyncAfter(deadline: .now() + timeoutInterval) {
                if !uploadSuccess {
                    //                 isLoading = false
                    //                 showError = true
                }
            }
        }

        let noteRef = db.collection("yourCollection").document()
        noteRef.setData(data) { error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error adding document: \(error)")
                    if isBackgroundSave {
                        showError = true
                    } else {
                        isLoading = false
                        showError = true
                    }
                    isRotating = false
                } else {
                    print("Document added successfully")
                    if let coll = snapshot.collectionName?.trimmingCharacters(in: .whitespacesAndNewlines), !coll.isEmpty {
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
                    } else {
                        activeDraftId = nil
                        isAddComposerEngaged = false
                        textEntry = ""
                        richTextData = nil
                        links = []
                        manualLinks = []
                        photoData = nil
                        selectedImageUrl = nil
                        selectedContactName = nil
                        selectedCollectionName = nil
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
    
    private func selectContactName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        selectedContactName = trimmed
        
        // Keep a small, de-duped (case/diacritic-insensitive) recent list.
        let normalizedSelected = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        recentContactNames.removeAll { existing in
            existing.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == normalizedSelected
        }
        recentContactNames.insert(trimmed, at: 0)
        if recentContactNames.count > 25 {
            recentContactNames = Array(recentContactNames.prefix(25))
        }
        persistRecentContactNames()
    }

    private func selectCollectionName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        selectedCollectionName = trimmed
        firestoreManager.recordRecentCollectionPickerName(trimmed)
        loadRecentCollectionNames()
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
            selectedButton = buttons.first ?? "Story"
        }
    }

    private func hasDraftableComposerContent() -> Bool {
        let trimmed = textEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return true }
        if photoData != nil { return true }
        if let url = selectedImageUrl, !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if !manualLinks.isEmpty || !links.isEmpty { return true }
        if let c = selectedContactName?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty { return true }
        if let coll = selectedCollectionName?.trimmingCharacters(in: .whitespacesAndNewlines), !coll.isEmpty { return true }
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
            return
        }

        let draftId = activeDraftId ?? UUID()
        var photoB64: String?
        if let photoData, photoData.count <= 12_000_000 {
            photoB64 = photoData.base64EncodedString()
        }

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
            selectedImageUrl: selectedImageUrl,
            photoDataBase64: photoB64,
            contactName: selectedContactName,
            collectionName: selectedCollectionName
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
        interestingForScore = d.interestingForScore
        selectedImageUrl = d.selectedImageUrl
        photoData = d.photoDataBase64.flatMap { Data(base64Encoded: $0) }
        selectedContactName = d.contactName
        selectedCollectionName = d.collectionName
        activeDraftId = d.id
        ignoredLinkURLs = []
        linkAction = nil
        linkEditorContext = nil
        viewModel.imageResults = []
        showImageCarousel = false
        isAddComposerEngaged = true
        isTextEditorFocused = true
    }
   
}

struct LinkAction: Equatable {
    let id: UUID
    let url: String
    let title: String
    let range: NSRange
    let shouldReplaceText: Bool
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
        textView.textContainerInset = UIEdgeInsets(top: 28, left: 34, bottom: 20, right: 34)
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
        private var lastSelectionRange = NSRange(location: 0, length: 0)
        private var isFormattingToolbar = false
        private var headingItem: UIBarButtonItem?
        private var boldButton: UIButton?
        private var italicButton: UIButton?
        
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
                toolbar.items = [
                    closeItem,
                    headingItem,
                    boldItem,
                    italicItem,
                    indentItem,
                    outdentItem,
                    bulletItem,
                    spacer,
                    exitFormattingItem
                ]
                updateHeadingButtonState()
                updateTextStyleButtonStates()
            } else {
                let photoItem = UIBarButtonItem(
                    image: UIImage(systemName: "photo"),
                    style: .plain,
                    target: self,
                    action: #selector(photoTapped)
                )
                let wandItem = UIBarButtonItem(
                    image: UIImage(systemName: "wand.and.stars"),
                    style: .plain,
                    target: self,
                    action: #selector(wandTapped)
                )
                let linkItem = UIBarButtonItem(
                    image: UIImage(systemName: "link"),
                    style: .plain,
                    target: self,
                    action: #selector(linkTapped)
                )
                let contactItem = UIBarButtonItem(
                    image: UIImage(systemName: "person.crop.circle.badge.plus"),
                    style: .plain,
                    target: self,
                    action: #selector(contactTapped)
                )
                let collectionItem = UIBarButtonItem(
                    image: UIImage(systemName: "rectangle.stack"),
                    style: .plain,
                    target: self,
                    action: #selector(collectionTapped)
                )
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
                    wandItem,
                    linkItem,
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
        
        @objc private func photoTapped() {
            actions.onPhoto()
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
                textView.typingAttributes = Coordinator.baseTypingAttributes()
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
            textView.typingAttributes = Coordinator.baseTypingAttributes()
        }
        
        private func toggleHeadingFormat() {
            guard let textView = textView else { return }
            guard textView.attributedText.length > 0 else {
                textView.typingAttributes = Coordinator.baseTypingAttributes()
                return
            }
            let range = currentLineRange(in: textView)
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let headingFont = headingFont()
            let currentFont = mutable.attribute(.font, at: max(range.location, 0), effectiveRange: nil) as? UIFont
            let isHeading = (currentFont?.pointSize ?? baseFont.pointSize) > baseFont.pointSize + 0.1
            
            let newFont = isHeading ? baseFont : headingFont
            mutable.addAttributes([.font: newFont], range: range)
            
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            textView.typingAttributes = Coordinator.baseTypingAttributes()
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
            guard textView.attributedText.length > 0 else {
                textView.typingAttributes = Coordinator.baseTypingAttributes()
                return
            }
            let range = selectionOrCurrentLineRange(in: textView)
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
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            textView.typingAttributes = Coordinator.baseTypingAttributes()
            textViewDidChange(textView)
        }

        private func toggleBoldFormat() {
            guard let textView = textView else { return }
            guard textView.attributedText.length > 0 else {
                textView.typingAttributes = Coordinator.baseTypingAttributes()
                return
            }
            let range = selectionOrCurrentLineRange(in: textView)
            let mutable = NSMutableAttributedString(attributedString: textView.attributedText)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = mutable.attribute(.font, at: max(range.location, 0), effectiveRange: nil) as? UIFont ?? baseFont
            let hasBold = currentFont.fontDescriptor.symbolicTraits.contains(.traitBold)
            let newFont = fontByTogglingTrait(baseFont: currentFont, trait: .traitBold, enable: !hasBold)
            mutable.addAttributes([.font: newFont], range: range)
            let selection = textView.selectedRange
            textView.attributedText = mutable
            textView.selectedRange = selection
            textView.typingAttributes = Coordinator.baseTypingAttributes()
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
            let length = textView.attributedText.length
            guard length > 0 else { return false }
            let location = min(max(textView.selectedRange.location, 0), length - 1)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = textView.attributedText.attribute(.font, at: location, effectiveRange: nil) as? UIFont ?? baseFont
            return currentFont.fontDescriptor.symbolicTraits.contains(.traitBold)
        }

        private func isItalicAtCursor(in textView: UITextView) -> Bool {
            let length = textView.attributedText.length
            guard length > 0 else { return false }
            let location = min(max(textView.selectedRange.location, 0), length - 1)
            let baseFont = UIFont.preferredFont(forTextStyle: .body)
            let currentFont = textView.attributedText.attribute(.font, at: location, effectiveRange: nil) as? UIFont ?? baseFont
            return currentFont.fontDescriptor.symbolicTraits.contains(.traitItalic)
        }

        private func isHeadingAtCursor(in textView: UITextView) -> Bool {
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
