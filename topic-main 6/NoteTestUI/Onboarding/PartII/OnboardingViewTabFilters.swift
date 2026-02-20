//
//  OnboardingViewTabFilters.swift
//  Upto
//
//  Created by Elliot Gilford on 09/03/2024.
//

import Foundation
import SwiftUI

let filterTimes = [
    ("Day", "Day"),
    ("Week", "Week"),
    ("Month", "Month"),
    ("Year", "Year")
]

struct OnboardingViewTabFilters: View {
    var body: some View {
        VStack {
            Text("Filter entries for who you're catching up with.")
                .font(.system(size: 30, weight: .bold, design: .default)) // Adjusts the font size and weight
                .frame(maxWidth: .infinity, alignment: .leading) // Aligns text to the left
                .padding(.leading, 20) // Adds padding to the left side
                .padding(.top, 30)
            
            ForEach(filterTimes, id: \.0) { filterTimes, iconName in
                HStack(alignment: .center, spacing: 10) { // Add alignment and spacing
                    Image(iconName)
                        .resizable() // Make the icon resizable
                        .scaledToFit() // Ensure the icon scales proportionally
                        .foregroundColor(.black) // Set the icon color to black
                        .frame(width: 60, height: 30) // Increase the size of the icons

                    Text(filterTimes)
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


struct OnboardingViewTabFilters_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingViewTabFilters()
    }
}
