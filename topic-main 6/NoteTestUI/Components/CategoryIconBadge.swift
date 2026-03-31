import SwiftUI

struct CategoryIconBadge: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.95))
                .overlay(
                    Circle().stroke(Color.black.opacity(0.9), lineWidth: 1.5)
                )
            Image(systemName: "tag")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundColor(.black)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Category")
    }
}
