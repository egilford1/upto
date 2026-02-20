//
//  OnboardingNoteCategories.swift
//  Upto
//
//  Created by Elliot Gilford on 07/02/2024.
//



import Foundation
import SwiftUI

let topics = [
    ("Memorable moments", "flame.fill"),
    ("Upcoming plans", "calendar"),
    ("Interesting ideas", "lightbulb.fill"),
    ("Notable news", "newspaper.fill")
]

struct OnboardingNoteCategories: View {
    var body: some View {
        VStack {
            Text("Collect conversation topics over time:")
                .font(.system(size: 30, weight: .bold, design: .default)) // Adjusts the font size and weight
                .frame(maxWidth: .infinity, alignment: .leading) // Aligns text to the left
                .padding(.leading, 20) // Adds padding to the left side
                .padding(.top, 30)
            
            ForEach(topics, id: \.0) { topic, iconName in
                HStack(alignment: .center, spacing: 10) { // Add alignment and spacing
                    Image(systemName: iconName)
                        .resizable() // Make the icon resizable
                        .scaledToFit() // Ensure the icon scales proportionally
                        .foregroundColor(.black) // Set the icon color to black
                        .frame(width: 24, height: 24) // Increase the size of the icons

                    Text(topic)
                        .font(.system(size: 26)) // Increase the size of the topic text
                        .frame(maxWidth: .infinity, alignment: .leading) // Ensure text is aligned to the left and takes full width
                }
                .padding(.leading, 20) // Add padding to the left side
                .padding(.top, 5) // Add padding to the top for spacing between topics
            }
            
            Spacer()

            Image("onboardingScreenshot2") // Use the name of your screenshot in the asset catalog
                .resizable()
                .scaledToFit()
                .edgesIgnoringSafeArea(.bottom) // Extend to the bottom edge of the screen

            Spacer()
        }
    }
}

struct OnboardingNoteCategories_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingNoteCategories()
    }
}
