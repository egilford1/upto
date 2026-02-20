//
//  OnboardingNoteImages.swift
//  Upto
//
//  Created by Elliot Gilford on 07/02/2024.
//

import Foundation
import SwiftUI

struct OnboardingNoteImages: View {
    let topics = [
        ("Select your own", "uploadImage"),
        ("Generate AI images from your note", "aiImage")
    ]

    var body: some View {
        VStack {
            Text("Bring notes to life with images:")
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
            Image("onboardingScreenshot4")
                .resizable()
                .scaledToFit()
                .padding(.top, 20)

            Spacer()
        }
    }
}

struct OnboardingNoteImages_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingNoteBoost()
    }
}
