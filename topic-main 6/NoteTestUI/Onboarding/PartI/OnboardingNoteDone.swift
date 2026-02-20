//
//  OnboardingNoteDone.swift
//  Upto
//
//  Created by Elliot Gilford on 23/02/2024.
//

import Foundation
import SwiftUI

struct OnboardingNoteDone: View {
    let topics = [
        ("A new note starts", "noteDone"),
        ("Saved notes show in the view tab", "viewButton")
    ]

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                            Text("Click ")
                                .font(.system(size: 30, weight: .bold))
                            Button(action: {}) { // Since the button doesn't need to do anything
                                Text("Done")
                                    .font(.system(size: 14, weight: .light))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.yellow)
                                    .cornerRadius(20)
                                    .shadow(radius: 3)
                            }
                            Text(" to save your")
                                .font(.system(size: 30, weight: .bold))
//                            Text(" note")
//                            .font(.system(size: 30, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 20)
                        .padding(.top, 30)
            Text("note.")
                .font(.system(size: 30, weight: .bold))
                .padding(.leading, 20)
//                            Text(" note")
//                            .font(.system(size: 30, weight: .bold))
            
            ForEach(topics, id: \.0) { topic, imageName in
                HStack {
                    Image(imageName) // Use your custom image
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                        .foregroundColor(.black) // ForegroundColor won't affect imported images, so it's safe to remove if not needed

                    Text(topic)
                        .font(.system(size: 26))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 20)
                .padding(.top, 5)
                
            }
            
            Spacer()
            
            // If you have a phone screenshot to include at the bottom, ensure the asset name matches
            Image("onboardingScreenshot5")
                .resizable()
                .scaledToFit()
                .padding(.top, 20)

            Spacer()
        }
    }
}

struct OnboardingNoteDone_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingNoteBoost()
    }
}
