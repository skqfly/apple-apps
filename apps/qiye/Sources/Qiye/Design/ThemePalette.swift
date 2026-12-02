import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

// MARK: - App Theme & Adaptive Monochrome Accent

/// Provides the app's unified Apple monochrome palette across Light and Dark modes.
/// Light Mode uses crisp near-black ink (`#141417`); Dark Mode uses crisp near-white (`#F2F2F7`).
@Observable
final class AppTheme: @unchecked Sendable {
    static let shared = AppTheme()

    static let lightAccentHex = "#141417"
    static let darkAccentHex = "#F2F2F7"

    static let lightAccentColor = Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 23.0 / 255.0)
    static let darkAccentColor = Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 247.0 / 255.0)

    #if canImport(UIKit)
    static let monochromeAccentUI = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 247.0 / 255.0, alpha: 1.0)
            : UIColor(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 23.0 / 255.0, alpha: 1.0)
    }

    static let monochromeOnAccentUI = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 23.0 / 255.0, alpha: 1.0)
            : UIColor.white
    }
    #endif

    /// Dynamic adaptive monochrome accent (`#141417` in Light Mode, `#F2F2F7` in Dark Mode).
    var accentColor: Color {
        #if canImport(UIKit)
        Color(uiColor: Self.monochromeAccentUI)
        #else
        Self.lightAccentColor
        #endif
    }

    /// Dynamic contrasting foreground on filled accent surfaces (`.white` in Light Mode, `#141417` in Dark Mode).
    var onAccentColor: Color {
        #if canImport(UIKit)
        Color(uiColor: Self.monochromeOnAccentUI)
        #else
        Color.white
        #endif
    }

    private init() {}
}
