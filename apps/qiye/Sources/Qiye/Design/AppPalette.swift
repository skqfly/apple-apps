import SwiftUI

extension Color {
    static let appBackground = Color("AppBackground")
    static let appSurface = Color("AppSurface")

    /// Dynamic adaptive Apple monochrome accent (`#141417` light / `#F2F2F7` dark).
    static var appAccent: Color { AppTheme.shared.accentColor }
    static var actionAccent: Color { AppTheme.shared.accentColor }
    static let actionAccentOnDark: Color = AppTheme.darkAccentColor

    /// Dynamic contrasting foreground for filled accent surfaces (`.white` light / `#141417` dark).
    static var appOnAccent: Color { AppTheme.shared.onAccentColor }

    static let actionDestructive = Color(red: 0.69, green: 0.12, blue: 0.19)
    static let actionDestructiveOnDark = Color(red: 1.00, green: 0.54, blue: 0.57)

    static func adaptiveAccent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? AppTheme.darkAccentColor : AppTheme.lightAccentColor
    }

    static func adaptiveOnAccent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? AppTheme.lightAccentColor : .white
    }
}

extension View {
    func appPageBackground() -> some View {
        background(Color.appBackground.ignoresSafeArea())
    }
}
