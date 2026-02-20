//
//  OnboardingAddNote.swift
//  Upto
//
//  Created by Elliot Gilford on 07/02/2024.
//

import Foundation
import SwiftUI

struct OnboardingAddNote: View {
    var body: some View {
        VStack {
            Text("Curate your world of conversation topics.")
                .font(.system(size: 30, weight: .bold, design: .default)) // Adjusts the font size and weight
                .frame(maxWidth: .infinity, alignment: .leading) // Aligns text to the left
                .padding(.leading, 20) // Adds padding to the left side
                .padding(.top, 30)
            Spacer()

            Image("onboardingScreenshot") // Use the name of your screenshot in the asset catalog
                .resizable()
                .scaledToFit()
                .edgesIgnoringSafeArea(.bottom) // Extend to the bottom edge of the screen

            Spacer()
        }
    }
}


struct OnboardingAddNote_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingAddNote()
    }
}
