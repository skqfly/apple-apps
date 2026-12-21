import SwiftUI
import Observation

/// User-controllable visual and tactile preferences inspired by Rex 1.2's
/// `settings.interface` (`reduceVisualEffects`, `haptics`) and `AtmosphereView`.
///
/// Always combines user toggles with system accessibility preferences such as
/// `accessibilityReduceTransparency` so reduced-effects mode is guaranteed everywhere.
@Observable @MainActor
final class DesignPreferences {
    static let shared = DesignPreferences()

    private enum Keys {
        static let atmosphereEnabled = "design.atmosphereEnabled"
        static let reduceVisualEffects = "design.reduceVisualEffects"
        static let hapticsEnabled = "design.hapticsEnabled"
    }

    var atmosphereEnabled: Bool {
        didSet {
            UserDefaults.standard.set(atmosphereEnabled, forKey: Keys.atmosphereEnabled)
        }
    }

    var reduceVisualEffects: Bool {
        didSet {
            UserDefaults.standard.set(reduceVisualEffects, forKey: Keys.reduceVisualEffects)
        }
    }

    var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: Keys.hapticsEnabled)
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        atmosphereEnabled = defaults.object(forKey: Keys.atmosphereEnabled) as? Bool ?? true
        reduceVisualEffects = defaults.object(forKey: Keys.reduceVisualEffects) as? Bool ?? false
        hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
    }

    /// True whenever either the user toggled reduced visual effects in Appearance
    /// or iOS Accessibility "Reduce Transparency" is active.
    func isReducedVisualEffects(systemReduceTransparency: Bool) -> Bool {
        reduceVisualEffects || systemReduceTransparency
    }

    /// True whenever ambient atmospheric washes should be rendered behind content.
    func showsAtmosphere(systemReduceTransparency: Bool) -> Bool {
        atmosphereEnabled && !isReducedVisualEffects(systemReduceTransparency: systemReduceTransparency)
    }
}
