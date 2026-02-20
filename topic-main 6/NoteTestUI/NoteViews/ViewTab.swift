import SwiftUI
import FirebaseFirestore
import FirebaseAuth

enum SortOption {
    case relevance, chronological
}

struct ViewTab: View {
    @ObservedObject var firestoreManager:FirestoreManager
    
    @State private var selectedTimeFrame: String = "All" // Default to "Day"
    @State private var sortOption: SortOption = .relevance  // Default sort option
    @Binding var selectedTab: Tab
    let categories: [String] = ["Story", "To Do", "Idea", "Media", "Games", "Other"]
    let placeholderText = "Add more notes here"
    let minCardsToShow = 3
    @AppStorage("signIn") var isSignIn: Bool = false
    @State private var showViewTabOnboarding: Bool = false
    @AppStorage("viewOnboardingCompleted") var hasCompletedViewOnboarding: Bool = false


    @State var isSavedShortlist = false
    @State var showNameChange = false
    @State var showSelectView = false
    @State var showsuccess = false
    @State var name = ""
    
    
    @State var errorMessage:AppError? = nil
    
    // Sort function
    private func sortNotes(entries: [NoteEntry]) -> [NoteEntry] {
        // First, calculate scores and log them
        let entriesWithScores = entries.map { entry -> (NoteEntry, Double) in
            let score = calculateScore(for: entry)
            print("Entry ID: \(entry.id ?? "unknown"), Score: \(score)")
            return (entry, score)
        }

        // Then, sort based on the selected sorting option
        switch sortOption {
        case .relevance:
            return entriesWithScores.sorted { $0.1 > $1.1 }.map { $0.0 }
        case .chronological:
            return entriesWithScores.sorted { $0.0.createdAt.dateValue() > $1.0.createdAt.dateValue() }.map { $0.0 }
        }
    }
    
    @State var selectedNote:NoteEntry? = nil
    
    var body: some View {
        NavigationView {
            ScrollView {
                
                TimeFrameSelectionView(selectedTimeFrame: $selectedTimeFrame)
                
                
                VStack(alignment: .leading, spacing: 15) {
                    if !firestoreManager.shortlist.isEmpty {
                        ShortlistView(shortlist: $firestoreManager.shortlist,isSavedShortList: $isSavedShortlist,name: $name,showNameChange: $showNameChange) {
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

                    ForEach(categories, id: \.self) { category in
                        // Here we filter and then always sort the entries by relevance
                        let filteredEntries = firestoreManager.entries.filter {
                            $0.selectedButton == category && isEntryWithinTimeFrame($0)
                        }.sorted { calculateScore(for: $0) > calculateScore(for: $1) }

                        CategoryView(category: category, entries: filteredEntries, shortlist: $firestoreManager.shortlist) { entry in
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
                }
                .padding(.bottom, 8)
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
                AddShortListNameView(onTapSave: { text in
                    showNameChange.toggle()
                    name = text
//                    let ids = shortlist.map { $0.id ?? "" }
//                    showNameChange.toggle()
//                    if let userId = Auth.auth().currentUser?.uid {
//                       let error = firestoreManager.createShortList(name: text, ids: ids, userId: userId)
//                        if !error.isEmpty {
//                            errorMessage = AppError(errorMessage: error)
//                        } else {
//                            name = text
//                            isSavedShortlist = true
//                        }
//                    }
                })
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
                        // Swipe from left to right
                        selectedTab = .add // Switch to the add tab
                    }
                }
            )
            .onAppear {
                print("test")
                        if !isSignIn { // Assuming onboarding should show only when user is signed in
                            return
                        }
                        if !hasCompletedViewOnboarding {
                            showViewTabOnboarding = true
                        }
                    
                if let userId = Auth.auth().currentUser?.uid {
                    firestoreManager.fetchData(for: userId)
                    firestoreManager.fetchShortListDataStart(for: userId)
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
            .onChange(of: firestoreManager.allFolders, perform: { newValue in
               
            })
           
            .fullScreenCover(isPresented: $showViewTabOnboarding) {
                OnboardingViewTab(hasCompletedViewOnboarding: $hasCompletedViewOnboarding)
            }
        }
    }
    func isEntryWithinTimeFrame(_ entry: NoteEntry) -> Bool {
        let entryDate = entry.createdAt.dateValue()
        let calendar = Calendar.current
        let currentDate = Date()

        switch selectedTimeFrame {
        case "All":
            let allTime = calendar.date(byAdding: .day, value: -1000, to: currentDate)!
            return entryDate >= allTime && entryDate <= currentDate
        case "Day":
            let twentyFourHoursAgo = calendar.date(byAdding: .hour, value: -24, to: currentDate)!
            return entryDate >= twentyFourHoursAgo && entryDate <= currentDate
        case "Week":
            let oneWeekAgo = calendar.date(byAdding: .day, value: -7, to: currentDate)!
            return entryDate >= oneWeekAgo && entryDate <= currentDate
        case "Month":
            let oneMonthAgo = calendar.date(byAdding: .day, value: -31, to: currentDate)!
            return entryDate >= oneMonthAgo && entryDate <= currentDate
        case "Year":
            let oneYearAgo = calendar.date(byAdding: .day, value: -365, to: currentDate)!
            return entryDate >= oneYearAgo && entryDate <= currentDate
        default:
            return false
        }
    }
    
  

}

struct TimeFrameSelectionView: View {
    @Binding var selectedTimeFrame: String
    let timeFrames = ["All", "Today", "Week", "Month", "Year"]

    var body: some View {
          VStack(alignment: .leading) { // Alignment set to leading
              Text("**Entries from:**")
                  .font(.system(size: 18))
                  .frame(maxWidth: .infinity, alignment: .leading) // Text frame stretches full width, text aligned to leading
                  .padding(.leading, 4) // Match this padding with the CategoryView's leading padding

              HStack(alignment: .center, spacing: 12) { // HStack should fill the width
                  ForEach(timeFrames, id: \.self) { timeFrame in
                      Button(action: {
                          selectedTimeFrame = timeFrame
                      }) {
                          Text(timeFrame)
                              .font(.system(size: 10))
                              .foregroundColor(selectedTimeFrame == timeFrame ? .white : .black)
                              .padding(.vertical, 10)
                              .padding(.horizontal, 18)
                              .background(selectedTimeFrame == timeFrame ? Color.black : Color.white)
                              .clipShape(Capsule())
                              .overlay(Capsule().stroke(Color.black, lineWidth: 2))
                      }
                  }
              }
              .frame(maxWidth: .infinity, alignment: .leading) // Ensure HStack fills the width
          }
          .padding(.leading, 14)
      }
}

struct CategoryView: View {
    var category: String
    var entries: [NoteEntry]
    @Binding var shortlist: [NoteEntry]
    let minCardsToShow = 3
    
    var onUpdateShortList:((NoteEntry) -> ())
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Category title
            Text("| \(category)")
                .font(.headline)
                .padding([.leading, .top])

            // Scroll view for entries and placeholders
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // Loop through each entry and display a StoryCard
                    ForEach(entries, id: \.id) { entry in
                        NavigationLink(destination: NoteDetailView(entry: entry)) {
                            StoryCard(entry: entry, isFavorited: shortlist.contains { $0.id == entry.id }) {
                                // Logic for adding/removing from shortlist
                                // Update this logic according to your app's functionality
                                onUpdateShortList(entry)
                                
                            }
                        }
                        
                        // Placeholder logic
                        if entries.count < minCardsToShow {
                            // Loop to display placeholders
                            ForEach(0..<(minCardsToShow - entries.count), id: \.self) { _ in
                                VStack(spacing: 10) {
                                    // Placeholder shape
                                    Rectangle()
                                        .fill(Color.gray.opacity(0.3))
                                        .frame(width: 135, height: 80)
                                        .clipped()
                                        .cornerRadius(15)
                                    
                                    // Placeholder text
                                    Text("Entries will show here :)")
                                        .font(Font.custom("Urbanist", size: 14).weight(.bold))
                                        .lineLimit(2)
                                        .foregroundColor(.black)
                                        .padding(.horizontal)
                                        .frame(width: 134, height: 76, alignment: .topLeading)
                                }
                                .background(Color.white)
                                .cornerRadius(15)
                                .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
                                .frame(width: 134, height: 130) // Adjusted height to accommodate additional elements
                            }
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 4)
                .padding([.leading, .top, .bottom])
            }
        }
        .background(Color.white)
        .cornerRadius(8)
    }
}



struct ViewTab_Previews: PreviewProvider {
    static var previews: some View {
        ViewTab(firestoreManager: FirestoreManager(), selectedTab: .constant(.view))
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
                .fill(Color.white)
                .shadow(radius: 5.0)
            HStack {
                AsyncImage(url: url) { image in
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
