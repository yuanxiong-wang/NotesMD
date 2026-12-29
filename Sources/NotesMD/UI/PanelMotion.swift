import AppKit
import SwiftUI

/// Drives the entrance of a panel's list items. `begin()` hides them, then shows them again.
final class RevealClock: ObservableObject {
    @Published private(set) var shown = false
    private var generation = 0

    func begin() {
        generation &+= 1
        let current = generation
        shown = false
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == current else { return }
            self.shown = true
        }
    }
}

/// Fades and slides one list item in, delayed by its position in the list.
struct StaggeredReveal: ViewModifier {
    let index: Int
    @ObservedObject var clock: RevealClock

    func body(content: Content) -> some View {
        content
            .opacity(clock.shown ? 1 : 0)
            .offset(x: clock.shown ? 0 : -10)
            .animation(revealAnimation, value: clock.shown)
    }

    private var revealAnimation: Animation? {
        guard clock.shown, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return nil }
        let delay = Double(min(index, 14)) * 0.028
        return .spring(response: 0.42, dampingFraction: 0.86).delay(delay)
    }
}

extension View {
    func staggeredReveal(_ index: Int, clock: RevealClock) -> some View {
        modifier(StaggeredReveal(index: index, clock: clock))
    }
}

/// Glass surface used by the sidebar and the menus it opens.
struct GlassBackground: View {
    var cornerRadius: CGFloat = 16
    /// Key panels draw their own blur. HUD panels already sit on a visual-effect view.
    var drawsMaterial = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if drawsMaterial {
                shape.fill(.ultraThinMaterial)
            } else {
                shape.fill(Color.clear)
            }
        }
        .overlay(shape.fill(Color.white.opacity(0.08)))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.55), Color.white.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
    }
}
