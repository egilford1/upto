//
//  ShortListTabView.swift
//  Upto
//
//  Created by Macbook 5 on 10/6/24.
//

import SwiftUI

struct ShortListTabView:View {
    
    @EnvironmentObject var vm:FirestoreManager
    
    
    var body: some View {
        NavigationView {
            VStack {
               
                ScrollView {
                    ForEach(vm.allFolders) { folder  in
                        ShortListCategoryView(category: folder.id!, entries: folder.entries ?? []) { entry in
                            
                        }
                    }
                }
                
            }
            .overlay {
                if vm.showProgress {
                    ProgressView()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button(action: {
                       
                    }) {
                        Text("Shortlist")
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
