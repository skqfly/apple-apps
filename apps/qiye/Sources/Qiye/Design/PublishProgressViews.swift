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
    var quietTint: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinAngle: Double = 0

    private var clamped: Double { min(1.0, max(0.0, progress)) }
    private var visualArc: Double { clamped < 0.05 ? 0.24 : max(0.14, clamped) }
    private var strokeWidth: CGFloat { max(1.6, size * 0.11) }

    private var activeColor: Color {
        if quietTint {
            switch state {
            case .active: return Color.primary.opacity(colorScheme == .dark ? 0.78 : 0.68)
            case .queued: return Color.secondary.opacity(0.65)
            case .success: return Color.green.opacity(colorScheme == .dark ? 0.90 : 0.84)
            case .failed: return colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive
            }
        }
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
                .stroke(Color.secondary.opacity(colorScheme == .dark ? 0.26 : 0.18), lineWidth: strokeWidth)

            Circle()
                .trim(from: 0, to: state == .success ? 1.0 : visualArc)
                .stroke(
                    activeColor,
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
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
            if size >= 18 {
                RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                    .fill(activeColor.opacity(0.75))
                    .frame(width: size * 0.28, height: size * 0.28)
                    .rotationEffect(.degrees(45))
            }
        case .success:
            Image(systemName: "checkmark")
                .font(.system(size: max(7, size * 0.48), weight: .bold))
                .foregroundStyle(activeColor)
        case .failed:
            Image(systemName: "exclamationmark")
                .font(.system(size: max(7.5, size * 0.50), weight: .bold))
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

/// Compact, low-contrast live progress bar shown inside management sheets (Publishing Studio).
struct PublishProgressBanner: View {
    let progress: GitHubRepository.PublishProgress
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var barFill: Color {
        progress.fraction >= 1.0
            ? Color.green.opacity(colorScheme == .dark ? 0.85 : 0.80)
            : Color.primary.opacity(colorScheme == .dark ? 0.62 : 0.52)
    }
    private var percent: Int { Int((min(1, max(0, progress.fraction)) * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RingProgressView(
                    progress: progress.fraction,
                    state: progress.fraction >= 1.0 ? .success : .active,
                    size: 16,
                    quietTint: true
                )

                Text(progress.stage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineLimit(1)

                if let detail = progress.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                Text("\(percent)%")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                    Capsule()
                        .fill(barFill)
                        .frame(width: max(6, geo.size.width * min(1, max(0, progress.fraction))))
                        .animation(
                            reduceMotion ? nil : MotionTokens.shared.easeOutCurve(duration: MotionTokens.shared.duration(0.22, for: .toast)),
                            value: progress.fraction
                        )
                }
            }
            .frame(height: 2.5)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .collectionSurface(radius: 13)
    }
}

/// Multi-module GitHub repository pull progress card shown inside Backup & Restore settings.
struct RepoSyncProgressCard: View {
    let progress: OfflineSyncProgress
    var errorMessage: String? = nil
    var onRetry: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var overallPercent: Int { Int((progress.overallFraction * 100).rounded()) }
    private var calmFill: Color { Color.primary.opacity(colorScheme == .dark ? 0.56 : 0.46) }
    private var doneTint: Color { Color.green.opacity(colorScheme == .dark ? 0.88 : 0.80) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RingProgressView(
                    progress: progress.overallFraction,
                    state: errorMessage != nil ? .failed : (progress.isFinished ? .success : .active),
                    size: 16,
                    quietTint: true
                )

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(progress.isFinished ? "已从 GitHub 同步到本地" : "正在同步仓库到本地")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(errorMessage ?? progress.summary)
                        .font(.caption2)
                        .foregroundStyle(errorMessage != nil ? Color.red : Color.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 6)

                if let onRetry, errorMessage != nil {
                    Button("重试", action: onRetry)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), in: Capsule())
                        .buttonStyle(CollectionPressStyle())
                } else {
                    Text("\(overallPercent)%")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 7) {
                ForEach(OfflineSyncProgress.ModuleKind.allCases) { kind in
                    moduleRow(kind: kind, state: progress.state(for: kind))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .collectionSurface(radius: 15)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("repo-sync-progress-card")
    }

    private func moduleRow(kind: OfflineSyncProgress.ModuleKind, state: OfflineSyncProgress.ModuleState) -> some View {
        let fraction = state.fraction
        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 6) {
                Image(systemName: state.isCompleted ? "checkmark.circle.fill" : kind.symbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(state.isCompleted ? doneTint : .secondary)
                    .frame(width: 13)

                Text(kind.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary.opacity(0.86))

                Spacer(minLength: 6)

                Text(state.countText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                    Capsule()
                        .fill(state.isCompleted ? doneTint : calmFill)
                        .frame(width: fraction > 0 ? max(4, geo.size.width * fraction) : 0)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.20),
                            value: fraction
                        )
                }
            }
            .frame(height: 2.5)
        }
    }
}

/// Compact per-section progress strip kept for auxiliary callers.
struct ModuleSyncProgressBanner: View {
    let kind: OfflineSyncProgress.ModuleKind
    let state: OfflineSyncProgress.ModuleState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var percent: Int { Int((state.fraction * 100).rounded()) }
    private var barFill: Color {
        state.isCompleted
            ? Color.green.opacity(colorScheme == .dark ? 0.85 : 0.80)
            : Color.primary.opacity(colorScheme == .dark ? 0.56 : 0.46)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                RingProgressView(
                    progress: state.fraction,
                    state: state.isCompleted ? .success : .active,
                    size: 14,
                    quietTint: true
                )
                Text(state.isCompleted ? "\(kind.shortTitle)已同步" : "同步\(kind.shortTitle)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary.opacity(0.85))
                Spacer(minLength: 6)
                Text(state.isCompleted ? state.countText : "\(state.countText) · \(percent)%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                    Capsule()
                        .fill(barFill)
                        .frame(width: state.fraction > 0 ? max(4, geo.size.width * state.fraction) : 0)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.20),
                            value: state.fraction
                        )
                }
            }
            .frame(height: 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .collectionSurface(radius: 12)
    }
}

/// Compact push and pull progress below the navigation title. Tap to expand the details.
struct LiveWorkActivityHeader: View {
    let publishProgress: GitHubRepository.PublishProgress?
    let syncProgress: OfflineSyncProgress?
    var syncError: String? = nil
    var preferredModule: OfflineSyncProgress.ModuleKind? = nil
    var onRetrySync: (() -> Void)? = nil
    var isHidden: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    private enum Mode: Equatable {
        case none
        case publish
        case syncError
        case sync
    }

    private var visibleSyncProgress: OfflineSyncProgress? {
        guard let syncProgress, !syncProgress.isSilentCheck else { return nil }
        return syncProgress
    }

    private var mode: Mode {
        guard !isHidden else { return .none }
        if publishProgress != nil { return .publish }
        if syncError != nil { return .syncError }
        if visibleSyncProgress != nil { return .sync }
        return .none
    }

    private var isVisible: Bool { mode != .none }

    private var isCompletedState: Bool {
        switch mode {
        case .publish:
            return (publishProgress?.fraction ?? 0) >= 1.0
        case .sync:
            return visibleSyncProgress?.isFinished ?? false
        case .syncError, .none:
            return false
        }
    }

    private var activeFraction: Double {
        switch mode {
        case .publish:
            return min(1.0, max(0.0, publishProgress?.fraction ?? 0))
        case .sync:
            guard let sync = visibleSyncProgress else { return 0 }
            return sync.activeDisplayInfo(preferred: preferredModule).fraction
        case .syncError, .none:
            return 0
        }
    }

    private var activePercent: Int {
        Int((activeFraction * 100).rounded())
    }

    private var ringState: RingProgressView.StateKind {
        switch mode {
        case .publish:
            return (publishProgress?.fraction ?? 0) >= 1.0 ? .success : .active
        case .sync:
            return (visibleSyncProgress?.isFinished ?? false) ? .success : .active
        case .syncError:
            return .failed
        case .none:
            return .queued
        }
    }

    private var pillLabel: String {
        switch mode {
        case .publish:
            guard let progress = publishProgress else { return "" }
            if progress.fraction >= 1.0 { return "已推送到 GitHub" }
            return compactPublishLabel(progress.stage)
        case .syncError:
            return "同步未完成"
        case .sync:
            guard let sync = visibleSyncProgress else { return "" }
            return sync.activeDisplayInfo(preferred: preferredModule).label
        case .none:
            return ""
        }
    }

    private var canExpand: Bool {
        switch mode {
        case .sync:
            return !(visibleSyncProgress?.isFinished ?? true)
        case .publish:
            return (publishProgress?.fraction ?? 1) < 1.0
        case .syncError:
            return true
        case .none:
            return false
        }
    }

    var body: some View {
        Group {
            if isVisible {
                if #available(iOS 26.0, *) {
                    GlassEffectContainer(spacing: 8) {
                        pillAndPopoverStack
                    }
                } else {
                    pillAndPopoverStack
                }
            }
        }
        .animation(
            reduceMotion ? .easeOut(duration: 0.14) : MotionTokens.shared.toastSpring(reduceMotion: reduceMotion),
            value: mode
        )
        .animation(
            reduceMotion ? .easeOut(duration: 0.14) : MotionTokens.shared.toastSpring(reduceMotion: reduceMotion),
            value: isExpanded
        )
        .onChange(of: isVisible) { _, visible in
            if !visible { isExpanded = false }
        }
        .onChange(of: isCompletedState) { _, done in
            if done { isExpanded = false }
        }
    }

    private var pillAndPopoverStack: some View {
        VStack(alignment: .leading, spacing: 8) {
            compactPill
                .transition(.opacity)

            if isExpanded, canExpand {
                expandedDetailCard
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, AppPageLayout.horizontalInset)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var compactPill: some View {
        let hairlineFill: Color = {
            switch ringState {
            case .success:
                return Color.green.opacity(colorScheme == .dark ? 0.72 : 0.65)
            case .failed:
                return (colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive).opacity(0.65)
            case .active, .queued:
                return Color.primary.opacity(colorScheme == .dark ? 0.44 : 0.34)
            }
        }()

        let statusContent = HStack(spacing: 7) {
            RingProgressView(
                progress: activeFraction,
                state: ringState,
                size: 13.5,
                quietTint: true
            )

            Text(pillLabel)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary.opacity(0.84))
                .lineLimit(1)
                .truncationMode(.tail)

            if !isCompletedState, mode != .syncError {
                Text("\(activePercent)%")
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())

                if canExpand {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }

        let core = HStack(spacing: 7) {
            if canExpand {
                Button {
                    Haptics.selection()
                    isExpanded.toggle()
                } label: {
                    statusContent
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                statusContent
            }

            if mode == .syncError, let onRetrySync {
                Button {
                    Haptics.light()
                    isExpanded = false
                    onRetrySync()
                } label: {
                    Text("重试")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: 260, alignment: .leading)
        .overlay(alignment: .bottom) {
            if mode != .syncError {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045))
                        Rectangle()
                            .fill(hairlineFill)
                            .frame(width: activeFraction > 0 ? max(8, geo.size.width * activeFraction) : 0)
                            .animation(
                                reduceMotion ? nil : .easeOut(duration: 0.20),
                                value: activeFraction
                            )
                    }
                }
                .frame(height: 2)
                .allowsHitTesting(false)
            }
        }
        .clipShape(Capsule())

        return applyPillSurface(core)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("live-work-activity-pill")
    }

    @ViewBuilder
    private func applyPillSurface<Content: View>(_ content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08), radius: 10, x: 0, y: 3)
        }
    }

    @ViewBuilder
    private var expandedDetailCard: some View {
        let cardContent = VStack(alignment: .leading, spacing: 8) {
            if mode == .publish, let progress = publishProgress {
                HStack(spacing: 7) {
                    Text("实时推送进度")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.88))
                    Spacer(minLength: 6)
                    Text("\(progress.completedSteps)/\(max(1, progress.totalSteps)) · \(activePercent)%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Text(progress.stage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                if let detail = progress.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                hairlineTrack(fraction: progress.fraction, completed: progress.fraction >= 1.0)
            } else if mode == .syncError {
                HStack(spacing: 7) {
                    Text("仓库同步未完成")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 6)
                    if let onRetrySync {
                        Button("立即重试") {
                            Haptics.light()
                            isExpanded = false
                            onRetrySync()
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                    }
                }
                if let syncError {
                    Text(syncError)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let sync = visibleSyncProgress {
                HStack(spacing: 6) {
                    Text("后台拉取进度")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.88))
                    if let sha = sync.commitShort {
                        Text(sha)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 6)
                    Text("\(Int((sync.overallFraction * 100).rounded()))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 6) {
                    ForEach(OfflineSyncProgress.ModuleKind.allCases) { kind in
                        let moduleState = sync.state(for: kind)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: moduleState.isCompleted ? "checkmark.circle.fill" : kind.symbol)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(
                                        moduleState.isCompleted
                                            ? Color.green.opacity(colorScheme == .dark ? 0.85 : 0.78)
                                            : .secondary
                                    )
                                    .frame(width: 12)
                                Text(kind.title)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.primary.opacity(0.85))
                                Spacer(minLength: 6)
                                Text(moduleState.countText)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            hairlineTrack(fraction: moduleState.fraction, completed: moduleState.isCompleted)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 300, alignment: .leading)

        if #available(iOS 26.0, *) {
            cardContent
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
        } else {
            cardContent
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.09), radius: 12, x: 0, y: 4)
        }
    }

    private func hairlineTrack(fraction: Double, completed: Bool) -> some View {
        let clamped = min(1.0, max(0.0, fraction))
        let fill: Color = completed
            ? Color.green.opacity(colorScheme == .dark ? 0.82 : 0.74)
            : Color.primary.opacity(colorScheme == .dark ? 0.52 : 0.42)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                Capsule()
                    .fill(fill)
                    .frame(width: clamped > 0 ? max(4, geo.size.width * clamped) : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: clamped)
            }
        }
        .frame(height: 2)
    }

    private func compactPublishLabel(_ stage: String) -> String {
        if stage.hasPrefix("上传媒体资源") {
            return stage.replacingOccurrences(of: "上传媒体资源", with: "上传媒体")
        }
        if stage.hasPrefix("已上传媒体资源") {
            return stage.replacingOccurrences(of: "已上传媒体资源", with: "已传媒体")
        }
        if stage.hasPrefix("准备上传") {
            return stage.replacingOccurrences(of: "准备上传 ", with: "准备媒体 ")
        }
        if stage.contains("打包本地更改") { return "打包改动…" }
        if stage.contains("连接 GitHub") { return "连接仓库…" }
        if stage.contains("读取远端分支基线") { return "校验基线…" }
        if stage.contains("重新合并基线") { return "合并基线…" }
        if stage.contains("合成文章") { return "合成变更…" }
        return stage
    }
}

extension View {
    func liveWorkActivityUnderTitle(
        publishProgress: GitHubRepository.PublishProgress?,
        syncProgress: OfflineSyncProgress?,
        syncError: String? = nil,
        preferredModule: OfflineSyncProgress.ModuleKind? = nil,
        onRetrySync: (() -> Void)? = nil,
        isHidden: Bool = false
    ) -> some View {
        safeAreaInset(edge: .top, alignment: .leading, spacing: 0) {
            LiveWorkActivityHeader(
                publishProgress: publishProgress,
                syncProgress: syncProgress,
                syncError: syncError,
                preferredModule: preferredModule,
                onRetrySync: onRetrySync,
                isHidden: isHidden
            )
        }
    }
}

/// Editorial empty-state plate shown on every root tab when the user has not signed in to GitHub.
struct SignedOutGateView: View {
    let title: String
    let symbol: String
    let subtitle: String
    let onSignIn: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035))
                        .frame(width: 82, height: 82)
                    Circle()
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.055))
                        .frame(width: 60, height: 60)
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.06),
                                    lineWidth: QiyeStroke.hairline
                                )
                        }
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.adaptiveAccent(colorScheme))
                }
                .accessibilityHidden(true)

                VStack(spacing: 7) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .tracking(-0.25)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)

                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3.5)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }

                HStack(spacing: 6) {
                    capabilityTag("离线缓存")
                    capabilityTag("本地草稿")
                    capabilityTag("原子推送")
                }
                .accessibilityHidden(true)

                Button {
                    Haptics.medium()
                    onSignIn()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                            .font(.subheadline.weight(.semibold))
                        Text("登录 GitHub")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Color.adaptiveOnAccent(colorScheme))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Color.adaptiveAccent(colorScheme), in: Capsule())
                }
                .buttonStyle(PressPlateStyle(pressedScale: 0.975, compressesShadow: false))
                .padding(.top, 4)
                .accessibilityIdentifier("signed-out-login-button")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            .frame(maxWidth: 360)
            .materialBackdrop(level: .elevated, radius: QiyeRadius.hero)

            Spacer(minLength: 24)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .appPageBackground()
    }

    private func capabilityTag(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.045),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.045),
                        lineWidth: QiyeStroke.hairline
                    )
            }
    }
}
