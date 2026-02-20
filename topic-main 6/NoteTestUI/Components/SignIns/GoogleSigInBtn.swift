//
//  GoogleSignInBtn.swift
//  NoteTestUI
//
//  Created by Elliot Gilford on 07/12/2023.
import UIKit
import Foundation
import SwiftUI
import Firebase
import FirebaseCore
import GoogleSignIn
import FirebaseAuth
import FirebaseFirestore

struct GoogleSigInBtn: View {
    var action: () -> Void

    var body: some View {
        
        Button(action: action) {
            HStack {
                Image("google") // Your Google logo image
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24) // Adjust the size of your Google logo as needed
                    .padding(.leading, 16) // Padding to the left of the image

                Text("Continue with Google")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Color(red: 0.24, green: 0.25, blue: 0.26))
                    .frame(maxWidth: .infinity, alignment: .center) // Force the text to take up all available space and center itself
                
                Spacer() // This will push the image and text to the left
            }
            .padding(.vertical, 10)
            .background(Color.white)
            .cornerRadius(20)
            .shadow(color: Color.gray.opacity(0.4), radius: 4, x: 0, y: 2)
        }
        .frame(height: 50) // Set the height of your button
        .padding(.horizontal) // This padding ensures that the button content is not right at the edges
    }
}

struct GoogleSignInButton_Previews: PreviewProvider {
    static var previews: some View {
        GoogleSigInBtn(action: {})
    }
}
