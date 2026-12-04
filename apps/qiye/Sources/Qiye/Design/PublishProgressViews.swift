import SwiftUI

/// Smooth circular ring progress indicator inspired by longBlog's `LBRingProgressView`:
/// shows an animated arc with a subtle center diamond while uploading/committing,
/// and transitions cleanly to a checkmark or warning glyph upon completion.
struct RingProgressView: View {
    enum StateKind: Equatable {
        case active
        case queued
        case success
        case failed
    }

    let progress: Double
    var state: StateKind = .active
    var size: CGFloat = 24

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinAngle: Double = 0

    private var clamped: Double { min(1.0, max(0.0, progress)) }
    private var visualArc: Double { clamped < 0.05 ? 0.24 : max(0.14, clamped) }

    private var activeColor: Color {
        switch state {
        case .active: return Color.adaptiveAccent(colorScheme)
        case .queued: return .secondary
        case .success: return Color.adaptiveAccent(colorScheme)
        case .failed: return colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive
        }
    }

    private var shouldSpin: Bool {
        !reduceMotion && (state == .queued || (state == .active && clamped < 0.96))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(colorScheme == .dark ? 0.28 : 0.20), lineWidth: 2.4)

            Circle()
                .trim(from: 0, to: state == .success ? 1.0 : visualArc)
                .stroke(
                    activeColor,
                    style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
                )
                .rotationEffect(.degrees(-90 + (shouldSpin ? spinAngle : 0)))
                .animation(
                    reduceMotion ? nil : MotionTokens.shared.easeOutCurve(duration: MotionTokens.shared.duration(0.22, for: .toast)),
                    value: visualArc
                )

            centerGlyph
                .id(state)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.72).combined(with: .opacity))
        }
        .animation(
            reduceMotion ? .easeOut(duration: 0.12) : MotionTokens.shared.easeOutCurve(duration: MotionTokens.shared.duration(0.20, for: .toast)),
            value: state
        )
        .frame(width: size, height: size)
        .onAppear { startSpinIfNeeded() }
        .onChange(of: shouldSpin) { _, _ in startSpinIfNeeded() }
        .accessibilityLabel(accessibilityText)
        .accessibilityValue("\(Int((clamped * 100).rounded()))%")
    }

    @ViewBuilder
    private var centerGlyph: some View {
        switch state {
        case .active, .queued:
            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                .fill(activeColor.opacity(0.75))
                .frame(width: size * 0.28, height: size * 0.28)
                .rotationEffect(.degrees(45))
        case .success:
            Image(systemName: "checkmark")
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(activeColor)
        case .failed:
            Image(systemName: "exclamationmark")
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundStyle(activeColor)
        }
    }

    private var accessibilityText: String {
        switch state {
        case .active: return "正在推送"
        case .queued: return "等待推送"
        case .success: return "推送完成"
        case .failed: return "推送未完成"
        }
    }

    private func startSpinIfNeeded() {
        guard shouldSpin else {
            spinAngle = 0
            return
        }
        spinAngle = 0
        withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
            spinAngle = 360
        }
    }
}

/// Compact live progress bar + ring status card shown during GitHub atomic publishing.
struct PublishProgressBanner: View {
    let progress: GitHubRepository.PublishProgress
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var percent: Int { Int((min(1, max(0, progress.fraction)) * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                RingProgressView(
                    progress: progress.fraction,
                    state: progress.fraction >= 1.0 ? .success : .active,
                    size: 24
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.stage)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let detail = progress.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text("\(percent)%")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(accent)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    Capsule()
                        .fill(accent)
                        .frame(width: max(8, geo.size.width * min(1, max(0, progress.fraction))))
                        .animation(
                            reduceMotion ? nil : MotionTokens.shared.easeOutCurve(duration: MotionTokens.shared.duration(0.24, for: .toast)),
                            value: progress.fraction
                        )
                }
            }
            .frame(height: 4.5)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(
            accent.opacity(colorScheme == .dark ? 0.10 : 0.05),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(accent.opacity(colorScheme == .dark ? 0.18 : 0.12), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }
}
