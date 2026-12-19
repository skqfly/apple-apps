import SwiftUI

/// A quiet two-layer ambient backdrop inspired by Rex's `AtmosphereView`.
///
/// Rex lays atmosphere under every container before adding material surfaces:
/// a light and a dark alpha for the same gradient. Qiye's page background was
/// a single flat fill, so this adds depth with a top-trailing cool wash and a
/// bottom-leading warm wash — both tuned low enough not to compete with text.
struct AtmosphereView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    // Tunable constants, mirroring Rex's `lightBaseAlpha` / `darkBaseAlpha`.
    static let lightBaseAlpha = 0.42
    static let darkBaseAlpha = 0.30
    static let backgroundOpacity = 1.0

    var body: some View {
        ZStack {
            Color.appBackground

            if !reduceTransparency {
                LinearGradient(
                    colors: [
                        (colorScheme == .dark
                            ? Color(red: 0.35, green: 0.42, blue: 0.68)
                            : Color(red: 0.82, green: 0.88, blue: 1.0))
                            .opacity(colorScheme == .dark ? Self.darkBaseAlpha : Self.lightBaseAlpha),
                        .clear
                    ],
                    startPoint: .topTrailing,
                    endPoint: .center
                )
                .opacity(Self.backgroundOpacity)

                RadialGradient(
                    colors: [
                        (colorScheme == .dark
                            ? Color(red: 0.55, green: 0.42, blue: 0.62)
                            : Color(red: 1.0, green: 0.90, blue: 0.80))
                            .opacity(colorScheme == .dark ? Self.darkBaseAlpha : Self.lightBaseAlpha),
                        .clear
                    ],
                    center: .bottomLeading,
                    startRadius: 0,
                    endRadius: 520
                )
                .opacity(Self.backgroundOpacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
