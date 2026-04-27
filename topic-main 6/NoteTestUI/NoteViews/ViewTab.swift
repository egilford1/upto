import SwiftUI
import Foundation
import CryptoKit
import UIKit
import os
import FirebaseFirestore
import FirebaseAuth

/// Reads the enclosing `UIScrollView` from the main View-tab list so pull-past-top (negative adjusted offset) is visible to SwiftUI.
/// SwiftUI `GeometryReader` + `PreferenceKey` often does not update during rubber-band, especially with a zero-height probe.
private struct ViewTabScrollPullReader: UIViewRepresentable {
    let onMetrics: (_ pullPastTop: CGFloat, _ scrolledDownFromTop: CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onMetrics: onMetrics)
    }

    func makeUIView(context: Context) -> ScrollProbeAnchorView {
        let v = ScrollProbeAnchorView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.coordinator = context.coordinator
        return v
    }

    func updateUIView(_ uiView: ScrollProbeAnchorView, context: Context) {
        context.coordinator.onMetrics = onMetrics
        uiView.coordinator = context.coordinator
        context.coordinator.attachIfNeeded(from: uiView)
    }

    /// Host view that re-attaches after SwiftUI inserts the probe into a `UIScrollView` (initial `superview` chain can be incomplete).
    final class ScrollProbeAnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                coordinator?.attachIfNeeded(from: self)
            }
        }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if superview != nil {
                coordinator?.attachIfNeeded(from: self)
            }
        }
    }

    final class Coordinator: NSObject {
        var onMetrics: (_ pullPastTop: CGFloat, _ scrolledDownFromTop: CGFloat) -> Void
        weak var scrollView: UIScrollView?
        var observation: NSKeyValueObservation?
        private var lastReportedPull: CGFloat?
        private var lastReportedScrolled: CGFloat?

        init(onMetrics: @escaping (_ pullPastTop: CGFloat, _ scrolledDownFromTop: CGFloat) -> Void) {
            self.onMetrics = onMetrics
        }

        func attachIfNeeded(from anchor: UIView) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let sv = Self.findEnclosingScrollView(from: anchor) else { return }
                if sv === self.scrollView {
                    self.emit(from: sv)
                    return
                }
                self.scrollView = sv
                self.lastReportedPull = nil
                self.lastReportedScrolled = nil
                self.observation?.invalidate()
                self.observation = sv.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scroll, _ in
                    guard let self else { return }
                    self.emit(from: scroll)
                }
            }
        }

        private func emit(from scroll: UIScrollView) {
            let edge = scroll.contentOffset.y + scroll.adjustedContentInset.top
            let pullPastTop = max(0, -edge)
            let scrolledDown = max(0, edge)
            if let lp = lastReportedPull, let ls = lastReportedScrolled,
               abs(pullPastTop - lp) < 0.75, abs(scrolledDown - ls) < 0.75 {
                return
            }
            lastReportedPull = pullPastTop
            lastReportedScrolled = scrolledDown
            onMetrics(pullPastTop, scrolledDown)
        }

        /// First `UIScrollView` walking toward the root — SwiftUI’s vertical list for this `ScrollView`. Nested horizontal strips are descendants, not ancestors.
        private static func findEnclosingScrollView(from view: UIView) -> UIScrollView? {
            var current: UIView? = view.superview
            while let c = current {
                if let s = c as? UIScrollView { return s }
                current = c.superview
            }
            return nil
        }

        deinit {
            observation?.invalidate()
        }
    }
}

/// Lets the list rubber-band even when content is shorter than the screen (otherwise pull-to-reveal never fires).
private struct ViewTabAlwaysBounceScrollModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.scrollBounceBehavior(.always, axes: .vertical)
        } else {
            content
        }
    }
}

private extension String {
    /// Best-effort plain text for matching user searches against stored rich text.
    var viewTabPlainTextFromRich: String {
        replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct ViewTabSearchBarMaxYPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ViewTab: View {
    @ObservedObject var firestoreManager:FirestoreManager
    
    @State private var selectedTimeFrame: String = "All" // Default to "Day"
    @AppStorage(ViewNotesSortOption.appStorageKey) private var sortOptionRaw: String = ViewNotesSortOption.boosted.rawValue
    @AppStorage(ViewNotesIncludeSharedPreference.appStorageKey) private var includeSharedNotesInView: Bool = true
    @AppStorage(ViewNotesIncludeCollectionsPreference.appStorageKey) private var groupCollectionsInView: Bool = true
    private var notesSortMode: ViewNotesSortOption {
        ViewNotesSortOption(rawValue: sortOptionRaw) ?? .boosted
    }
    private var notesSortBinding: Binding<ViewNotesSortOption> {
        Binding(
            get: { ViewNotesSortOption(rawValue: sortOptionRaw) ?? .boosted },
            set: { sortOptionRaw = $0.rawValue }
        )
    }
    var onSwipeToAdd: () -> Void = {}
    @Binding var selectedDetailEntry: NoteEntry?
    @Binding var isShowingDetail: Bool
    @Binding var notesAddedCount: Int
    @Binding var selectedAppTab: AppTab
    @Binding var selectedAddTab: Tab
    @Binding var openDraftRequestId: UUID?
    @EnvironmentObject private var draftStore: NoteDraftStore
    @AppStorage(CategoryStore.customCategoryDefaultsKey) private var customCategoryName: String = ""
    private var categories: [String] { CategoryStore.viewCategories(custom: customCategoryName) }
    let placeholderText = "Add more notes here"
    let minCardsToShow = 3
    private let viewTabSearchOverscrollRevealPt: CGFloat = 28
    private let viewTabSearchDebounceMs: Int = 180
    /// Cover images to prefetch globally (most recently created visible notes).
    private let viewTabRecentCoverPrefetchCount = 50
    /// Cover images to prefetch at the start of each View category row (matches carousel order).
    private let viewTabCategoryHeadCoverPrefetchCount = 10

    private var viewTabSearchQueryTrimmed: String {
        viewTabSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isViewTabSearchBarShown: Bool {
        isViewTabSearchRevealed || !viewTabSearchQueryTrimmed.isEmpty || isViewTabSearchFocused
    }

    /// When searching, hide category rows that have no matching notes.
    private var viewTabCategoriesForDisplay: [String] {
        if viewTabSearchQueryTrimmed.isEmpty { return categories }
        return categories.filter { !((categorizedEntries[$0] ?? []).isEmpty) }
    }
    @AppStorage("signIn") var isSignIn: Bool = false
    @State private var showViewTabOnboarding: Bool = false
    @AppStorage("viewOnboardingCompleted") var hasCompletedViewOnboarding: Bool = false

    @State private var viewTabSearchText: String = ""
    @State private var isViewTabSearchRevealed: Bool = false
    @State private var viewTabSemanticScoresByNoteId: [String: Double] = [:]
    @State private var viewTabSearchSuggestions: [ViewTabSearchSuggestion] = []
    @State private var viewTabSearchDebounceWorkItem: DispatchWorkItem?
    @State private var viewTabCanRevealSearchAfterTopLanding: Bool = false
    @FocusState private var isViewTabSearchFocused: Bool

    @State var isSavedShortlist = false
    @State var showNameChange = false
    @State var showSelectView = false
    @State var showsuccess = false
    @State var name = ""
    
    
    @State var errorMessage:AppError? = nil
    @State private var categorizedEntries: [String: [NoteEntry]] = [:]
    
    @State var selectedNote:NoteEntry? = nil

    private struct ViewTabSearchSuggestion: Identifiable {
        enum Kind {
            case query(String)
            case note(NoteEntry)
        }
        let id: String
        let kind: Kind
        let title: String
        let subtitle: String?
    }

    var body: some View {
        rootContent
    }

    private var rootContent: some View {
        NavigationView {
            VStack(spacing: 0) {
                headerSection
                notesContentSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.white)
            .navigationBarHidden(true)
        }
        .onChange(of: isShowingDetail) { newValue in
            if !newValue {
                selectedDetailEntry = nil
            }
        }
//            .sheet(item: $selectedNote, content: { note in
//                ShortListsAddSheetView(shortlistName: $name) { new in
//                    showSelectView.toggle()
//                    if new {
//                        withAnimation {
//                            isSavedShortlist = false
//                            name = ""
//                            shortlist.removeAll()
//                            shortlist.append(note)
//                            selectedNote = nil
//                        }
//                    } else {
//                        withAnimation {
//                            shortlist.append(note)
//                            selectedNote = nil
//                            let ids = shortlist.map { $0.id ?? ""}
//                            firestoreManager.updateIdsFromShortList(name: name, ids: ids,note:note,isAdd: true)
//                        }
//                    }
//                }
//            })
            .sheet(isPresented: $showNameChange) {
                AddShortListNameView(
                    existingCollectionNames: firestoreManager.allFolders.compactMap(\.id).filter { !$0.isEmpty },
                    onSelectExisting: { collectionName in
                        showNameChange = false
                        let err = firestoreManager.appendEntriesToShortList(collectionName: collectionName, entriesToAdd: firestoreManager.shortlist)
                        if err.isEmpty {
                            name = ""
                            isSavedShortlist = false
                            firestoreManager.shortlist.removeAll()
                            showsuccess = true
                        } else {
                            errorMessage = AppError(errorMessage: err)
                        }
                    },
                    onTapSave: { text in
                        let ids = firestoreManager.shortlist.map { $0.id ?? "" }
                        let err = firestoreManager.createShortList(name: text, ids: ids, userId: firestoreManager.userId)
                        if err.isEmpty {
                            showNameChange = false
                            name = ""
                            isSavedShortlist = false
                            firestoreManager.shortlist.removeAll()
                            showsuccess = true
                        } else {
                            errorMessage = AppError(errorMessage: err)
                        }
                    }
                )
            }
            .sheet(item: $errorMessage, content: { message in
                AppErrorView(errorName: $errorMessage)
            })
            .sheet(isPresented: $showsuccess, content: {
                AppSuccessView(isShow: $showsuccess)
            })
            .gesture(
                DragGesture().onEnded { value in
                    if value.translation.width > 100 {
                        onSwipeToAdd()
                    }
                }
            )
            .onAppear {
                draftStore.reloadFromDisk()
                print("test")
                rebuildCategoryBuckets(from: firestoreManager.entries)
                        if !isSignIn { // Assuming onboarding should show only when user is signed in
                            return
                        }
                        if !hasCompletedViewOnboarding {
                            showViewTabOnboarding = true
                        }
                    
                if let userId = Auth.auth().currentUser?.uid {
                    firestoreManager.fetchData(for: userId)
//                    shortlist = firestoreManager.allFolders.last?.entries ?? []
//                    name = firestoreManager.allFolders.last?.id ?? ""
//                    isSavedShortlist = !shortlist.isEmpty
                    print("auth")
                } else {
                    print("No user logged in")
                    // Handle the case where there is no logged-in user
//                    isSignIn = false
                    print("updated")
                }
            }
            .onChange(of: firestoreManager.entries) { newEntries in
                rebuildCategoryBuckets(from: newEntries)
            }
            .onChange(of: selectedTimeFrame) { _ in
                rebuildCategoryBuckets(from: firestoreManager.entries)
            }
            .onChange(of: sortOptionRaw) { _ in
                rebuildCategoryBuckets(from: firestoreManager.entries)
            }
            .onChange(of: includeSharedNotesInView) { _ in
                rebuildCategoryBuckets(from: firestoreManager.entries)
            }
            .onChange(of: viewTabSearchText) { _ in
                scheduleViewTabSearchRefresh()
            }
            .onChange(of: firestoreManager.allFolders) { newFolders in
                prefetchImages(from: newFolders)
            }
           
            .fullScreenCover(isPresented: $showViewTabOnboarding) {
                OnboardingViewTab(hasCompletedViewOnboarding: $hasCompletedViewOnboarding)
            }
    }

    private var headerSection: some View {
        TabHeaderView(
            selectedTab: .constant(.add),
            notesAddedCount: $notesAddedCount,
            showDraftsTab: false,
            isViewNotesScreen: true,
            showsBack: isShowingDetail,
            onBack: {
                isShowingDetail = false
                selectedDetailEntry = nil
            },
            onSwitchToView: {},
            onSwitchToAdd: {
                selectedAddTab = .add
                selectedAppTab = .add
            },
            viewNotesSort: notesSortBinding
        )
    }

    @ViewBuilder
    private var searchBarSection: some View {
        if isViewTabSearchBarShown {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Color.black.opacity(0.45))
                    TextField("Search your notes", text: $viewTabSearchText)
                        .focused($isViewTabSearchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 16))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color(red: 0.96, green: 0.96, blue: 0.96))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if isViewTabSearchFocused && !viewTabSearchSuggestions.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(viewTabSearchSuggestions) { suggestion in
                            Button(action: {
                                switch suggestion.kind {
                                case .query(let q):
                                    viewTabSearchText = q
                                case .note(let note):
                                    viewTabSearchText = suggestion.title
                                    selectedDetailEntry = note
                                    isShowingDetail = true
                                    isViewTabSearchFocused = false
                                }
                            }) {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: suggestionIcon(for: suggestion))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(Color.black.opacity(0.55))
                                        .frame(width: 16, height: 16)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(suggestion.title)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.black)
                                            .lineLimit(1)
                                        if let subtitle = suggestion.subtitle, !subtitle.isEmpty {
                                            Text(subtitle)
                                                .font(.system(size: 12))
                                                .foregroundColor(Color.black.opacity(0.55))
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(Color(red: 1, green: 1, blue: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ViewTabSearchBarMaxYPreferenceKey.self,
                        value: proxy.frame(in: .named("ViewTabScrollSpace")).maxY
                    )
                }
            )
        }
    }

    private var notesContentSection: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    searchBarSection
                    TimeFrameSelectionView(selectedTimeFrame: $selectedTimeFrame)

                    VStack(alignment: .leading, spacing: 15) {
                        if viewTabSearchQueryTrimmed.isEmpty, !firestoreManager.shortlist.isEmpty {
                            ShortlistView(shortlist: $firestoreManager.shortlist, isSavedShortList: $isSavedShortlist, name: $name, showNameChange: $showNameChange) {
                                let ids = firestoreManager.shortlist.map { $0.id ?? "" }
                                let err = firestoreManager.createShortList(name: name, ids: ids, userId: firestoreManager.userId)
                                if err.isEmpty {
                                    name = ""
                                    isSavedShortlist = false
                                    firestoreManager.shortlist.removeAll()
                                    showsuccess.toggle()
                                } else {
                                    errorMessage = AppError(errorMessage: err)
                                }
                            }
                        }

                        ForEach(viewTabCategoriesForDisplay, id: \.self) { category in
                            let filteredEntries = categorizedEntries[category] ?? []
                            CategoryView(
                                category: category,
                                entries: filteredEntries,
                                entriesSortMode: notesSortMode,
                                groupCollectionsInView: groupCollectionsInView,
                                showPlaceholders: !firestoreManager.userHasEntries && viewTabSearchQueryTrimmed.isEmpty,
                                shortlist: $firestoreManager.shortlist,
                                firestoreManager: firestoreManager,
                                onSelectEntry: { entry in
                                    selectedDetailEntry = entry
                                    isShowingDetail = true
                                }
                            ) { entry in
                                withAnimation {
                                    if let index = firestoreManager.shortlist.firstIndex(where: { $0.id == entry.id }) {
                                        firestoreManager.shortlist.remove(at: index)
                                        if firestoreManager.shortlist.isEmpty {
                                            name = ""
                                            isSavedShortlist = false
                                        }
                                    } else {
                                        firestoreManager.shortlist.append(entry)
                                    }
                                }
                            }
                        }

                        if !viewTabSearchQueryTrimmed.isEmpty,
                           viewTabCategoriesForDisplay.isEmpty,
                           firestoreManager.userHasEntries {
                            Text("No notes match your search.")
                                .font(.subheadline)
                                .foregroundColor(Color.black.opacity(0.45))
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 28)
                        }
                    }
                    .padding(.bottom, 8)

                    // In-scroll probe: must stay inside the scroll content so `superview` walk finds this vertical `UIScrollView`.
                    ViewTabScrollPullReader { pullPastTop, scrolledDown in
                        let atTopWithoutPull = scrolledDown < 10 && pullPastTop < 2
                        if atTopWithoutPull {
                            viewTabCanRevealSearchAfterTopLanding = true
                        }

                        if !isViewTabSearchRevealed,
                           (viewTabCanRevealSearchAfterTopLanding || scrolledDown < 6),
                           pullPastTop > viewTabSearchOverscrollRevealPt {
                            isViewTabSearchRevealed = true
                            viewTabCanRevealSearchAfterTopLanding = false
                        }
                    }
                    .frame(height: 1)
                    .frame(maxWidth: .infinity)
                }
            }
            .modifier(ViewTabAlwaysBounceScrollModifier())
            .coordinateSpace(name: "ViewTabScrollSpace")
            .onPreferenceChange(ViewTabSearchBarMaxYPreferenceKey.self) { searchBarMaxY in
                guard searchBarMaxY.isFinite else { return }
                // Out of viewport above top edge -> deactivate search and fully hide.
                if searchBarMaxY < -2 {
                    if isViewTabSearchFocused || !viewTabSearchQueryTrimmed.isEmpty {
                        deactivateViewTabSearch()
                    }
                    if isViewTabSearchRevealed {
                        isViewTabSearchRevealed = false
                        viewTabCanRevealSearchAfterTopLanding = false
                    }
                }
            }

            NavigationLink(
                destination: Group {
                    if let entry = selectedDetailEntry {
                        NoteDetailView(entry: entry, onEditRequested: handleEditRequested(from:))
                            .navigationBarHidden(true)
                    } else {
                        EmptyView()
                    }
                },
                isActive: $isShowingDetail
            ) {
                EmptyView()
            }
            .hidden()
        }
    }

    private func prefetchImages(from folders: [ShortListItem]) {
        var urls: [URL] = []
        let allEntries = folders.flatMap { $0.entries ?? [] }
        let recent = allEntries.sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
        for entry in recent.prefix(viewTabRecentCoverPrefetchCount) {
            if let url = ImageLocalStore.coverPhotoURL(for: entry) { urls.append(url) }
        }
        for folder in folders {
            let ordered = firestoreManager.resolvedOrderedNotes(for: folder, sortMode: notesSortMode)
            for entry in ordered.prefix(viewTabCategoryHeadCoverPrefetchCount) {
                if let url = ImageLocalStore.coverPhotoURL(for: entry) { urls.append(url) }
            }
        }
        ImageLocalStore.shared.prefetch(urls: urls)
    }

    private func prefetchViewTabCoverImages(visibleEntries: [NoteEntry], categorized: [String: [NoteEntry]]) {
        var urls: [URL] = []
        let recent = visibleEntries.sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
        for entry in recent.prefix(viewTabRecentCoverPrefetchCount) {
            if let url = ImageLocalStore.coverPhotoURL(for: entry) { urls.append(url) }
        }
        for category in categories {
            guard let row = categorized[category] else { continue }
            for entry in row.prefix(viewTabCategoryHeadCoverPrefetchCount) {
                if let url = ImageLocalStore.coverPhotoURL(for: entry) { urls.append(url) }
            }
        }
        ImageLocalStore.shared.prefetch(urls: urls)
    }

    private func rebuildCategoryBuckets(from entries: [NoteEntry]) {
        let inTimeframe = entries.filter(isEntryWithinTimeFrame)
        let visible = includeSharedNotesInView ? inTimeframe : inTimeframe.filter { !$0.isImportedSharedNote }
        let queryRaw = viewTabSearchQueryTrimmed
        let queryLower = queryRaw.lowercased()
        let searchResult: ([NoteEntry], [String: Double]) = {
            guard !queryLower.isEmpty else { return (visible, [:]) }
            return semanticSearchResults(for: visible, queryRaw: queryRaw, normalizedQuery: queryLower)
        }()
        let searchFiltered = searchResult.0
        viewTabSemanticScoresByNoteId = searchResult.1
        let sortedByCategory: [String: [NoteEntry]] = Dictionary(grouping: searchFiltered, by: {
            CategoryStore.viewSectionKey(forStoredCategory: $0.selectedButton, customCategoryStored: customCategoryName)
        }).mapValues { categoryEntries in
            relevanceSortedEntries(categoryEntries, mode: notesSortMode)
        }
        withAnimation(CarouselDeleteLayoutAnimation.deleteReflowSpring) {
            categorizedEntries = sortedByCategory
        }
        viewTabSearchSuggestions = makeViewTabSearchSuggestions(
            query: queryLower,
            visibleEntries: visible,
            categorized: sortedByCategory
        )
        prefetchViewTabCoverImages(visibleEntries: visible, categorized: sortedByCategory)
    }

    private func scheduleViewTabSearchRefresh() {
        viewTabSearchDebounceWorkItem?.cancel()
        let work = DispatchWorkItem { [entries = firestoreManager.entries] in
            rebuildCategoryBuckets(from: entries)
        }
        viewTabSearchDebounceWorkItem = work
        let delay = DispatchTimeInterval.milliseconds(viewTabSearchDebounceMs)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func deactivateViewTabSearch() {
        isViewTabSearchFocused = false
        if !viewTabSearchText.isEmpty {
            viewTabSearchText = ""
        }
        viewTabSearchSuggestions = []
        viewTabSearchDebounceWorkItem?.cancel()
    }

    private func makeViewTabSearchSuggestions(
        query: String,
        visibleEntries: [NoteEntry],
        categorized: [String: [NoteEntry]]
    ) -> [ViewTabSearchSuggestion] {
        guard !query.isEmpty else { return [] }

        var queryCandidates: [String: Int] = [:]
        for entry in visibleEntries.prefix(250) {
            for token in semanticTokens(from: viewTabNoteSearchHaystack(entry))
            where token.hasPrefix(query) && token.count >= max(3, query.count) {
                queryCandidates[token, default: 0] += 1
            }
        }

        let querySuggestions = queryCandidates
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(3)
            .map { token in
                ViewTabSearchSuggestion(
                    id: "query-\(token.key)",
                    kind: .query(token.key),
                    title: token.key.capitalized,
                    subtitle: "Suggested keyword"
                )
            }

        let topNotes = categorized.values
            .flatMap { $0 }
            .prefix(3)
            .map { entry in
                let title = entry.field1.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayTitle = title.isEmpty ? "Untitled note" : title
                let category = CategoryStore.viewSectionKey(forStoredCategory: entry.selectedButton, customCategoryStored: customCategoryName)
                return ViewTabSearchSuggestion(
                    id: "note-\(entry.id ?? UUID().uuidString)",
                    kind: .note(entry),
                    title: displayTitle,
                    subtitle: category
                )
            }

        return Array(querySuggestions + topNotes)
    }

    private func relevanceSortedEntries(_ entries: [NoteEntry], mode: ViewNotesSortOption) -> [NoteEntry] {
        let fallbackSorted = sortedNoteEntries(entries, mode: mode)
        let fallbackRank = Dictionary(uniqueKeysWithValues: fallbackSorted.enumerated().map { ($0.element.id ?? UUID().uuidString, $0.offset) })
        return entries.sorted { lhs, rhs in
            let lhsKey = lhs.id ?? ""
            let rhsKey = rhs.id ?? ""
            let lhsScore = viewTabSemanticScoresByNoteId[lhsKey] ?? 0
            let rhsScore = viewTabSemanticScoresByNoteId[rhsKey] ?? 0
            if abs(lhsScore - rhsScore) > 0.0001 { return lhsScore > rhsScore }
            return (fallbackRank[lhsKey] ?? .max) < (fallbackRank[rhsKey] ?? .max)
        }
    }

    private func semanticSearchResults(
        for entries: [NoteEntry],
        queryRaw: String,
        normalizedQuery: String
    ) -> ([NoteEntry], [String: Double]) {
        _ = queryRaw // Lexical-only path for responsiveness.
        let rawQueryTokens = semanticTokens(from: normalizedQuery)
        let expandedQueryTokens = expandedSearchTokens(rawQueryTokens)

        var scoredBase: [(entry: NoteEntry, score: Double)] = []
        scoredBase.reserveCapacity(min(entries.count, 256))

        for entry in entries {
            let haystack = viewTabNoteSearchHaystack(entry)
            let containsExact = haystack.contains(normalizedQuery)
            let noteTokens = semanticTokens(from: haystack)
            let overlap = tokenOverlapScore(queryTokens: expandedQueryTokens, noteTokens: noteTokens)
            let prefixOverlap = prefixOverlapScore(queryTokens: expandedQueryTokens, noteTokens: noteTokens)
            let baseScore = (containsExact ? 1.0 : 0.0) + (0.85 * overlap) + (0.30 * prefixOverlap)

            let passesBaseGate = containsExact || overlap >= 0.34 || prefixOverlap >= 0.50 || baseScore >= 0.45
            if passesBaseGate {
                scoredBase.append((entry, baseScore))
            }
        }

        if scoredBase.isEmpty { return ([], [:]) }

        scoredBase.sort { $0.score > $1.score }
        var scores: [String: Double] = [:]
        var results: [NoteEntry] = []
        results.reserveCapacity(scoredBase.count)

        for candidate in scoredBase {
            let entry = candidate.entry
            let finalScore = candidate.score
            if let id = entry.id, !id.isEmpty {
                scores[id] = finalScore
            }
            results.append(entry)
        }

        return (results, scores)
    }

    private func semanticTokens(from text: String) -> Set<String> {
        Set(
            text.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .map(normalizedSearchToken)
                .filter { $0.count > 1 }
        )
    }

    private func normalizedSearchToken(_ token: String) -> String {
        var t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > 4 && t.hasSuffix("ing") { t.removeLast(3) }
        if t.count > 3 && t.hasSuffix("es") { t.removeLast(2) }
        else if t.count > 2 && t.hasSuffix("s") { t.removeLast(1) }
        return t
    }

    private func expandedSearchTokens(_ tokens: Set<String>) -> Set<String> {
        guard !tokens.isEmpty else { return [] }
        var expanded = tokens
        for token in tokens {
            for synonym in searchSemanticSynonyms[token] ?? [] {
                expanded.insert(synonym)
            }
        }
        return expanded
    }

    private var searchSemanticSynonyms: [String: Set<String>] {
        [
            "food": ["recipe", "cook", "meal", "dish", "kitchen"],
            "recipe": ["food", "cook", "meal", "dish", "kitchen"],
            "meal": ["food", "recipe", "dish"],
            "cook": ["food", "recipe", "kitchen", "meal"],
            "restaurant": ["food", "dinner", "lunch", "meal"],
            "health": ["fitness", "wellness", "habit"],
            "workout": ["fitness", "exercise", "health", "training"],
            "trip": ["travel", "journey", "vacation", "holiday"],
            "travel": ["trip", "journey", "vacation", "flight"],
            "idea": ["brainstorm", "concept", "thought", "plan"],
            "business": ["startup", "company", "work", "project"],
        ]
    }

    private func tokenOverlapScore(queryTokens: Set<String>, noteTokens: Set<String>) -> Double {
        guard !queryTokens.isEmpty else { return 0 }
        guard !noteTokens.isEmpty else { return 0 }
        let overlap = queryTokens.intersection(noteTokens).count
        return Double(overlap) / Double(queryTokens.count)
    }

    private func prefixOverlapScore(queryTokens: Set<String>, noteTokens: Set<String>) -> Double {
        guard !queryTokens.isEmpty else { return 0 }
        let prefixMatches = queryTokens.filter { q in
            noteTokens.contains(where: { $0.hasPrefix(q) || q.hasPrefix($0) })
        }.count
        return Double(prefixMatches) / Double(queryTokens.count)
    }

    private func suggestionIcon(for suggestion: ViewTabSearchSuggestion) -> String {
        switch suggestion.kind {
        case .query:
            return "text.magnifyingglass"
        case .note:
            return "note.text"
        }
    }

    private func viewTabNoteSearchHaystack(_ entry: NoteEntry) -> String {
        var fragments: [String] = []
        fragments.append(entry.field1)
        if let rt = entry.field1RichText, !rt.isEmpty {
            fragments.append(rt.viewTabPlainTextFromRich)
        }
        fragments.append(contentsOf: entry.resolvedContactNames())
        fragments.append(contentsOf: entry.resolvedSavedCollectionTitles())
        if let t = entry.linkTitle, !t.isEmpty { fragments.append(t) }
        if let u = entry.linkURL, !u.isEmpty { fragments.append(u) }
        if let d = entry.linkDescription, !d.isEmpty { fragments.append(d) }
        if let links = entry.links {
            for link in links {
                fragments.append(link.title)
                fragments.append(link.url)
            }
        }
        return fragments.joined(separator: "\n").lowercased()
    }

    private func handleEditRequested(from note: NoteEntry) {
        guard let draft = draftStore.upsertEditDraft(from: note) else { return }
        openDraftRequestId = draft.id
        selectedAddTab = .add
        selectedAppTab = .add
        isShowingDetail = false
        selectedDetailEntry = nil
    }

    func isEntryWithinTimeFrame(_ entry: NoteEntry) -> Bool {
        let entryDate = entry.createdAt.dateValue()
        let calendar = Calendar.current
        let currentDate = Date()

        switch selectedTimeFrame {
        case "All":
            let allTime = calendar.date(byAdding: .day, value: -1000, to: currentDate)!
            return entryDate >= allTime && entryDate <= currentDate
        case "Today":
            let twentyFourHoursAgo = calendar.date(byAdding: .hour, value: -24, to: currentDate)!
            return entryDate >= twentyFourHoursAgo && entryDate <= currentDate
        case "1 Week":
            let oneWeekAgo = calendar.date(byAdding: .day, value: -7, to: currentDate)!
            return entryDate >= oneWeekAgo && entryDate <= currentDate
        case "1 Month":
            let oneMonthAgo = calendar.date(byAdding: .day, value: -31, to: currentDate)!
            return entryDate >= oneMonthAgo && entryDate <= currentDate
        case "1 Year":
            let oneYearAgo = calendar.date(byAdding: .day, value: -365, to: currentDate)!
            return entryDate >= oneYearAgo && entryDate <= currentDate
        default:
            return false
        }
    }
    
  

}

/// Horizontal `ScrollView` otherwise clips subviews a hair on the top/bottom (rims, shadows). iOS 17+.
private struct ViewTabLoosenHorizontalScrollClipping: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.scrollClipDisabled(true)
        } else {
            content
        }
    }
}

private extension View {
    func viewTabLoosenHorizontalScrollClipping() -> some View {
        modifier(ViewTabLoosenHorizontalScrollClipping())
    }
}

private enum TimeFrameSelectionHaptics {
    private static let impact = UIImpactFeedbackGenerator(style: .light)

    static func selectionChanged() {
        impact.prepare()
        impact.impactOccurred()
    }
}

struct TimeFrameSelectionView: View {
    @Binding var selectedTimeFrame: String
    let timeFrames = ["All", "Today", "1 Week", "1 Month", "1 Year"]

    var body: some View {
          VStack(alignment: .leading) { // Alignment set to leading
              Text("**Show entries from:**")
                  .font(.system(size: 18))
                  .frame(maxWidth: .infinity, alignment: .leading) // Text frame stretches full width, text aligned to leading
                  .padding(.leading, 4) // Match this padding with the CategoryView's leading padding

              ScrollView(.horizontal, showsIndicators: false) {
                  HStack(alignment: .center, spacing: 10) {
                      ForEach(timeFrames, id: \.self) { timeFrame in
                          Button(action: {
                              if selectedTimeFrame != timeFrame {
                                  TimeFrameSelectionHaptics.selectionChanged()
                              }
                              selectedTimeFrame = timeFrame
                          }) {
                              Text(timeFrame)
                                  .font(.system(size: 10))
                                  .lineLimit(1)
                                  .multilineTextAlignment(.center)
                                  .fixedSize(horizontal: true, vertical: false)
                                  .foregroundColor(selectedTimeFrame == timeFrame ? .white : .black)
                                  .padding(.vertical, 10)
                                  .padding(.horizontal, 14)
                                  .background(selectedTimeFrame == timeFrame ? Color.black : Color.white)
                                  .clipShape(Capsule())
                                  .overlay(
                                      Capsule()
                                          .stroke(
                                              selectedTimeFrame == timeFrame
                                                  ? Color.white.opacity(0.22)
                                                  : Color.black.opacity(0.12),
                                              lineWidth: 1
                                          )
                                  )
                                  .premiumPillDropShadow(darkFill: selectedTimeFrame == timeFrame)
                          }
                          .buttonStyle(.plain)
                      }
                  }
                  .padding(.trailing, 2)
                  .padding(.vertical, 2)
              }
              .viewTabLoosenHorizontalScrollClipping()
              .padding(.top, 4)
              // Extra bottom inset avoids overlap with white category cards below.
              .padding(.bottom, 6)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(.horizontal, 10)
      }
}

struct CategoryView: View {
    var category: String
    var entries: [NoteEntry]
    /// Boosted vs chronological — defines both carousel order and which in-category note “leads” a collection stack.
    var entriesSortMode: ViewNotesSortOption
    /// When false, notes with the same `collectionName` are listed as separate cards instead of one stack.
    var groupCollectionsInView: Bool = true
    var showPlaceholders: Bool
    @Binding var shortlist: [NoteEntry]
    @ObservedObject var firestoreManager: FirestoreManager
    var onSelectEntry: (NoteEntry) -> Void
    let minCardsToShow = 3
    
    var onUpdateShortList:((NoteEntry) -> ())
    
    @State private var expandedCollectionNames: Set<String> = []
    @EnvironmentObject private var carouselDeleteMode: CarouselDeleteModeStore
    /// Finger-down highlight for carousel long-press (matches “hold” affordance).
    @State private var pressingVisualKey: String?

    private var carouselItems: [ViewTabCarouselItem] {
        viewTabCarouselItems(from: entries, mode: entriesSortMode, groupCollections: groupCollectionsInView)
    }

    private var collectionCountsByNormalizedTitle: [String: Int] {
        var buckets: [String: Set<String>] = [:]
        for entry in entries {
            let entryId = entry.id ?? UUID().uuidString
            for raw in entry.resolvedSavedCollectionTitles() {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let key = NoteEntry.normalizedSavedCollectionKey(trimmed)
                buckets[key, default: []].insert(entryId)
            }
        }
        return buckets.mapValues { $0.count }
    }

    private func collectionIconVariant(for entry: NoteEntry) -> CollectionIconBadge.Variant {
        let titles = entry.resolvedSavedCollectionTitles()
        guard !titles.isEmpty else { return .singleCard }
        for raw in titles {
            let key = NoteEntry.normalizedSavedCollectionKey(raw)
            if (collectionCountsByNormalizedTitle[key] ?? 0) > 1 {
                return .multipleCards
            }
        }
        return .singleCard
    }

    private var hasCarouselContent: Bool {
        !entries.isEmpty || showPlaceholders
    }

    var body: some View {
        categoryChrome
            .onChange(of: entriesSignature) { _ in
                pruneExpandedCollections()
                // Intentionally do not end delete mode here — a delete changes the signature; Xs stay until another long-press toggles.
                pressingVisualKey = nil
            }
            .onChange(of: groupCollectionsInView) { newValue in
                if !newValue { expandedCollectionNames.removeAll() }
                carouselDeleteMode.deactivate()
                pressingVisualKey = nil
            }
    }

    private var entriesSignature: String {
        entries.map { $0.id ?? "" }.joined(separator: "|")
    }

    private var categoryChrome: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("| \(category)")
                .font(.headline)
                .padding([.leading, .top])
                .padding(.bottom, 1)

            if hasCarouselContent {
                horizontalCarousel
                    .padding(.top, 10)
            } else {
                Color.clear
                    .frame(height: 18)
            }
        }
        .padding(.bottom, 4)
        .background(Color(red: 1, green: 1, blue: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var horizontalCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(carouselItems) { item in
                    carouselCell(for: item)
                }
                if showPlaceholders {
                    placeholderCards
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 6)
            .padding([.leading, .top, .bottom])
            .background(HorizontalScrollDelaysContentTouchesFix())
        }
        .viewTabLoosenHorizontalScrollClipping()
    }

    private func completeCarouselDeleteModeLongPress() {
        carouselDeleteMode.toggleWithHaptics()
        pressingVisualKey = nil
    }

    @ViewBuilder
    private func carouselCell(for item: ViewTabCarouselItem) -> some View {
        switch item {
        case .single(let entry):
            let pressKey = entry.carouselLongPressVisualKey
            StoryCard(
                entry: entry,
                isFavorited: shortlist.contains { $0.id == entry.id },
                onFavorite: { onUpdateShortList(entry) },
                collectionIconVariant: collectionIconVariant(for: entry)
            )
            .scaleEffect(pressingVisualKey == pressKey ? 0.97 : 1)
            .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == pressKey)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !carouselDeleteMode.isActive else { return }
                onSelectEntry(entry)
            }
            .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                firestoreManager.deleteNoteEntry(entry)
            }
            .onLongPressGesture(
                minimumDuration: 1.0,
                maximumDistance: 160,
                pressing: { pressing in
                    withAnimation(.easeInOut(duration: 0.12)) {
                        pressingVisualKey = pressing ? pressKey : nil
                    }
                },
                perform: { completeCarouselDeleteModeLongPress() }
            )

        case .collectionGroup(let collectionName, let groupEntries):
            if expandedCollectionNames.contains(collectionName) {
                expandedCollectionCluster(collectionName: collectionName, groupEntries: groupEntries)
            } else {
                let collKey = "coll:\(NoteEntry.normalizedSavedCollectionKey(collectionName))"
                CollectionStackCard(
                    collectionName: collectionName,
                    groupEntries: groupEntries,
                    isEntryFavorited: { entry in shortlist.contains { $0.id == entry.id } },
                    onFavoriteEntry: onUpdateShortList,
                    onTap: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            _ = expandedCollectionNames.insert(collectionName)
                        }
                    },
                    blockPrimaryTap: carouselDeleteMode.isActive
                )
                .scaleEffect(pressingVisualKey == collKey ? 0.97 : 1)
                .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == collKey)
                .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                    firestoreManager.deleteUserSavedCollectionNamed(collectionName)
                }
                .onLongPressGesture(
                    minimumDuration: 1.0,
                    maximumDistance: 160,
                    pressing: { pressing in
                        withAnimation(.easeInOut(duration: 0.12)) {
                            pressingVisualKey = pressing ? collKey : nil
                        }
                    },
                    perform: { completeCarouselDeleteModeLongPress() }
                )
            }
        }
    }

    private var placeholderCardCount: Int {
        max(0, minCardsToShow - entries.count)
    }

    private var placeholderCards: some View {
        ForEach(0..<placeholderCardCount, id: \.self) { _ in
            VStack(spacing: 10) {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: 135, height: 80)
                    .clipped()
                    .cornerRadius(15)

                Text("Entries will show here :)")
                    .font(Font.custom("Urbanist", size: 14).weight(.bold))
                    .lineLimit(2)
                    .foregroundColor(.black)
                    .padding(.horizontal)
                    .frame(width: 134, height: 76, alignment: .topLeading)
            }
            .background(Color(red: 1, green: 1, blue: 1))
            .cornerRadius(15)
            .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
            .frame(width: 134, height: StoryCard.carouselLayoutHeight)
        }
    }

    private func pruneExpandedCollections() {
        expandedCollectionNames = expandedCollectionNames.filter { name in
            carouselItems.contains {
                if case .collectionGroup(let n, _) = $0 { return n == name }
                return false
            }
        }
    }

    @ViewBuilder
    private func expandedCollectionCluster(collectionName: String, groupEntries: [NoteEntry]) -> some View {
        let leadKey = "collLead:\(NoteEntry.normalizedSavedCollectionKey(collectionName))"
        HStack(alignment: .top, spacing: 8) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.22)) {
                    _ = expandedCollectionNames.remove(collectionName)
                }
            }) {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(Color(red: 0, green: 0, blue: 0, opacity: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Collapse \(collectionName)")

            // Full-size cover matching the collapsed stack (collection title + lead note); not a duplicate in the strip.
            StoryCard(
                entry: groupEntries[0],
                isFavorited: shortlist.contains { $0.id == groupEntries[0].id },
                onFavorite: { onUpdateShortList(groupEntries[0]) },
                titleOverride: collectionName,
                carouselLayout: .full,
                collectionIconVariant: .multipleCards
            )
            .scaleEffect(pressingVisualKey == leadKey ? 0.97 : 1)
            .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == leadKey)
            .contentShape(Rectangle())
            .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                firestoreManager.deleteUserSavedCollectionNamed(collectionName)
                _ = expandedCollectionNames.remove(collectionName)
            }
            .onLongPressGesture(
                minimumDuration: 1.0,
                maximumDistance: 160,
                pressing: { pressing in
                    withAnimation(.easeInOut(duration: 0.12)) {
                        pressingVisualKey = pressing ? leadKey : nil
                    }
                },
                perform: { completeCarouselDeleteModeLongPress() }
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    if groupEntries.count > 1 {
                        ForEach(Array(groupEntries.dropFirst())) { entry in
                            let memberKey = entry.carouselLongPressVisualKey
                            StoryCard(
                                entry: entry,
                                isFavorited: shortlist.contains { $0.id == entry.id },
                                onFavorite: { onUpdateShortList(entry) },
                                carouselLayout: .compactExpanded,
                                collectionIconVariant: .multipleCards
                            )
                            .scaleEffect(pressingVisualKey == memberKey ? 0.97 : 1)
                            .animation(.easeInOut(duration: 0.12), value: pressingVisualKey == memberKey)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard !carouselDeleteMode.isActive else { return }
                                onSelectEntry(entry)
                            }
                            .carouselCardDeleteOverlay(isActive: carouselDeleteMode.isActive) {
                                firestoreManager.deleteNoteEntry(entry)
                            }
                            .onLongPressGesture(
                                minimumDuration: 1.0,
                                maximumDistance: 160,
                                pressing: { pressing in
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        pressingVisualKey = pressing ? memberKey : nil
                                    }
                                },
                                perform: { completeCarouselDeleteModeLongPress() }
                            )
                        }
                    }
                }
                .animation(
                    CarouselDeleteLayoutAnimation.deleteReflowSpring,
                    value: groupEntries.map { $0.id ?? "" }.joined()
                )
                .padding(.top, 2)
                .padding(.bottom, 6)
                .background(HorizontalScrollDelaysContentTouchesFix())
            }
            .viewTabLoosenHorizontalScrollClipping()
        }
    }
}

struct ViewTab_Previews: PreviewProvider {
    static var previews: some View {
        ViewTab(
            firestoreManager: FirestoreManager(),
            onSwipeToAdd: {},
            selectedDetailEntry: .constant(nil),
            isShowingDetail: .constant(false),
            notesAddedCount: .constant(0),
            selectedAppTab: .constant(.view),
            selectedAddTab: .constant(.add),
            openDraftRequestId: .constant(nil)
        )
        .environmentObject(NoteDraftStore.shared)
        .environmentObject(CarouselDeleteModeStore())
    }
}


struct GorupLinkEcnt {
    let evenNAme:String
    let date:String?
}

struct ABCView: View {
    
    let event:GorupLinkEcnt
    var body: some View {
        VStack {
            Text(event.evenNAme)
            if let date = event.date {
                Text(date)
            }
            if let date = event.date {
                Text(date)
            }
            if let date = event.date {
                Text(date)
            }
            if let date = event.date {
                Text(date)
            }
        }
    }
}


struct ShortListCategoryRow:View {
    
    var url:URL
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15)
                .fill(Color(red: 1, green: 1, blue: 1))
                .shadow(radius: 5.0)
            HStack {
                LocalCachedImage(url: url) { image in
                    image.resizable()
                } placeholder: {
                    Color.gray
                }
                .aspectRatio(contentMode: .fill)
                .frame(width: 120, height: 65)
                .clipped()
                .cornerRadius(15)
                VStack {
                    Text("Clicking a saved shortlist on the shortlist tab allows you to swipe through the saved entries")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text("Clicking a saved shortlist on the shortlist tab allows you to swipe through the saved entries")
                        .font(.footnote)
                        .fontWeight(.regular)
                }
            }
        }
        .frame(height: 65)
        
    }
}

struct AppError:Identifiable {
    let id = UUID().uuidString
    let errorMessage:String
}

final class ImageLocalStore {
    /// Disk index cap — sized for “recent 50” plus per-category heads across View and Collections.
    static let shared = ImageLocalStore(maxItems: 220)

    /// Log loads slower than this (end-to-end from `image(for:)`) in Xcode / Console (`subsystem: ImageLocalStore`).
    private static let slowLoadLogThresholdSeconds: Double = 2.0

    private let log = Logger(subsystem: "ImageLocalStore", category: "photos")

    private enum DownloadKind {
        /// On-screen `LocalCachedImage` — higher URLSession priority and a separate connection pool so prefetch can’t starve it.
        case userVisible
        /// Background warm — capped connections so visible work stays responsive.
        case prefetch

        var label: String {
            switch self {
            case .userVisible: return "visible"
            case .prefetch: return "prefetch"
            }
        }
    }

    private struct Entry: Codable {
        let fileName: String
        var lastAccess: TimeInterval
    }

    private let maxItems: Int
    private let fileManager = FileManager.default
    /// Coordinates `inflight` / network starts / prefetch **scheduling** only — never perform heavy disk+decode work here or visible loads will stall.
    private let queue = DispatchQueue(label: "ImageLocalStore.coordination", qos: .utility)
    private let ioQueue = DispatchQueue(label: "ImageLocalStore.prefetchIO", qos: .utility)
    private let memoryCache = NSCache<NSString, UIImage>()
    private let indexLock = NSRecursiveLock()

    private var index: [String: Entry] = [:]
    /// One network fetch per `stableImageCacheKey`; multiple waiters share the same result.
    private var inflight: [String: [(UIImage?) -> Void]] = [:]
    /// Wall-clock start when a **new** network download was kicked off for `cacheKey` (not updated for coalesced waiters).
    private var networkStart: [String: CFAbsoluteTime] = [:]
    /// Bumped on each `prefetch` call so an older pipeline stops chaining (avoids piling work when filters / search refresh rapidly).
    private var prefetchGeneration: Int = 0
    private let prefetchStartupDelay: TimeInterval = 0.12
    private let directoryURL: URL
    private let indexURL: URL

    private lazy var interactiveSession: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 6
        c.timeoutIntervalForRequest = 45
        c.timeoutIntervalForResource = 120
        return URLSession(configuration: c)
    }()

    private lazy var prefetchSession: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 2
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 180
        return URLSession(configuration: c)
    }()

    init(maxItems: Int) {
        self.maxItems = maxItems
        memoryCache.countLimit = 180
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.directoryURL = caches.appendingPathComponent("UptoImageStore", isDirectory: true)
        self.indexURL = caches.appendingPathComponent("UptoImageStoreIndex.json")
        createDirectoryIfNeeded()
        loadIndex()
    }

    /// Best-effort URL for a stored photo string (`URL(string:)` alone often fails on minor encoding issues).
    static func urlFromPhotoString(_ raw: String) -> URL? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let u = URL(string: t) { return u }
        if let u = URL(string: t.replacingOccurrences(of: " ", with: "%20")) { return u }
        return nil
    }

    /// First remote photo used on cards and carousels (`StoryCard` cover).
    static func coverPhotoURL(for entry: NoteEntry) -> URL? {
        guard let raw = entry.resolvedPhotoURLs().first?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return urlFromPhotoString(raw)
    }

    /// Disk/memory key: Firebase Storage URLs often get a new `token=` while pointing at the same object; stripping the query keeps one cached file per photo.
    static func stableImageCacheKey(for url: URL) -> String {
        let abs = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let host = url.host?.lowercased() else {
            return NoteEntry.normalizedPhotoURLKey(abs)
        }
        let isFirebaseStorageHost =
            host.contains("firebasestorage.googleapis.com")
            || host.contains("firebasestorage.app")
        if isFirebaseStorageHost {
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
            c?.query = nil
            c?.fragment = nil
            if let s = c?.string, !s.isEmpty {
                return NoteEntry.normalizedPhotoURLKey(s)
            }
        }
        return NoteEntry.normalizedPhotoURLKey(abs)
    }

    private func keyTag(_ cacheKey: String) -> String {
        String(fileName(forStableKey: cacheKey).dropLast(4).prefix(12))
    }

    /// Host + filename only (no query) so tokens aren’t spilled into logs.
    private static func safeURLLine(_ url: URL) -> String {
        let host = url.host ?? "?"
        let tail = (url.path as NSString).lastPathComponent
        return "\(host)/\(tail)"
    }

    private func logImageResult(
        tag: String,
        url: URL,
        source: String,
        totalSeconds: Double,
        image: UIImage?,
        extra: String = ""
    ) {
        let urlLine = Self.safeURLLine(url)
        let ms = Int(totalSeconds * 1000)
        if image == nil {
            log.error("photo FAIL key=\(tag, privacy: .public) source=\(source, privacy: .public) \(ms, privacy: .public)ms url=\(urlLine, privacy: .public) \(extra, privacy: .public)")
        } else if totalSeconds >= Self.slowLoadLogThresholdSeconds {
            log.warning("photo SLOW key=\(tag, privacy: .public) source=\(source, privacy: .public) \(ms, privacy: .public)ms url=\(urlLine, privacy: .public) \(extra, privacy: .public)")
        } else {
            log.debug("photo ok key=\(tag, privacy: .public) source=\(source, privacy: .public) \(ms, privacy: .public)ms url=\(urlLine, privacy: .public)")
        }
    }

    func imageAsync(for url: URL) async -> UIImage? {
        await withCheckedContinuation { continuation in
            var resumed = false
            image(for: url) { image in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: image)
            }
        }
    }

    func image(for url: URL, completion: @escaping (UIImage?) -> Void) {
        let cacheKey = Self.stableImageCacheKey(for: url)
        let tag = keyTag(cacheKey)
        let wallStart = CFAbsoluteTimeGetCurrent()
        let memKey = cacheKey as NSString
        if let cached = memoryCache.object(forKey: memKey) {
            let elapsed = CFAbsoluteTimeGetCurrent() - wallStart
            logImageResult(tag: tag, url: url, source: "memory", totalSeconds: elapsed, image: cached)
            completion(cached)
            touch(cacheKey: cacheKey)
            return
        }

        indexLock.lock()
        let diskEntry = index[cacheKey]
        indexLock.unlock()

        if let entry = diskEntry {
            let fileURL = directoryURL.appendingPathComponent(entry.fileName)
            let diskT0 = CFAbsoluteTimeGetCurrent()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
                    self.memoryCache.setObject(image, forKey: memKey)
                    self.touch(cacheKey: cacheKey)
                    let diskMs = Int((CFAbsoluteTimeGetCurrent() - diskT0) * 1000)
                    let total = CFAbsoluteTimeGetCurrent() - wallStart
                    DispatchQueue.main.async {
                        let extra = "diskReadMs=\(diskMs)"
                        self.logImageResult(tag: tag, url: url, source: "disk", totalSeconds: total, image: image, extra: extra)
                        completion(image)
                    }
                    return
                }
                self.indexLock.lock()
                self.index.removeValue(forKey: cacheKey)
                self.persistIndexWhileLocked()
                self.indexLock.unlock()
                self.log.debug("photo stale_index key=\(tag, privacy: .public) url=\(Self.safeURLLine(url), privacy: .public)")
                self.queue.async {
                    self.downloadAndStore(url: url, kind: .userVisible) { image in
                        DispatchQueue.main.async {
                            let total = CFAbsoluteTimeGetCurrent() - wallStart
                            if let image = image {
                                self.logImageResult(tag: tag, url: url, source: "network", totalSeconds: total, image: image)
                            }
                            completion(image)
                        }
                    }
                }
            }
            return
        }

        queue.async {
            self.downloadAndStore(url: url, kind: .userVisible) { image in
                DispatchQueue.main.async {
                    let total = CFAbsoluteTimeGetCurrent() - wallStart
                    if let image = image {
                        self.logImageResult(tag: tag, url: url, source: "network", totalSeconds: total, image: image)
                    }
                    completion(image)
                }
            }
        }
    }

    func prefetch(urls: [URL]) {
        let unique = Self.uniqueURLsPreservingOrder(urls)
        prefetchGeneration += 1
        let generation = prefetchGeneration
        queue.asyncAfter(deadline: .now() + prefetchStartupDelay) { [weak self] in
            guard let self else { return }
            guard generation == self.prefetchGeneration else { return }
            self.runPrefetchStage(unique: unique, urlIndex: 0, generation: generation)
        }
    }

    private func runPrefetchStage(unique: [URL], urlIndex: Int, generation: Int) {
        guard urlIndex < unique.count, generation == prefetchGeneration else { return }
        let url = unique[urlIndex]
        let cacheKey = Self.stableImageCacheKey(for: url)
        let memKey = cacheKey as NSString

        if memoryCache.object(forKey: memKey) != nil {
            touch(cacheKey: cacheKey)
            queue.async { [weak self] in
                guard let self else { return }
                self.runPrefetchStage(unique: unique, urlIndex: urlIndex + 1, generation: generation)
            }
            return
        }

        indexLock.lock()
        let entryOpt = index[cacheKey]
        indexLock.unlock()

        if let entry = entryOpt {
            let fileURL = directoryURL.appendingPathComponent(entry.fileName)
            ioQueue.async { [weak self] in
                guard let self else { return }
                guard generation == self.prefetchGeneration else { return }
                if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
                    self.memoryCache.setObject(image, forKey: memKey)
                    self.touch(cacheKey: cacheKey)
                }
                self.queue.async { [weak self] in
                    guard let self else { return }
                    guard generation == self.prefetchGeneration else { return }
                    self.runPrefetchStage(unique: unique, urlIndex: urlIndex + 1, generation: generation)
                }
            }
            return
        }

        downloadAndStore(url: url, kind: .prefetch) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard generation == self.prefetchGeneration else { return }
                self.runPrefetchStage(unique: unique, urlIndex: urlIndex + 1, generation: generation)
            }
        }
    }

    /// Dedupes by stable cache key but keeps the **last** URL for each key so Firebase `token=` tends to be the freshest when the list mixes old + new links.
    private static func uniqueURLsPreservingOrder(_ urls: [URL]) -> [URL] {
        var lastByKey: [String: URL] = [:]
        lastByKey.reserveCapacity(urls.count)
        for url in urls {
            lastByKey[stableImageCacheKey(for: url)] = url
        }
        var seen = Set<String>()
        var out: [URL] = []
        out.reserveCapacity(lastByKey.count)
        for url in urls {
            let cacheKey = stableImageCacheKey(for: url)
            guard seen.insert(cacheKey).inserted, let best = lastByKey[cacheKey] else { continue }
            out.append(best)
        }
        return out
    }

    /// Must run on `queue` so `inflight` coalescing is safe.
    private func downloadAndStore(url: URL, kind: DownloadKind, completion: @escaping (UIImage?) -> Void) {
        let cacheKey = Self.stableImageCacheKey(for: url)
        if var waiters = inflight[cacheKey] {
            waiters.append(completion)
            inflight[cacheKey] = waiters
            let tag = keyTag(cacheKey)
            log.debug("photo coalesced key=\(tag, privacy: .public) kind=\(kind.label, privacy: .public) waiters=\(waiters.count, privacy: .public) url=\(Self.safeURLLine(url), privacy: .public)")
            return
        }
        inflight[cacheKey] = [completion]
        networkStart[cacheKey] = CFAbsoluteTimeGetCurrent()
        let tag = keyTag(cacheKey)
        log.debug("photo download_start key=\(tag, privacy: .public) kind=\(kind.label, privacy: .public) url=\(Self.safeURLLine(url), privacy: .public)")

        let session = kind == .userVisible ? interactiveSession : prefetchSession
        let timeout: TimeInterval = kind == .userVisible ? 45 : 60
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: timeout)
        request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            self.queue.async {
                self.handleDownloadResponse(
                    cacheKey: cacheKey,
                    url: url,
                    kind: kind,
                    data: data,
                    response: response,
                    attempt: 0
                )
            }
        }
        task.priority = kind == .userVisible ? URLSessionTask.highPriority : URLSessionTask.lowPriority
        task.resume()
    }

    /// Always invoked on `queue`.
    private func handleDownloadResponse(
        cacheKey: String,
        url: URL,
        kind: DownloadKind,
        data: Data?,
        response: URLResponse?,
        attempt: Int
    ) {
        let session = kind == .userVisible ? interactiveSession : prefetchSession
        let timeout: TimeInterval = kind == .userVisible ? 45 : 60

        let httpOk: Bool = {
            guard let http = response as? HTTPURLResponse else { return false }
            return (200...299).contains(http.statusCode)
        }()

        let image: UIImage? = {
            guard httpOk, let data = data, !data.isEmpty else { return nil }
            return UIImage(data: data)
        }()

        if image == nil, kind == .userVisible, attempt == 0 {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let bytes = data?.count ?? 0
            let tag = keyTag(cacheKey)
            let reason = Self.networkFailureReason(data: data, response: response)
            log.notice("photo retry key=\(tag, privacy: .public) attempt=0→1 status=\(status, privacy: .public) bytes=\(bytes, privacy: .public) why=\(reason, privacy: .public) url=\(Self.safeURLLine(url), privacy: .public)")
            var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: timeout)
            request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
            request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")
            let retry = session.dataTask(with: request) { [weak self] data, response, _ in
                guard let self else { return }
                self.queue.async {
                    self.handleDownloadResponse(
                        cacheKey: cacheKey,
                        url: url,
                        kind: kind,
                        data: data,
                        response: response,
                        attempt: 1
                    )
                }
            }
            retry.priority = URLSessionTask.highPriority
            retry.resume()
            return
        }

        func broadcast(_ image: UIImage?) {
            let netElapsed = networkStart.removeValue(forKey: cacheKey).map { CFAbsoluteTimeGetCurrent() - $0 }
            let callbacks = inflight.removeValue(forKey: cacheKey) ?? []
            if let dt = netElapsed, image != nil, dt >= Self.slowLoadLogThresholdSeconds, kind == .prefetch {
                let tag = keyTag(cacheKey)
                let ms = Int(dt * 1000)
                log.warning("photo prefetch_net_slow key=\(tag, privacy: .public) netMs=\(ms, privacy: .public) waiters=\(callbacks.count, privacy: .public) url=\(Self.safeURLLine(url), privacy: .public) attempt=\(attempt, privacy: .public)")
            }
            if image == nil, let dt = netElapsed {
                let tag = keyTag(cacheKey)
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                let bytes = data?.count ?? 0
                let reason = Self.networkFailureReason(data: data, response: response)
                log.error("photo net_fail key=\(tag, privacy: .public) kind=\(kind.label, privacy: .public) netMs=\(Int(dt * 1000), privacy: .public) status=\(status, privacy: .public) bytes=\(bytes, privacy: .public) why=\(reason, privacy: .public) attempt=\(attempt, privacy: .public) url=\(Self.safeURLLine(url), privacy: .public)")
            }
            for cb in callbacks {
                DispatchQueue.main.async {
                    cb(image)
                }
            }
        }

        guard let image = image, let data = data, !data.isEmpty else {
            broadcast(nil)
            return
        }

        let fileName = fileName(forStableKey: cacheKey)
        let fileURL = directoryURL.appendingPathComponent(fileName)
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            networkStart.removeValue(forKey: cacheKey)
            let callbacks = inflight.removeValue(forKey: cacheKey) ?? []
            let tag = keyTag(cacheKey)
            log.error("photo disk_write_fail key=\(tag, privacy: .public) err=\(String(describing: error), privacy: .public) url=\(Self.safeURLLine(url), privacy: .public)")
            for cb in callbacks {
                DispatchQueue.main.async {
                    cb(nil)
                }
            }
            return
        }

        indexLock.lock()
        index[cacheKey] = Entry(fileName: fileName, lastAccess: Date().timeIntervalSince1970)
        pruneIfNeededLocked()
        persistIndexWhileLocked()
        indexLock.unlock()
        memoryCache.setObject(image, forKey: cacheKey as NSString)
        broadcast(image)
    }

    private static func networkFailureReason(data: Data?, response: URLResponse?) -> String {
        if response == nil { return "no_response" }
        guard let http = response as? HTTPURLResponse else { return "non_http_response" }
        if !(200...299).contains(http.statusCode) { return "http_\(http.statusCode)" }
        guard let data = data else { return "nil_body" }
        if data.isEmpty { return "empty_body" }
        if UIImage(data: data) == nil { return "bytes_not_image" }
        return "unknown"
    }

    private func touch(cacheKey: String) {
        indexLock.lock()
        defer { indexLock.unlock() }
        if var entry = index[cacheKey] {
            entry.lastAccess = Date().timeIntervalSince1970
            index[cacheKey] = entry
        }
        persistIndexWhileLocked()
    }

    private func persistIndexWhileLocked() {
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func pruneIfNeededLocked() {
        guard index.count > maxItems else { return }
        let sorted = index.sorted { $0.value.lastAccess < $1.value.lastAccess }
        let overflow = sorted.prefix(index.count - maxItems)
        for (cacheKey, entry) in overflow {
            let fileURL = directoryURL.appendingPathComponent(entry.fileName)
            try? fileManager.removeItem(at: fileURL)
            index.removeValue(forKey: cacheKey)
        }
    }

    private func fileName(forStableKey stableKey: String) -> String {
        let hash = SHA256.hash(data: Data(stableKey.utf8))
        let hex = hash.map { String(format: "%02x", $0) }.joined()
        return "\(hex).img"
    }

    private func createDirectoryIfNeeded() {
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        guard let legacy = try? JSONDecoder().decode([String: Entry].self, from: data) else { return }
        var migrated: [String: Entry] = [:]
        migrated.reserveCapacity(legacy.count)
        for (rawKey, entry) in legacy {
            let newKey: String
            if let u = URL(string: rawKey) {
                newKey = Self.stableImageCacheKey(for: u)
            } else {
                newKey = NoteEntry.normalizedPhotoURLKey(rawKey)
            }
            migrated[newKey] = entry
        }
        indexLock.lock()
        index = migrated
        persistIndexWhileLocked()
        indexLock.unlock()
    }

    private func saveIndex() {
        indexLock.lock()
        defer { indexLock.unlock() }
        persistIndexWhileLocked()
    }
}

struct LocalCachedImage<Content: View, Placeholder: View>: View {
    let url: URL?
    let content: (Image) -> Content
    let placeholder: () -> Placeholder

    @State private var uiImage: UIImage?

    private var urlKey: String { url?.absoluteString ?? "" }

    init(url: URL?, @ViewBuilder content: @escaping (Image) -> Content, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let uiImage = uiImage {
                content(Image(uiImage: uiImage))
            } else {
                placeholder()
            }
        }
        .task(id: urlKey) {
            guard let url = url else {
                uiImage = nil
                return
            }
            let loaded = await ImageLocalStore.shared.imageAsync(for: url)
            guard !Task.isCancelled else { return }
            uiImage = loaded
        }
    }
}
