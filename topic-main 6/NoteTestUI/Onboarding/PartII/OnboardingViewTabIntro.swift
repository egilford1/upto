//
//  OnboardingViewTabIntro.swift
//  Upto
//
//  Created by Elliot Gilford on 09/03/2024.
//

import Foundation
import SwiftUI

struct OnboardingViewTabIntro: View {
    var body: some View {
        VStack {
            Text("View is where your entries show.")
                .font(.system(size: 30, weight: .bold, design: .default)) // Adjusts the font size and weight
                .frame(maxWidth: .infinity, alignment: .leading) // Aligns text to the left
                .padding(.leading, 20) // Adds padding to the left side
                .padding(.top, 30)
            Spacer()

            Image("onboardingViewTab1") // Use the name of your screenshot in the asset catalog
                .resizable()
                .scaledToFit()
                .edgesIgnoringSafeArea(.bottom) // Extend to the bottom edge of the screen
        }
    }
}


struct OnboardingViewTabIntro_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingViewTabIntro()
    }
}

