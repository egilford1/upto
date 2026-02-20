//
//  ImageCarouselView.swift
//  Upto
//
//  Created by Elliot Gilford on 29/05/2024.
//

import Foundation
import SwiftUI

struct ImageCarouselView: View {
    @Binding var showImageCarousel: Bool
    @Binding var selectedImageUrl: String?
    var viewModel: ImageSearchViewModel
    
    var body: some View {
        VStack(alignment: .trailing) {
            Button(action: { showImageCarousel = false }) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.gray)
                    .font(.title)
                    .padding(.trailing, 20)
                    .padding(.top, 5)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(viewModel.imageResults, id: \.self) { imageUrl in
                        AsyncImage(url: URL(string: imageUrl)) { image in
                            image.resizable()
                        } placeholder: {
                            Color.gray
                        }
                        .frame(width: 100, height: 100)
                        .cornerRadius(10)
                        .overlay(
                            ZStack {
                                if selectedImageUrl == imageUrl {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.black)
                                        .font(.system(size: 25))
                                        .background(Color.white.opacity(1))
                                        .clipShape(Circle())
                                        .padding(5)
                                }
                            },
                            alignment: .bottomTrailing
                        )
                        .onTapGesture { self.selectedImageUrl = imageUrl }
                    }
                }
            }
        }
        .zIndex(1)
    }
}
