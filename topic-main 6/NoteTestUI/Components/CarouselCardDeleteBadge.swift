import SwiftUI
import UIKit

/// Shared “delete mode” (× badges) for every horizontal `StoryCard` strip — View tab category rows, Collections tab rows, etc.
/// All carousels read the same instance so a long-press on one card enables badges everywhere.
final class CarouselDeleteModeStore: ObservableObject {
    @Published var isActive: Bool = false

    func toggleWithHaptics() {
        isActive.toggle()
        CarouselDeleteModeHaptics.impactForToggle(deleteModeNowOn: isActive)
    }

    /// No haptics (tab change, data reset).
    func deactivate() {
        isActive = false
    }
}

/// The × chip — `CarouselDeleteCornerControl` also draws this; keep for reuse if needed.
struct CarouselCardDeleteBadge: View {
    var action: () -> Void

    private let hitSide: CGFloat = 48
    private let iconPointSize: CGFloat = 20

    var body: some View {
        Button(action: action) {
            ZStack {
                Color.clear
                    .frame(width: hitSide, height: hitSide)
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: iconPointSize, weight: .semibold))
                    .foregroundColor(.black.opacity(0.8))
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.9))
                    )
                    .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 1)
            }
        }
        .buttonStyle(CarouselDeleteCornerButtonStyle())
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel("Delete")
    }
}

/// Snappy, reliable tap for the full corner area (big hit test).
private struct CarouselDeleteCornerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Fills the **top-trailing** region of a card (most of the top-right quadrant) with one tappable surface so
/// horizontal `ScrollView` and small icons don’t drop taps.
private struct CarouselDeleteCornerControl: View {
    var action: () -> Void
    var cardSize: CGSize

    private var hitWidth: CGFloat {
        min(max(cardSize.width * 0.78, 100), 148)
    }

    private var hitHeight: CGFloat {
        min(max(cardSize.height * 0.52, 84), 108)
    }

    private let iconSize: CGFloat = 20

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .frame(width: hitWidth, height: hitHeight)
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundColor(.black.opacity(0.8))
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.9))
                    )
                    .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 1)
                    .padding(.top, 2)
                    .padding(.trailing, 2)
                    .allowsHitTesting(false)
            }
            .frame(width: hitWidth, height: hitHeight, alignment: .topTrailing)
            .contentShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
        .buttonStyle(CarouselDeleteCornerButtonStyle())
        .accessibilityLabel("Delete")
    }
}

// MARK: - Remove animation + delete overlay

private struct CarouselDeleteOverlayModifier: ViewModifier {
    let isActive: Bool
    let onDelete: () -> Void

    /// 0 = idle, 1 = nudge up, 2 = drop / fade
    @State private var removePhase: Int = 0

    private var yOffset: CGFloat {
        switch removePhase {
        case 1: return -3
        case 2: return 8
        default: return 0
        }
    }

    private var contentOpacity: Double {
        removePhase == 2 ? 0 : 1
    }

    private var contentScale: CGFloat {
        removePhase == 2 ? 0.98 : 1
    }

    func body(content: Content) -> some View {
        content
            .offset(y: yOffset)
            .opacity(contentOpacity)
            .scaleEffect(contentScale)
            .overlay(alignment: .topTrailing) {
                if isActive, removePhase == 0 {
                    GeometryReader { geo in
                        CarouselDeleteCornerControl(
                            action: { startRemoveSequence() },
                            cardSize: geo.size
                        )
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topTrailing)
                    }
                }
            }
            .onChange(of: isActive) { newValue in
                if !newValue {
                    removePhase = 0
                }
            }
    }

    private func startRemoveSequence() {
        guard removePhase == 0, isActive else { return }
        withAnimation(.spring(response: 0.2, dampingFraction: 0.78)) {
            removePhase = 1
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000) // 0.1s
            guard removePhase == 1 else { return }
            CarouselDeleteModeHaptics.successOnDelete()
            withAnimation(.easeIn(duration: 0.2)) {
                removePhase = 2
            }
            try? await Task.sleep(nanoseconds: 220_000_000) // 0.22s
            guard removePhase == 2 else { return }
            onDelete()
        }
    }
}

extension View {
    func carouselCardDeleteOverlay(isActive: Bool, onDelete: @escaping () -> Void) -> some View {
        modifier(CarouselDeleteOverlayModifier(isActive: isActive, onDelete: onDelete))
    }
}

// MARK: - Horizontal carousel: let long-press win over scroll delay

/// SwiftUI horizontal `ScrollView` often delays delivery to children; long press then never fires. Disable for the nearest enclosing `UIScrollView`.
struct HorizontalScrollDelaysContentTouchesFix: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            guard let sv = Self.enclosingScrollView(from: uiView) else { return }
            sv.delaysContentTouches = false
            // Don’t let a tiny wiggle cancel the `Button` / × in the card corner (default `true` often drops the tap).
            sv.canCancelContentTouches = false
        }
    }

    private static func enclosingScrollView(from view: UIView) -> UIScrollView? {
        var current: UIView? = view.superview
        while let c = current {
            if let s = c as? UIScrollView { return s }
            current = c.superview
        }
        return nil
    }
}

/// Spring used when a carousel note is removed and neighbors fill the space (drives `withAnimation` in View tab + layout).
enum CarouselDeleteLayoutAnimation {
    /// Short, tight spring so the strip snaps closed right after the delete micro-animation, not on network round-trip.
    static var deleteReflowSpring: Animation {
        .spring(response: 0.28, dampingFraction: 0.94)
    }
}

enum CarouselDeleteModeHaptics {
    static func impactForToggle(deleteModeNowOn: Bool) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle = deleteModeNowOn ? .medium : .light
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        g.impactOccurred()
    }

    /// When the user commits a delete (end of the exit micro-animation, before the model updates).
    static func successOnDelete() {
        let g = UINotificationFeedbackGenerator()
        g.prepare()
        g.notificationOccurred(.success)
    }
}

extension NoteEntry {
    /// Stable key for press-down highlight (View tab + Collections carousels).
    var carouselLongPressVisualKey: String {
        if let id, !id.isEmpty { return id }
        let t = createdAt.dateValue().timeIntervalSince1970
        return "anon-\(t)-\(field1.hashValue)"
    }
}
