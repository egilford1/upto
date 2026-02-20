//
//  AppleSignInBtn.swift
//  NoteTestUI
//
//  Created by Elliot Gilford on 12/01/2024.
//

import AuthenticationServices
import SwiftUI
import Firebase

import SwiftUI
import AuthenticationServices

struct AppleSignInBtn: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: "applelogo") // Apple logo
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .foregroundColor(.black)
                    .padding(.leading, 16)

                Text("Continue with Apple")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(Color(red: 0.24, green: 0.25, blue: 0.26))
                    .frame(maxWidth: .infinity, alignment: .center)
                
                Spacer()
            }
            .padding(.vertical, 10)
            .background(Color.white)
            .cornerRadius(20)
            .shadow(color: Color.gray.opacity(0.4), radius: 4, x: 0, y: 2)
        }
        .frame(height: 50)
        .padding(.horizontal)
    }
}



