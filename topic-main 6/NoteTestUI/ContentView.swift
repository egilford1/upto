import SwiftUI
import UIKit

enum AppTab: Int, CaseIterable, Hashable {
    case add = 0
    case view = 1
    case collections = 2
}

extension View {
    /// Hides the root `TabView` bar until the user engages Notes (see `revealAppTabBar`).
    fileprivate func notesAppTabBarVisibility(_ revealed: Bool) -> some View {
        // Keep the modifier shape stable so toggling tab-bar visibility does not
        // replace the Notes view hierarchy and wipe local composer `@State`.
        self.toolbar(revealed ? .visible : .hidden, for: .tabBar)
    }
}

struct ContentView: View {
    @Binding var revealAppTabBar: Bool
    @Binding var selectedAppTab: AppTab
    @Binding var notesAddedCount: Int

    @EnvironmentObject var firestoreManager: FirestoreManager
    @EnvironmentObject var sharePayload: SharePayloadStore
    @EnvironmentObject var draftStore: NoteDraftStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false
    @State private var showOnboarding = false
    /// Composer (`.add`) vs local draft list (`.drafts`) inside the Add root tab.
    @Binding var selectedTab: Tab
    @Binding var openDraftRequestId: UUID?
    /// Drives the Add-tab header Done control (mirrors former keyboard-toolbar gating).
    @State private var addComposerHeaderDoneEnabled = false
    @State private var addComposerHeaderDoneTitle = "Done"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewTabHeaderSegmentFrame: CGRect = .zero
    @State private var saveToViewFlightEntry: NoteEntry?
    @State private var saveToViewFlightStartRect: CGRect = .zero
    @State private var saveToViewFlightEndRect: CGRect = .zero
    @State private var showSaveToViewFlight: Bool = false
    @State private var saveToViewFlightPrefetchedCover: UIImage?

    init(
        revealAppTabBar: Binding<Bool> = .constant(true),
        selectedAppTab: Binding<AppTab> = .constant(.add),
        notesAddedCount: Binding<Int> = .constant(0),
        selectedTab: Binding<Tab> = .constant(.add),
        openDraftRequestId: Binding<UUID?> = .constant(nil)
    ) {
        _revealAppTabBar = revealAppTabBar
        _selectedAppTab = selectedAppTab
        _notesAddedCount = notesAddedCount
        _selectedTab = selectedTab
        _openDraftRequestId = openDraftRequestId
        UISegmentedControl.appearance().selectedSegmentTintColor = .white
        UISegmentedControl.appearance().backgroundColor = .black
        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont.preferredFont(forTextStyle: .largeTitle)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor: UIColor.white], for: .normal)
    }

    var body: some View {
        NavigationView {
            ZStack {
                VStack(spacing: 0) {
                    TabHeaderView(
                        selectedTab: $selectedTab,
                        notesAddedCount: $notesAddedCount,
                        showDraftsTab: !draftStore.drafts.isEmpty,
                        isViewNotesScreen: false,
                        showsBack: false,
                        onBack: {},
                        onSwitchToView: { selectedAppTab = .view },
                        onSwitchToAdd: {},
                        viewNotesSort: .constant(.boosted),
                        addComposerDoneEnabled: addComposerHeaderDoneEnabled,
                        addComposerDoneTitle: addComposerHeaderDoneTitle,
                        onAddComposerDone: {
                            NotificationCenter.default.post(name: .addComposerHeaderDoneRequested, object: nil)
                        }
                    )

                    ZStack {
                        AddView(
                            selectedTab: $selectedTab,
                            selectedAppTab: $selectedAppTab,
                            hasCompletedOnboarding: $hasCompletedOnboarding,
                            showOnboarding: $showOnboarding,
                            openDraftRequestId: $openDraftRequestId,
                            notesAddedCount: $notesAddedCount,
                            revealAppTabBar: $revealAppTabBar,
                            headerDoneButtonEnabled: $addComposerHeaderDoneEnabled,
                            headerDoneButtonTitle: $addComposerHeaderDoneTitle,
                            onSwitchToAllNotes: { selectedAppTab = .view },
                            onNoteSavedToViewTabFlight: { entry, startRect, cover in
                                saveToViewFlightStartRect = startRect
                                saveToViewFlightEndRect = viewTabHeaderSegmentFrame
                                saveToViewFlightEntry = entry
                                saveToViewFlightPrefetchedCover = cover
                                showSaveToViewFlight = true
                            }
                        )
                        .opacity(selectedTab == .add ? 1 : 0)
                        .allowsHitTesting(selectedTab == .add)
                        .accessibilityHidden(selectedTab != .add)

                        DraftsTabView(
                            selectedTab: $selectedTab,
                            openDraftRequestId: $openDraftRequestId,
                            onSwitchToViewNotes: { selectedAppTab = .view }
                        )
                        .opacity(selectedTab == .drafts ? 1 : 0)
                        .allowsHitTesting(selectedTab == .drafts)
                        .accessibilityHidden(selectedTab != .drafts)
                    }
                    .padding(.top, selectedTab == .add ? -10 : 0)
                    .zIndex(selectedTab == .add ? 1 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Color.white)

                if showSaveToViewFlight, let entry = saveToViewFlightEntry {
                    SavedNoteToViewTabFlightOverlay(
                        entry: entry,
                        prefetchedCover: saveToViewFlightPrefetchedCover,
                        startRect: saveToViewFlightStartRect,
                        endRect: saveToViewFlightEndRect,
                        reduceMotion: reduceMotion,
                        onViewTabAbsorb: {
                            NotificationCenter.default.post(name: .viewTabHeaderSaveFlightBounce, object: nil)
                        },
                        onComplete: {
                            showSaveToViewFlight = false
                            saveToViewFlightEntry = nil
                            saveToViewFlightPrefetchedCover = nil
                        }
                    )
                    .zIndex(1000)
                }
            }
            .coordinateSpace(name: AddTabContentCoordinateSpace.name)
            .onPreferenceChange(ViewTabHeaderSegmentFrameKey.self) { viewTabHeaderSegmentFrame = $0 }
            .navigationBarHidden(true)
            .onChange(of: selectedTab) { newTab in
                if newTab != .add {
                    revealAppTabBar = true
                }
            }
            .onChange(of: draftStore.drafts.count) { count in
                if count == 0 && selectedTab == .drafts {
                    selectedTab = .add
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background {
                    NotificationCenter.default.post(name: .persistAddComposerDraftIfNeeded, object: nil)
                }
            }
            .onAppear {
                draftStore.reloadFromDisk()
                SkipNoteAutoSaveService.shared.resumeProcessingIfNeeded()
                print("ContentView appeared. hasCompletedOnboarding: \(hasCompletedOnboarding)")

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if !self.hasCompletedOnboarding {
                        print("Showing onboarding...")
                        self.showOnboarding = true
                    }
                }
                sharePayload.loadPersistedPayload()
                if sharePayload.payload != nil {
                    selectedTab = .add
                    selectedAppTab = .add
                }
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding, showOnboarding: $showOnboarding)
        }
        .onChange(of: showOnboarding) { newValue in
            print("1 showOnboarding changed to \(newValue)")
        }
        .onChange(of: sharePayload.payload) { payload in
            if payload != nil {
                selectedTab = .add
                selectedAppTab = .add
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            draftStore.reloadFromDisk()
            sharePayload.loadPersistedPayload()
            if sharePayload.payload != nil {
                selectedTab = .add
                selectedAppTab = .add
            }
        }
    }
}

private struct SharedNoteSheetItem: Identifiable {
    let id: String
}

struct AppTabView: View {
    @State private var selectedAppTab: AppTab = .add
    @State private var revealAppTabBar = false
    @State private var notesAddedCount = 0
    @StateObject private var firestoreManager = FirestoreManager()
    @ObservedObject private var sharePayloadStore = SharePayloadStore.shared
    @State private var isShowingNoteDetail = false
    @State private var noteDetailEntry: NoteEntry?
    @State private var addStackTab: Tab = .add
    @State private var openDraftRequestId: UUID?
    @State private var sharedNoteSheetItem: SharedNoteSheetItem?
    /// Full-screen overlay (tab bar stays visible in the cleared strip below).
    @State private var sharedCollectionShareId: String?
    @State private var tabBarBottomReserve: CGFloat = 83
    @StateObject private var carouselDeleteMode = CarouselDeleteModeStore()

    init() {
        // Icon colours only — do not set `UITabBarAppearance` here; that stacks an extra grey layer
        // under SwiftUI’s tab bar. Bar fill is opaque white via `.toolbarBackground` on `TabView`.
        UITabBar.appearance().tintColor = .black
        UITabBar.appearance().unselectedItemTintColor = .systemGray
    }

    /// `UITabBar` only shows SF Symbols or `UIImage`s — a SwiftUI `Canvas` in `tabItem` renders empty.
    private func collectionsTabBarUIImage() -> UIImage {
        if let custom = CollectionStackCardsGlyph.barButtonImage(pointSize: 25) {
            return custom
        }
        let symbol = UIImage(systemName: "rectangle.stack")
            ?? UIImage(systemName: "square.stack")
            ?? UIImage()
        return symbol.withRenderingMode(.alwaysTemplate)
    }

    var body: some View {
        ZStack {
            // Fills the system “shelf” between tab content and the bar when UIKit tab-bar
            // appearance isn’t customized (avoids the light grey strip from default materials).
            Color.white
                .ignoresSafeArea(edges: .bottom)

            TabView(selection: $selectedAppTab) {
                ContentView(
                    revealAppTabBar: $revealAppTabBar,
                    selectedAppTab: $selectedAppTab,
                    notesAddedCount: $notesAddedCount,
                    selectedTab: $addStackTab,
                    openDraftRequestId: $openDraftRequestId
                )
                    .environmentObject(firestoreManager)
                    .environmentObject(carouselDeleteMode)
                    .environmentObject(SharePayloadStore.shared)
                    .environmentObject(NoteDraftStore.shared)
                    .notesAppTabBarVisibility(selectedAppTab != .add || revealAppTabBar)
                    .tag(AppTab.add)
                    .tabItem {
                        Label("Add", systemImage: "square.and.pencil")
                    }

                ViewTab(
                    firestoreManager: firestoreManager,
                    onSwipeToAdd: {
                        addStackTab = .add
                        selectedAppTab = .add
                    },
                    selectedDetailEntry: $noteDetailEntry,
                    isShowingDetail: $isShowingNoteDetail,
                    notesAddedCount: $notesAddedCount,
                    selectedAppTab: $selectedAppTab,
                    selectedAddTab: $addStackTab,
                    openDraftRequestId: $openDraftRequestId
                )
                .environmentObject(firestoreManager)
                .environmentObject(carouselDeleteMode)
                .environmentObject(NoteDraftStore.shared)
                .notesAppTabBarVisibility(true)
                .tag(AppTab.view)
                .tabItem {
                    Label("View", systemImage: "note")
                }

                ShortListTabView()
                    .environmentObject(firestoreManager)
                    .environmentObject(carouselDeleteMode)
                    .notesAppTabBarVisibility(true)
                    .tag(AppTab.collections)
                    .tabItem {
                        Label {
                            Text("Collections")
                        } icon: {
                            Image(uiImage: collectionsTabBarUIImage())
                                .renderingMode(.template)
                        }
                    }
            }
            .toolbarBackground(Color.white, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarColorScheme(.light, for: .tabBar)
            .tint(.black)

            if let collId = sharedCollectionShareId {
                VStack(spacing: 0) {
                    SharedCollectionPreviewView(shareId: collId, onDismiss: {
                        sharedCollectionShareId = nil
                    })
                    .environmentObject(firestoreManager)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))

                    Color.clear
                        .frame(height: tabBarBottomReserve)
                        .allowsHitTesting(false)
                }
                .background(Color(.systemBackground))
                .zIndex(1000)
                .transition(.opacity)
                .onAppear {
                    refreshTabBarBottomReserve()
                }
            }
        }
        .onAppear {
            firestoreManager.fetchData(for: firestoreManager.userId)
            refreshTabBarBottomReserve()
        }
        .onChange(of: selectedAppTab) { newTab in
            if newTab != .view {
                isShowingNoteDetail = false
                noteDetailEntry = nil
            }
            carouselDeleteMode.deactivate()
            refreshTabBarBottomReserve()
        }
        .onChange(of: sharePayloadStore.pendingSharedNoteId) { noteId in
            guard let noteId, !noteId.isEmpty else { return }
            sharePayloadStore.clearPendingSharedNoteId()
            sharedNoteSheetItem = SharedNoteSheetItem(id: noteId)
        }
        .onChange(of: sharePayloadStore.pendingSharedCollectionId) { shareId in
            guard let shareId, !shareId.isEmpty else { return }
            sharePayloadStore.clearPendingSharedCollectionId()
            refreshTabBarBottomReserve()
            sharedCollectionShareId = shareId
        }
        .sheet(item: $sharedNoteSheetItem) { item in
            SharedNotePreviewView(noteId: item.id)
                .environmentObject(firestoreManager)
                // Makes this feel like a real sheet: grabber, optional mid height, swipe down to dismiss.
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func refreshTabBarBottomReserve() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first(where: { $0.isKeyWindow }) else {
            tabBarBottomReserve = 83
            return
        }
        // Standard UITabBar row plus home-indicator safe area (tab bar is above indicator).
        tabBarBottomReserve = 49 + window.safeAreaInsets.bottom
    }
}
