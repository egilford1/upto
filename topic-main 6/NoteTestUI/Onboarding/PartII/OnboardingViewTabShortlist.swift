//
//  OnboardingViewTabShortlist.swift
//  Upto
//
//  Created by Elliot Gilford on 09/03/2024.
//

import Foundation
import SwiftUI

let favourite = [
    ("Favourite your topic to shortlist", "Favourite"),
]

struct OnboardingViewTabShortlist: View {
    var body: some View {
        VStack {
            Text("Shortlist topics for your next catch up.")
                .font(.system(size: 30, weight: .bold, design: .default)) // Adjusts the font size and weight
                .frame(maxWidth: .infinity, alignment: .leading) // Aligns text to the left
                .padding(.leading, 20) // Adds padding to the left side
                .padding(.top, 30)
            
            ForEach(favourite, id: \.0) { favourite, iconName in
                HStack(alignment: .center, spacing: 10) { // Add alignment and spacing
                    Image(iconName)
                        .resizable() // Make the icon resizable
                        .scaledToFit() // Ensure the icon scales proportionally
                        .foregroundColor(.black) // Set the icon color to black
                        .frame(width: 120, height: 120) // Increase the size of the icons

                    Text(favourite)
                        .font(.system(size: 26)) // Increase the size of the topic text
                        .frame(maxWidth: .infinity, alignment: .leading) // Ensure text is aligned to the left and takes full width
                }
                .padding(.leading, 20) // Add padding to the left side
                .padding(.top, 5) // Add padding to the top for spacing between topics
            }
            
            Spacer()

            Image("onboardingViewTab2") // Use the name of your screenshot in the asset catalog
                .resizable()
                .scaledToFit()
                .edgesIgnoringSafeArea(.bottom) // Extend to the bottom edge of the screen

            Spacer()
        }
    }
}


struct OnboardingViewTabShortlist_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingViewTabShortlist()
    }
}
