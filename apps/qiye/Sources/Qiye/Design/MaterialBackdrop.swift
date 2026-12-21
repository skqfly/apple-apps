import SwiftUI

// MARK: - Rex-Inspired Switchboard Material System

/// Layered surface elevation & optical material levels modeled on Rex 1.2's
/// `MaterialBackdropView` switchboard (`usesGlass`, `showsBorder`, `floatsOverContent`,
/// `usesReducedSurface`, `respectsReducedVisualEffects`).
enum MaterialSurfaceLevel: Equatable, Sendable {
    /// Quiet recessed fill matching Rex's `--grouped-fill` (light/dark translucent slate).
    case subtle
    /// Standard elevated content card: glazed sheen, 0.5pt top specular rim, 5%/10% stroke.
    case surface
    /// Flagship hero / spotlight card: deeper shadow envelope & brighter optical rim.
    case elevated
    /// Floating control / dock / pill: native iOS 26 Liquid Glass with ultraThin fallback.
    case glass
}

@MainActor
struct MaterialBackdropModifier: ViewModifier {
    var level: MaterialSurfaceLevel = .surface
    var radius: CGFloat = QiyeRadius.card
    var showsBorder: Bool = true
    var showsSpecularRim: Bool = true
    var interactive: Bool = false
    var respectsReducedVisualEffects: Bool = true
    var floatsOverContent: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var preferences: DesignPreferences { .shared }

    private var isReduced: Bool {
        respectsReducedVisualEffects && preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        switch level {
        case .glass:
            glassBody(content: content, shape: shape)
        case .subtle:
            subtleBody(content: content, shape: shape)
        case .surface, .elevated:
            cardBody(content: content, shape: shape, isElevated: level == .elevated)
        }
    }

    @ViewBuilder
    private func glassBody(content: Content, shape: RoundedRectangle) -> some View {
        if isReduced {
            content
                .background {
                    shape.fill(Color.appSurface)
                }
                .overlay {
                    if showsBorder {
                        shape
                            .strokeBorder(borderColor(strong: true), lineWidth: QiyeStroke.cardBorder)
                            .allowsHitTesting(false)
                    }
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.24 : 0.05),
                    radius: floatsOverContent ? 14 : 8,
                    y: floatsOverContent ? 5 : 2
                )
        } else if #available(iOS 26, *) {
            content
                .glassEffect(
                    .regular.interactive(interactive),
                    in: .rect(cornerRadius: radius)
                )
        } else {
            content
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            shape
                                .fill(
                                    colorScheme == .dark
                                        ? Color.white.opacity(0.04)
                                        : Color.white.opacity(0.36)
                                )
                                .allowsHitTesting(false)
                        }
                }
                .overlay {
                    if showsSpecularRim {
                        specularRimOverlay(shape: shape, boosted: floatsOverContent)
                    }
                }
                .overlay {
                    if showsBorder {
                        shape
                            .strokeBorder(borderColor(strong: floatsOverContent), lineWidth: 0.75)
                            .allowsHitTesting(false)
                    }
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.07),
                    radius: floatsOverContent ? 18 : 12,
                    y: floatsOverContent ? 7 : 4
                )
        }
    }

    @ViewBuilder
    private func subtleBody(content: Content, shape: RoundedRectangle) -> some View {
        let fill: Color = isReduced
            ? Color.appSurface
            : (colorScheme == .dark
                ? Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 34.0 / 255.0).opacity(0.56)
                : Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 247.0 / 255.0).opacity(0.68))

        content
            .background {
                shape.fill(fill)
            }
            .overlay {
                if showsBorder {
                    shape
                        .strokeBorder(borderColor(strong: false), lineWidth: QiyeStroke.mediaBorder)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private func cardBody(content: Content, shape: RoundedRectangle, isElevated: Bool) -> some View {
        let sheen = LinearGradient(
            colors: [
                colorScheme == .dark
                    ? Color.white.opacity(isElevated ? 0.075 : 0.055)
                    : Color(red: 0.90, green: 0.94, blue: 1.0).opacity(isElevated ? 0.62 : 0.50),
                colorScheme == .dark
                    ? Color.white.opacity(0.015)
                    : Color.white.opacity(0.18),
                .clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        let ambientOpacity = colorScheme == .dark
            ? (isElevated ? 0.34 : 0.24)
            : (isElevated ? 0.075 : 0.048)
        let contactOpacity = colorScheme == .dark
            ? (isElevated ? 0.26 : 0.16)
            : (isElevated ? 0.04 : 0.025)

        content
            .background {
                if isReduced {
                    shape.fill(Color.appSurface)
                } else {
                    shape
                        .fill(Color.appSurface.opacity(colorScheme == .dark ? 0.88 : 0.93))
                        .overlay {
                            shape.fill(.ultraThinMaterial.opacity(colorScheme == .dark ? 0.24 : 0.30))
                                .allowsHitTesting(false)
                        }
                        .overlay {
                            shape.fill(sheen).allowsHitTesting(false)
                        }
                }
            }
            .overlay {
                if showsSpecularRim && !isReduced {
                    specularRimOverlay(shape: shape, boosted: isElevated)
                }
            }
            .overlay {
                if showsBorder {
                    shape
                        .strokeBorder(borderColor(strong: isElevated), lineWidth: QiyeStroke.cardBorder)
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: Color.black.opacity(contactOpacity),
                radius: isElevated ? 3 : 2,
                y: 1
            )
            .shadow(
                color: Color.black.opacity(ambientOpacity),
                radius: isElevated ? 20 : 12,
                y: isElevated ? 8 : 4
            )
    }

    private func borderColor(strong: Bool) -> Color {
        if colorScheme == .dark {
            return Color.white.opacity(strong ? 0.13 : QiyeStroke.rexDarkBorderAlpha)
        } else {
            return Color.black.opacity(strong ? 0.07 : QiyeStroke.rexLightBorderAlpha)
        }
    }

    private func specularRimOverlay(shape: RoundedRectangle, boosted: Bool) -> some View {
        let topAlpha: Double = colorScheme == .dark
            ? (boosted ? 0.22 : 0.15)
            : (boosted ? 0.95 : 0.80)

        return shape
            .strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(topAlpha),
                        Color.white.opacity(topAlpha * 0.25),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.42)
                ),
                lineWidth: QiyeStroke.hairline
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Rex `.art::after` Optical Inner Artwork Border

struct RexArtworkBorderModifier: ViewModifier {
    let radius: CGFloat
    var darkOverride: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let usesLightStroke = darkOverride || colorScheme == .dark
        content
            .overlay {
                shape
                    .strokeBorder(
                        usesLightStroke
                            ? Color.white.opacity(darkOverride ? 0.14 : QiyeStroke.rexDarkBorderAlpha)
                            : Color.black.opacity(QiyeStroke.rexLightBorderAlpha),
                        lineWidth: QiyeStroke.cardBorder
                    )
                    .allowsHitTesting(false)
            }
    }
}

// MARK: - Rex PressScale & PressShadow Tactile Button Physics

/// Tactile press physics modeled on Rex 1.2's `PressScale` + `PressShadow`:
/// depresses scale smoothly, subtly tones surface brightness, and compresses elevation on press.
struct PressPlateStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.978
    var compressesShadow: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? pressedScale : 1.0)
            .brightness(pressed ? (colorScheme == .dark ? 0.02 : -0.015) : 0)
            .opacity(isEnabled ? (pressed ? 0.94 : 1.0) : 0.38)
            .offset(y: (pressed && compressesShadow && !reduceMotion) ? 1.0 : 0)
            .animation(reduceMotion ? nil : CollectionStyle.press, value: pressed)
    }
}

// MARK: - Rex ListPlate Section Backdrop & Position-Aware Divider

/// Grouped list container modeled on Rex 1.2's `ListSectionBackdropView` + `ListPlateCell`.
struct ListPlateContainer<Content: View>: View {
    var radius: CGFloat = QiyeRadius.card
    var level: MaterialSurfaceLevel = .surface
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .materialBackdrop(level: level, radius: radius)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Text-aligned hairline divider mirroring Rex's `usesTextAlignedSectionSeparator`.
struct ListPlateDivider: View {
    var leadingInset: CGFloat = 56
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
            .frame(height: QiyeStroke.hairline)
            .padding(.leading, leadingInset)
            .allowsHitTesting(false)
    }
}

// MARK: - Convenience View Extensions

extension View {
    func materialBackdrop(
        level: MaterialSurfaceLevel = .surface,
        radius: CGFloat = QiyeRadius.card,
        showsBorder: Bool = true,
        showsSpecularRim: Bool = true,
        interactive: Bool = false,
        respectsReducedVisualEffects: Bool = true,
        floatsOverContent: Bool = false
    ) -> some View {
        modifier(
            MaterialBackdropModifier(
                level: level,
                radius: radius,
                showsBorder: showsBorder,
                showsSpecularRim: showsSpecularRim,
                interactive: interactive,
                respectsReducedVisualEffects: respectsReducedVisualEffects,
                floatsOverContent: floatsOverContent
            )
        )
    }

    func rexArtworkBorder(radius: CGFloat = QiyeRadius.railArt, darkOverride: Bool = false) -> some View {
        modifier(RexArtworkBorderModifier(radius: radius, darkOverride: darkOverride))
    }
}
