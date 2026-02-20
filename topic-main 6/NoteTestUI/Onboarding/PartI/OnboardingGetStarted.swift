//
//  OnboardingGetStarted.swift
//  Upto
//
//  Created by Elliot Gilford on 23/02/2024.
//



import Foundation
import SwiftUI

struct OnboardingGetStarted: View {
    @Binding var hasCompletedOnboarding: Bool // Add binding here
    @Binding var showOnboarding: Bool // Add binding here
    @Environment(\.presentationMode) var presentationMode

    var body: some View {
        VStack {
            Text("Enter your first note now.")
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
                print("Onboarding completed, updating hasCompletedOnboarding to true")
                print(hasCompletedOnboarding)
                hasCompletedOnboarding = true
                print(hasCompletedOnboarding)
                showOnboarding = false
                presentationMode.wrappedValue.dismiss() // Dismiss the onboarding view

                
                print(hasCompletedOnboarding)
            }) {
                Text("GET STARTED")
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

struct OnboardingGetStarted_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingGetStarted(hasCompletedOnboarding: .constant(false), showOnboarding: .constant(true))
    }
}
