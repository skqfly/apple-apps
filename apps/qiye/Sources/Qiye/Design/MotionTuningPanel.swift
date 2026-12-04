#if DEBUG
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Development-Only Floating Motion Tuning Panel (Section 4)

@MainActor
struct MotionTuningOverlay: View {
    @State private var isExpanded = ProcessInfo.processInfo.arguments.contains("--motion-tuner")
    @State private var selectedKind: MotionPresetKind = .menu
    @State private var copied = false
    @State private var copyTask: Task<Void, Never>?
    @State private var pillOffsetY: CGFloat = 0
    @Namespace private var tabKnobNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tokens: MotionTokens { .shared }

    /// Keep CI screenshots and automated UI tests completely unobstructed unless explicitly requested.
    static var shouldShowLauncher: Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--motion-tuner") { return true }
        let automatedFlags = [
            "--uitest-content",
            "--uitest-long-photo",
            "--uitest-signed-in",
            "--tab",
            "--account",
            "--article",
            "--projects",
            "--friends"
        ]
        return !automatedFlags.contains { args.contains($0) }
    }

    var body: some View {
        if Self.shouldShowLauncher {
            ZStack(alignment: .bottomTrailing) {
                if isExpanded {
                    panelBody
                        .padding(.horizontal, 12)
                        .padding(.bottom, 64)
                        .transition(.motionToast(edge: .bottom, reduceMotion: reduceMotion))
                } else {
                    launcherPill
                        .padding(.trailing, 12)
                        .padding(.bottom, 74)
                        .offset(y: pillOffsetY)
                        .gesture(
                            DragGesture(minimumDistance: 6)
                                .onChanged { value in
                                    pillOffsetY = min(max(value.translation.height, -360), 40)
                                }
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .onDisappear { copyTask?.cancel() }
        }
    }

    private var launcherPill: some View {
        Button {
            Haptics.light()
            withAnimation(tokens.panelSpring(reduceMotion: reduceMotion)) {
                isExpanded = true
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                Text("动效")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .liquidGlassCapsule(interactive: true)
        }
        .buttonStyle(CollectionPressStyle())
        .accessibilityLabel("打开动效调参面板")
        .accessibilityIdentifier("motion-tuner-launcher")
    }

    private var panelBody: some View {
        let evaluation = tokens.evaluateCurve(for: selectedKind)

        return VStack(alignment: .leading, spacing: 10) {
            // Top bar: tabs with sliding knob + 1x/0.25x + Replay + Reset + Close
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(MotionPresetKind.allCases) { kind in
                            let active = selectedKind == kind
                            Button {
                                Haptics.selection()
                                withAnimation(tokens.easeOutCurve(duration: 0.20)) {
                                    selectedKind = kind
                                }
                            } label: {
                                Text(kind.title)
                                    .font(.caption2.weight(active ? .semibold : .medium))
                                    .foregroundStyle(active ? Color.adaptiveOnAccent(colorScheme) : .secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background {
                                        if active {
                                            Capsule()
                                                .fill(Color.adaptiveAccent(colorScheme))
                                                .matchedGeometryEffect(id: "motion-tab-knob", in: tabKnobNamespace)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                        in: Capsule()
                    )
                }

                Button {
                    Haptics.light()
                    withAnimation(tokens.exitAnimation(for: .panel, reduceMotion: reduceMotion)) {
                        isExpanded = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起调参面板")
            }

            // Playback controls beside tabs: 1x / 0.25x, Replay, conditional Reset, Copy
            HStack(spacing: 6) {
                speedSwitch

                Button {
                    Haptics.selection()
                    tokens.triggerReplay(for: selectedKind)
                } label: {
                    Label("重播", systemImage: "arrow.counterclockwise")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)

                if tokens.hasChanges(for: selectedKind) {
                    Button {
                        Haptics.selection()
                        tokens.reset(selectedKind)
                    } label: {
                        Text("重置")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .transition(.motionChip(reduceMotion: reduceMotion))
                }

                Spacer(minLength: 4)

                Button {
                    copyTokens()
                } label: {
                    Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(copied ? Color.adaptiveOnAccent(colorScheme) : .primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            copied ? Color.adaptiveAccent(colorScheme) : Color.primary.opacity(0.08),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }

            // Parameter rows for selected kind
            VStack(spacing: 8) {
                rowsForSelectedKind
            }

            // Live curve graph with overshoot peak marker & ms label
            MotionCurveGraphView(evaluation: evaluation)
                .frame(height: 76)
        }
        .padding(14)
        .frame(maxWidth: 380)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            if #available(iOS 26, *) {
                shape
                    .fill(Color.appSurface.opacity(colorScheme == .dark ? 0.88 : 0.94))
                    .glassEffect(.regular, in: shape)
                    .shadow(color: Color.black.opacity(0.24), radius: 22, y: 10)
            } else {
                shape
                    .fill(.regularMaterial)
                    .overlay {
                        shape.strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                            lineWidth: 0.75
                        )
                    }
                    .shadow(color: Color.black.opacity(0.24), radius: 22, y: 10)
            }
        }
    }

    private var speedSwitch: some View {
        HStack(spacing: 2) {
            speedOption(label: "1x", slow: false)
            speedOption(label: "0.25x", slow: true)
        }
        .padding(2)
        .background(Color.primary.opacity(0.08), in: Capsule())
    }

    private func speedOption(label: String, slow: Bool) -> some View {
        let active = tokens.isSlowMotion == slow
        return Button {
            Haptics.selection()
            tokens.isSlowMotion = slow
            tokens.triggerReplay(for: selectedKind)
        } label: {
            Text(label)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(active ? Color.adaptiveOnAccent(colorScheme) : .secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(active ? Color.adaptiveAccent(colorScheme) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var rowsForSelectedKind: some View {
        switch selectedKind {
        case .menu:
            MotionSliderRow(
                title: "压扁",
                value: Binding(get: { tokens.menuSquash }, set: { tokens.menuSquash = $0 }),
                range: 0.5...1.0,
                defaultValue: 0.86,
                formattedValue: { String(format: "%.2f", $0) },
                onRelease: { tokens.triggerReplay(for: .menu) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.menuOffset }, set: { tokens.menuOffset = $0 }),
                range: 0...24,
                defaultValue: 6,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .menu) }
            )
            MotionSliderRow(
                title: "回弹",
                value: Binding(get: { tokens.menuBounceY1 }, set: { tokens.menuBounceY1 = $0 }),
                range: 1.0...2.2,
                defaultValue: 1.45,
                formattedValue: { String(format: "+%.1f%%", MotionCurveMath.menuOvershootPercent(y1: $0)) },
                onRelease: { tokens.triggerReplay(for: .menu) }
            )

        case .submenu:
            MotionSliderRow(
                title: "压扁",
                value: Binding(get: { tokens.submenuSquash }, set: { tokens.submenuSquash = $0 }),
                range: 0.5...1.0,
                defaultValue: 0.88,
                formattedValue: { String(format: "%.2f", $0) },
                onRelease: { tokens.triggerReplay(for: .submenu) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.submenuOffset }, set: { tokens.submenuOffset = $0 }),
                range: 0...24,
                defaultValue: 8,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .submenu) }
            )
            MotionSliderRow(
                title: "回弹",
                value: Binding(get: { tokens.submenuBounceY1 }, set: { tokens.submenuBounceY1 = $0 }),
                range: 1.0...2.2,
                defaultValue: 1.45,
                formattedValue: { String(format: "+%.1f%%", MotionCurveMath.menuOvershootPercent(y1: $0)) },
                onRelease: { tokens.triggerReplay(for: .submenu) }
            )

        case .panel:
            MotionSliderRow(
                title: "初始缩放",
                value: Binding(get: { tokens.panelStartScale }, set: { tokens.panelStartScale = $0 }),
                range: 0.6...1.0,
                defaultValue: 0.94,
                formattedValue: { String(format: "%.2f", $0) },
                onRelease: { tokens.triggerReplay(for: .panel) }
            )
            MotionSliderRow(
                title: "阻尼比",
                value: Binding(get: { tokens.panelDampingRatio }, set: { tokens.panelDampingRatio = $0 }),
                range: 0.35...1.0,
                defaultValue: 0.68,
                formattedValue: { String(format: "%.2f", $0) },
                onRelease: { tokens.triggerReplay(for: .panel) }
            )

        case .preview:
            MotionSliderRow(
                title: "初始缩放",
                value: Binding(get: { tokens.previewStartScale }, set: { tokens.previewStartScale = $0 }),
                range: 0.5...1.0,
                defaultValue: 0.78,
                formattedValue: { String(format: "%.2f", $0) },
                onRelease: { tokens.triggerReplay(for: .preview) }
            )
            MotionSliderRow(
                title: "阻尼",
                value: Binding(get: { tokens.previewDamping }, set: { tokens.previewDamping = $0 }),
                range: 16...50,
                defaultValue: 26,
                formattedValue: { "\(Int($0.rounded()))" },
                onRelease: { tokens.triggerReplay(for: .preview) }
            )

        case .toolbar:
            MotionSliderRow(
                title: "滞后",
                value: Binding(get: { tokens.toolbarLagMs }, set: { tokens.toolbarLagMs = $0 }),
                range: 0...120,
                defaultValue: 30,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .toolbar) }
            )
            MotionSliderRow(
                title: "滑入",
                value: Binding(get: { tokens.toolbarSlide }, set: { tokens.toolbarSlide = $0 }),
                range: 0...40,
                defaultValue: 10,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .toolbar) }
            )

        case .tooltip:
            MotionSliderRow(
                title: "时长",
                value: Binding(get: { tokens.tooltipDurationMs }, set: { tokens.tooltipDurationMs = $0 }),
                range: 60...360,
                defaultValue: 140,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .tooltip) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.tooltipOffset }, set: { tokens.tooltipOffset = $0 }),
                range: 0...16,
                defaultValue: 4,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .tooltip) }
            )

        case .accordion:
            MotionSliderRow(
                title: "时长",
                value: Binding(get: { tokens.accordionDurationMs }, set: { tokens.accordionDurationMs = $0 }),
                range: 120...500,
                defaultValue: 280,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .accordion) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.accordionOffset }, set: { tokens.accordionOffset = $0 }),
                range: 0...24,
                defaultValue: 6,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .accordion) }
            )
            MotionSliderRow(
                title: "错峰",
                value: Binding(get: { tokens.accordionStaggerMs }, set: { tokens.accordionStaggerMs = $0 }),
                range: 0...100,
                defaultValue: 40,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .accordion) }
            )

        case .listGrid:
            MotionSliderRow(
                title: "时长",
                value: Binding(get: { tokens.listDurationMs }, set: { tokens.listDurationMs = $0 }),
                range: 100...450,
                defaultValue: 240,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .listGrid) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.listOffset }, set: { tokens.listOffset = $0 }),
                range: 0...24,
                defaultValue: 8,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .listGrid) }
            )
            MotionSliderRow(
                title: "错峰",
                value: Binding(get: { tokens.listStaggerMs }, set: { tokens.listStaggerMs = $0 }),
                range: 0...80,
                defaultValue: 30,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .listGrid) }
            )

        case .toast:
            MotionSliderRow(
                title: "时长",
                value: Binding(get: { tokens.toastDurationMs }, set: { tokens.toastDurationMs = $0 }),
                range: 100...450,
                defaultValue: 260,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .toast) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.toastOffset }, set: { tokens.toastOffset = $0 }),
                range: 0...32,
                defaultValue: 12,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .toast) }
            )
            MotionSliderRow(
                title: "错峰",
                value: Binding(get: { tokens.toastStaggerMs }, set: { tokens.toastStaggerMs = $0 }),
                range: 0...80,
                defaultValue: 30,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .toast) }
            )

        case .tabSheet:
            MotionSliderRow(
                title: "时长",
                value: Binding(get: { tokens.tabDurationMs }, set: { tokens.tabDurationMs = $0 }),
                range: 100...450,
                defaultValue: 240,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .tabSheet) }
            )
            MotionSliderRow(
                title: "偏移",
                value: Binding(get: { tokens.tabOffset }, set: { tokens.tabOffset = $0 }),
                range: 0...24,
                defaultValue: 8,
                formattedValue: { "\(Int($0.rounded()))px" },
                onRelease: { tokens.triggerReplay(for: .tabSheet) }
            )
            MotionSliderRow(
                title: "错峰",
                value: Binding(get: { tokens.tabStaggerMs }, set: { tokens.tabStaggerMs = $0 }),
                range: 0...80,
                defaultValue: 25,
                formattedValue: { "\(Int($0.rounded()))ms" },
                onRelease: { tokens.triggerReplay(for: .tabSheet) }
            )
        }

        // Every tab includes Speed (factor on every duration, 0.5-2.0)
        MotionSliderRow(
            title: "倍率",
            value: Binding(
                get: { tokens.speedFactor(for: selectedKind) },
                set: { tokens.setSpeedFactor($0, for: selectedKind) }
            ),
            range: 0.5...2.0,
            defaultValue: 1.0,
            formattedValue: { String(format: "%.2fx", $0) },
            onRelease: { tokens.triggerReplay(for: selectedKind) }
        )
    }

    private func copyTokens() {
        #if canImport(UIKit)
        UIPasteboard.general.string = tokens.swiftTokenExport()
        #endif
        Haptics.success()
        copyTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) { copied = true }
        copyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.14)) { copied = false }
        }
    }
}

// MARK: - Custom Slider with Default Tick Mark, Upright Handle & Value Box

private struct MotionSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let formattedValue: (Double) -> String
    let onRelease: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var normalizedValue: Double {
        let span = max(range.upperBound - range.lowerBound, 0.0001)
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    private var normalizedDefault: Double {
        let span = max(range.upperBound - range.lowerBound, 0.0001)
        return min(max((defaultValue - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
                .lineLimit(1)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let fillWidth = max(4, width * normalizedValue)
                let defaultX = width * normalizedDefault
                let handleX = min(max(width * normalizedValue, 4), width - 4)

                ZStack(alignment: .leading) {
                    // Outlined track
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                        .overlay {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
                        }
                        .frame(height: 8)

                    // Filled progress up to value
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.adaptiveAccent(colorScheme).opacity(0.82))
                        .frame(width: fillWidth, height: 8)

                    // Default mark on the track
                    Rectangle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 1.5, height: 12)
                        .offset(x: defaultX - 0.75)

                    // Upright handle
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.adaptiveAccent(colorScheme))
                        .overlay {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(Color.adaptiveOnAccent(colorScheme), lineWidth: 1)
                        }
                        .frame(width: 7, height: 18)
                        .offset(x: handleX - 3.5)
                }
                .frame(height: 24)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let frac = min(max(drag.location.x / width, 0), 1)
                            value = range.lowerBound + frac * (range.upperBound - range.lowerBound)
                        }
                        .onEnded { _ in
                            Haptics.selection()
                            onRelease()
                        }
                )
            }
            .frame(height: 24)

            Text(formattedValue(value))
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .frame(width: 54, height: 22)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.055),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        }
    }
}

// MARK: - Live Progress-Over-Time Curve Graph

private struct MotionCurveGraphView: View {
    let evaluation: MotionCurveEvaluation
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = Color.adaptiveAccent(colorScheme)
        let maxY = max(1.16, evaluation.peakValue + 0.08)

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.6)
                }

            Canvas { context, size in
                let padX: CGFloat = 10
                let padTop: CGFloat = 12
                let padBottom: CGFloat = 10
                let plotW = max(size.width - padX * 2, 1)
                let plotH = max(size.height - padTop - padBottom, 1)

                func yPos(_ val: Double) -> CGFloat {
                    let norm = val / maxY
                    return padTop + plotH * (1.0 - CGFloat(norm))
                }

                // Target 1.0 dashed guide line
                var targetLine = Path()
                let targetY = yPos(1.0)
                targetLine.move(to: CGPoint(x: padX, y: targetY))
                targetLine.addLine(to: CGPoint(x: padX + plotW, y: targetY))
                context.stroke(
                    targetLine,
                    with: .color(Color.secondary.opacity(0.35)),
                    style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])
                )

                // Curve path
                var path = Path()
                for (idx, sample) in evaluation.samples.enumerated() {
                    let pt = CGPoint(x: padX + CGFloat(sample.timeFraction) * plotW, y: yPos(sample.value))
                    if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                context.stroke(path, with: .color(accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                // Peak overshoot dot when overshoot > 0.2%
                if evaluation.overshootPercent > 0.2 {
                    let peakX = padX + CGFloat(evaluation.peakTimeMs / max(evaluation.totalDurationMs, 1)) * plotW
                    let peakY = yPos(evaluation.peakValue)
                    let dotRect = CGRect(x: peakX - 3.5, y: peakY - 3.5, width: 7, height: 7)
                    context.fill(Path(ellipseIn: dotRect), with: .color(accent))
                }
            }

            HStack(spacing: 6) {
                if evaluation.overshootPercent > 0.2 {
                    Text(String(format: "峰值 +%.1f%% · %dms", evaluation.overshootPercent, Int(evaluation.peakTimeMs.rounded())))
                } else {
                    Text("无过冲 · \(Int(evaluation.totalDurationMs.rounded()))ms")
                }
                Spacer()
                Text("\(Int(evaluation.totalDurationMs.rounded()))ms")
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 5)
        }
    }
}
#endif
