//
//  ProfileCircleAvatar.swift
//  NoteTestUI
//

import SwiftUI

enum ProfilePhotoStorageKey {
    static let url = "profilePhotoURL"
}

/// Circular avatar used in the profile screen header and the main tab header; loads from `urlString` when set.
struct ProfileCircleAvatar: View {
    var urlString: String
    var size: CGFloat
    var systemPlaceholderName: String = "person.crop.circle"

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .empty:
                        ProgressView()
                            .frame(width: size, height: size)
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: size, height: size)
                            .clipped()
                    case .failure:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var placeholder: some View {
        Image(systemName: systemPlaceholderName)
            .font(.system(size: size * 0.92))
            .foregroundColor(.black)
            .frame(width: size, height: size)
    }
}
