import Foundation
import SwiftUI
import Observation

// MARK: - Motion Preset Kinds

enum MotionPresetKind: String, CaseIterable, Identifiable, Sendable {
    case menu
    case submenu
    case panel
    case preview
    case toolbar
    case tooltip
    case accordion
    case listGrid
    case toast
    case tabSheet

    var id: String { rawValue }

    var title: String {
        switch self {
        case .menu: return "菜单"
        case .submenu: return "子菜单"
        case .panel: return "面板"
        case .preview: return "预览"
        case .toolbar: return "浮条"
        case .tooltip: return "气泡"
        case .accordion: return "折叠"
        case .listGrid: return "列表"
        case .toast: return "提示"
        case .tabSheet: return "页面"
        }
    }
}

// MARK: - Curve Evaluation for Live Graph & Physics Helpers

struct MotionCurveSample: Sendable {
    let timeFraction: Double
    let value: Double
}

struct MotionCurveEvaluation: Sendable {
    let samples: [MotionCurveSample]
    let totalDurationMs: Double
    let peakValue: Double
    let peakTimeMs: Double

    var overshootPercent: Double {
        max(0, (peakValue - 1.0) * 100.0)
    }
}

enum MotionCurveMath {
    /// Evaluates a CSS-style cubic-bezier(x1, y1, x2, y2) curve at normalized time `t` in [0, 1].
    static func cubicBezierY(t: Double, x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        let clampedT = min(max(t, 0), 1)
        if clampedT <= 0 { return 0 }
        if clampedT >= 1 { return 1 }

        // Solve B_x(u) = clampedT using Newton-Raphson with binary search fallback.
        var u = clampedT
        for _ in 0..<8 {
            let x = sampleCubic(u, p1: x1, p2: x2) - clampedT
            let dx = sampleCubicDerivative(u, p1: x1, p2: x2)
            if abs(x) < 1e-6 { break }
            if abs(dx) < 1e-6 { break }
            u = min(max(u - x / dx, 0), 1)
        }
        // Refine if needed via bisection for steep curves.
        if abs(sampleCubic(u, p1: x1, p2: x2) - clampedT) > 1e-4 {
            var lo = 0.0
            var hi = 1.0
            for _ in 0..<18 {
                let mid = (lo + hi) * 0.5
                if sampleCubic(mid, p1: x1, p2: x2) < clampedT {
                    lo = mid
                } else {
                    hi = mid
                }
            }
            u = (lo + hi) * 0.5
        }
        return sampleCubic(u, p1: y1, p2: y2)
    }

    private static func sampleCubic(_ u: Double, p1: Double, p2: Double) -> Double {
        let inv = 1.0 - u
        return 3.0 * inv * inv * u * p1 + 3.0 * inv * u * u * p2 + u * u * u
    }

    private static func sampleCubicDerivative(_ u: Double, p1: Double, p2: Double) -> Double {
        let inv = 1.0 - u
        return 3.0 * inv * inv * p1 + 6.0 * inv * u * (p2 - p1) + 3.0 * u * u * (1.0 - p2)
    }

    /// Evaluates unit step response of a mass=1 spring with given stiffness & damping at time `t` (seconds).
    static func springResponse(at t: Double, stiffness: Double, damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let k = max(stiffness, 1.0)
        let c = max(damping, 0.1)
        let w0 = sqrt(k)
        let zeta = c / (2.0 * w0)

        if zeta < 0.9999 {
            let wd = w0 * sqrt(1.0 - zeta * zeta)
            let envelope = exp(-zeta * w0 * t)
            let cosTerm = cos(wd * t)
            let sinTerm = (zeta / sqrt(1.0 - zeta * zeta)) * sin(wd * t)
            return 1.0 - envelope * (cosTerm + sinTerm)
        } else if zeta > 1.0001 {
            let sq = sqrt(zeta * zeta - 1.0)
            let r1 = -w0 * (zeta - sq)
            let r2 = -w0 * (zeta + sq)
            let a = r2 / (r2 - r1)
            let b = -r1 / (r2 - r1)
            return 1.0 - (a * exp(r1 * t) + b * exp(r2 * t))
        } else {
            return 1.0 - exp(-w0 * t) * (1.0 + w0 * t)
        }
    }

    /// Analytical settling duration (to within ~1%) for a mass=1 spring.
    static func springSettlingDuration(stiffness: Double, damping: Double) -> Double {
        let k = max(stiffness, 1.0)
        let c = max(damping, 0.1)
        let w0 = sqrt(k)
        let zeta = c / (2.0 * w0)
        if zeta < 1.0 {
            return min(max(4.6 / max(zeta * w0, 0.5), 0.14), 1.4)
        }
        return min(max(5.2 / max(w0, 0.5), 0.14), 1.4)
    }

    /// Exact overshoot percentage for cubic-bezier(0.2, y1, 0.35, 1).
    static func menuOvershootPercent(y1: Double) -> Double {
        var maxY = 1.0
        for i in 1...80 {
            let y = cubicBezierY(t: Double(i) / 80.0, x1: 0.2, y1: y1, x2: 0.35, y2: 1.0)
            if y > maxY { maxY = y }
        }
        return max(0, (maxY - 1.0) * 100.0)
    }

    static func evaluateBezier(
        durationMs: Double,
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        sampleCount: Int = 72
    ) -> MotionCurveEvaluation {
        var samples: [MotionCurveSample] = []
        samples.reserveCapacity(sampleCount + 1)
        var peakVal = 0.0
        var peakT = 1.0
        for i in 0...sampleCount {
            let frac = Double(i) / Double(sampleCount)
            let y = cubicBezierY(t: frac, x1: x1, y1: y1, x2: x2, y2: y2)
            samples.append(MotionCurveSample(timeFraction: frac, value: y))
            if y > peakVal {
                peakVal = y
                peakT = frac
            }
        }
        return MotionCurveEvaluation(
            samples: samples,
            totalDurationMs: durationMs,
            peakValue: peakVal,
            peakTimeMs: peakT * durationMs
        )
    }

    static func evaluateSpring(
        stiffness: Double,
        damping: Double,
        durationScale: Double,
        sampleCount: Int = 72
    ) -> MotionCurveEvaluation {
        let baseSettle = springSettlingDuration(stiffness: stiffness, damping: damping)
        let totalSeconds = baseSettle * max(durationScale, 0.1)
        let scaledK = stiffness / (durationScale * durationScale)
        let scaledC = damping / durationScale
        var samples: [MotionCurveSample] = []
        samples.reserveCapacity(sampleCount + 1)
        var peakVal = 0.0
        var peakT = 1.0
        for i in 0...sampleCount {
            let frac = Double(i) / Double(sampleCount)
            let t = frac * totalSeconds
            let y = springResponse(at: t, stiffness: scaledK, damping: scaledC)
            samples.append(MotionCurveSample(timeFraction: frac, value: y))
            if y > peakVal {
                peakVal = y
                peakT = frac
            }
        }
        return MotionCurveEvaluation(
            samples: samples,
            totalDurationMs: totalSeconds * 1_000.0,
            peakValue: peakVal,
            peakTimeMs: peakT * totalSeconds * 1_000.0
        )
    }
}

// MARK: - Shared Live Motion Tokens

@Observable @MainActor
final class MotionTokens {
    static let shared = MotionTokens()

    // Global playback switch (1x vs 0.25x slow-motion) & live replay signal
    var isSlowMotion: Bool = false
    var replayNonce: Int = 0
    var lastReplayKind: MotionPresetKind?

    // 2a. Menu (below/above trigger)
    var menuSquash: Double = 0.86          // 0.5...1.0
    var menuOffset: Double = 6             // 0...24 pt
    var menuBounceY1: Double = 1.45        // 1.0...2.2 (~+6.6% at 1.45)
    var menuSpeed: Double = 1.0            // 0.5...2.0
    let menuBaseDuration: Double = 0.36
    let menuBaseOpacityDuration: Double = 0.17
    let menuCrossSquash: Double = 0.96

    // 2b. Submenu (to one side)
    var submenuSquash: Double = 0.88       // 0.5...1.0
    var submenuOffset: Double = 8          // 0...24 pt
    var submenuBounceY1: Double = 1.45     // 1.0...2.2
    var submenuSpeed: Double = 1.0         // 0.5...2.0
    let submenuBaseDuration: Double = 0.36
    let submenuBaseOpacityDuration: Double = 0.17
    let submenuCrossSquash: Double = 0.98

    // 2c. Centered Panel / Dialog
    var panelStartScale: Double = 0.94     // 0.6...1.0
    var panelDampingRatio: Double = 0.68   // 0.35...1.0
    var panelSpeed: Double = 1.0           // 0.5...2.0
    let panelOffsetY: Double = 8
    let panelBaseDuration: Double = 0.18
    let panelBaseOpacityDuration: Double = 0.08

    // 2d. Content Preview / Image Viewer
    var previewStartScale: Double = 0.78   // 0.5...1.0
    var previewDamping: Double = 26        // 16...50 at stiffness 600
    var previewSpeed: Double = 1.0         // 0.5...2.0
    let previewStiffness: Double = 600
    let previewBaseOpacityDuration: Double = 0.11
    let previewControlsDelay: Double = 0.06
    let previewControlsStartScale: Double = 0.70
    let previewControlsStiffness: Double = 640
    let previewControlsDamping: Double = 38

    // 2e. Floating Toolbar
    var toolbarLagMs: Double = 30          // 0...120 ms (content trails by 2/3)
    var toolbarSlide: Double = 10          // 0...40 pt
    var toolbarSpeed: Double = 1.0         // 0.5...2.0
    let toolbarSurfaceFade: Double = 0.14
    let toolbarSurfaceSettle: Double = 0.16
    let toolbarWidthExpand: Double = 0.24
    let toolbarContentExpand: Double = 0.26
    let toolbarButtonDuration: Double = 0.28
    let toolbarStartOpacity: Double = 0.72

    // 2f. Tooltip / Popover
    var tooltipDurationMs: Double = 140    // 60...360 ms
    var tooltipOffset: Double = 4          // 0...16 pt
    var tooltipSpeed: Double = 1.0         // 0.5...2.0
    let tooltipStartScale: Double = 0.97
    let tooltipBaseOpacityDuration: Double = 0.10

    // 2g. Accordion / Expanding Section
    var accordionDurationMs: Double = 280  // 120...500 ms
    var accordionOffset: Double = 6        // 0...24 pt
    var accordionStaggerMs: Double = 40    // 0...100 ms
    var accordionSpeed: Double = 1.0       // 0.5...2.0
    let accordionCollapseDuration: Double = 0.20

    // 2h. List / Grid / Cards
    var listDurationMs: Double = 240       // 100...450 ms
    var listOffset: Double = 8             // 0...24 pt
    var listStaggerMs: Double = 30         // 0...80 ms
    var listSpeed: Double = 1.0            // 0.5...2.0
    let listMaxStaggerItems: Int = 8

    // 2i. Toast / Banner
    var toastDurationMs: Double = 260      // 100...450 ms
    var toastOffset: Double = 12           // 0...32 pt
    var toastStaggerMs: Double = 30        // 0...80 ms
    var toastSpeed: Double = 1.0           // 0.5...2.0
    let toastStiffness: Double = 600
    let toastDamping: Double = 30
    let toastStartScale: Double = 0.96

    // 2j. Tab / Sheet / Page
    var tabDurationMs: Double = 240        // 100...450 ms
    var tabOffset: Double = 8              // 0...24 pt
    var tabStaggerMs: Double = 25          // 0...80 ms
    var tabSpeed: Double = 1.0             // 0.5...2.0
    let tabExitDuration: Double = 0.12
    let tabBaseOpacityDuration: Double = 0.16

    // Shared 1c/1d constants
    let backdropScale: Double = 0.95
    let backdropBlur: Double = 4.0
    let backdropBaseDuration: Double = 0.36
    let exitBaseDuration: Double = 0.15

    private init() {}

    // MARK: - Speed & Duration Scaling

    func speedFactor(for kind: MotionPresetKind) -> Double {
        switch kind {
        case .menu: return menuSpeed
        case .submenu: return submenuSpeed
        case .panel: return panelSpeed
        case .preview: return previewSpeed
        case .toolbar: return toolbarSpeed
        case .tooltip: return tooltipSpeed
        case .accordion: return accordionSpeed
        case .listGrid: return listSpeed
        case .toast: return toastSpeed
        case .tabSheet: return tabSpeed
        }
    }

    func setSpeedFactor(_ value: Double, for kind: MotionPresetKind) {
        switch kind {
        case .menu: menuSpeed = value
        case .submenu: submenuSpeed = value
        case .panel: panelSpeed = value
        case .preview: previewSpeed = value
        case .toolbar: toolbarSpeed = value
        case .tooltip: tooltipSpeed = value
        case .accordion: accordionSpeed = value
        case .listGrid: listSpeed = value
        case .toast: toastSpeed = value
        case .tabSheet: tabSpeed = value
        }
    }

    var slowMotionMultiplier: Double {
        isSlowMotion ? 4.0 : 1.0
    }

    func timeMultiplier(for kind: MotionPresetKind) -> Double {
        max(0.2, speedFactor(for: kind) * slowMotionMultiplier)
    }

    func duration(_ baseSeconds: Double, for kind: MotionPresetKind) -> Double {
        max(0.03, baseSeconds * timeMultiplier(for: kind))
    }

    // MARK: - Curves & Springs

    /// Standard fast-in, slow-out curve: cubic-bezier(0.22, 1, 0.36, 1)
    func easeOutCurve(duration: Double) -> Animation {
        .timingCurve(0.22, 1.0, 0.36, 1.0, duration: max(0.03, duration))
    }

    /// Backdrop recession curve: cubic-bezier(0.2, 0.9, 0.1, 1), no bounce
    func backdropAnimation(reduceMotion: Bool) -> Animation {
        let d = duration(backdropBaseDuration, for: .preview)
        if reduceMotion { return .easeOut(duration: d * 0.45) }
        return .timingCurve(0.2, 0.9, 0.1, 1.0, duration: d)
    }

    /// Shorter ease-in exit with no bounce (140-160ms)
    func exitAnimation(for kind: MotionPresetKind, reduceMotion: Bool) -> Animation {
        let base = kind == .tabSheet ? tabExitDuration : exitBaseDuration
        let d = duration(base, for: kind)
        return reduceMotion ? .easeOut(duration: min(d, 0.12)) : .easeIn(duration: d)
    }

    /// Small overlay bounce curve: cubic-bezier(0.2, y1, 0.35, 1)
    func menuAnimation(isSubmenu: Bool = false, reduceMotion: Bool) -> Animation {
        let kind: MotionPresetKind = isSubmenu ? .submenu : .menu
        if reduceMotion {
            return .easeOut(duration: duration(0.14, for: kind))
        }
        let y1 = isSubmenu ? submenuBounceY1 : menuBounceY1
        let d = duration(isSubmenu ? submenuBaseDuration : menuBaseDuration, for: kind)
        return .timingCurve(0.2, y1, 0.35, 1.0, duration: d)
    }

    func menuOpacityAnimation(isSubmenu: Bool = false) -> Animation {
        let kind: MotionPresetKind = isSubmenu ? .submenu : .menu
        return .easeOut(duration: duration(isSubmenu ? submenuBaseOpacityDuration : menuBaseOpacityDuration, for: kind))
    }

    /// Centered panel spring (damping ratio 0.68 landing in ~180ms)
    func panelSpring(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: duration(0.12, for: .panel))
        }
        let mult = timeMultiplier(for: .panel)
        let (k, c) = panelSpringConstants()
        return .interpolatingSpring(mass: 1.0, stiffness: k / (mult * mult), damping: c / mult)
    }

    func panelSpringConstants() -> (stiffness: Double, damping: Double) {
        // Choose natural frequency so damping ratio 0.68 settles around 180ms with ~5.4% overshoot.
        let zeta = min(max(panelDampingRatio, 0.35), 1.0)
        let w0 = 4.6 / max(zeta * panelBaseDuration, 0.08)
        let k = w0 * w0
        let c = 2.0 * zeta * w0
        return (k, c)
    }

    func panelOpacityAnimation() -> Animation {
        .easeOut(duration: duration(panelBaseOpacityDuration, for: .panel))
    }

    /// Content preview spring (stiffness 600, damping 26 -> ~540ms, ~3% overshoot)
    func previewSpring(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: duration(0.14, for: .preview))
        }
        return scaledSpring(stiffness: previewStiffness, damping: previewDamping, for: .preview)
    }

    /// Preview's own chrome buttons spring (stiffness 640, damping 38)
    func previewControlsSpring(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: duration(0.14, for: .preview))
        }
        return scaledSpring(stiffness: previewControlsStiffness, damping: previewControlsDamping, for: .preview)
    }

    func previewOpacityAnimation() -> Animation {
        .easeOut(duration: duration(previewBaseOpacityDuration, for: .preview))
    }

    /// Toast / banner spring (stiffness 600, damping 30)
    func toastSpring(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: duration(0.14, for: .toast))
        }
        let baseMult = max(0.3, (toastDurationMs / 260.0)) * timeMultiplier(for: .toast)
        return .interpolatingSpring(
            mass: 1.0,
            stiffness: toastStiffness / (baseMult * baseMult),
            damping: toastDamping / baseMult
        )
    }

    func tooltipAnimation(reduceMotion: Bool) -> Animation {
        let d = duration(tooltipDurationMs / 1_000.0, for: .tooltip)
        return reduceMotion ? .easeOut(duration: d * 0.7) : easeOutCurve(duration: d)
    }

    func accordionAnimation(expanding: Bool, reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeOut(duration: duration(0.12, for: .accordion))
        }
        let base = expanding ? (accordionDurationMs / 1_000.0) : accordionCollapseDuration
        let d = duration(base, for: .accordion)
        return expanding ? easeOutCurve(duration: d) : .easeIn(duration: d)
    }

    func listAnimation(reduceMotion: Bool) -> Animation {
        let d = duration(listDurationMs / 1_000.0, for: .listGrid)
        return reduceMotion ? .easeOut(duration: d * 0.5) : easeOutCurve(duration: d)
    }

    func listOpacityAnimation() -> Animation {
        .easeOut(duration: duration((listDurationMs / 1_000.0) * 0.52, for: .listGrid))
    }

    func tabAnimation(reduceMotion: Bool) -> Animation {
        let d = duration(tabDurationMs / 1_000.0, for: .tabSheet)
        return reduceMotion ? .easeOut(duration: d * 0.5) : easeOutCurve(duration: d)
    }

    func tabOpacityAnimation() -> Animation {
        .easeOut(duration: duration(tabBaseOpacityDuration, for: .tabSheet))
    }

    func pressAnimation(reduceMotion: Bool) -> Animation? {
        if reduceMotion { return nil }
        return easeOutCurve(duration: 0.16 * slowMotionMultiplier)
    }

    func scaledSpring(stiffness: Double, damping: Double, for kind: MotionPresetKind) -> Animation {
        let mult = timeMultiplier(for: kind)
        return .interpolatingSpring(
            mass: 1.0,
            stiffness: stiffness / (mult * mult),
            damping: damping / mult
        )
    }

    /// Toolbar derived delays (content trails by two-thirds of button lag)
    var toolbarButtonLagSeconds: Double {
        duration(toolbarLagMs / 1_000.0, for: .toolbar)
    }

    var toolbarContentLagSeconds: Double {
        duration((toolbarLagMs * (2.0 / 3.0)) / 1_000.0, for: .toolbar)
    }

    func staggerDelay(index: Int, for kind: MotionPresetKind, reduceMotion: Bool) -> Double {
        guard !reduceMotion, index > 0 else { return 0 }
        let capped = min(index, listMaxStaggerItems)
        let stepMs: Double
        switch kind {
        case .listGrid: stepMs = listStaggerMs
        case .toast: stepMs = toastStaggerMs
        case .accordion: stepMs = accordionStaggerMs
        case .tabSheet: stepMs = tabStaggerMs
        default: stepMs = 30
        }
        return duration((Double(capped) * stepMs) / 1_000.0, for: kind)
    }

    // MARK: - Live Replay & Curve Inspection

    func triggerReplay(for kind: MotionPresetKind) {
        lastReplayKind = kind
        replayNonce &+= 1
    }

    func evaluateCurve(for kind: MotionPresetKind) -> MotionCurveEvaluation {
        let mult = timeMultiplier(for: kind)
        switch kind {
        case .menu:
            return MotionCurveMath.evaluateBezier(
                durationMs: menuBaseDuration * mult * 1_000.0,
                x1: 0.2, y1: menuBounceY1, x2: 0.35, y2: 1.0
            )
        case .submenu:
            return MotionCurveMath.evaluateBezier(
                durationMs: submenuBaseDuration * mult * 1_000.0,
                x1: 0.2, y1: submenuBounceY1, x2: 0.35, y2: 1.0
            )
        case .panel:
            let (k, c) = panelSpringConstants()
            return MotionCurveMath.evaluateSpring(stiffness: k, damping: c, durationScale: mult)
        case .preview:
            return MotionCurveMath.evaluateSpring(stiffness: previewStiffness, damping: previewDamping, durationScale: mult)
        case .toolbar:
            return MotionCurveMath.evaluateBezier(
                durationMs: toolbarButtonDuration * mult * 1_000.0,
                x1: 0.22, y1: 1.0, x2: 0.36, y2: 1.0
            )
        case .tooltip:
            return MotionCurveMath.evaluateBezier(
                durationMs: tooltipDurationMs * mult,
                x1: 0.22, y1: 1.0, x2: 0.36, y2: 1.0
            )
        case .accordion:
            return MotionCurveMath.evaluateBezier(
                durationMs: accordionDurationMs * mult,
                x1: 0.22, y1: 1.0, x2: 0.36, y2: 1.0
            )
        case .listGrid:
            return MotionCurveMath.evaluateBezier(
                durationMs: listDurationMs * mult,
                x1: 0.22, y1: 1.0, x2: 0.36, y2: 1.0
            )
        case .toast:
            let toastMult = max(0.3, toastDurationMs / 260.0) * mult
            return MotionCurveMath.evaluateSpring(stiffness: toastStiffness, damping: toastDamping, durationScale: toastMult)
        case .tabSheet:
            return MotionCurveMath.evaluateBezier(
                durationMs: tabDurationMs * mult,
                x1: 0.22, y1: 1.0, x2: 0.36, y2: 1.0
            )
        }
    }

    // MARK: - Dirty Detection & Reset

    func hasChanges(for kind: MotionPresetKind) -> Bool {
        let eps = 0.001
        switch kind {
        case .menu:
            return abs(menuSquash - 0.86) > eps || abs(menuOffset - 6) > eps || abs(menuBounceY1 - 1.45) > eps || abs(menuSpeed - 1.0) > eps
        case .submenu:
            return abs(submenuSquash - 0.88) > eps || abs(submenuOffset - 8) > eps || abs(submenuBounceY1 - 1.45) > eps || abs(submenuSpeed - 1.0) > eps
        case .panel:
            return abs(panelStartScale - 0.94) > eps || abs(panelDampingRatio - 0.68) > eps || abs(panelSpeed - 1.0) > eps
        case .preview:
            return abs(previewStartScale - 0.78) > eps || abs(previewDamping - 26) > eps || abs(previewSpeed - 1.0) > eps
        case .toolbar:
            return abs(toolbarLagMs - 30) > eps || abs(toolbarSlide - 10) > eps || abs(toolbarSpeed - 1.0) > eps
        case .tooltip:
            return abs(tooltipDurationMs - 140) > eps || abs(tooltipOffset - 4) > eps || abs(tooltipSpeed - 1.0) > eps
        case .accordion:
            return abs(accordionDurationMs - 280) > eps || abs(accordionOffset - 6) > eps || abs(accordionStaggerMs - 40) > eps || abs(accordionSpeed - 1.0) > eps
        case .listGrid:
            return abs(listDurationMs - 240) > eps || abs(listOffset - 8) > eps || abs(listStaggerMs - 30) > eps || abs(listSpeed - 1.0) > eps
        case .toast:
            return abs(toastDurationMs - 260) > eps || abs(toastOffset - 12) > eps || abs(toastStaggerMs - 30) > eps || abs(toastSpeed - 1.0) > eps
        case .tabSheet:
            return abs(tabDurationMs - 240) > eps || abs(tabOffset - 8) > eps || abs(tabStaggerMs - 25) > eps || abs(tabSpeed - 1.0) > eps
        }
    }

    func reset(_ kind: MotionPresetKind) {
        switch kind {
        case .menu:
            menuSquash = 0.86; menuOffset = 6; menuBounceY1 = 1.45; menuSpeed = 1.0
        case .submenu:
            submenuSquash = 0.88; submenuOffset = 8; submenuBounceY1 = 1.45; submenuSpeed = 1.0
        case .panel:
            panelStartScale = 0.94; panelDampingRatio = 0.68; panelSpeed = 1.0
        case .preview:
            previewStartScale = 0.78; previewDamping = 26; previewSpeed = 1.0
        case .toolbar:
            toolbarLagMs = 30; toolbarSlide = 10; toolbarSpeed = 1.0
        case .tooltip:
            tooltipDurationMs = 140; tooltipOffset = 4; tooltipSpeed = 1.0
        case .accordion:
            accordionDurationMs = 280; accordionOffset = 6; accordionStaggerMs = 40; accordionSpeed = 1.0
        case .listGrid:
            listDurationMs = 240; listOffset = 8; listStaggerMs = 30; listSpeed = 1.0
        case .toast:
            toastDurationMs = 260; toastOffset = 12; toastStaggerMs = 30; toastSpeed = 1.0
        case .tabSheet:
            tabDurationMs = 240; tabOffset = 8; tabStaggerMs = 25; tabSpeed = 1.0
        }
        triggerReplay(for: kind)
    }

    func swiftTokenExport() -> String {
        func f(_ v: Double, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }
        return """
        // Qiye MotionTokens defaults
        // 2a Menu:       squash=\(f(menuSquash)), offset=\(f(menuOffset, 0))pt, bounceY1=\(f(menuBounceY1)) (+\(f(MotionCurveMath.menuOvershootPercent(y1: menuBounceY1), 1))%), speed=\(f(menuSpeed))
        // 2b Submenu:    squash=\(f(submenuSquash)), offset=\(f(submenuOffset, 0))pt, bounceY1=\(f(submenuBounceY1)) (+\(f(MotionCurveMath.menuOvershootPercent(y1: submenuBounceY1), 1))%), speed=\(f(submenuSpeed))
        // 2c Panel:      startScale=\(f(panelStartScale)), dampingRatio=\(f(panelDampingRatio)), speed=\(f(panelSpeed))
        // 2d Preview:    startScale=\(f(previewStartScale)), stiffness=600, damping=\(f(previewDamping, 1)), speed=\(f(previewSpeed))
        // 2e Toolbar:    lag=\(f(toolbarLagMs, 0))ms (content=\(f(toolbarLagMs * 2.0 / 3.0, 0))ms), slide=\(f(toolbarSlide, 0))pt, speed=\(f(toolbarSpeed))
        // 2f Tooltip:    duration=\(f(tooltipDurationMs, 0))ms, offset=\(f(tooltipOffset, 0))pt, speed=\(f(tooltipSpeed))
        // 2g Accordion:  duration=\(f(accordionDurationMs, 0))ms, offset=\(f(accordionOffset, 0))pt, stagger=\(f(accordionStaggerMs, 0))ms, speed=\(f(accordionSpeed))
        // 2h List/Grid:  duration=\(f(listDurationMs, 0))ms, offset=\(f(listOffset, 0))pt, stagger=\(f(listStaggerMs, 0))ms, speed=\(f(listSpeed))
        // 2i Toast:      duration=\(f(toastDurationMs, 0))ms, offset=\(f(toastOffset, 0))pt, stagger=\(f(toastStaggerMs, 0))ms, speed=\(f(toastSpeed))
        // 2j Tab/Sheet:  duration=\(f(tabDurationMs, 0))ms, offset=\(f(tabOffset, 0))pt, stagger=\(f(tabStaggerMs, 0))ms, speed=\(f(tabSpeed))
        """
    }
}
