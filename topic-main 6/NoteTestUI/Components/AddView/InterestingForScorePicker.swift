//
//  InterestingForScorePicker.swift
//  Upto
//
//  1–7 “surf report” bar selector for entry rating on the Add screen.
//

import SwiftUI
import UIKit

private enum InterestingForBarHaptics {
    private static let impact = UIImpactFeedbackGenerator(style: .medium)

    static func tick() {
        impact.prepare()
        impact.impactOccurred()
    }
}

enum InterestingForDescriptors {
    static let labels: [String] = [
        "Fleeting",
        "Passing",
        "Good",
        "Great",
        "Epic",
        "Legendary",
        "Timeless"
    ]

    static func descriptor(for score: Int) -> String {
        let i = min(max(score, 1), InterestingForStorage.ratingCount) - 1
        return labels[i]
    }
}

/// Maps 1…7 into existing Firestore `timeFrame` values for sort / boost logic.
enum InterestingForStorage {
    static let ratingCount: Int = 7

    static func timeFrame(for score: Int) -> String {
        let s = min(max(score, 1), ratingCount)
        switch s {
        case 1: return "Week"
        case 2...4: return "Month"
        default: return "Year"
        }
    }

    /// Decode helper: scores stored as 8…10 are legacy 1–10 scale; map into 1…7. Values 1…7 are kept as-is.
    static func normalizedStoredScore(_ raw: Int) -> Int {
        let c = min(max(raw, 1), 10)
        if c > ratingCount {
            return Int((Double(c - 1) / 9.0 * Double(ratingCount - 1)).rounded()) + 1
        }
        return min(c, ratingCount)
    }
}

struct InterestingForScorePicker: View {
    @Binding var selectedScore: Int
    var showsHeader: Bool = true
    var leadingAlignInset: CGFloat = 2
    var onUserInteracted: (() -> Void)? = nil
    var onSelectionEnded: ((Int) -> Void)? = nil

    /// Extend bars downward while keeping top peak alignment.
    private let canvasH: CGFloat = 50
    private let padV: CGFloat = 2
    /// Each bar width as a fraction of chart width—hairline-style vertical marks, not wide bars.
    private let barWidthFraction: CGFloat = 0.05
    private let barLineMinWidth: CGFloat = 1.25
    private let barLineMaxWidth: CGFloat = 2.25
    private let ratingCount = InterestingForStorage.ratingCount

    private var headerColor: Color { Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255) }
    private var scoreColor: Color { Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255) }

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: leadingAlignInset)
            VStack(alignment: .leading, spacing: 8) {
                if showsHeader {
                    Text("ENTRY RATING")
                        .font(.system(size: 11, weight: .semibold))
                        .kerning(0.08 * 11)
                        .foregroundColor(headerColor)
                        .textCase(.uppercase)
                }
                ZStack(alignment: .topLeading) {
                    barChart

                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("\(min(max(selectedScore, 1), ratingCount))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(scoreColor)
                        Text(" – ")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(scoreColor)
                        Text(InterestingForDescriptors.descriptor(for: selectedScore))
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(scoreColor)
                    }
                    .padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var barChart: some View {
        GeometryReader { geo in
            let innerW = max(geo.size.width, 0)
            let innerH = canvasH - padV * 2
            let n = CGFloat(ratingCount)
            let rawBarW = innerW * barWidthFraction
            let barW = min(
                max(rawBarW, barLineMinWidth),
                barLineMaxWidth,
                innerW > 0 ? innerW / max(n, 1) : barLineMaxWidth
            )
            /// Leading edges: bar 1 flush with chart start (same as first pill), last bar trailing at chart end.
            let span = max(innerW - barW, 0)
            let minBarH = innerH * 0.08

            ZStack(alignment: .topLeading) {
                Color.white

                ForEach(0..<ratingCount, id: \.self) { i in
                    let barScore = i + 1
                    let t = pow(Double(barScore) / Double(ratingCount), 2.0)
                    let h = minBarH + CGFloat(t) * (innerH - minBarH)
                    let baseL = Double((72.0 - (Double(barScore) / Double(ratingCount)) * 72.0).rounded()) / 100.0
                    let inSelectedRange = barScore <= min(max(selectedScore, 1), ratingCount)
                    let L = inSelectedRange ? max(baseL * 0.58, 0.06) : baseL
                    let fill = Color(white: L)
                    let alpha = inSelectedRange ? 1.0 : 0.2
                    let x: CGFloat = n > 1 ? (CGFloat(i) / (n - 1)) * span : 0

                    Capsule(style: .continuous)
                        .fill(fill.opacity(alpha))
                        .frame(width: barW, height: max(h, 1))
                        .offset(x: x, y: padV + innerH - max(h, 1))
                }
            }
            .frame(width: geo.size.width, height: canvasH)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        applySelection(relativeX: value.location.x, innerW: innerW, shouldNotifyEnd: false)
                    }
                    .onEnded { value in
                        applySelection(relativeX: value.location.x, innerW: innerW, shouldNotifyEnd: true)
                    }
            )
        }
        .frame(height: canvasH)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func applySelection(relativeX x: CGFloat, innerW: CGFloat, shouldNotifyEnd: Bool) {
        guard innerW > 0 else { return }
        let segment = innerW / CGFloat(ratingCount)
        let idx = min(max(Int(x / segment), 0), ratingCount - 1)
        let newScore = idx + 1
        if newScore != selectedScore {
            selectedScore = newScore
            InterestingForBarHaptics.tick()
        }
        if shouldNotifyEnd {
            onUserInteracted?()
            onSelectionEnded?(selectedScore)
        }
    }
}

#if DEBUG
struct InterestingForScorePicker_Previews: PreviewProvider {
    static var previews: some View {
        InterestingForScorePicker(selectedScore: .constant(4))
            .padding()
            .background(Color.white)
    }
}
#endif
