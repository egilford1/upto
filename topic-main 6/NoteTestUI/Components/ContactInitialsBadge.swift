import SwiftUI

struct ContactInitialsBadge: View {
    let name: String
    var size: CGFloat = 28

    var body: some View {
        let initials = ContactInitialsBadge.initials(from: name)
        if initials.isEmpty {
            EmptyView()
        } else {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.95))
                    .overlay(
                        Circle().stroke(Color.black.opacity(0.9), lineWidth: 1.5)
                    )
                Text(initials)
                    .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                    .foregroundColor(.black)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .padding(2)
            }
            .frame(width: size, height: size)
            .accessibilityLabel("Contact \(name)")
        }
    }

    static func initials(from rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }

        let parts = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0) }
            .filter { !$0.isEmpty }

        guard let first = parts.first else { return "" }
        let firstInitial = first.unicodeScalars.first.map { String(Character($0)).uppercased() } ?? ""

        if parts.count == 1 {
            return firstInitial
        }

        let last = parts.last ?? first
        let lastInitial = last.unicodeScalars.first.map { String(Character($0)).uppercased() } ?? ""

        // First + last handles "laurits just" -> "LJ" and "Mary Jane Watson" -> "MW".
        return (firstInitial + lastInitial)
    }
}

