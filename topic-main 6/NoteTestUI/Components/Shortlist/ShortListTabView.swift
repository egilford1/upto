//
//  ShortListTabView.swift
//  Upto
//
//  Created by Macbook 5 on 10/6/24.
//

import SwiftUI

struct ShortListTabView:View {
    
    @EnvironmentObject var vm:FirestoreManager
    @AppStorage(ProfilePhotoStorageKey.url) private var profilePhotoURL: String = ""
    @AppStorage(ViewNotesSortOption.appStorageKey) private var sortOptionRaw: String = ViewNotesSortOption.boosted.rawValue
    @State private var shareFailureMessage: String?
    @State private var showShareFailure = false
    private var sortMode: ViewNotesSortOption {
        ViewNotesSortOption(rawValue: sortOptionRaw) ?? .boosted
    }
    
    var body: some View {
        NavigationView {
            VStack {
               
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        let suggestedClusters = uptoClustersHavingNotes(
                            (vm.confirmedClusters + vm.autoSemanticClusters)
                                .sorted { (a, b) in
                                    let ad = a.lastNoteAt?.dateValue() ?? Date.distantPast
                                    let bd = b.lastNoteAt?.dateValue() ?? Date.distantPast
                                    return ad > bd
                                },
                            entries: vm.entries
                        )
                        if !suggestedClusters.isEmpty {
                            CollectionsCarouselView(
                                title: "Suggested topics",
                                clusters: suggestedClusters,
                                entries: vm.entries,
                                firestoreManager: vm
                            )
                            .padding(.top, 6)
                        }

                        if vm.allFolders.contains(where: { folder in
                            !vm.resolvedOrderedNotes(for: folder, sortMode: sortMode).isEmpty
                        }) {
                            UserSavedCollectionsCarouselsView(
                                folders: vm.allFolders,
                                firestoreManager: vm,
                                sortMode: sortMode,
                                shortlist: $vm.shortlist,
                                onToggleFavorite: { entry in
                                    withAnimation {
                                        if let index = vm.shortlist.firstIndex(where: { $0.id == entry.id }) {
                                            vm.shortlist.remove(at: index)
                                        } else {
                                            vm.shortlist.append(entry)
                                        }
                                    }
                                },
                                onShareCollection: { title, noteIds in
                                    guard !noteIds.isEmpty else {
                                        shareFailureMessage = "This collection has no notes to share yet."
                                        showShareFailure = true
                                        return
                                    }
                                    vm.publishSharedCollectionBundle(title: title, noteIds: noteIds) { result in
                                        DispatchQueue.main.async {
                                            switch result {
                                            case .success(let shareId):
                                                let enc = shareId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? shareId
                                                let url = "https://\(SharePayloadStore.shareWebHost)/shared/collection/\(enc)"
                                                SharePayloadStore.openWhatsApp(message: url)
                                            case .failure(let error):
                                                shareFailureMessage = error.localizedDescription
                                                showShareFailure = true
                                            }
                                        }
                                    }
                                }
                            )
                        }
                    }
                    .padding(.bottom, 8)
                }
                
            }
            .overlay {
                if vm.showProgress {
                    ProgressView()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink(destination: Profile()) {
                        ProfileCircleAvatar(urlString: profilePhotoURL, size: 30)
                    }
                    .buttonStyle(.plain)
                }
                ToolbarItem(placement: .principal) {
                    Button(action: {
                       
                    }) {
                        Text("Collections")
                            .font(.headline.bold())
                            .foregroundColor(.black)
                            .underline(true, color: .black)
                    }
                }
                
            }
            .onAppear {
                prefetchImages(from: vm.allFolders)
            }
            .onChange(of: vm.allFolders) { newValue in
                prefetchImages(from: newValue)
            }
            .alert("Couldn’t share", isPresented: $showShareFailure, actions: {
                Button("OK", role: .cancel) {}
            }, message: {
                Text(shareFailureMessage ?? "Something went wrong.")
            })
        }
        
    }

    private func prefetchImages(from folders: [ShortListItem]) {
        let entries = folders.flatMap { $0.entries ?? [] }
        let urls = entries.compactMap { $0.photoURL }.compactMap(URL.init)
        ImageLocalStore.shared.prefetch(urls: Array(urls.prefix(100)))
    }
}

struct ShortListCategoryView: View {
    var category: String
    var entries: [NoteEntry]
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
                        NavigationLink(destination: NoteDetailView(isShortListItem: true,title: category,entry: entry)) {
                            StoryCard(entry: entry, isFavorited: true) {
                                // Logic for adding/removing from shortlist
                                // Update this logic according to your app's functionality
                                onUpdateShortList(entry)
                                
                            }
                        }
                        .buttonStyle(.plain)
                        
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
