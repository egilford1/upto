//
//  PlaceholderTextView.swift
//  Upto
//
//  Created by Elliot Gilford on 29/05/2024.
//

import Foundation
import SwiftUI

struct PlaceholderTextView: View {
    @Binding var textEntry: String
    @Binding var placeholderText: String
    @FocusState var isTextEditorFocused: Bool
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            if textEntry.isEmpty {
                Text(placeholderText)
                    .foregroundColor(.gray)
                    .padding(.horizontal, 34)
                    .padding(.vertical, 20)
                    .padding(.top, 8)
                    .transition(.opacity)
                    .onAppear { startTyping() }
                Rectangle()
                    .fill(Color.black)
                    .frame(width: 2, height: 22)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 24)
                    .opacity(isTextEditorFocused ? 1 : 0)
                    .animation(Animation.linear(duration: 0.5).repeatForever(autoreverses: true), value: isTextEditorFocused)
                    .onAppear { self.isTextEditorFocused = true }
            }
            TextEditor(text: $textEntry)
                .disableAutocorrection(true)
                .frame(minHeight: 200, maxHeight: .infinity)
                .padding()
                .background(Color.white)
                .foregroundColor(.black)
                .border(Color.clear, width: 0)
                .cornerRadius(8)
                .opacity(textEntry.isEmpty ? 0 : 1)
                .onTapGesture {
                    if textEntry.isEmpty { self.textEntry = " " }
                }
                .onChange(of: textEntry) { newValue in
                    if newValue == " " { self.textEntry = "" }
                }
                .focused($isTextEditorFocused)
            Spacer()
        }
    }

    func startTyping() {
        // Implement the startTyping function here
    }
}
