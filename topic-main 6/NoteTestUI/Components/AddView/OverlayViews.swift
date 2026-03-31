//
//  OverlayViews.swift
//  Upto
//
//  Created by Elliot Gilford on 29/05/2024.
//

import Foundation
import SwiftUI
import AudioToolbox

struct LoadingView: View {
    /// Local state so each appearance runs `false → true` and restarts `repeatForever` (a sticky `Binding` stayed `true` after the first load and killed the animation).
    @State private var isRotating = false

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.black, lineWidth: 20)
                    .frame(width: 50, height: 50)
                    .overlay(
                        Circle()
                            .trim(from: 0, to: 1)
                            .stroke(
                                LinearGradient(
                                    gradient: Gradient(colors: [Color.black, Color.white]),
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                style: StrokeStyle(lineWidth: 20)
                            )
                    )
                    .rotationEffect(.degrees(isRotating ? 360 : 0))
                    .animation(Animation.linear(duration: 1).repeatForever(autoreverses: false), value: isRotating)
            }
            .padding(.top, 30)
        }
        .frame(width: 150, height: 150)
        .onAppear {
            isRotating = false
            DispatchQueue.main.async {
                isRotating = true
            }
        }
        .onDisappear {
            isRotating = false
        }
    }
}

struct SuccessView: View {
    @Binding var showPopAnimation: Bool
    @Binding var uploadSuccess: Bool
    
    var body: some View {
        VStack {
            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 50, height: 50)
                .foregroundColor(.black)
                .scaleEffect(showPopAnimation ? 2 : 1)
                .animation(.easeIn(duration: 0.4), value: showPopAnimation)
                .onAppear {
                    showPopAnimation = true
                    AudioServicesPlaySystemSound(1057)
                    let generator = UINotificationFeedbackGenerator()
                    generator.notificationOccurred(.success)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        showPopAnimation = false
                    }
                }
        }
        .padding()
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                uploadSuccess = false
            }
        }
    }
}

struct ErrorView: View {
    @Binding var showError: Bool
    
    var body: some View {
        VStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 50, height: 50)
                .foregroundColor(.red)
            Text("Failed to upload.")
        }
        .padding()
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                showError = false
            }
        }
    }
}
