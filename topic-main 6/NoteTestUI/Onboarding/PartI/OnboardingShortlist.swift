//
//  OnboardingShortlist.swift
//  Upto
//
//  Created by Elliot Gilford on 07/02/2024.
//

import Foundation
import SwiftUI

struct OnboardingShortlist: View {
    var body: some View {
        VStack {
            Text("Add Photos to Your Topics")
                .font(.title)
                .fontWeight(.bold)
            
            Image(systemName: "photo.on.rectangle")
                .resizable()
                .scaledToFit()
                .frame(height: 200)
                .padding()
            
            Text("Tap the camera icon to upload images related to your conversation topics.")
                .font(.body)
                .multilineTextAlignment(.center)
                .padding()
        }
    }
}

struct OnboardingShortlist_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingShortlist()
    }
}
