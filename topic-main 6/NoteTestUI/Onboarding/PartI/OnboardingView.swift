//
//  OnboardingView.swift
//  Upto
//
//  Created by Elliot Gilford on 07/02/2024.
//

import Foundation
import SwiftUI

struct OnboardingView: View {
    @Binding var hasCompletedOnboarding: Bool
    @Binding var showOnboarding: Bool
    var body: some View {
        TabView {
            OnboardingAddNote()
            OnboardingNoteCategories()
            OnboardingNoteBoost()
            OnboardingNoteImages()
            OnboardingNoteDone()
            OnboardingGetStarted(hasCompletedOnboarding: $hasCompletedOnboarding, showOnboarding: $showOnboarding)
        }
        .tabViewStyle(PageTabViewStyle(indexDisplayMode: .always))
        .indexViewStyle(PageIndexViewStyle(backgroundDisplayMode: .always))
        
    }
}

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingView(hasCompletedOnboarding: .constant(false), showOnboarding: .constant(false))
    }
}
