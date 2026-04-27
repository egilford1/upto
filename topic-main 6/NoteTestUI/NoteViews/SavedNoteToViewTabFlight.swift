import SwiftUI
import UIKit

/// Named coordinate space for the Add screen container (header + composer) so flight paths line up.
enum AddTabContentCoordinateSpace {
    static let name = "addTabContentSpace"
}

struct AddComposerContentFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

struct ViewTabHeaderSegmentFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

struct SavedNoteToViewTabFlightOverlay: View {
    let entry: NoteEntry
    var prefetchedCover: UIImage?
    var startRect: CGRect
    var endRect: CGRect
    var reduceMotion: Bool
    var onViewTabAbsorb: (() -> Void)? = nil
    var onComplete: () -> Void

    @State private var progress: CGFloat = 0
    @State private var didStartFlight: Bool = false

    /// Wall-clock length; “linger” and “quick home” come from time remaps below, not a longer drag overall.
    private let totalDuration: TimeInterval = 1.9

    var body: some View {
        GeometryReader { geo in
            let start = resolveStart(in: geo)
            let end = resolveEnd(in: geo)
            let t = progress
            let tPath = pathProgress(raw: t)
            let pos0 = pointOnArc(start: start, end: end, tRaw: tPath)
            // Pull the last few *path* samples into the “View” tab (use `tPath` so it tracks the sped-up home leg).
            let wPull: CGFloat = tPath > 0.86 ? (tPath - 0.86) / 0.14 : 0
            let sPull: CGFloat = wPull * wPull * (3.0 - 2.0 * wPull)
            let pos = CGPoint(
                x: pos0.x + (end.x - pos0.x) * 0.12 * sPull,
                y: pos0.y + (end.y - pos0.y) * 0.12 * sPull
            )
            // Flatter, wider hump = stays at (near) full scale longer; scale is keyed to `t` so it can peak while the path idles.
            let hump: CGFloat = pow(sin(.pi * t), 0.25)
            // Slightly larger at peak than a typical View-tab card, then it shrinks and fades into the header control.
            let nearPeak: CGFloat = pow(sin(.pi * t), 1.15)
            let peakBoost: CGFloat = 1.0 + 0.12 * nearPeak
            // Keep scale in a readable range: `scaleEffect` is multiplicative on `StoryCard`. Values near 0.1 read as a dot; use ~0.8→~1.35 so it’s always “card-sized”.
            let baseScale: CGFloat = (0.76 + 0.52 * hump) * peakBoost
            // Sink: starts after the “full + linger” window so the card reads big for longer, then tucks in.
            let sinkT = max(0, min(1, (t - 0.7) / 0.3))
            let endFade: CGFloat = 1.0 - sinkT * sinkT * sinkT
            // Slower falloff: opacity stays higher longer than 1:1 with `endFade` (e.g. when endFade is 0.4, opacity ~0.63 instead of 0.4).
            let opacity: CGFloat = pow(max(0, endFade), 0.5)
            // Shrink a bit more as it homes, plus a “pinch” tuck in the last segment of the path.
            let baseTie: CGFloat = 0.35 + 0.65 * endFade
            let tail: CGFloat = tPath > 0.78 ? min(1, (tPath - 0.78) / 0.22) : 0
            let pinch: CGFloat = tPath > 0.78 ? 1.0 - 0.14 * (tail * tail) : 1.0
            let scaleTie: CGFloat = baseTie * pinch
            let displayScale: CGFloat = baseScale * scaleTie
            let lean: Double = t < 0.07
                ? 0
                : 0.95 * sin(Double((t - 0.07) / 0.93) * .pi) * (1.0 - Double(sinkT)) * 0.75

            ZStack {
                if !reduceMotion {
                    StoryCard(entry: entry, isFavorited: false, onFavorite: {}, carouselLayout: .full, prefetchedCover: prefetchedCover)
                        .scaleEffect(displayScale, anchor: .center)
                        .rotationEffect(.degrees(lean))
                        .opacity(opacity)
                        .position(x: pos.x, y: pos.y)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .onAppear { runIfNeeded() }
        }
    }

    /// Much of the path is compressed into the end of the timeline so the “into View” leg feels quicker, while the first half can feel big + linger.
    private func pathProgress(raw t: CGFloat) -> CGFloat {
        if t <= 0.52 {
            return (t / 0.52) * 0.26
        } else {
            return 0.26 + (t - 0.52) / 0.48 * 0.74
        }
    }

    private func resolveStart(in geo: GeometryProxy) -> CGPoint {
        if startRect != .zero {
            return CGPoint(x: startRect.midX, y: startRect.midY)
        }
        return CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.48)
    }

    private func resolveEnd(in geo: GeometryProxy) -> CGPoint {
        if endRect != .zero {
            // Visual center of the “View” label row; tiny upward bias reads closer to the text cap height.
            return CGPoint(x: endRect.midX, y: endRect.midY - 0.5)
        }
        return CGPoint(x: geo.size.width * 0.5, y: 52)
    }

    private func runIfNeeded() {
        guard !didStartFlight else { return }
        didStartFlight = true
        if reduceMotion {
            onComplete()
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        progress = 0
        withAnimation(
            .timingCurve(0.18, 0.2, 0.15, 1, duration: totalDuration)
        ) {
            progress = 1
        }
        // `onChange(of: progress)` is unreliable with implicit layer animation. Fire absorb on a fixed delay aligned with the path “home” (see `pathProgress` / `totalDuration`).
        let absorbDelay = totalDuration * 0.56
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, absorbDelay) * 1_000_000_000))
            onViewTabAbsorb?()
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((totalDuration + 0.04) * 1_000_000_000))
            onComplete()
        }
    }

    /// Curved start, then a straight “home” to the measured tab center. `quad(m)` is the full arc for m∈0…1; we run m up to 0.72, then lerp to the true end.
    private func pointOnArc(start: CGPoint, end: CGPoint, tRaw: CGFloat) -> CGPoint {
        let t = min(1, max(0, tRaw))
        let a = CGPoint(x: start.x, y: start.y + 40)
        let b = end
        let c = CGPoint(
            x: (a.x + b.x) * 0.5,
            y: (a.y + b.y) * 0.5 - 32
        )
        func quad(_ m: CGFloat) -> CGPoint {
            let u = 1.0 - m
            return CGPoint(
                x: u * u * a.x + 2.0 * u * m * c.x + m * m * b.x,
                y: u * u * a.y + 2.0 * u * m * c.y + m * m * b.y
            )
        }
        let k: CGFloat = 0.72
        let mMax: CGFloat = 0.72
        if t <= k {
            let m = t / k * mMax
            return quad(m)
        } else {
            let pBlend = quad(mMax)
            let pEnd = quad(1.0)
            let u = (t - k) / (1.0 - k)
            let s = u * u * (3.0 - 2.0 * u)
            return CGPoint(
                x: pBlend.x + (pEnd.x - pBlend.x) * s,
                y: pBlend.y + (pEnd.y - pBlend.y) * s
            )
        }
    }
}
