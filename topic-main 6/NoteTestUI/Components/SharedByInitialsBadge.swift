import SwiftUI

struct SharedByInitialsBadge: View {
    let name: String
    var size: CGFloat = 28

    var body: some View {
        let initials = ContactInitialsBadge.initials(from: name)
        if initials.isEmpty {
            EmptyView()
        } else {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.9))
                Text(initials)
                    .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(2)
            }
            .frame(width: size, height: size)
            .accessibilityLabel("Shared by \(name)")
        }
    }
}
