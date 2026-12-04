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

/// Multi-module GitHub repository pull progress card shown on Home and Backup screens.
struct RepoSyncProgressCard: View {
    let progress: OfflineSyncProgress
    var errorMessage: String? = nil
    var onRetry: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var overallPercent: Int { Int((progress.overallFraction * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                RingProgressView(
                    progress: progress.overallFraction,
                    state: errorMessage != nil ? .failed : (progress.isFinished ? .success : .active),
                    size: 24
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.isFinished ? "已从 GitHub 同步到本地" : "正在从 GitHub 拉取仓库")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(errorMessage ?? progress.summary)
                        .font(.caption)
                        .foregroundStyle(errorMessage != nil ? Color.red : Color.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                if let onRetry, errorMessage != nil {
                    Button("重试", action: onRetry)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(accent, in: Capsule())
                        .buttonStyle(CollectionPressStyle())
                } else {
                    Text("\(overallPercent)%")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(accent)
                }
            }

            VStack(spacing: 9) {
                ForEach(OfflineSyncProgress.ModuleKind.allCases) { kind in
                    moduleRow(kind: kind, state: progress.state(for: kind))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("repo-sync-progress-card")
    }

    private func moduleRow(kind: OfflineSyncProgress.ModuleKind, state: OfflineSyncProgress.ModuleState) -> some View {
        let fraction = state.fraction
        return VStack(alignment: .leading, spacing: 4.5) {
            HStack(spacing: 6) {
                Image(systemName: state.isCompleted ? "checkmark.circle.fill" : kind.symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(state.isCompleted ? accent : .secondary)
                    .frame(width: 14)

                Text(kind.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)

                Spacer(minLength: 6)

                Text(state.countText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(state.isCompleted ? accent : .secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.07))
                    Capsule()
                        .fill(state.isCompleted ? accent : accent.opacity(0.82))
                        .frame(width: fraction > 0 ? max(6, geo.size.width * fraction) : 0)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.20),
                            value: fraction
                        )
                }
            }
            .frame(height: 4)
        }
    }
}

/// Compact per-section progress banner shown at the top of Blog, Talks, and Photos tabs while syncing.
struct ModuleSyncProgressBanner: View {
    let kind: OfflineSyncProgress.ModuleKind
    let state: OfflineSyncProgress.ModuleState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Color.adaptiveAccent(colorScheme) }
    private var percent: Int { Int((state.fraction * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                RingProgressView(
                    progress: state.fraction,
                    state: state.isCompleted ? .success : .active,
                    size: 18
                )
                Text(state.isCompleted ? "\(kind.title)已存入本地" : "正在拉取\(kind.title)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 6)
                Text(state.isCompleted ? state.countText : "\(state.countText) · \(percent)%")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08))
                    Capsule()
                        .fill(accent)
                        .frame(width: state.fraction > 0 ? max(6, geo.size.width * state.fraction) : 0)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.20),
                            value: state.fraction
                        )
                }
            }
            .frame(height: 3.5)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .collectionSurface(radius: 14)
    }
}

/// Minimal empty state shown on every root tab when the user has not signed in to GitHub.
struct SignedOutGateView: View {
    let title: String
    let symbol: String
    let subtitle: String
    let onSignIn: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                    .frame(width: 64, height: 64)
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }

            Button {
                Haptics.medium()
                onSignIn()
            } label: {
                Label("登录 GitHub", systemImage: "person.crop.circle.badge.checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(Color.adaptiveAccent(colorScheme), in: Capsule())
            }
            .buttonStyle(CollectionPressStyle())
            .padding(.top, 4)
            .accessibilityIdentifier("signed-out-login-button")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appPageBackground()
    }
}
