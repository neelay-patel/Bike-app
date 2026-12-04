import SwiftUI

// The card becomes the ride (polish audit 11, 4 Dec 2026): tap a ride's card and it grows into the ride page,
// and a swipe back shrinks it into its spot. iOS 18's zoom transition; on iOS 17, the usual push.

extension View {
    /// The card a ride page zooms out of.
    @ViewBuilder func zoomSource(_ id: String, in ns: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: ns) { $0.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)) }
        } else {
            self
        }
    }

    /// The ride page, zooming from the card it was opened from.
    @ViewBuilder func zoomDestination(_ id: String, in ns: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: id, in: ns))
        } else {
            self
        }
    }
}

/// A card you can press: it dips to 97% with a light tap under the finger (polish audit 11 and 12).
struct CardPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}
