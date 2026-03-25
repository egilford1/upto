import SwiftUI
import Foundation
import CryptoKit
import UIKit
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
    @Binding var selectedDetailEntry: NoteEntry?
    @Binding var isShowingDetail: Bool
    @AppStorage(CategoryStore.customCategoryDefaultsKey) private var customCategoryName: String = ""
    private var categories: [String] { CategoryStore.viewCategories(custom: customCategoryName) }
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
    @State private var categorizedEntries: [String: [NoteEntry]] = [:]
    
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
            ZStack {
                ScrollView {
                    TimeFrameSelectionView(selectedTimeFrame: $selectedTimeFrame)
                    
                    VStack(alignment: .leading, spacing: 15) {
                        let collections = (firestoreManager.confirmedClusters + firestoreManager.autoSemanticClusters)
                            .sorted { (a, b) in
                                let ad = a.lastNoteAt?.dateValue() ?? Date.distantPast
                                let bd = b.lastNoteAt?.dateValue() ?? Date.distantPast
                                return ad > bd
                            }
                        
                        if !collections.isEmpty {
                            CollectionsCarouselView(
                                title: "Collections",
                                clusters: collections,
                                entries: firestoreManager.entries,
                                firestoreManager: firestoreManager
                            )
                            .padding(.top, 6)
                        }
                        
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
                            let filteredEntries = categorizedEntries[category] ?? []
                            CategoryView(
                                category: category,
                                entries: filteredEntries,
                                showPlaceholders: !firestoreManager.userHasEntries,
                                shortlist: $firestoreManager.shortlist,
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
                    }
                    .padding(.bottom, 8)
                }
                
                NavigationLink(
                    destination: Group {
                        if let entry = selectedDetailEntry {
                            NoteDetailView(entry: entry)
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
                prefetchImages(from: newEntries)
                rebuildCategoryBuckets(from: newEntries)
            }
            .onChange(of: selectedTimeFrame) { _ in
                rebuildCategoryBuckets(from: firestoreManager.entries)
            }
            .onChange(of: sortOption) { _ in
                rebuildCategoryBuckets(from: firestoreManager.entries)
            }
            .onChange(of: firestoreManager.allFolders) { newFolders in
                prefetchImages(from: newFolders)
            }
           
            .fullScreenCover(isPresented: $showViewTabOnboarding) {
                OnboardingViewTab(hasCompletedViewOnboarding: $hasCompletedViewOnboarding)
            }
    }

    private func prefetchImages(from entries: [NoteEntry]) {
        let urls = entries.compactMap { $0.photoURL }.compactMap(URL.init)
        ImageLocalStore.shared.prefetch(urls: Array(urls.prefix(100)))
    }

    private func prefetchImages(from folders: [ShortListItem]) {
        let entries = folders.flatMap { $0.entries ?? [] }
        prefetchImages(from: entries)
    }

    private func rebuildCategoryBuckets(from entries: [NoteEntry]) {
        let inTimeframe = entries.filter(isEntryWithinTimeFrame)
        let sortedByCategory: [String: [NoteEntry]] = Dictionary(grouping: inTimeframe, by: { $0.selectedButton }).mapValues { categoryEntries in
            switch sortOption {
            case .chronological:
                return categoryEntries.sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
            case .relevance:
                let scores = Dictionary(uniqueKeysWithValues: categoryEntries.map { entry in
                    (entry.id ?? UUID().uuidString, calculateScore(for: entry))
                })
                return categoryEntries.sorted {
                    let left = scores[$0.id ?? ""] ?? 0
                    let right = scores[$1.id ?? ""] ?? 0
                    return left > right
                }
            }
        }
        categorizedEntries = sortedByCategory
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
    var showPlaceholders: Bool
    @Binding var shortlist: [NoteEntry]
    var onSelectEntry: (NoteEntry) -> Void
    let minCardsToShow = 3
    
    var onUpdateShortList:((NoteEntry) -> ())
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("| \(category)")
                .font(.headline)
                .padding([.leading, .top])

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(entries, id: \.id) { entry in
                        Button(action: {
                            onSelectEntry(entry)
                        }) {
                            StoryCard(entry: entry, isFavorited: shortlist.contains { $0.id == entry.id }) {
                                onUpdateShortList(entry)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if showPlaceholders {
                        let placeholderCount = max(0, minCardsToShow - entries.count)
                        ForEach(0..<placeholderCount, id: \.self) { _ in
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
                            .background(Color.white)
                            .cornerRadius(15)
                            .shadow(color: Color(red: 0, green: 0, blue: 0, opacity: 0.15), radius: 4, x: 2, y: 2)
                            .frame(width: 134, height: 130)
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
        ViewTab(
            firestoreManager: FirestoreManager(),
            selectedTab: .constant(.view),
            selectedDetailEntry: .constant(nil),
            isShowingDetail: .constant(false)
        )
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
    static let shared = ImageLocalStore(maxItems: 100)

    private struct Entry: Codable {
        let fileName: String
        var lastAccess: TimeInterval
    }

    private let maxItems: Int
    private let fileManager = FileManager.default
    private let queue = DispatchQueue(label: "ImageLocalStore", qos: .utility)
    private let memoryCache = NSCache<NSString, UIImage>()

    private var index: [String: Entry] = [:]
    private let directoryURL: URL
    private let indexURL: URL

    init(maxItems: Int) {
        self.maxItems = maxItems
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.directoryURL = caches.appendingPathComponent("UptoImageStore", isDirectory: true)
        self.indexURL = caches.appendingPathComponent("UptoImageStoreIndex.json")
        createDirectoryIfNeeded()
        loadIndex()
    }

    func image(for url: URL, completion: @escaping (UIImage?) -> Void) {
        let key = url.absoluteString as NSString
        if let cached = memoryCache.object(forKey: key) {
            completion(cached)
            touch(urlString: url.absoluteString)
            return
        }

        queue.async {
            if let entry = self.index[url.absoluteString] {
                let fileURL = self.directoryURL.appendingPathComponent(entry.fileName)
                if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
                    self.memoryCache.setObject(image, forKey: key)
                    self.touch(urlString: url.absoluteString)
                    DispatchQueue.main.async {
                        completion(image)
                    }
                    return
                } else {
                    self.index.removeValue(forKey: url.absoluteString)
                    self.saveIndex()
                }
            }

            self.downloadAndStore(url: url) { image in
                DispatchQueue.main.async {
                    completion(image)
                }
            }
        }
    }

    func prefetch(urls: [URL]) {
        let unique = Array(Set(urls.map { $0.absoluteString })).compactMap(URL.init)
        queue.async {
            for url in unique.prefix(self.maxItems) {
                if self.index[url.absoluteString] != nil { continue }
                self.downloadAndStore(url: url, completion: { _ in })
            }
        }
    }

    private func downloadAndStore(url: URL, completion: @escaping (UIImage?) -> Void) {
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
        request.setValue("image/*,*/*", forHTTPHeaderField: "Accept")
        request.setValue("Upto/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data, let image = UIImage(data: data) else {
                completion(nil)
                return
            }

            let fileName = self.fileName(for: url.absoluteString)
            let fileURL = self.directoryURL.appendingPathComponent(fileName)
            try? data.write(to: fileURL, options: .atomic)

            self.index[url.absoluteString] = Entry(fileName: fileName, lastAccess: Date().timeIntervalSince1970)
            self.pruneIfNeeded()
            self.saveIndex()
            self.memoryCache.setObject(image, forKey: url.absoluteString as NSString)
            completion(image)
        }.resume()
    }

    private func touch(urlString: String) {
        queue.async {
            if var entry = self.index[urlString] {
                entry.lastAccess = Date().timeIntervalSince1970
                self.index[urlString] = entry
                self.saveIndex()
            }
        }
    }

    private func pruneIfNeeded() {
        guard index.count > maxItems else { return }
        let sorted = index.sorted { $0.value.lastAccess < $1.value.lastAccess }
        let overflow = sorted.prefix(index.count - maxItems)
        for (urlString, entry) in overflow {
            let fileURL = directoryURL.appendingPathComponent(entry.fileName)
            try? fileManager.removeItem(at: fileURL)
            index.removeValue(forKey: urlString)
        }
    }

    private func fileName(for urlString: String) -> String {
        let hash = SHA256.hash(data: Data(urlString.utf8))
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
        if let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            index = decoded
        }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}

struct LocalCachedImage<Content: View, Placeholder: View>: View {
    let url: URL?
    let content: (Image) -> Content
    let placeholder: () -> Placeholder

    @State private var uiImage: UIImage?
    @State private var isLoading = false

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
        .onAppear(perform: load)
        .onChange(of: url) { _ in load() }
    }

    private func load() {
        guard let url = url, !isLoading else { return }
        isLoading = true
        ImageLocalStore.shared.image(for: url) { image in
            self.uiImage = image
            self.isLoading = false
        }
    }
}
