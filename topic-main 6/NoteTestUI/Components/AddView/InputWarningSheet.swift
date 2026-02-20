//
//  InputWarningSheet.swift
//  Upto
//
//  Created by Elliot Gilford on 29/05/2024.
//

import Foundation
import SwiftUI

struct InputWarningSheet: View {
    let message: String
    @Binding var isPresented: Bool

    var body: some View {
        Text(message)
            .padding()
            .font(.system(size: 28))
            .padding()
        Spacer()
        Image("wand")
            .resizable()
            .scaledToFit()
            .frame(height: 400)
        Spacer()
        Button("OK") {
            isPresented = false
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 100)
        .foregroundColor(.white)
        .background(Color.black)
        .clipShape(Capsule())
        Spacer()
    }
}
