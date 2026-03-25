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
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        ZStack(alignment: .topTrailing) {
            TabView {
                OnboardingViewTabIntro()
                OnboardingViewTabFilters()
                OnboardingViewTabShortlist()
                OnboardingViewTabGetStarted(hasCompletedViewOnboarding: $hasCompletedViewOnboarding, showOnboarding: $showOnboarding)
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .always))
            .indexViewStyle(PageIndexViewStyle(backgroundDisplayMode: .always))

            Button {
                hasCompletedViewOnboarding = true
                showOnboarding = false
                presentationMode.wrappedValue.dismiss()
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

//struct OnboardingViewTab_Previews: PreviewProvider {
//    static var previews: some View {
//        OnboardingView(hasCompletedOnboarding: .constant(false))
//    }
//}
