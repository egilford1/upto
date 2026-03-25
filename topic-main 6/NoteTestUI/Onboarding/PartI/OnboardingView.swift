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
        ZStack(alignment: .topTrailing) {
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

            Button {
                hasCompletedOnboarding = true
                showOnboarding = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .padding(.top, 12)
            .padding(.trailing, 16)
        }
    }
}

struct OnboardingView_Previews: PreviewProvider {
    static var previews: some View {
        OnboardingView(hasCompletedOnboarding: .constant(false), showOnboarding: .constant(false))
    }
}
