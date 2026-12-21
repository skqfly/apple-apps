import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Native Haptic Feedback System

@MainActor
enum Haptics {
    #if canImport(UIKit)
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private static let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()
    #endif

    private static var isAllowed: Bool {
        DesignPreferences.shared.hapticsEnabled
    }

    static func light() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        lightGenerator.impactOccurred()
        #endif
    }

    static func medium() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        mediumGenerator.impactOccurred()
        #endif
    }

    static func selection() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        selectionGenerator.selectionChanged()
        #endif
    }

    static func success() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        notificationGenerator.notificationOccurred(.success)
        #endif
    }

    static func error() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        notificationGenerator.notificationOccurred(.error)
        #endif
    }

    /// Pre-warms Taptic Engine generators before a drag-to-reorder gesture so pickup and
    /// slot-crossing haptics fire with zero wake-up latency.
    static func prepareDrag() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        mediumGenerator.prepare()
        selectionGenerator.prepare()
        softGenerator.prepare()
        #endif
    }

    /// Solid tactile pickup when a tile lifts off the grid into floating reorder mode.
    static func dragLift() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        mediumGenerator.impactOccurred(intensity: 0.85)
        selectionGenerator.prepare()
        #endif
    }

    /// Crisp mechanical tick each time a dragged tile swaps into a sibling slot.
    static func dragStep() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
        #endif
    }

    /// Soft cushioned landing when the lifted tile settles back into its destination slot.
    static func dragDrop() {
        #if canImport(UIKit)
        guard isAllowed else { return }
        softGenerator.impactOccurred(intensity: 0.72)
        #endif
    }
}

// MARK: - Official iOS 26 / 27 Toolbar & Capsule Styles

private struct ProminentGlassModifier: ViewModifier {
    let isCircle: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .buttonStyle(.glassProminent)
                .buttonBorderShape(isCircle ? ButtonBorderShape.circle : .capsule)
                .tint(Color.adaptiveAccent(colorScheme))
                .foregroundStyle(isEnabled ? Color.adaptiveOnAccent(colorScheme) : Color.secondary)
        } else {
            content
                .tint(Color.adaptiveAccent(colorScheme))
        }
    }
}

extension View {
    /// Official iOS 26+ prominent glass confirmation action for modal sheets and editors.
    @ViewBuilder
    func toolbarConfirmationStyle() -> some View {
        modifier(ProminentGlassModifier(isCircle: true))
    }

    /// Official iOS 26+ sub-header filter pill style using native `.glass` / `.glassProminent`
    /// inside a `GlassEffectContainer`, with clean capsule fallback for iOS 17–18.
    @ViewBuilder
    func nativeFilterCapsuleStyle(isSelected: Bool) -> some View {
        if #available(iOS 26, *) {
            if isSelected {
                modifier(ProminentGlassModifier(isCircle: false))
                    .controlSize(.small)
            } else {
                buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
            }
        } else {
            contentActionStyle(isSelected ? .prominent : .standard)
        }
    }
}

enum ButtonMetrics {
    static let minimumHitSide: CGFloat = QiyeSize.minimumHitSide
    static let floatingSide: CGFloat = QiyeSize.floatingControl
    static let floatingSpacing: CGFloat = 6
    static let floatingInset: CGFloat = 4
}

// MARK: - Content Buttons

enum ContentActionSize: Equatable {
    case medium, large

    var height: CGFloat { self == .large ? 50 : 34 }
}

enum ContentActionEmphasis: Equatable {
    case borderless, standard, prominent
}

struct ContentActionStyle: ButtonStyle {
    let emphasis: ContentActionEmphasis
    let size: ContentActionSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let isDestructive = configuration.role == .destructive
        let isProminent = emphasis == .prominent && isEnabled
        let accent = isDestructive ? Color.actionDestructive : Color.adaptiveAccent(colorScheme)
        let prominentForeground: Color = isDestructive ? .white : Color.adaptiveOnAccent(colorScheme)
        let foreground: Color = !isEnabled ? Color(uiColor: .tertiaryLabel)
            : isProminent ? prominentForeground
            : colorScheme == .dark ? (isDestructive ? .actionDestructiveOnDark : .actionAccentOnDark) : accent
        let fill = emphasis == .borderless ? Color.clear
            : isProminent ? accent : Color(uiColor: .tertiarySystemFill)

        configuration.label
            .font(size == .large ? .body.weight(.semibold) : .subheadline.weight(.medium))
            .padding(.horizontal, size == .large ? 20 : 14)
            .padding(.vertical, size == .large ? 13 : 7)
            .frame(minWidth: size.height, minHeight: size.height)
            .foregroundStyle(foreground)
            .background {
                Capsule()
                    .fill(fill)
                    .overlay {
                        if configuration.isPressed && isEnabled {
                            Capsule().fill(
                                isProminent
                                    ? prominentForeground.opacity(0.14)
                                    : Color.primary.opacity(0.08)
                            )
                        }
                    }
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : CollectionStyle.press, value: configuration.isPressed)
            .frame(minWidth: ButtonMetrics.minimumHitSide, minHeight: ButtonMetrics.minimumHitSide)
            .contentShape(Rectangle())
    }
}

extension View {
    func contentActionStyle(_ emphasis: ContentActionEmphasis = .standard,
                            size: ContentActionSize = .medium) -> some View {
        buttonStyle(ContentActionStyle(emphasis: emphasis, size: size))
    }
}

/// Keep choices on one line when they fit and reflow them at larger text sizes.
struct ContentActionChoices<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Group {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 8) {
                    adaptiveStack
                }
            } else {
                adaptiveStack
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var adaptiveStack: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
                .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 6) { content }
        }
    }
}

// MARK: - Optically Balanced SF Symbol Actions

/// Normalizes SF Symbols whose intrinsic bounding boxes vary wildly (for example,
/// tall protruding-arrow glyphs like `tray.and.arrow.up` vs compact `plus` or `xmark`)
/// so adjacent icons inside iOS 26 / 27 Liquid Glass capsules look visually uniform.
enum OpticalSymbolMetrics {
    static func font(for symbol: String, baseSize: CGFloat = 16) -> Font {
        switch symbol {
        // Tall box + protruding arrow or wide multi-layer symbols: step down slightly
        case "tray.and.arrow.up", "tray.and.arrow.up.fill", "tray.and.arrow.down",
             "square.and.arrow.up", "square.and.arrow.down",
             "photo.on.rectangle.angled", "photo.badge.plus", "doc.badge.plus",
             "externaldrive.badge.icloud":
            return .system(size: baseSize - 1.5, weight: .medium)
        // Compact stroke-only geometric symbols: step up slightly with semibold stroke
        case "plus", "xmark", "checkmark", "arrow.up.arrow.down",
             "line.3.horizontal.decrease", "pencil":
            return .system(size: baseSize + 0.5, weight: .semibold)
        // Enclosed circular / square symbols: balanced medium weight at base size
        default:
            return .system(size: baseSize, weight: .medium)
        }
    }
}

/// Pure native `Label` calibrated with `OpticalSymbolMetrics` so UINavigationBar /
/// SwiftUI Toolbar on iOS 26 & 27 renders matching glyph proportions inside single
/// circles and dual-icon capsules.
struct ToolbarActionIcon: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .font(OpticalSymbolMetrics.font(for: systemImage, baseSize: 16))
                .imageScale(.medium)
        }
        .labelStyle(.iconOnly)
    }
}

/// Fixed label geometry for floating controls outside the system navigation bar.
struct ActionIcon: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Image(systemName: systemImage)
            .symbolRenderingMode(.monochrome)
            .font(OpticalSymbolMetrics.font(for: systemImage, baseSize: 16.5))
            .imageScale(.medium)
            .modifier(ActionHitArea())
            .accessibilityLabel(title)
    }
}

struct ActionHitArea: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(width: ButtonMetrics.floatingSide, height: ButtonMetrics.floatingSide)
            .contentShape(Rectangle())
    }
}

// MARK: - Optical Transparency Cards & Floating Capsules

struct LiquidGlassCard: ViewModifier {
    var cornerRadius: CGFloat = 20
    var interactive: Bool = false

    func body(content: Content) -> some View {
        content.collectionSurface(radius: cornerRadius)
    }
}

/// Floating Liquid Glass capsule (for media viewer docks, batch bars, notices).
@MainActor
struct LiquidGlassCapsule: ViewModifier {
    var interactive: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var preferences: DesignPreferences { .shared }

    func body(content: Content) -> some View {
        let reduced = preferences.isReducedVisualEffects(systemReduceTransparency: reduceTransparency)
        if reduced {
            content
                .background(Capsule().fill(Color.appSurface))
                .overlay {
                    Capsule().strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                        lineWidth: 0.75
                    )
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.05),
                    radius: 10, y: 3
                )
        } else if #available(iOS 26, *) {
            content
                .glassEffect(.regular.interactive(interactive), in: .capsule)
        } else {
            content
                .background(
                    Capsule().fill(.ultraThinMaterial.opacity(colorScheme == .dark ? 0.55 : 0.72))
                )
                .overlay {
                    Capsule().strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.08),
                        lineWidth: 0.75
                    )
                }
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.05),
                    radius: 14, y: 4
                )
        }
    }
}

/// Standard circular glass modifier for floating controls outside the navigation bar.
struct LiquidGlassCircle: ViewModifier {
    var size: CGFloat = ButtonMetrics.floatingSide
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(Rectangle())
        } else {
            content
                .frame(width: size, height: size)
                .background(
                    Circle().fill(.ultraThinMaterial.opacity(0.58))
                )
                .overlay {
                    Circle()
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.08),
                            lineWidth: 0.75
                        )
                }
                .contentShape(Rectangle())
        }
    }
}

extension View {
    func liquidGlassCircle(size: CGFloat = ButtonMetrics.floatingSide) -> some View {
        modifier(LiquidGlassCircle(size: size))
    }

    func liquidGlassCard(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        modifier(LiquidGlassCard(cornerRadius: cornerRadius, interactive: interactive))
    }

    func liquidGlassCapsule(interactive: Bool = true) -> some View {
        modifier(LiquidGlassCapsule(interactive: interactive))
    }
}

/// Floating multi-button action capsule (used in MediaViewer, Photos batch bar, TalkEditor).
/// Wrapped in `GlassEffectContainer` on iOS 26+ per Apple's Liquid Glass guidelines.
struct GlassActionGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: ButtonMetrics.floatingSpacing) {
                HStack(spacing: ButtonMetrics.floatingSpacing) { content }
                    .padding(.horizontal, ButtonMetrics.floatingInset)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            HStack(spacing: ButtonMetrics.floatingSpacing) { content }
                .padding(.horizontal, ButtonMetrics.floatingInset)
                .liquidGlassCapsule(interactive: false)
        }
    }
}
