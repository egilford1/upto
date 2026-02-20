//
//  OnboardingViewTab.swift
//  Upto
//
//  Created by Elliot Gilford on 09/03/2024.
//

import Foundation
import SwiftUI

struct OnboardingViewTab: View {
    @Binding var hasCompletedViewOnboarding: Bool
    @State private var showOnboarding: Bool = true

    var body: some View {
        TabView {
            OnboardingViewTabIntro()
            OnboardingViewTabFilters()
            OnboardingViewTabShortlist()
            OnboardingViewTabGetStarted(hasCompletedViewOnboarding: $hasCompletedViewOnboarding, showOnboarding: $showOnboarding)
        }
        .tabViewStyle(PageTabViewStyle(indexDisplayMode: .always))
        .indexViewStyle(PageIndexViewStyle(backgroundDisplayMode: .always))
        
    }
}

//struct OnboardingViewTab_Previews: PreviewProvider {
//    static var previews: some View {
//        OnboardingView(hasCompletedOnboarding: .constant(false))
//    }
//}
