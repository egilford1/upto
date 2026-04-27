import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Width ÷ height of the reference stack icon art (1024×945).
private let collectionStackIconAspectRatio: CGFloat = 1024 / 945

/// How far each behind-card is stepped right, as a fraction of card width (higher = reads more like a deck).
private let collectionStackPeekFraction: CGFloat = 0.20

/// Visible outline for a “behind” card: top & bottom straights run from `visibleFromX` to the rear corners
/// (aligned with the card in front), plus right edge and both right-hand corners.
private func collectionStackBackCardVisiblePath(rect: CGRect, cornerRadius: CGFloat, visibleFromX: CGFloat) -> Path {
    let ox = rect.minX
    let yTop = rect.minY
    let cardW = rect.width
    let cardH = rect.height
    let yBottom = yTop + cardH
    let r = min(cornerRadius, cardW * 0.5, cardH * 0.5)
    let xTop0 = max(visibleFromX, ox + r)
    let xTop1 = ox + cardW - r
    let xBot0 = max(visibleFromX, ox + r)
    var p = Path()
    guard xTop0 < xTop1 - 0.25 else {
        return p
    }
    p.move(to: CGPoint(x: xTop0, y: yTop))
    p.addLine(to: CGPoint(x: xTop1, y: yTop))
    p.addArc(
        center: CGPoint(x: ox + cardW - r, y: yTop + r),
        radius: r,
        startAngle: .degrees(-90),
        endAngle: .degrees(0),
        clockwise: false
    )
    p.addLine(to: CGPoint(x: ox + cardW, y: yBottom - r))
    p.addArc(
        center: CGPoint(x: ox + cardW - r, y: yBottom - r),
        radius: r,
        startAngle: .degrees(0),
        endAngle: .degrees(90),
        clockwise: false
    )
    let xBotRight = ox + cardW - r
    if xBot0 < xBotRight - 0.25 {
        p.addLine(to: CGPoint(x: xBot0, y: yBottom))
    }
    return p
}

/// Stack-of-cards collection mark: three rounded rects stepped right (outline matches reference).
struct CollectionStackCardsGlyph: View {
    enum Style {
        /// Tonal context (badges on cards / sheets): slightly soft black.
        case layeredSurface
        /// Tab bar / toolbar template tint.
        case flatTemplate
    }

    var symbolSize: CGFloat
    var style: Style = .layeredSurface

    var body: some View {
        CollectionStackCardsGlyphDrawn(symbolSize: symbolSize, style: style)
            .frame(width: frameWidth, height: frameHeight, alignment: .center)
            .accessibilityHidden(true)
    }

    private var frameWidth: CGFloat { symbolSize * collectionStackIconAspectRatio }
    private var frameHeight: CGFloat { symbolSize }

    #if canImport(UIKit)
    /// Bar button / tab: template `UIImage` rasterized from the vector glyph.
    @MainActor
    static func barButtonImage(pointSize: CGFloat = 22) -> UIImage? {
        let h = pointSize * 1.02
        let w = h * collectionStackIconAspectRatio
        let view = CollectionStackCardsGlyph(symbolSize: h, style: .flatTemplate)
            .frame(width: w, height: h)
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: w, height: h)
        renderer.scale = UIScreen.main.scale
        return renderer.uiImage?.withRenderingMode(.alwaysTemplate)
    }
    #endif
}

// MARK: - Drawn glyph (masked rear layers so strokes don’t show through the front face)

private struct CollectionStackCardsGlyphDrawn: View {
    var symbolSize: CGFloat
    var style: CollectionStackCardsGlyph.Style

    private let layers = 3

    var body: some View {
        let cardH = symbolSize * 0.88
        let f = collectionStackPeekFraction
        let cardW = cardH * collectionStackIconAspectRatio / (1 + f * 2)
        let peek = cardW * f
        /// Slightly smaller than `peek` so a sliver of top/bottom straight sits past the card in front
        /// (matches stacked-stationery line art; `0.24` alone hides straights behind the front face).
        let corner = min(cardW * 0.22, peek * 0.88, cardH * 0.24)
        let lineWidth = max(1, symbolSize * 0.065)
        let stackW = cardW + CGFloat(layers - 1) * peek

        let yTop = (symbolSize - cardH) / 2

        Canvas { context, _ in
            let strokeStyle = StrokeStyle(lineWidth: lineWidth, lineJoin: .round)

            // Back → front so joins read cleanly; rear layers use explicit “sliver” paths so top/bottom
            // horizontals run flush from the card-in-front’s right edge (no clipped-off straights).
            for i in (0..<layers).reversed() {
                let ox = CGFloat(i) * peek
                let rect = CGRect(x: ox, y: yTop, width: cardW, height: cardH)
                let path: Path
                if i == 0 {
                    path = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
                } else {
                    let behindFrontRightX = CGFloat(i - 1) * peek + cardW
                    path = collectionStackBackCardVisiblePath(
                        rect: rect,
                        cornerRadius: corner,
                        visibleFromX: behindFrontRightX
                    )
                }
                context.stroke(path, with: .color(strokeColor), style: strokeStyle)
            }
        }
        .frame(width: stackW, height: symbolSize, alignment: .center)
    }

    private var strokeColor: Color {
        switch style {
        case .layeredSurface:
            return Color.black.opacity(0.88)
        case .flatTemplate:
            return Color.black
        }
    }
}

struct CollectionIconBadge: View {
    enum Variant: Equatable {
        case singleCard
        case multipleCards
    }

    var size: CGFloat = 28
    var variant: Variant = .singleCard

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.95))
                .overlay(
                    Circle().stroke(Color.black.opacity(0.9), lineWidth: 1.5)
                )
            if variant == .singleCard {
                CollectionSingleCardGlyph(symbolSize: size * 0.62, style: .layeredSurface)
            } else {
                CollectionStackCardsGlyph(symbolSize: size * 0.62, style: .layeredSurface)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Collection")
    }
}

/// One-card collection mark using the same geometry and stroke weight as the front card
/// in `CollectionStackCardsGlyphDrawn`, so single/multi icons feel like one system.
private struct CollectionSingleCardGlyph: View {
    var symbolSize: CGFloat
    var style: CollectionStackCardsGlyph.Style

    var body: some View {
        let cardH = symbolSize * 0.88
        let f = collectionStackPeekFraction
        let cardW = cardH * collectionStackIconAspectRatio / (1 + f * 2)
        let peek = cardW * f
        let corner = min(cardW * 0.22, peek * 0.88, cardH * 0.24)
        let lineWidth = max(1, symbolSize * 0.065)
        let rect = CGRect(x: 0, y: (symbolSize - cardH) / 2, width: cardW, height: cardH)
        let path = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)

        Canvas { context, _ in
            context.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        .frame(width: cardW, height: symbolSize, alignment: .center)
    }

    private var strokeColor: Color {
        switch style {
        case .layeredSurface:
            return Color.black.opacity(0.88)
        case .flatTemplate:
            return Color.black
        }
    }
}

#if DEBUG
// MARK: - Xcode Canvas (tune the glyph here)

/// Open `CollectionIconBadge.swift` and run the Preview on this struct to verify the mark.
struct CollectionStackIconPreviewLab: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Collections glyph — flat")
                    .font(.headline)
                HStack(spacing: 32) {
                    ForEach([16.0, 23.0, 34.0, 48.0], id: \.self) { pt in
                        VStack {
                            CollectionStackCardsGlyph(symbolSize: pt, style: .flatTemplate)
                            Text("\(Int(pt)) pt")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("On light / gray / dark backgrounds")
                    .font(.headline)
                HStack(spacing: 20) {
                    CollectionStackCardsGlyph(symbolSize: 34, style: .layeredSurface)
                        .padding(12)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    CollectionStackCardsGlyph(symbolSize: 34, style: .flatTemplate)
                        .padding(12)
                        .background(Color(white: 0.92))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Group {
                        if let ui = CollectionStackCardsGlyph.barButtonImage(pointSize: 34) {
                            Image(uiImage: ui)
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 34 * collectionStackIconAspectRatio, height: 34)
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(12)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Text("Circle badge (card chrome)")
                    .font(.headline)
                HStack(spacing: 24) {
                    CollectionIconBadge(size: 28)
                    CollectionIconBadge(size: 36)
                }
                Text("Bar button size (~22 pt baseline)")
                    .font(.headline)
                CollectionStackCardsGlyph(symbolSize: 22 * 1.02, style: .flatTemplate)
            }
            .padding()
        }
    }
}

#Preview("Collections icon lab") {
    CollectionStackIconPreviewLab()
}

#Preview("Glyph-only @ 23 pt") {
    CollectionStackCardsGlyph(symbolSize: 23, style: .flatTemplate)
        .padding(40)
        .background(Color(white: 0.95))
}
#endif
