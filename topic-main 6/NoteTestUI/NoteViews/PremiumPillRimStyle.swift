import SwiftUI

/// Bevel-style rim: mostly **black** edge with a **tight, low-opacity** cool-silver glint on the top-leading arc.
enum PremiumPillRimStyle {
    static let lineWidth: CGFloat = 1.1

    private static let silver: Color = Color(red: 0.82, green: 0.84, blue: 0.88)
    /// Inset the gradient a hair so the specular doesn’t sit on the sharp top-left point of the capsule.
    private static let rimStart = UnitPoint(x: 0.20, y: 0.24)
    private static let rimEnd = UnitPoint(x: 0.95, y: 0.96)

    /// White / very light fill — category chips, unselected time filters.
    static var lightBackgroundStroke: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color.black.opacity(0.24), location: 0.0),
                // Tight, low-watt glint (not on the very corner); mostly black.
                .init(color: Color.black.opacity(0.28), location: 0.06),
                .init(color: silver.opacity(0.055), location: 0.11),
                .init(color: Color.black.opacity(0.32), location: 0.16),
                .init(color: Color.black.opacity(0.42), location: 0.40),
                .init(color: Color.black.opacity(0.52), location: 0.65),
                .init(color: Color.black.opacity(0.60), location: 1.0)
            ],
            startPoint: rimStart,
            endPoint: rimEnd
        )
    }

    /// Black fill (e.g. selected time pill) — almost all ink; barely-there cool highlight at the corner.
    static var darkBackgroundStroke: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color.black.opacity(0.20), location: 0.0),
                .init(color: silver.opacity(0.04), location: 0.08),
                .init(color: Color.black.opacity(0.30), location: 0.14),
                .init(color: Color.black.opacity(0.50), location: 0.38),
                .init(color: Color.black.opacity(0.64), location: 0.68),
                .init(color: Color.black.opacity(0.78), location: 0.92),
                .init(color: Color.black.opacity(0.88), location: 1.0)
            ],
            startPoint: rimStart,
            endPoint: rimEnd
        )
    }
}

extension View {
    /// Subtle float like the reference — stronger lift on the dark (selected) segment.
    func premiumPillDropShadow(darkFill: Bool) -> some View {
        shadow(
            color: Color.black.opacity(darkFill ? 0.30 : 0.09),
            radius: darkFill ? 3.0 : 2.0,
            x: 0,
            y: darkFill ? 2.0 : 1.0
        )
    }
}
