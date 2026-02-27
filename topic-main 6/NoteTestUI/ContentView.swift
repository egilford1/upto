import SwiftUI

struct ContentView: View {
    
    @EnvironmentObject var firestoreManager:FirestoreManager
    @EnvironmentObject var sharePayload: SharePayloadStore
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false
    @State private var showOnboarding = false
    @State private var notesAddedCount = 0  // <-- Add this line
    @State private var isShowingNoteDetail = false
    @State private var noteDetailEntry: NoteEntry? = nil

    
    init() {
        //this changes the "thumb" that selects between items
        UISegmentedControl.appearance().selectedSegmentTintColor = .white
        //and this changes the color for the whole "bar" background
        UISegmentedControl.appearance().backgroundColor = .black

        //this will change the font size
        UISegmentedControl.appearance().setTitleTextAttributes([.font : UIFont.preferredFont(forTextStyle: .largeTitle)], for: .normal)

        //these lines change the text color for various states
        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor : UIColor.black], for: .selected)
        UISegmentedControl.appearance().setTitleTextAttributes([.foregroundColor : UIColor.white], for: .normal)
        
    }

    @State private var selectedTab: Tab = .add
    let timeFrames: [String] = ["Today", "Week", "Month", "Year", "More"] // Declare and initialize the timeFrames array

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    TabHeaderView(
                        selectedTab: $selectedTab,
                        notesAddedCount: $notesAddedCount,
                        showsBack: isShowingNoteDetail,
                        onBack: {
                            isShowingNoteDetail = false
                            noteDetailEntry = nil
                        }
                    )
                    
                    if selectedTab == .view {
                        ViewTab(
                            firestoreManager: firestoreManager,
                            selectedTab: $selectedTab,
                            selectedDetailEntry: $noteDetailEntry,
                            isShowingDetail: $isShowingNoteDetail
                        )
                    } else if selectedTab == .add {
                        AddView(selectedTab: $selectedTab, hasCompletedOnboarding: $hasCompletedOnboarding, showOnboarding: $showOnboarding, notesAddedCount: $notesAddedCount)
                    }
                    
                    Spacer()
                }
            }
            .onChange(of: selectedTab) { newTab in
                if newTab != .view {
                    isShowingNoteDetail = false
                    noteDetailEntry = nil
                }
            }
            .onAppear {
                print("ContentView appeared. hasCompletedOnboarding: \(hasCompletedOnboarding)")
                
                // Reset for debugging purposes
//                // Comment out the following line after testing
//                self.hasCompletedOnboarding = false
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if !self.hasCompletedOnboarding {
                        print("Showing onboarding...")
                        self.showOnboarding = true
                    }
                }
                sharePayload.loadPersistedPayload()
                if sharePayload.payload != nil {
                    selectedTab = .add
                }
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            
            // For debugging, directly show OnboardingView
            // Remove/comment the .constant(true) after debugging
            OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding, showOnboarding: $showOnboarding) // .constant(true) for force display
        }
        .onChange(of: showOnboarding) { newValue in
            print("1 showOnboarding changed to \(newValue)")
        }
        .onChange(of: sharePayload.payload) { payload in
            if payload != nil {
                selectedTab = .add
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            sharePayload.loadPersistedPayload()
            if sharePayload.payload != nil {
                selectedTab = .add
            }
        }
    }
}


enum AppTab:Int,CaseIterable {
    case notes
    case shortList
    case coaching
}

struct AppTabView: View {
    
    @State var selectedTab:AppTab = .notes
    @StateObject var firestoreManager = FirestoreManager()
    
    
    init() {
        // Set the color of the selected tab icon and text
        UITabBar.appearance().tintColor = UIColor.white // Change to desired color

        // Set the color of unselected tab icons and text
        UITabBar.appearance().unselectedItemTintColor = UIColor.gray

        // Change the background color of the tab bar
        UITabBar.appearance().backgroundColor = UIColor.white
    }
    
    
    var body: some View {
        TabView(selection: $selectedTab) {
            ContentView()
                .environmentObject(firestoreManager)
                .environmentObject(SharePayloadStore.shared)
                .tag(AppTab.notes.rawValue)
                .tabItem {
                    VStack {
                        if selectedTab == .notes {
                            Image(systemName: "note")
                                .bold()
                        } else {
                            Image(systemName: "note")
                        }
                       
                        Text("Notes")
                    }
                }

            
            ShortListTabView()
                .environmentObject(firestoreManager)
                .tag(AppTab.shortList.rawValue)
                .tabItem {
                    VStack {
                        if selectedTab == .shortList {
                            Image(systemName: "heart")
//                                .bold()
                        } else {
                            Image(systemName: "heart")
                        }
                       
                        Text("ShortList")
                    }
                }

// coaching to be added here too
//            Text("Coaching")
//                .tag(AppTab.coaching.rawValue)
//                .tabItem {
//                    VStack {
//                        if selectedTab == .coaching {
//                            Image(systemName: "message")
//                                .bold()
//                        } else {
//                            Image(systemName: "message")
//                        }
//                       
//                        Text("Coaching")
//                    }
//                }

        }
        .onAppear {

            // Apply appearance settings again to ensure they take effect
            DispatchQueue.main.async {
                UITabBar.appearance().tintColor = UIColor.white
                UITabBar.appearance().unselectedItemTintColor = UIColor.gray
                UITabBar.appearance().backgroundColor = UIColor.white
            }
            firestoreManager.fetchData(for: firestoreManager.userId)
        }
    }
}
