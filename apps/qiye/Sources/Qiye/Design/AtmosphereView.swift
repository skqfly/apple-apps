import SwiftUI

/// Multi-layer ambient backdrop inspired by Rex 1.2's `AtmosphereView`.
///
/// Rex lays atmosphere beneath every screen container before adding material surfaces,
/// balancing independent light and dark alpha channels (`lightBaseAlpha` / `darkBaseAlpha`).
/// Automatically collapses to a clean solid canvas when either iOS Reduce Transparency
/// or the in-app "减弱视觉效果 / 氛围背景" preference disables ambient layers.
@MainActor
struct AtmosphereView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var preferences: DesignPreferences { .shared }

    // Calibrated alpha constants mirroring Rex's `AtmosphereView` dual-theme tuning.
    static let lightBaseAlpha: Double = 0.46
    static let darkBaseAlpha: Double = 0.34
    static let lightSecondaryAlpha: Double = 0.24
    static let darkSecondaryAlpha: Double = 0.22
    static let backgroundOpacity: Double = 1.0

    var body: some View {
        ZStack {
            Color.appBackground

            if preferences.showsAtmosphere(systemReduceTransparency: reduceTransparency) {
                // 1. Primary top-trailing cool wash — creates airy depth under the nav bar & hero.
                LinearGradient(
                    colors: [
                        coolWashColor.opacity(baseAlpha),
                        coolWashColor.opacity(baseAlpha * 0.22),
                        .clear
                    ],
                    startPoint: .topTrailing,
                    endPoint: UnitPoint(x: 0.28, y: 0.62)
                )
                .opacity(Self.backgroundOpacity)

                // 2. Upper-leading subtle mist — gives glass pills & leading titles gentle contrast.
                RadialGradient(
                    colors: [
                        mistBloomColor.opacity(secondaryAlpha),
                        .clear
                    ],
                    center: UnitPoint(x: 0.08, y: 0.14),
                    startRadius: 12,
                    endRadius: 360
                )
                .opacity(Self.backgroundOpacity)

                // 3. Bottom-leading warm wash — balances cool top highlight with organic warmth.
                RadialGradient(
                    colors: [
                        warmWashColor.opacity(baseAlpha * 0.92),
                        warmWashColor.opacity(baseAlpha * 0.25),
                        .clear
                    ],
                    center: UnitPoint(x: 0.06, y: 0.94),
                    startRadius: 0,
                    endRadius: 520
                )
                .opacity(Self.backgroundOpacity)

                // 4. Subtle bottom depth anchor behind the floating tab bar.
                LinearGradient(
                    colors: [
                        .clear,
                        (colorScheme == .dark ? Color.black : Color(red: 0.92, green: 0.93, blue: 0.96))
                            .opacity(colorScheme == .dark ? 0.18 : 0.22)
                    ],
                    startPoint: UnitPoint(x: 0.5, y: 0.78),
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var baseAlpha: Double {
        colorScheme == .dark ? Self.darkBaseAlpha : Self.lightBaseAlpha
    }

    private var secondaryAlpha: Double {
        colorScheme == .dark ? Self.darkSecondaryAlpha : Self.lightSecondaryAlpha
    }

    private var coolWashColor: Color {
        colorScheme == .dark
            ? Color(red: 0.32, green: 0.41, blue: 0.70)
            : Color(red: 0.80, green: 0.87, blue: 1.00)
    }

    private var mistBloomColor: Color {
        colorScheme == .dark
            ? Color(red: 0.44, green: 0.50, blue: 0.72)
            : Color(red: 0.90, green: 0.92, blue: 0.99)
    }

    private var warmWashColor: Color {
        colorScheme == .dark
            ? Color(red: 0.56, green: 0.40, blue: 0.62)
            : Color(red: 1.00, green: 0.89, blue: 0.78)
    }
}
