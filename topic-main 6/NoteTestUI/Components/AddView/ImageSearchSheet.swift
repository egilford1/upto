//
//  ImageSearchSheet.swift
//  Upto
//
//  Created by Elliot Gilford on 19/02/2025.
//

import Foundation
import SwiftUI

struct ImageSearchSheet: View {
    let textEntry: String
    @StateObject private var viewModel = ImageSearchViewModel()
    @Binding var selectedImageUrl: String?
    @Binding var showSheet: Bool
    @State private var searchText: String = ""

    init(textEntry: String, selectedImageUrl: Binding<String?>, showSheet: Binding<Bool>) {
        self.textEntry = textEntry
        self._selectedImageUrl = selectedImageUrl
        self._showSheet = showSheet
//        self._searchText = State(initialValue: textEntry) // Start with text entry as query
    }

    var body: some View {
        VStack {
            // Search Bar
            TextField("Find images for your entry...", text: $searchText, onCommit: {
                viewModel.fetchImageData(query: searchText)
            })
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(10)
            .padding()

            // Image Grid
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                    ForEach(viewModel.imageResults, id: \.self) { imageUrl in
                        LocalCachedImage(url: URL(string: imageUrl)) { image in
                            image.resizable()
                                .scaledToFill()
                                .frame(width: 100, height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    Group {
                                        if selectedImageUrl == imageUrl {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(.black)
                                                .background(Color.white.opacity(0.9))
                                                .clipShape(Circle())
                                                .padding(5)
                                        }
                                    },
                                    alignment: .bottomTrailing
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(selectedImageUrl == imageUrl ? Color.black : Color.clear, lineWidth: 3)
                                )
                                .onTapGesture {
                                    selectedImageUrl = imageUrl
                                }
                        } placeholder: {
                            Color.gray
                                .frame(width: 100, height: 100)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }

                }
                .padding()
            }

            // "OK" Button to Confirm Selection
            Button(action: {
                if selectedImageUrl == nil {
                    // Show alert if no image is selected
                    showImageSelectionWarning = true
                } else {
                    showSheet = false
                }
            }) {
                Text ("Add")
//                Image(systemName: "magnifyingglass") // 🔍 Icon instead of text
                    .font(.title2)
                    .frame(maxWidth: UIScreen.main.bounds.width * 0.5) // 75% width
                    .padding()
                    .background(Color.black)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .padding(.bottom, 20)
        }
        .alert(isPresented: $showImageSelectionWarning) {
            Alert(
                title: Text("Select an Image"),
                message: Text("Please select an image before proceeding."),
                dismissButton: .default(Text("OK"))
            )
        }
        .onAppear {
            viewModel.fetchImageData(query: textEntry) // Fetch images initially
        }
    }

    @State private var showImageSelectionWarning = false
}
