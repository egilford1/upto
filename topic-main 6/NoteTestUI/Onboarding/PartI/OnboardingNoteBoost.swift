//
//  OnboardingNoteBoost.swift
//  Upto
//
//  Created by Elliot Gilford on 07/02/2024.
//



import Foundation
import SwiftUI

struct OnboardingNoteBoost: View {
    let topics = [
        ("One week", "7daycalendar"),
        ("One month", "31daycalendar"),
        ("One year", "365daycalendar")
    ]

    var body: some View {
        VStack {
            Text("Choose how long topics remain important for:")
                .font(.system(size: 30, weight: .bold, design: .default))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
                .padding(.top, 30)
            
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
            Image("onboardingScreenshot3")
                .resizable()
                .scaledToFit()
                .padding(.top, 20)

            Spacer()
        }
    }
}

struct OnboardingNoteBoost_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingNoteBoost()
    }
}


