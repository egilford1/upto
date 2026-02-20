//
//  OnboardingViewTabGetStarted.swift
//  Upto
//
//  Created by Elliot Gilford on 11/03/2024.
//

import Foundation
import SwiftUI

struct OnboardingViewTabGetStarted: View {
    @Binding var hasCompletedViewOnboarding: Bool // Add binding here
    @Binding var showOnboarding: Bool // Add binding here
    @Environment(\.presentationMode) var presentationMode
    
    var body: some View {
        VStack {
            Text("View your notes.")
                .font(.system(size: 30, weight: .bold, design: .default))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
                .padding(.top, 30)
            
            Spacer()
            Spacer()
            
            Image("getStarted")
                .resizable()
                .scaledToFit()
                .padding()
            
            Spacer()
            
            Button(action: {
                // Set hasCompletedOnboarding to true when the button is tapped
                hasCompletedViewOnboarding = true
                showOnboarding = false
                presentationMode.wrappedValue.dismiss() // Dismiss the onboarding view
            }) {
                Text("Continue")
                    .font(.system(size: 20, weight: .medium, design: .default)) // Change font weight to .medium
                    .foregroundColor(.black)
                    .frame(minWidth: 0, maxWidth: .infinity) // Makes the button expand to the full width of its container
                    .padding() // Adds padding inside the button, making it taller
                    .background(Color.yellow) // Use the color that matches your design
                    .cornerRadius(40) // Adjusts the corner radius to make the button round
                    .shadow(color: .gray, radius: 5, x: 0, y: 2) // Add drop shadow
                
            }
            .padding()
            Spacer()
            Spacer()
            
        }
    }
}

//needs sorting for part II of onboarding
//struct OnboardingViewTabGetStarted_Previews: PreviewProvider {
//    static var previews: some View {
////        OnboardingGetStarted(hasCompletedOnboarding: .constant(false))
//    }
//}
