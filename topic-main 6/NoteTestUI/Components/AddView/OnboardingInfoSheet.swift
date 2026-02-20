//
//  OnboardingInfoSheet.swift
//  Upto
//
//  Created by Elliot Gilford on 29/05/2024.
//

import Foundation
import SwiftUI

struct OnboardingInfoSheet: View {
    @Binding var showFirstTimeInfo: Bool
    
    var body: some View {
        VStack {
            Spacer()
            Text("Click the wand to search images based on your note.")
                .font(.system(size: 28))
                .padding()
            Spacer()
            Image("wand")
                .resizable()
                .scaledToFit()
                .frame(height: 400)
            Spacer()
            Button("Got it!") {
                showFirstTimeInfo = false
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 100)
            .foregroundColor(.white)
            .background(Color.black)
            .clipShape(Capsule())
            Spacer()
        }
    }
}
