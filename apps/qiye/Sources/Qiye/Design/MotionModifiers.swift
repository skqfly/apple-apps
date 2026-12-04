import SwiftUI

// MARK: - 1d. Backdrop Recession (Scale 0.95 + Blur 4pt, 360ms, No Bounce)

@MainActor
struct MotionBackdropRecessionModifier: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        // Stay on CoreAnimation's GPU transform fast-path (no persistent .blur offscreen pass on Lists).
        content
            .scaleEffect(isActive && !reduceMotion ? tokens.backdropScale : 1.0)
            .opacity(isActive && !reduceMotion ? 0.90 : 1.0)
            .animation(tokens.backdropAnimation(reduceMotion: reduceMotion), value: isActive)
    }
}

// MARK: - 2h. Staggered List / Grid / Card Entrance (Up to 8 Items, 8pt Rise + Fast Opacity)

@MainActor
struct MotionStaggeredEntranceModifier: ViewModifier {
    let index: Int
    var kind: MotionPresetKind = .listGrid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var opacityVisible = false
    @State private var hasAppearedOnce = false
    @State private var animTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        let offsetY: CGFloat = reduceMotion || isVisible ? 0 : CGFloat(tokens.listOffset)
        content
            .offset(y: offsetY)
            .opacity(opacityVisible ? 1 : 0)
            .onAppear {
                guard !hasAppearedOnce else { return }
                hasAppearedOnce = true
                runEntrance()
            }
            .onDisappear { animTask?.cancel() }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == kind {
                    runEntrance(resetFirst: true)
                }
            }
    }

    private func runEntrance(resetFirst: Bool = false) {
        animTask?.cancel()
        if resetFirst {
            isVisible = false
            opacityVisible = false
        }
        if reduceMotion || index >= 6 {
            isVisible = true
            opacityVisible = true
            return
        }
        let delay = tokens.staggerDelay(index: index, for: kind, reduceMotion: reduceMotion)
        if delay <= 0.001 {
            trigger()
        } else {
            animTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled else { return }
                trigger()
            }
        }
    }

    private func trigger() {
        withAnimation(tokens.listAnimation(reduceMotion: reduceMotion)) {
            isVisible = true
        }
        withAnimation(tokens.listOpacityAnimation()) {
            opacityVisible = true
        }
    }
}

// MARK: - 1e / 2j. Sheet Container-First, Content-After Staggered Reveal

@MainActor
struct MotionSheetContentModifier: ViewModifier {
    var index: Int = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    @State private var opacitySettled = false
    @State private var hasRevealedOnce = false
    @State private var revealTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        let travel: CGFloat = reduceMotion || settled ? 0 : CGFloat(min(tokens.tabOffset, 10))
        content
            .offset(y: travel)
            .opacity(opacitySettled ? 1 : (reduceMotion ? 0 : 0.72))
            .onAppear {
                guard !hasRevealedOnce else { return }
                hasRevealedOnce = true
                runReveal()
            }
            .onDisappear { revealTask?.cancel() }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == .tabSheet {
                    runReveal(resetFirst: true)
                }
            }
    }

    private func runReveal(resetFirst: Bool = false) {
        revealTask?.cancel()
        if resetFirst {
            settled = false
            opacitySettled = false
        }
        let baseLag = reduceMotion ? 0 : tokens.duration((tokens.tabStaggerMs * Double(index + 1)) / 1_000.0, for: .tabSheet)
        if baseLag <= 0.001 {
            applyReveal()
        } else {
            revealTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(baseLag * 1_000_000_000))
                guard !Task.isCancelled else { return }
                applyReveal()
            }
        }
    }

    private func applyReveal() {
        withAnimation(tokens.tabAnimation(reduceMotion: reduceMotion)) {
            settled = true
        }
        withAnimation(tokens.tabOpacityAnimation()) {
            opacitySettled = true
        }
    }
}

// MARK: - 2j. Directional Tab / Route Panel Transition

@MainActor
struct MotionTabEntranceModifier: ViewModifier {
    let trigger: Int
    let direction: CGFloat // +1 coming from trailing, -1 from leading
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = true
    @State private var opacitySettled = true
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        let shift = reduceMotion || settled ? 0 : direction * CGFloat(tokens.tabOffset)
        content
            .offset(x: shift)
            .opacity(opacitySettled ? 1 : 0)
            .onChange(of: trigger) { _, _ in
                play()
            }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == .tabSheet {
                    play()
                }
            }
    }

    private func play() {
        settled = false
        opacitySettled = false
        withAnimation(tokens.tabAnimation(reduceMotion: reduceMotion)) {
            settled = true
        }
        withAnimation(tokens.tabOpacityAnimation()) {
            opacitySettled = true
        }
    }
}

// MARK: - 2e. Floating Toolbar Layered Entrance (Surface -> Content -> Buttons)

@MainActor
struct MotionFloatingToolbarSurfaceModifier: ViewModifier {
    var fromBottom: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var surfaceOpacity: Double = 0
    @State private var surfaceSettled = false
    @State private var materialExpanded = false
    @State private var contentExpanded = false
    @State private var contentTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        let offsetY: CGFloat = reduceMotion || surfaceSettled ? 0 : (fromBottom ? 3 : -3)
        let scale: CGFloat = reduceMotion || surfaceSettled ? 1.0 : 0.96
        let scaleX: CGFloat = reduceMotion || materialExpanded ? 1.0 : 0.88
        content
            .scaleEffect(x: scaleX, y: 1.0, anchor: .center)
            .scaleEffect(scale)
            .offset(y: offsetY)
            .opacity(surfaceOpacity)
            .environment(\.motionToolbarContentReady, contentExpanded || reduceMotion)
            .onAppear { runEntrance() }
            .onDisappear { contentTask?.cancel() }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == .toolbar {
                    runEntrance(resetFirst: true)
                }
            }
    }

    private func runEntrance(resetFirst: Bool = false) {
        contentTask?.cancel()
        if resetFirst {
            surfaceOpacity = 0
            surfaceSettled = false
            materialExpanded = false
            contentExpanded = false
        }
        let fadeDuration = tokens.duration(tokens.toolbarSurfaceFade, for: .toolbar)
        let settleDuration = tokens.duration(tokens.toolbarSurfaceSettle, for: .toolbar)
        let widthDuration = tokens.duration(tokens.toolbarWidthExpand, for: .toolbar)

        withAnimation(.easeOut(duration: fadeDuration)) {
            surfaceOpacity = 1
        }
        if reduceMotion {
            surfaceSettled = true
            materialExpanded = true
            contentExpanded = true
            return
        }
        withAnimation(.easeOut(duration: settleDuration)) {
            surfaceSettled = true
        }
        withAnimation(tokens.easeOutCurve(duration: widthDuration)) {
            materialExpanded = true
        }
        let contentLag = tokens.toolbarContentLagSeconds
        contentTask = Task { @MainActor in
            if contentLag > 0.001 {
                try? await Task.sleep(nanoseconds: UInt64(contentLag * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            let expandDur = tokens.duration(tokens.toolbarContentExpand, for: .toolbar)
            withAnimation(tokens.easeOutCurve(duration: expandDur)) {
                contentExpanded = true
            }
        }
    }
}

@MainActor
struct MotionToolbarButtonModifier: ViewModifier {
    var index: Int = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    @State private var delayTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        let slideX: CGFloat = reduceMotion || settled ? 0 : -CGFloat(tokens.toolbarSlide)
        content
            .offset(x: slideX)
            .opacity(settled || reduceMotion ? 1.0 : tokens.toolbarStartOpacity)
            .onAppear { runEntrance() }
            .onDisappear { delayTask?.cancel() }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == .toolbar {
                    runEntrance(resetFirst: true)
                }
            }
    }

    private func runEntrance(resetFirst: Bool = false) {
        delayTask?.cancel()
        if resetFirst { settled = false }
        if reduceMotion {
            withAnimation(.easeOut(duration: tokens.duration(0.12, for: .toolbar))) {
                settled = true
            }
            return
        }
        let baseLag = tokens.toolbarButtonLagSeconds + Double(min(index, 6)) * tokens.duration(0.014, for: .toolbar)
        delayTask = Task { @MainActor in
            if baseLag > 0.001 {
                try? await Task.sleep(nanoseconds: UInt64(baseLag * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            let dur = tokens.duration(tokens.toolbarButtonDuration, for: .toolbar)
            withAnimation(tokens.easeOutCurve(duration: dur)) {
                settled = true
            }
        }
    }
}

private extension EnvironmentValues {
    @Entry var motionToolbarContentReady: Bool = true
}

// MARK: - 2d. Preview Controls Delayed Soft Spring Entrance (60ms lag, scale 0.7 -> 1)

@MainActor
struct MotionPreviewChromeModifier: ViewModifier {
    let isShown: Bool
    let edgeOffsetY: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasEntered = false
    @State private var enterTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    func body(content: Content) -> some View {
        let enteredScale: CGFloat = reduceMotion ? 1.0 : (hasEntered ? 1.0 : CGFloat(tokens.previewControlsStartScale))
        let toggleScale: CGFloat = reduceMotion ? 1.0 : (isShown ? 1.0 : 0.96)
        let toggleOffset: CGFloat = reduceMotion ? 0 : (isShown ? 0 : edgeOffsetY)
        content
            .scaleEffect(enteredScale * toggleScale)
            .offset(y: toggleOffset)
            .opacity(hasEntered ? 1.0 : 0.0)
            .onAppear { playEntrance() }
            .onDisappear { enterTask?.cancel() }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == .preview {
                    playEntrance(resetFirst: true)
                }
            }
    }

    private func playEntrance(resetFirst: Bool = false) {
        enterTask?.cancel()
        if resetFirst { hasEntered = false }
        let delay = reduceMotion ? 0 : tokens.duration(tokens.previewControlsDelay, for: .preview)
        enterTask = Task { @MainActor in
            if delay > 0.001 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            withAnimation(tokens.previewControlsSpring(reduceMotion: reduceMotion)) {
                hasEntered = true
            }
        }
    }
}

// MARK: - 2i. Toast / Banner Spring Transition (12pt + scale 0.96, stiffness 600 / damping 30)

private struct MotionToastTransitionModifier: ViewModifier {
    let offsetY: CGFloat
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .offset(y: offsetY)
            .opacity(opacity)
    }
}

extension AnyTransition {
    @MainActor
    static func motionToast(edge: VerticalEdge = .top, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        let tokens = MotionTokens.shared
        let dir: CGFloat = edge == .top ? -1 : 1
        let active = MotionToastTransitionModifier(
            offsetY: dir * CGFloat(tokens.toastOffset),
            scale: CGFloat(tokens.toastStartScale),
            opacity: 0
        )
        let identity = MotionToastTransitionModifier(offsetY: 0, scale: 1, opacity: 1)
        return .asymmetric(
            insertion: .modifier(active: active, identity: identity),
            removal: .modifier(
                active: MotionToastTransitionModifier(
                    offsetY: dir * CGFloat(tokens.toastOffset * 0.5),
                    scale: 0.98,
                    opacity: 0
                ),
                identity: identity
            )
        )
    }

    @MainActor
    static func motionChip(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let active = MotionToastTransitionModifier(offsetY: -4, scale: 0.94, opacity: 0)
        let identity = MotionToastTransitionModifier(offsetY: 0, scale: 1, opacity: 1)
        return .asymmetric(
            insertion: .modifier(active: active, identity: identity),
            removal: .modifier(active: MotionToastTransitionModifier(offsetY: -2, scale: 0.92, opacity: 0), identity: identity)
        )
    }

    @MainActor
    static func motionListRow(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let tokens = MotionTokens.shared
        let active = MotionToastTransitionModifier(offsetY: CGFloat(tokens.listOffset), scale: 0.98, opacity: 0)
        let identity = MotionToastTransitionModifier(offsetY: 0, scale: 1, opacity: 1)
        return .asymmetric(
            insertion: .modifier(active: active, identity: identity),
            removal: .modifier(active: MotionToastTransitionModifier(offsetY: -4, scale: 0.97, opacity: 0), identity: identity)
        )
    }

    @MainActor
    static func motionInlineSwap(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let activeIn = MotionToastTransitionModifier(offsetY: 6, scale: 0.98, opacity: 0)
        let activeOut = MotionToastTransitionModifier(offsetY: -6, scale: 0.98, opacity: 0)
        let identity = MotionToastTransitionModifier(offsetY: 0, scale: 1, opacity: 1)
        return .asymmetric(
            insertion: .modifier(active: activeIn, identity: identity),
            removal: .modifier(active: activeOut, identity: identity)
        )
    }
}

// MARK: - 2g. Accordion / Expanding Section (Height Grow + Delayed Content Slide/Fade)

@MainActor
struct MotionAccordionContent<Content: View>: View {
    let isExpanded: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentVisible = false
    @State private var containerExpanded = false
    @State private var transitionTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if containerExpanded || isExpanded {
                content()
                    .offset(y: reduceMotion || contentVisible ? 0 : -CGFloat(tokens.accordionOffset))
                    .opacity(contentVisible ? 1 : 0)
                    .clipped()
            }
        }
        .frame(maxHeight: containerExpanded ? nil : 0, alignment: .top)
        .clipped()
        .onAppear {
            containerExpanded = isExpanded
            contentVisible = isExpanded
        }
        .onChange(of: isExpanded) { _, expanded in
            animateToggle(expanded)
        }
        .onChange(of: tokens.replayNonce) { _, _ in
            if tokens.lastReplayKind == .accordion && isExpanded {
                containerExpanded = false
                contentVisible = false
                animateToggle(true)
            }
        }
        .onDisappear { transitionTask?.cancel() }
    }

    private func animateToggle(_ expanded: Bool) {
        transitionTask?.cancel()
        if reduceMotion {
            containerExpanded = expanded
            withAnimation(.easeOut(duration: 0.12)) {
                contentVisible = expanded
            }
            return
        }
        if expanded {
            withAnimation(tokens.accordionAnimation(expanding: true, reduceMotion: false)) {
                containerExpanded = true
            }
            let lag = tokens.duration(tokens.accordionStaggerMs / 1_000.0, for: .accordion)
            transitionTask = Task { @MainActor in
                if lag > 0.001 {
                    try? await Task.sleep(nanoseconds: UInt64(lag * 1_000_000_000))
                }
                guard !Task.isCancelled else { return }
                let contentDur = tokens.duration((tokens.accordionDurationMs / 1_000.0) * 0.72, for: .accordion)
                withAnimation(tokens.easeOutCurve(duration: contentDur)) {
                    contentVisible = true
                }
            }
        } else {
            // Collapse: content fades out first, then container height closes over 200ms.
            let fadeDur = tokens.duration(0.08, for: .accordion)
            withAnimation(.easeIn(duration: fadeDur)) {
                contentVisible = false
            }
            transitionTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(fadeDur * 0.65 * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(tokens.accordionAnimation(expanding: false, reduceMotion: false)) {
                    containerExpanded = false
                }
            }
        }
    }
}

// MARK: - 2a / 2b. Anchored Menu & Flipped Submenu Surface

enum MotionMenuOrigin: Sendable {
    case topTrailing
    case topLeading
    case bottomTrailing
    case bottomLeading

    var anchor: UnitPoint {
        switch self {
        case .topTrailing: return .topTrailing
        case .topLeading: return .topLeading
        case .bottomTrailing: return .bottomTrailing
        case .bottomLeading: return .bottomLeading
        }
    }

    var offsetSignY: CGFloat {
        switch self {
        case .topTrailing, .topLeading: return -1
        case .bottomTrailing, .bottomLeading: return 1
        }
    }
}

@MainActor
struct MotionAnchoredMenuOverlay<MenuContent: View>: View {
    @Binding var isPresented: Bool
    var origin: MotionMenuOrigin = .topTrailing
    var topInset: CGFloat = 6
    var horizontalInset: CGFloat = 16
    var width: CGFloat = 232
    @ViewBuilder let menuContent: () -> MenuContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var rendered = false
    @State private var expanded = false
    @State private var opacityVisible = false
    @State private var closeTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    var body: some View {
        ZStack(alignment: overlayAlignment) {
            if rendered {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isPresented = false
                    }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    menuContent()
                }
                .padding(.vertical, 6)
                .frame(width: width, alignment: .leading)
                .background {
                    menuSurfaceBackground
                }
                .scaleEffect(
                    x: reduceMotion || expanded ? 1.0 : CGFloat(tokens.menuCrossSquash),
                    y: reduceMotion || expanded ? 1.0 : CGFloat(tokens.menuSquash),
                    anchor: origin.anchor
                )
                .offset(y: reduceMotion || expanded ? 0 : origin.offsetSignY * CGFloat(tokens.menuOffset))
                .opacity(opacityVisible ? 1 : 0)
                .padding(.horizontal, horizontalInset)
                .padding(.top, origin == .topLeading || origin == .topTrailing ? topInset : 0)
                .padding(.bottom, origin == .bottomLeading || origin == .bottomTrailing ? topInset : 0)
            }
        }
        .onChange(of: isPresented, initial: true) { _, open in
            syncPresentation(open)
        }
        .onChange(of: tokens.replayNonce) { _, _ in
            if tokens.lastReplayKind == .menu && isPresented {
                expanded = false
                opacityVisible = false
                syncPresentation(true)
            }
        }
        .onDisappear { closeTask?.cancel() }
    }

    private var overlayAlignment: Alignment {
        switch origin {
        case .topTrailing: return .topTrailing
        case .topLeading: return .topLeading
        case .bottomTrailing: return .bottomTrailing
        case .bottomLeading: return .bottomLeading
        }
    }

    @ViewBuilder
    private var menuSurfaceBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if #available(iOS 26, *) {
            shape
                .fill(.clear)
                .glassEffect(.regular.interactive(), in: shape)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12), radius: 20, y: 10)
        } else {
            shape
                .fill(.regularMaterial)
                .overlay {
                    shape.strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                        lineWidth: 0.75
                    )
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12), radius: 20, y: 10)
        }
    }

    private func syncPresentation(_ open: Bool) {
        closeTask?.cancel()
        if open {
            rendered = true
            withAnimation(tokens.menuAnimation(isSubmenu: false, reduceMotion: reduceMotion)) {
                expanded = true
            }
            withAnimation(tokens.menuOpacityAnimation(isSubmenu: false)) {
                opacityVisible = true
            }
        } else if rendered {
            let exitDur = tokens.duration(tokens.exitBaseDuration, for: .menu)
            withAnimation(tokens.exitAnimation(for: .menu, reduceMotion: reduceMotion)) {
                expanded = false
                opacityVisible = false
            }
            closeTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((exitDur + 0.02) * 1_000_000_000))
                guard !Task.isCancelled, !isPresented else { return }
                rendered = false
            }
        }
    }
}

/// 2b. Side-opening submenu panel that flips squash & offset cleanly left or right.
@MainActor
struct MotionSubmenuReveal<Content: View>: View {
    let isExpanded: Bool
    var opensToLeft: Bool = true
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var opacityShown = false
    @State private var mounted = false
    @State private var hideTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    var body: some View {
        let anchor: UnitPoint = opensToLeft ? .trailing : .leading
        let offsetSign: CGFloat = opensToLeft ? 1 : -1
        Group {
            if mounted {
                content()
                    .scaleEffect(
                        x: reduceMotion || shown ? 1.0 : CGFloat(tokens.submenuSquash),
                        y: reduceMotion || shown ? 1.0 : CGFloat(tokens.submenuCrossSquash),
                        anchor: anchor
                    )
                    .offset(x: reduceMotion || shown ? 0 : offsetSign * CGFloat(tokens.submenuOffset))
                    .opacity(opacityShown ? 1 : 0)
            }
        }
        .onChange(of: isExpanded, initial: true) { _, open in
            sync(open)
        }
        .onChange(of: tokens.replayNonce) { _, _ in
            if tokens.lastReplayKind == .submenu && isExpanded {
                shown = false
                opacityShown = false
                sync(true)
            }
        }
        .onDisappear { hideTask?.cancel() }
    }

    private func sync(_ open: Bool) {
        hideTask?.cancel()
        if open {
            mounted = true
            withAnimation(tokens.menuAnimation(isSubmenu: true, reduceMotion: reduceMotion)) {
                shown = true
            }
            withAnimation(tokens.menuOpacityAnimation(isSubmenu: true)) {
                opacityShown = true
            }
        } else if mounted {
            let exitDur = tokens.duration(tokens.exitBaseDuration, for: .submenu)
            withAnimation(tokens.exitAnimation(for: .submenu, reduceMotion: reduceMotion)) {
                shown = false
                opacityShown = false
            }
            hideTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((exitDur + 0.02) * 1_000_000_000))
                guard !Task.isCancelled, !isExpanded else { return }
                mounted = false
            }
        }
    }
}

struct MotionMenuSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

struct MotionMenuRowButton: View {
    let title: String
    let systemImage: String
    var isSelected: Bool = false
    var isDestructive: Bool = false
    var trailingChevron: Bool = false
    var chevronExpanded: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "checkmark" : systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if trailingChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(chevronExpanded ? 90 : 0))
                }
            }
            .foregroundStyle(
                isDestructive
                    ? (colorScheme == .dark ? Color.actionDestructiveOnDark : Color.actionDestructive)
                    : Color.primary
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2f. Tooltip / Popover Card (4pt Offset, scale 0.97, 140ms, No Bounce)

@MainActor
struct MotionTooltipBubble<Content: View>: View {
    let isVisible: Bool
    var fromTop: Bool = false
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var shown = false
    @State private var opacityShown = false
    private var tokens: MotionTokens { .shared }

    var body: some View {
        let dir: CGFloat = fromTop ? -1 : 1
        content()
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                                lineWidth: 0.75
                            )
                    }
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.10), radius: 14, y: 6)
            }
            .scaleEffect(reduceMotion || shown ? 1.0 : CGFloat(tokens.tooltipStartScale), anchor: fromTop ? .top : .bottom)
            .offset(y: reduceMotion || shown ? 0 : dir * CGFloat(tokens.tooltipOffset))
            .opacity(opacityShown ? 1 : 0)
            .onAppear { sync(isVisible) }
            .onChange(of: isVisible) { _, open in sync(open) }
            .onChange(of: tokens.replayNonce) { _, _ in
                if tokens.lastReplayKind == .tooltip && isVisible {
                    shown = false
                    opacityShown = false
                    sync(true)
                }
            }
    }

    private func sync(_ open: Bool) {
        if open {
            withAnimation(tokens.tooltipAnimation(reduceMotion: reduceMotion)) {
                shown = true
            }
            withAnimation(.easeOut(duration: tokens.duration(tokens.tooltipBaseOpacityDuration, for: .tooltip))) {
                opacityShown = true
            }
        } else {
            withAnimation(tokens.exitAnimation(for: .tooltip, reduceMotion: reduceMotion)) {
                shown = false
                opacityShown = false
            }
        }
    }
}

// MARK: - 2c. Centered Modal Panel (scale 0.94, y:+8pt, damping 0.68 / 180ms + 80ms opacity)

@MainActor
struct MotionCenteredPanelOverlay<PanelContent: View>: View {
    @Binding var isPresented: Bool
    var title: String
    var message: String? = nil
    @ViewBuilder let panelContent: () -> PanelContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var mounted = false
    @State private var shown = false
    @State private var opacityShown = false
    @State private var closeTask: Task<Void, Never>?
    private var tokens: MotionTokens { .shared }

    var body: some View {
        ZStack {
            if mounted {
                Color.black.opacity(opacityShown ? (colorScheme == .dark ? 0.52 : 0.28) : 0)
                    .ignoresSafeArea()
                    .onTapGesture {
                        isPresented = false
                    }

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let message, !message.isEmpty {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    panelContent()
                }
                .padding(20)
                .frame(maxWidth: 340)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                    if #available(iOS 26, *) {
                        shape
                            .fill(Color.appSurface.opacity(colorScheme == .dark ? 0.92 : 0.96))
                            .glassEffect(.regular, in: shape)
                            .shadow(color: Color.black.opacity(0.24), radius: 28, y: 12)
                    } else {
                        shape
                            .fill(Color.appSurface)
                            .overlay {
                                shape.strokeBorder(
                                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                                    lineWidth: 0.8
                                )
                            }
                            .shadow(color: Color.black.opacity(0.24), radius: 28, y: 12)
                    }
                }
                .scaleEffect(reduceMotion || shown ? 1.0 : CGFloat(tokens.panelStartScale), anchor: .center)
                .offset(y: reduceMotion || shown ? 0 : CGFloat(tokens.panelOffsetY))
                .opacity(opacityShown ? 1 : 0)
                .padding(.horizontal, 24)
            }
        }
        .onChange(of: isPresented, initial: true) { _, open in
            sync(open)
        }
        .onChange(of: tokens.replayNonce) { _, _ in
            if tokens.lastReplayKind == .panel && isPresented {
                shown = false
                opacityShown = false
                sync(true)
            }
        }
        .onDisappear { closeTask?.cancel() }
    }

    private func sync(_ open: Bool) {
        closeTask?.cancel()
        if open {
            mounted = true
            withAnimation(tokens.panelSpring(reduceMotion: reduceMotion)) {
                shown = true
            }
            withAnimation(tokens.panelOpacityAnimation()) {
                opacityShown = true
            }
        } else if mounted {
            let exitDur = tokens.duration(tokens.exitBaseDuration, for: .panel)
            withAnimation(tokens.exitAnimation(for: .panel, reduceMotion: reduceMotion)) {
                shown = false
                opacityShown = false
            }
            closeTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64((exitDur + 0.02) * 1_000_000_000))
                guard !Task.isCancelled, !isPresented else { return }
                mounted = false
            }
        }
    }
}

// MARK: - Convenient View Extensions

extension View {
    func motionBackdropRecede(_ isActive: Bool) -> some View {
        modifier(MotionBackdropRecessionModifier(isActive: isActive))
    }

    func motionStaggeredEntrance(index: Int, kind: MotionPresetKind = .listGrid) -> some View {
        modifier(MotionStaggeredEntranceModifier(index: index, kind: kind))
    }

    func motionSheetContent(index: Int = 0) -> some View {
        modifier(MotionSheetContentModifier(index: index))
    }

    func motionTabEntrance(trigger: Int, direction: CGFloat) -> some View {
        modifier(MotionTabEntranceModifier(trigger: trigger, direction: direction))
    }

    func motionFloatingToolbar(fromBottom: Bool = true) -> some View {
        modifier(MotionFloatingToolbarSurfaceModifier(fromBottom: fromBottom))
    }

    func motionToolbarButton(index: Int = 0) -> some View {
        modifier(MotionToolbarButtonModifier(index: index))
    }

    func motionPreviewChrome(isShown: Bool, edgeOffsetY: CGFloat) -> some View {
        modifier(MotionPreviewChromeModifier(isShown: isShown, edgeOffsetY: edgeOffsetY))
    }
}
