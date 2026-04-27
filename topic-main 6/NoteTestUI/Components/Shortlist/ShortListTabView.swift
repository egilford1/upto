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
    @State private var displayMode: CollectionsDisplayMode = .collections
    private var sortMode: ViewNotesSortOption {
        ViewNotesSortOption(rawValue: sortOptionRaw) ?? .boosted
    }
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        if vm.allFolders.contains(where: { folder in
                            !vm.resolvedOrderedNotes(for: folder, sortMode: sortMode).isEmpty
                        }) {
                            UserSavedCollectionsCarouselsView(
                                folders: vm.allFolders,
                                firestoreManager: vm,
                                sortMode: sortMode,
                                displayMode: displayMode,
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.white)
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
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 0) {
                        Button(action: { displayMode = .collections }) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(displayMode == .collections ? .white : .black.opacity(0.75))
                                .frame(width: 40, height: 24)
                                .background(
                                    Capsule()
                                        .fill(displayMode == .collections ? Color.black : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)

                        Button(action: { displayMode = .people }) {
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(displayMode == .people ? .white : .black.opacity(0.75))
                                .frame(width: 40, height: 24)
                                .background(
                                    Capsule()
                                        .fill(displayMode == .people ? Color.black : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 3)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.9))
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.black.opacity(0.12), lineWidth: 0.8)
                    )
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
        var urls: [URL] = []
        let allEntries = folders.flatMap { $0.entries ?? [] }
        let recent = allEntries.sorted { $0.createdAt.dateValue() > $1.createdAt.dateValue() }
        for entry in recent.prefix(50) {
            if let url = ImageLocalStore.coverPhotoURL(for: entry) { urls.append(url) }
        }
        for folder in folders {
            let ordered = vm.resolvedOrderedNotes(for: folder, sortMode: sortMode)
            for entry in ordered.prefix(10) {
                if let url = ImageLocalStore.coverPhotoURL(for: entry) { urls.append(url) }
            }
        }
        ImageLocalStore.shared.prefetch(urls: urls)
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
                                .frame(width: 134, height: StoryCard.carouselLayoutHeight)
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
