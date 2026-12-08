import SwiftUI
import Photos
import UIKit

struct MediaViewerItem: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    var previewURL: URL? = nil
    var fallbackPreviewURL: URL? = nil
}

/// WeChat-style full-screen media viewer with:
/// - Exact thumbnail-to-fullscreen hero morphing (simultaneous frame, aspect-crop, and corner-radius transition)
/// - Ghost-free source thumbnail hiding synced dynamically across horizontal paging
/// - 2D finger-anchored interactive pan-to-dismiss with dynamic shrink (`1.0 -> 0.35`) and quadratic backdrop fade (`1.0 -> 0.0`)
/// - Seamless handoff from dragged finger position straight back into the current page's thumbnail
/// - Single-tap to dismiss back to thumbnail, double-tap to zoom at touch point, native UIScrollView pinch/pan zoom
/// - Optional pull-up drawer trigger (for PhotoInfoSheet) and full Reduce Motion support.
@MainActor
struct MediaViewer: View {
    let items: [MediaViewerItem]
    let actions: AnyView?
    let allowsDismissal: Bool
    var isActionBusy: Bool = false
    var isBackdropReceded: Bool = false
    var onIndexChange: ((Int) -> Void)?
    var onSwipeUp: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.photoLightbox) private var lightbox
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver

    @State private var index: Int
    @State private var phase: ViewerPhase = .opening
    @State private var hasStartedEntrance = false

    // Hero transition & 2D drag state (single source of truth for open, drag, snap-back, and close)
    @State private var usesHeroImageLayer = false
    @State private var heroFrame: CGRect = .zero
    @State private var heroCornerRadius: CGFloat = 0
    @State private var heroContentMode: ContentMode = .fill
    @State private var heroOpacity: Double = 1.0
    @State private var heroFallbackScale: CGFloat = 1.0
    @State private var backdropOpacity: Double = 0.0
    @State private var showsChrome = false
    @State private var hidesStatusBar = true

    // Cached/live images & viewport geometry
    @State private var loadedImages: [String: UIImage] = [:]
    @State private var lastContainerSize: CGSize = .zero
    @State private var lastGlobalOrigin: CGPoint = .zero

    // Interactive paging, zoom & drag state
    @State private var isZoomed = false
    @State private var zoomResetToken = 0
    @GestureState private var isGestureActive = false
    @State private var pageOffset: CGFloat = 0
    @State private var pullUpOffset: CGFloat = 0
    @State private var dragAxis: DragAxis?
    @State private var dragBeganTouch: CGPoint = .zero
    @State private var dragBeganImageFrame: CGRect = .zero
    @State private var fallbackDragOffset: CGSize = .zero
    @State private var fallbackDragScale: CGFloat = 1.0

    // Async tasks & actions
    @State private var phaseTask: Task<Void, Never>?
    @State private var chromeTask: Task<Void, Never>?
    @State private var gestureCancelRecoveryTask: Task<Void, Never>?
    @State private var prefetchTask: Task<Void, Never>?
    @State private var isSaving = false
    @State private var feedback: String?
    @State private var showsFeedback = false
    @State private var share: ShareAsset?
    @State private var isPreparingShare = false
    @State private var shareTask: Task<Void, Never>?

    init(
        items: [MediaViewerItem],
        initialIndex: Int = 0,
        actions: AnyView? = nil,
        allowsDismissal: Bool = true,
        isActionBusy: Bool = false,
        isBackdropReceded: Bool = false,
        onIndexChange: ((Int) -> Void)? = nil,
        onSwipeUp: (() -> Void)? = nil
    ) {
        self.items = items
        self.actions = actions
        self.allowsDismissal = allowsDismissal
        self.isActionBusy = isActionBusy
        self.isBackdropReceded = isBackdropReceded
        self.onIndexChange = onIndexChange
        self.onSwipeUp = onSwipeUp
        _index = State(initialValue: min(max(initialIndex, 0), max(items.count - 1, 0)))
    }

    private enum ViewerPhase: Equatable {
        case opening
        case interactive
        case dragging
        case closing
    }

    private enum DragAxis {
        case horizontal
        case verticalDown
        case verticalUp
        case ignored
    }

    private struct ShareAsset: Identifiable {
        let url: URL
        var id: URL { url }
    }

    private struct IndexedMediaItem: Identifiable {
        let position: Int
        let item: MediaViewerItem
        var id: String { item.id }
    }

    private var current: MediaViewerItem? {
        items.indices.contains(index) ? offlineItem(items[index]) : nil
    }

    private var currentHeroImage: UIImage? {
        current.flatMap { resolvedImage(for: $0) }
    }

    private var chromeOpacity: Double {
        guard showsChrome else { return 0 }
        let upFade = max(0.0, 1.0 - Double(abs(pullUpOffset)) / 90.0)
        return upFade
    }

    private var nearbyItems: [IndexedMediaItem] {
        guard !items.isEmpty else { return [] }
        let lower = max(0, index - 1)
        let upper = min(items.count - 1, index + 1)
        guard lower <= upper else { return [] }
        return (lower...upper).map { IndexedMediaItem(position: $0, item: items[$0]) }
    }

    private func offlineItem(_ item: MediaViewerItem) -> MediaViewerItem {
        let preview = item.previewURL.map { localMediaResolver($0) ?? offlineWebsite?.imageURL(for: $0) ?? WebsiteMedia.currentURL($0) }
        let fallback = item.fallbackPreviewURL.map { localMediaResolver($0) ?? offlineWebsite?.imageURL(for: $0) ?? WebsiteMedia.currentURL($0) }
        let original = localMediaResolver(item.url) ?? offlineWebsite?.imageURL(for: item.url) ?? WebsiteMedia.currentURL(item.url)
        return MediaViewerItem(id: item.id, url: original, previewURL: preview, fallbackPreviewURL: fallback)
    }

    private func resolvedImage(for item: MediaViewerItem) -> UIImage? {
        if let live = loadedImages[item.id] {
            return live
        }
        if let cached = RemoteImageCache.shared.anyCachedImage(for: item.url, preferredPixelSize: 4_096) {
            return cached
        }
        if let previewURL = item.previewURL,
           let cached = RemoteImageCache.shared.anyCachedImage(for: previewURL, preferredPixelSize: 1_600) {
            return cached
        }
        if let fallbackURL = item.fallbackPreviewURL,
           let cached = RemoteImageCache.shared.anyCachedImage(for: fallbackURL, preferredPixelSize: 1_600) {
            return cached
        }
        if item.url.isFileURL,
           let cg = ImageThumbnailCache.shared.anyCachedImage(for: item.url, preferredPixelSize: 1_600) {
            return UIImage(cgImage: cg)
        }
        if let previewURL = item.previewURL, previewURL.isFileURL,
           let cg = ImageThumbnailCache.shared.anyCachedImage(for: previewURL, preferredPixelSize: 600) {
            return UIImage(cgImage: cg)
        }
        return nil
    }

    private func localSourceInfo(for itemID: String, size: CGSize, globalOrigin: CGPoint) -> PhotoHeroSourceInfo? {
        let visibleGlobalBounds = CGRect(origin: globalOrigin, size: size)
        guard let info = lightbox?.sourceInfo(for: itemID, within: visibleGlobalBounds) else { return nil }
        let localFrame = info.frame.offsetBy(dx: -globalOrigin.x, dy: -globalOrigin.y)
        return PhotoHeroSourceInfo(
            frame: localFrame,
            cornerRadius: info.cornerRadius,
            contentMode: info.contentMode,
            token: info.token
        )
    }

    private static func aspectFitRect(for imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard containerSize.width > 0, containerSize.height > 0 else { return .zero }
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: (containerSize.width - width) * 0.5,
            y: (containerSize.height - height) * 0.5,
            width: width,
            height: height
        )
    }

    var body: some View {
        ZStack {
            // Full-bleed canvas layer in true screen coordinates for pixel-accurate hero alignment
            GeometryReader { fullGeo in
                let size = fullGeo.size
                let globalOrigin = fullGeo.frame(in: .global).origin

                ZStack {
                    Color.black
                        .opacity(backdropOpacity)
                        .ignoresSafeArea()

                    if current != nil {
                        imagePages(size: size)
                            .opacity(usesHeroImageLayer ? 0 : heroOpacity)
                            .allowsHitTesting(!usesHeroImageLayer && phase == .interactive)
                            .motionBackdropRecede(isBackdropReceded)

                        if usesHeroImageLayer, let heroImage = currentHeroImage {
                            heroImageLayer(image: heroImage, containerSize: size)
                        }
                    } else {
                        ContentUnavailableView("暂无照片", systemImage: "photo")
                    }
                }
                .frame(width: size.width, height: size.height)
                .contentShape(.rect)
                .simultaneousGesture(
                    dragGesture(size: size, globalOrigin: globalOrigin),
                    including: (isZoomed || phase == .closing || phase == .opening) ? .subviews : .all
                )
                .accessibilityLabel("照片，第 \(index + 1) 张，共 \(items.count) 张")
                .accessibilityHint(
                    onSwipeUp != nil
                        ? "单击关闭，左右滑动切换，双击缩放，向上滑动查看详情，向下拖拽关闭"
                        : "单击关闭，左右滑动切换，双击缩放，向下拖拽关闭"
                )
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: turnPage(by: 1)
                    case .decrement: turnPage(by: -1)
                    @unknown default: break
                    }
                }
                .onAppear {
                    lastContainerSize = size
                    lastGlobalOrigin = globalOrigin
                    if !hasStartedEntrance, size.width > 0, size.height > 0 {
                        startOpenTransition(size: size, globalOrigin: globalOrigin)
                    }
                }
                .onChange(of: size) { _, newSize in
                    lastContainerSize = newSize
                    lastGlobalOrigin = fullGeo.frame(in: .global).origin
                    if !hasStartedEntrance, newSize.width > 0, newSize.height > 0 {
                        startOpenTransition(size: newSize, globalOrigin: lastGlobalOrigin)
                    }
                }
            }
            .ignoresSafeArea()

            // Safe-area-respecting chrome layer (top close, centered page counter, bottom actions)
            chromeOverlay
        }
        .presentationBackground(.clear)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-viewer")
        .preferredColorScheme(.dark)
        .statusBarHidden(hidesStatusBar)
        .interactiveDismissDisabled(!allowsDismissal || isZoomed)
        .alert("照片", isPresented: $showsFeedback) {
            Button("好", role: .cancel) { }
        } message: { Text(feedback ?? "") }
        .sheet(item: $share) { asset in
            MediaShareSheet(url: asset.url)
        }
        .onChange(of: index) { _, value in
            isZoomed = false
            if items.indices.contains(value) {
                lightbox?.hiddenSourceID = items[value].id
            }
            prefetchAdjacentImages(around: value)
            onIndexChange?(value)
        }
        .onChange(of: isGestureActive) { _, active in
            gestureCancelRecoveryTask?.cancel()
            guard !active else { return }
            // Defer cancellation recovery so `.onEnded` always runs first and can commit a dismiss.
            gestureCancelRecoveryTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 70_000_000)
                guard !Task.isCancelled, !isGestureActive else { return }
                if phase == .dragging {
                    dragAxis = nil
                    cancelDragDismiss()
                } else if dragAxis != nil {
                    dragAxis = nil
                    animate {
                        pageOffset = 0
                        pullUpOffset = 0
                    }
                }
            }
        }
        .onChange(of: lightbox?.dismissRequestNonce ?? 0) { oldValue, newValue in
            if newValue != oldValue {
                initiateDismiss(fromDragging: false)
            }
        }
        .onChange(of: MotionTokens.shared.replayNonce) { _, _ in
            if MotionTokens.shared.lastReplayKind == .preview,
               lastContainerSize.width > 0, lastContainerSize.height > 0 {
                hasStartedEntrance = false
                startOpenTransition(size: lastContainerSize, globalOrigin: lastGlobalOrigin)
            }
        }
        .onDisappear {
            phaseTask?.cancel()
            chromeTask?.cancel()
            gestureCancelRecoveryTask?.cancel()
            prefetchTask?.cancel()
            shareTask?.cancel()
        }
    }

    // MARK: - Safe-Area Chrome Layer

    private var chromeOverlay: some View {
        ZStack {
            Color.clear
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            Button {
                initiateDismiss(fromDragging: false)
            } label: {
                ActionIcon("关闭", systemImage: "xmark")
                    .foregroundStyle(.white)
                    .liquidGlassCircle()
            }
            .buttonStyle(CollectionPressStyle())
            .disabled(!allowsDismissal || phase == .closing)
            .opacity(chromeOpacity)
            .allowsHitTesting(allowsDismissal && phase != .closing)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("media-viewer-close")
            .padding(20)
        }
        .overlay(alignment: .top) {
            if items.count > 1 {
                counterPill
                    .frame(height: ButtonMetrics.floatingSide)
                    .padding(.top, 20)
                    .opacity(chromeOpacity)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            topTrailingActionsMenu
                .opacity(chromeOpacity)
                .allowsHitTesting(showsChrome && phase != .closing)
                .padding(20)
        }
    }

    @ViewBuilder
    private var counterPill: some View {
        let label = Text("\(index + 1) / \(items.count)")
            .font(.footnote.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

        if #available(iOS 26, *) {
            label
                .glassEffect(.regular, in: .capsule)
        } else {
            label
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                }
        }
    }

    // MARK: - Hero Image Layer & Interactive Pages

    @ViewBuilder
    private func heroImageLayer(image: UIImage, containerSize: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: max(0, heroCornerRadius), style: .continuous)
        let rendered = Image(uiImage: image).resizable()
        Group {
            if heroContentMode == .fill {
                rendered.scaledToFill()
            } else {
                rendered.scaledToFit()
            }
        }
        .frame(width: max(heroFrame.width, 1), height: max(heroFrame.height, 1))
        .clipped()
        .clipShape(shape)
        .scaleEffect(heroFallbackScale)
        .opacity(heroOpacity)
        .position(x: heroFrame.midX, y: heroFrame.midY)
        .allowsHitTesting(false)
    }

    private func imagePages(size: CGSize) -> some View {
        let pageStride = size.width + 16
        return ZStack {
            ForEach(nearbyItems) { entry in
                let isCurrent = entry.position == index
                ZoomablePhotoScrollView(
                    item: offlineItem(entry.item),
                    isActive: isCurrent,
                    resetToken: zoomResetToken,
                    reduceMotion: reduceMotion,
                    onZoomStateChange: { zoomed in
                        guard isCurrent else { return }
                        if isZoomed != zoomed {
                            isZoomed = zoomed
                        }
                    },
                    onSingleTap: {
                        guard isCurrent, phase == .interactive, allowsDismissal else { return }
                        initiateDismiss(fromDragging: false)
                    },
                    onImageLoaded: { image in
                        if loadedImages[entry.item.id] !== image {
                            loadedImages[entry.item.id] = image
                        }
                    }
                )
                .frame(width: size.width, height: size.height)
                .offset(x: CGFloat(entry.position - index) * pageStride + pageOffset)
                .accessibilityHidden(!isCurrent)
            }
        }
        .offset(x: fallbackDragOffset.width, y: fallbackDragOffset.height + pullUpOffset)
        .scaleEffect(fallbackDragScale * heroFallbackScale)
        .frame(width: size.width, height: size.height)
        .contentShape(.rect)
        .clipped()
    }

    private var topTrailingActionsMenu: some View {
        Menu {
            ControlGroup {
                Button(action: prepareShare) {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
                .disabled(current == nil || isPreparingShare)

                Button {
                    Task { await saveToPhotos() }
                } label: {
                    Label("保存", systemImage: "square.and.arrow.down")
                }
                .disabled(current == nil || isSaving)
            }

            if let actions {
                actions
            }
        } label: {
            Group {
                if isPreparingShare || isSaving || isActionBusy {
                    ProgressView()
                        .tint(.white)
                        .modifier(ActionHitArea())
                } else {
                    ActionIcon("更多操作", systemImage: "ellipsis")
                        .foregroundStyle(.white)
                }
            }
            .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .disabled(current == nil || phase == .closing || isActionBusy)
        .accessibilityLabel("更多操作")
        .accessibilityIdentifier("photo-detail-menu")
    }

    // MARK: - WeChat-Style Open / Close / Snap-Back Transitions

    private func startOpenTransition(size: CGSize, globalOrigin: CGPoint) {
        hasStartedEntrance = true
        phaseTask?.cancel()
        chromeTask?.cancel()

        guard let item = current else {
            phase = .interactive
            backdropOpacity = 1.0
            showsChrome = true
            return
        }

        lightbox?.hiddenSourceID = item.id
        prefetchAdjacentImages(around: index)
        let image = resolvedImage(for: item)
        let source = localSourceInfo(for: item.id, size: size, globalOrigin: globalOrigin)
        let timeScale = MotionTokens.shared.timeMultiplier(for: .preview)

        if let image, let source, !reduceMotion {
            let targetRect = Self.aspectFitRect(for: image.size, in: size)
            var seed = Transaction(animation: nil)
            seed.disablesAnimations = true
            withTransaction(seed) {
                phase = .opening
                usesHeroImageLayer = true
                heroFrame = source.frame
                heroCornerRadius = source.cornerRadius
                heroContentMode = source.contentMode
                heroOpacity = 1.0
                heroFallbackScale = 1.0
                backdropOpacity = 0.0
                showsChrome = false
                hidesStatusBar = true
            }

            let openDuration = 0.26 * timeScale
            phaseTask = Task { @MainActor in
                // Yield one display-commit turn so frame 0 latches at the source rect without multi-frame sleep lag.
                await Self.awaitNextFrameCommit()
                guard !Task.isCancelled, phase == .opening else { return }

                withAnimation(.spring(response: openDuration, dampingFraction: 0.90)) {
                    heroFrame = targetRect
                    heroCornerRadius = 0
                    backdropOpacity = 1.0
                }

                chromeTask = Task { @MainActor in
                    let chromeDelay = UInt64(max(0.04, 0.06 * timeScale) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: chromeDelay)
                    guard !Task.isCancelled, phase == .opening || phase == .interactive else { return }
                    withAnimation(.easeOut(duration: 0.15 * timeScale)) {
                        showsChrome = true
                    }
                }

                let settleNs = UInt64((openDuration + 0.02) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: settleNs)
                guard !Task.isCancelled, phase == .opening else { return }

                var handoff = Transaction(animation: nil)
                handoff.disablesAnimations = true
                withTransaction(handoff) {
                    usesHeroImageLayer = false
                    phase = .interactive
                    showsChrome = true
                }
            }
        } else {
            var seed = Transaction(animation: nil)
            seed.disablesAnimations = true
            withTransaction(seed) {
                phase = .interactive
                usesHeroImageLayer = false
                heroFallbackScale = reduceMotion ? 1.0 : 0.92
                heroOpacity = 0.0
                backdropOpacity = 0.0
                showsChrome = false
                hidesStatusBar = true
            }
            withAnimation(
                reduceMotion
                    ? .easeOut(duration: 0.14)
                    : .spring(response: 0.26 * timeScale, dampingFraction: 0.92)
            ) {
                heroFallbackScale = 1.0
                heroOpacity = 1.0
                backdropOpacity = 1.0
                showsChrome = true
            }
        }
    }

    private func initiateDismiss(fromDragging: Bool) {
        guard (allowsDismissal || fromDragging), phase != .closing else { return }
        phaseTask?.cancel()
        chromeTask?.cancel()

        let size = lastContainerSize
        let globalOrigin = lastGlobalOrigin
        let timeScale = MotionTokens.shared.timeMultiplier(for: .preview)

        let currentItem = current
        let image = currentItem.flatMap { resolvedImage(for: $0) }
        let targetSource = currentItem.flatMap { localSourceInfo(for: $0.id, size: size, globalOrigin: globalOrigin) }

        withAnimation(.easeOut(duration: 0.10)) {
            showsChrome = false
        }
        hidesStatusBar = false

        if let image, let targetSource, !reduceMotion, size.width > 0, size.height > 0 {
            let startFrame: CGRect
            if (fromDragging || phase == .opening) && usesHeroImageLayer && heroFrame.width > 1 {
                startFrame = heroFrame
            } else {
                startFrame = Self.aspectFitRect(for: image.size, in: size)
            }

            let needsFrameSeed = !fromDragging && phase != .opening
            var seed = Transaction(animation: nil)
            seed.disablesAnimations = true
            withTransaction(seed) {
                lightbox?.hiddenSourceID = currentItem?.id
                phase = .closing
                usesHeroImageLayer = true
                heroFrame = startFrame
                heroCornerRadius = 0
                heroContentMode = targetSource.contentMode
                heroOpacity = 1.0
                heroFallbackScale = 1.0
                if isZoomed {
                    isZoomed = false
                    zoomResetToken += 1
                }
            }

            let closeDuration = 0.25 * timeScale
            phaseTask = Task { @MainActor in
                if needsFrameSeed {
                    await Self.awaitNextFrameCommit()
                    guard !Task.isCancelled else { return }
                }
                withAnimation(.spring(response: closeDuration, dampingFraction: 0.90)) {
                    heroFrame = targetSource.frame
                    heroCornerRadius = targetSource.cornerRadius
                    backdropOpacity = 0.0
                }
                let settleNs = UInt64((closeDuration + 0.015) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: settleNs)
                guard !Task.isCancelled else { return }
                completeDismissal()
            }
        } else {
            phase = .closing
            let closeDuration = reduceMotion ? 0.14 : (0.20 * timeScale)
            withAnimation(.easeIn(duration: closeDuration)) {
                backdropOpacity = 0.0
                heroOpacity = 0.0
                if !reduceMotion {
                    heroFallbackScale = 0.84
                    fallbackDragScale = min(fallbackDragScale, 0.84)
                }
            }
            phaseTask = Task { @MainActor in
                let settleNs = UInt64((closeDuration + 0.02) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: settleNs)
                guard !Task.isCancelled else { return }
                completeDismissal()
            }
        }
    }

    private func cancelDragDismiss() {
        guard phase == .dragging else { return }
        let timeScale = MotionTokens.shared.timeMultiplier(for: .preview)
        let restoreDuration = 0.26 * timeScale
        let targetRect = dragBeganImageFrame

        phaseTask?.cancel()
        withAnimation(.spring(response: restoreDuration, dampingFraction: 0.86)) {
            if usesHeroImageLayer && targetRect.width > 1 {
                heroFrame = targetRect
                heroCornerRadius = 0
            }
            fallbackDragOffset = .zero
            fallbackDragScale = 1.0
            backdropOpacity = 1.0
            showsChrome = true
        }
        hidesStatusBar = true

        phaseTask = Task { @MainActor in
            let settleNs = UInt64((restoreDuration + 0.02) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: settleNs)
            guard !Task.isCancelled, phase == .dragging else { return }
            var handoff = Transaction(animation: nil)
            handoff.disablesAnimations = true
            withTransaction(handoff) {
                usesHeroImageLayer = false
                phase = .interactive
            }
        }
    }

    private func completeDismissal() {
        if let lightbox, lightbox.presentation != nil {
            lightbox.finishDismiss()
        } else {
            dismiss()
        }
    }

    // MARK: - 2D Finger-Anchored Drag-to-Dismiss & Horizontal Paging Gesture

    private func dragGesture(size: CGSize, globalOrigin: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .updating($isGestureActive) { _, active, _ in active = true }
            .onChanged { value in
                gestureCancelRecoveryTask?.cancel()
                guard !isZoomed, phase == .interactive || phase == .dragging else { return }
                lastContainerSize = size
                lastGlobalOrigin = globalOrigin

                let translation = value.translation
                if dragAxis == nil {
                    guard abs(translation.width) + abs(translation.height) >= 10 else { return }
                    if abs(translation.width) > abs(translation.height) * 1.1, items.count > 1 {
                        dragAxis = .horizontal
                    } else if translation.height > 0, allowsDismissal {
                        dragAxis = .verticalDown
                        beginInteractiveDismissDrag(startLocation: value.startLocation, size: size)
                    } else if translation.height < 0, onSwipeUp != nil {
                        dragAxis = .verticalUp
                    } else {
                        dragAxis = .ignored
                    }
                }

                switch dragAxis {
                case .horizontal:
                    let atEdge = (index == 0 && translation.width > 0)
                        || (index == items.count - 1 && translation.width < 0)
                    var tx = Transaction(animation: nil)
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        pageOffset = translation.width * (atEdge ? 0.24 : 1.0)
                    }
                case .verticalDown:
                    updateInteractiveDismissDrag(value: value, size: size)
                case .verticalUp:
                    var tx = Transaction(animation: nil)
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        pullUpOffset = -min(abs(min(translation.height, 0)) * 0.35, 52)
                    }
                case .ignored, nil:
                    break
                }
            }
            .onEnded { value in
                gestureCancelRecoveryTask?.cancel()
                let finishedAxis = dragAxis
                dragAxis = nil
                switch finishedAxis {
                case .verticalDown:
                    let dy = value.translation.height
                    let predictedDY = value.predictedEndTranslation.height
                    let isReversingUpward = predictedDY < dy - 50
                    let shouldDismiss = (dy > 85 && !isReversingUpward)
                        || (dy > 20 && predictedDY > 220)
                    if shouldDismiss {
                        initiateDismiss(fromDragging: true)
                    } else {
                        cancelDragDismiss()
                    }
                case .verticalUp:
                    let shouldOpenDrawer = value.translation.height < -56
                        || (value.translation.height < -24 && value.predictedEndTranslation.height < -150)
                    animate { pullUpOffset = 0 }
                    if shouldOpenDrawer, let onSwipeUp {
                        Haptics.light()
                        onSwipeUp()
                    }
                case .horizontal:
                    let distance = value.translation.width
                    let predicted = value.predictedEndTranslation.width
                    let threshold = min(size.width * 0.22, 84)
                    if abs(distance) > threshold || abs(predicted) > size.width * 0.42 {
                        let delta = distance < 0 ? 1 : -1
                        let target = min(max(index + delta, 0), max(items.count - 1, 0))
                        if target != index {
                            Haptics.selection()
                            turnPage(by: delta)
                        } else {
                            animate { pageOffset = 0 }
                        }
                    } else {
                        animate { pageOffset = 0 }
                    }
                case .ignored, nil:
                    if phase == .dragging {
                        cancelDragDismiss()
                    } else {
                        animate {
                            pageOffset = 0
                            pullUpOffset = 0
                        }
                    }
                }
            }
    }

    private func beginInteractiveDismissDrag(startLocation: CGPoint, size: CGSize) {
        phaseTask?.cancel()
        chromeTask?.cancel()
        dragBeganTouch = startLocation

        if let currentItem = current {
            lightbox?.hiddenSourceID = currentItem.id
        }

        if let image = currentHeroImage {
            let fitted = Self.aspectFitRect(for: image.size, in: size)
            dragBeganImageFrame = fitted
            var seed = Transaction(animation: nil)
            seed.disablesAnimations = true
            withTransaction(seed) {
                phase = .dragging
                usesHeroImageLayer = true
                heroFrame = fitted
                heroCornerRadius = 0
                heroContentMode = .fill
                heroOpacity = 1.0
                heroFallbackScale = 1.0
            }
        } else {
            dragBeganImageFrame = CGRect(origin: .zero, size: size)
            phase = .dragging
            usesHeroImageLayer = false
        }

        withAnimation(.easeOut(duration: 0.10)) {
            showsChrome = false
        }
        hidesStatusBar = false
    }

    /// Lantern / YBImageBrowser finger-anchored 2D scaling math:
    /// Keeps the exact point on the photo touched at gesture start glued under the user's finger
    /// while scaling smoothly down to `0.35` and fading the black backdrop quadratically to `0.0`.
    private func updateInteractiveDismissDrag(value: DragGesture.Value, size: CGSize) {
        let dy = max(0, value.translation.height)
        let screenHeight = max(size.height, 1)

        let scale: CGFloat = reduceMotion
            ? 1.0
            : min(1.0, max(0.35, 1.0 - dy / (screenHeight * 0.95)))

        let fadeProgress = min(1.0, max(0.0, dy / (screenHeight * 0.56)))
        let alpha = (1.0 - fadeProgress) * (1.0 - fadeProgress)

        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            if usesHeroImageLayer, dragBeganImageFrame.width > 1, dragBeganImageFrame.height > 1 {
                let began = dragBeganImageFrame
                let xRate = min(max((dragBeganTouch.x - began.minX) / began.width, 0), 1)
                let yRate = min(max((dragBeganTouch.y - began.minY) / began.height, 0), 1)
                let newWidth = began.width * scale
                let newHeight = began.height * scale
                let newX = value.location.x - xRate * newWidth
                let newY = value.location.y - yRate * newHeight
                heroFrame = CGRect(x: newX, y: newY, width: newWidth, height: newHeight)
            } else {
                fallbackDragOffset = value.translation
                fallbackDragScale = scale
            }

            backdropOpacity = Double(alpha)
            pullUpOffset = 0
        }
    }

    private func prefetchAdjacentImages(around center: Int) {
        prefetchTask?.cancel()
        let offsets = [1, -1, 2]
        let candidates: [MediaViewerItem] = offsets.compactMap { delta in
            let target = center + delta
            guard items.indices.contains(target) else { return nil }
            return offlineItem(items[target])
        }
        guard !candidates.isEmpty else { return }
        prefetchTask = Task(priority: .utility) {
            for (offset, item) in candidates.enumerated() {
                guard !Task.isCancelled else { return }
                if let previewURL = item.previewURL, previewURL != item.url {
                    _ = try? await RemoteImageCache.shared.loadImage(from: previewURL, maximumPixelSize: 1_600)
                }
                guard !Task.isCancelled else { return }
                if offset < 2 {
                    _ = try? await RemoteImageCache.shared.loadImage(from: item.url, maximumPixelSize: 4_096)
                }
            }
        }
    }

    private static func awaitNextFrameCommit() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }

    private func turnPage(by delta: Int) {
        let next = min(max(index + delta, 0), max(items.count - 1, 0))
        animate {
            index = next
            pageOffset = 0
            pullUpOffset = 0
            isZoomed = false
            zoomResetToken += 1
        }
    }

    private func animate(_ changes: () -> Void) {
        let timeScale = MotionTokens.shared.timeMultiplier(for: .preview)
        withAnimation(
            reduceMotion ? nil : .spring(response: 0.27 * timeScale, dampingFraction: 0.90),
            changes
        )
    }

    private func report(_ message: String) {
        feedback = message
        showsFeedback = true
    }

    private func saveToPhotos() async {
        guard let item = current, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard authorization == .authorized || authorization == .limited else {
            report("尚未获得添加照片的权限，请在系统设置中允许访问照片。")
            return
        }
        do {
            let file = try await Self.localFile(for: item)
            try Task.checkCancellation()
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: file, options: nil)
            }
            Haptics.success()
            report("已保存到系统相册。")
        } catch is CancellationError {
        } catch {
            Haptics.error()
            report("保存失败：\(error.localizedDescription)")
        }
    }

    private func prepareShare() {
        guard let item = current, !isPreparingShare else { return }
        Haptics.light()
        isPreparingShare = true
        shareTask = Task {
            defer { isPreparingShare = false }
            do {
                let file = try await Self.localFile(for: item)
                try Task.checkCancellation()
                share = ShareAsset(url: file)
            } catch is CancellationError {
            } catch {
                Haptics.error()
                report("无法准备分享：\(error.localizedDescription)")
            }
        }
    }

    private static func localFile(for item: MediaViewerItem) async throws -> URL {
        if item.url.isFileURL { return item.url }
        let (downloaded, response) = try await URLSession.shared.download(from: item.url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let mime = http.mimeType, mime.hasPrefix("image/") else { throw URLError(.badServerResponse) }
        let directory = URL.temporaryDirectory.appendingPathComponent("MediaViewerShares", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let proposedExtension = URL(fileURLWithPath: response.suggestedFilename ?? "photo.jpg").pathExtension
        let file = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(proposedExtension.isEmpty ? "jpg" : proposedExtension)
        try FileManager.default.moveItem(at: downloaded, to: file)
        return file
    }
}

// MARK: - Native UIScrollView Zoom Canvas

@MainActor
private struct ZoomablePhotoScrollView: UIViewRepresentable {
    let item: MediaViewerItem
    let isActive: Bool
    let resetToken: Int
    let reduceMotion: Bool
    let onZoomStateChange: (Bool) -> Void
    let onSingleTap: () -> Void
    let onImageLoaded: (UIImage) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onZoomStateChange: onZoomStateChange,
            onSingleTap: onSingleTap,
            onImageLoaded: onImageLoaded,
            reduceMotion: reduceMotion
        )
    }

    func makeUIView(context: Context) -> PhotoZoomScrollView {
        let scrollView = PhotoZoomScrollView()
        let coordinator = context.coordinator
        coordinator.attach(to: scrollView)
        coordinator.load(item: item, force: true)
        return scrollView
    }

    func updateUIView(_ uiView: PhotoZoomScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onZoomStateChange = onZoomStateChange
        coordinator.onSingleTap = onSingleTap
        coordinator.onImageLoaded = onImageLoaded
        coordinator.reduceMotion = reduceMotion
        coordinator.load(item: item, force: false)

        if !isActive {
            coordinator.resetZoomProgrammatically(on: uiView, animated: false)
        } else if resetToken != coordinator.lastResetToken {
            coordinator.lastResetToken = resetToken
            coordinator.resetZoomProgrammatically(on: uiView, animated: !reduceMotion)
        }
    }

    static func dismantleUIView(_ uiView: PhotoZoomScrollView, coordinator: Coordinator) {
        coordinator.tearDown(from: uiView)
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var onZoomStateChange: (Bool) -> Void
        var onSingleTap: () -> Void
        var onImageLoaded: (UIImage) -> Void
        var reduceMotion: Bool
        var lastResetToken = 0

        private weak var scrollView: PhotoZoomScrollView?
        private var singleTap: UITapGestureRecognizer?
        private var doubleTap: UITapGestureRecognizer?
        private var loadedItem: MediaViewerItem?
        private var lastReportedZoomed = false
        private var isProgrammaticReset = false
        private var loadTask: Task<Void, Never>?

        init(
            onZoomStateChange: @escaping (Bool) -> Void,
            onSingleTap: @escaping () -> Void,
            onImageLoaded: @escaping (UIImage) -> Void,
            reduceMotion: Bool
        ) {
            self.onZoomStateChange = onZoomStateChange
            self.onSingleTap = onSingleTap
            self.onImageLoaded = onImageLoaded
            self.reduceMotion = reduceMotion
            super.init()
        }

        func attach(to scrollView: PhotoZoomScrollView) {
            self.scrollView = scrollView
            scrollView.delegate = self

            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.cancelsTouchesInView = false
            doubleTap.delegate = self

            let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
            singleTap.numberOfTapsRequired = 1
            singleTap.cancelsTouchesInView = false
            singleTap.require(toFail: doubleTap)
            singleTap.delegate = self

            scrollView.addGestureRecognizer(doubleTap)
            scrollView.addGestureRecognizer(singleTap)
            self.doubleTap = doubleTap
            self.singleTap = singleTap

            scrollView.onRetry = { [weak self] in
                guard let self, let item = self.loadedItem else { return }
                self.load(item: item, force: true)
            }
        }

        func tearDown(from scrollView: PhotoZoomScrollView) {
            loadTask?.cancel()
            loadTask = nil
            if let singleTap { scrollView.removeGestureRecognizer(singleTap) }
            if let doubleTap { scrollView.removeGestureRecognizer(doubleTap) }
            singleTap = nil
            doubleTap = nil
            scrollView.onRetry = nil
            scrollView.delegate = nil
            self.scrollView = nil
        }

        func resetZoomProgrammatically(on scrollView: PhotoZoomScrollView, animated: Bool) {
            isProgrammaticReset = true
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1.0, animated: animated)
                scrollView.centerImage()
            }
            scrollView.panGestureRecognizer.isEnabled = false
            lastReportedZoomed = false
            isProgrammaticReset = false
        }

        func load(item: MediaViewerItem, force: Bool) {
            if !force, loadedItem == item { return }
            loadTask?.cancel()
            loadedItem = item
            guard let scrollView else { return }

            resetZoomProgrammatically(on: scrollView, animated: false)

            // Synchronous 0ms cache lookup eliminates any black flash when opening from a grid.
            if let exactFull = RemoteImageCache.shared.image(for: item.url, maximumPixelSize: 4_096) {
                scrollView.displayImage(exactFull, animated: false)
                reportLoadedImage(exactFull)
                return
            }

            let warmPreview = RemoteImageCache.shared.anyCachedImage(for: item.url, preferredPixelSize: 4_096)
                ?? item.previewURL.flatMap { RemoteImageCache.shared.anyCachedImage(for: $0, preferredPixelSize: 1_600) }
                ?? item.fallbackPreviewURL.flatMap { RemoteImageCache.shared.anyCachedImage(for: $0, preferredPixelSize: 1_600) }

            if let warmPreview {
                scrollView.displayImage(warmPreview, animated: false)
                reportLoadedImage(warmPreview)
            } else {
                scrollView.showLoading()
            }

            let shouldAnimate = !reduceMotion
            loadTask = Task { [weak self] in
                guard let self else { return }

                // Stage 1: fetch lightweight preview quickly if nothing is visible yet.
                if self.scrollView?.imageView.image == nil {
                    let previewCandidates = [item.previewURL, item.fallbackPreviewURL].compactMap { $0 }
                        .filter { $0 != item.url }
                    for candidate in previewCandidates {
                        if let preview = try? await RemoteImageCache.shared.loadImage(from: candidate, maximumPixelSize: 1_600) {
                            guard !Task.isCancelled else { return }
                            self.scrollView?.displayImage(preview, animated: shouldAnimate)
                            self.reportLoadedImage(preview)
                            break
                        }
                    }
                }

                // Stage 2: upgrade seamlessly to crisp full-resolution asset.
                do {
                    let fullImage = try await RemoteImageCache.shared.loadImage(from: item.url, maximumPixelSize: 4_096)
                    guard !Task.isCancelled else { return }
                    let hadImage = self.scrollView?.imageView.image != nil
                    self.scrollView?.displayImage(fullImage, animated: shouldAnimate && hadImage)
                    self.reportLoadedImage(fullImage)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if self.scrollView?.imageView.image == nil,
                       let fallback = item.fallbackPreviewURL,
                       let fallbackImage = try? await RemoteImageCache.shared.loadImage(from: fallback, maximumPixelSize: 1_600) {
                        guard !Task.isCancelled else { return }
                        self.scrollView?.displayImage(fallbackImage, animated: shouldAnimate)
                        self.reportLoadedImage(fallbackImage)
                    }
                    let hasPreview = self.scrollView?.imageView.image != nil
                    if item.url.isFileURL && hasPreview {
                        return
                    }
                    self.scrollView?.showFailure(keepPreview: hasPreview)
                }
            }
        }

        private func reportLoadedImage(_ image: UIImage) {
            DispatchQueue.main.async { [weak self] in
                self?.onImageLoaded(image)
            }
        }

        func syncZoomState(for scrollView: UIScrollView) {
            let zoomed = scrollView.zoomScale > 1.01
            scrollView.panGestureRecognizer.isEnabled = zoomed
            guard !isProgrammaticReset else { return }
            if zoomed != lastReportedZoomed {
                lastReportedZoomed = zoomed
                onZoomStateChange(zoomed)
            }
        }

        // MARK: UIScrollViewDelegate

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? PhotoZoomScrollView)?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? PhotoZoomScrollView)?.centerImage()
            syncZoomState(for: scrollView)
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            let zoomed = scale > 1.01
            scrollView.panGestureRecognizer.isEnabled = zoomed
            if !zoomed {
                (scrollView as? PhotoZoomScrollView)?.centerImage()
            }
            guard !isProgrammaticReset else { return }
            if zoomed != lastReportedZoomed {
                lastReportedZoomed = zoomed
                onZoomStateChange(zoomed)
            }
        }

        // MARK: UIGestureRecognizerDelegate & Actions

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if current is UIControl { return false }
                view = current.superview
            }
            return true
        }

        @objc private func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            onSingleTap()
        }

        @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let scrollView else { return }
            let location = recognizer.location(in: scrollView.imageView)
            scrollView.handleDoubleTap(at: location, animated: !reduceMotion)
            syncZoomState(for: scrollView)
        }
    }
}

@MainActor
private final class PhotoZoomScrollView: UIScrollView {
    let imageView = UIImageView()
    var onRetry: (() -> Void)?

    private let spinner = UIActivityIndicatorView(style: .medium)
    private let failureStack = UIStackView()
    private var lastLayoutBoundsSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        minimumZoomScale = 1.0
        maximumZoomScale = 5.0
        bounces = true
        bouncesZoom = true
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false
        panGestureRecognizer.isEnabled = false
        isAccessibilityElement = false

        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = false
        imageView.isAccessibilityElement = false
        addSubview(imageView)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        setupFailureOverlay()

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: frameLayoutGuide.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: frameLayoutGuide.centerYAnchor),
            failureStack.centerXAnchor.constraint(equalTo: frameLayoutGuide.centerXAnchor),
            failureStack.centerYAnchor.constraint(equalTo: frameLayoutGuide.centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupFailureOverlay() {
        failureStack.axis = .vertical
        failureStack.alignment = .center
        failureStack.spacing = 12
        failureStack.isHidden = true
        failureStack.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: "wifi.exclamationmark"))
        icon.tintColor = .white
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 24, weight: .medium)

        let label = UILabel()
        label.text = "照片加载失败"
        label.textColor = .white
        label.font = .preferredFont(forTextStyle: .callout)

        var config = UIButton.Configuration.filled()
        config.title = "重试"
        config.baseBackgroundColor = UIColor.white.withAlphaComponent(0.18)
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 18, bottom: 8, trailing: 18)

        let retryButton = UIButton(configuration: config)
        retryButton.addTarget(self, action: #selector(handleRetryTap), for: .touchUpInside)

        failureStack.addArrangedSubview(icon)
        failureStack.addArrangedSubview(label)
        failureStack.addArrangedSubview(retryButton)
        addSubview(failureStack)
    }

    @objc private func handleRetryTap() {
        onRetry?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if bounds.size != lastLayoutBoundsSize {
            lastLayoutBoundsSize = bounds.size
            if zoomScale <= 1.01 {
                resetImageLayout(recenter: true)
            } else {
                centerImage()
            }
        } else if !isZooming && !isDragging && !isDecelerating {
            centerImage()
        }
    }

    func showLoading() {
        imageView.image = nil
        imageView.alpha = 1.0
        failureStack.isHidden = true
        spinner.startAnimating()
        resetImageLayout(recenter: true)
    }

    func showFailure(keepPreview: Bool) {
        spinner.stopAnimating()
        imageView.alpha = keepPreview ? 0.42 : 0.0
        failureStack.isHidden = false
    }

    func displayImage(_ image: UIImage, animated: Bool) {
        spinner.stopAnimating()
        failureStack.isHidden = true
        imageView.alpha = 1.0

        let applyImage = {
            self.imageView.image = image
        }
        if animated {
            UIView.transition(
                with: imageView,
                duration: 0.18,
                options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: applyImage
            )
        } else {
            applyImage()
        }

        if zoomScale <= 1.01 {
            resetImageLayout(recenter: true)
        }
    }

    func resetImageLayout(recenter: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let fittedSize: CGSize
        if let image = imageView.image, image.size.width > 0, image.size.height > 0 {
            let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
            fittedSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        } else {
            fittedSize = bounds.size
        }

        if zoomScale != 1.0 {
            zoomScale = 1.0
        }
        imageView.transform = .identity
        imageView.frame = CGRect(origin: .zero, size: fittedSize)
        contentSize = fittedSize
        centerImage()
        if recenter {
            contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        }
        panGestureRecognizer.isEnabled = false
    }

    func centerImage() {
        let horizontalInset = max((bounds.width - contentSize.width) * 0.5, 0)
        let verticalInset = max((bounds.height - contentSize.height) * 0.5, 0)
        let target = UIEdgeInsets(
            top: verticalInset,
            left: horizontalInset,
            bottom: verticalInset,
            right: horizontalInset
        )
        if abs(contentInset.top - target.top) > 0.5 || abs(contentInset.left - target.left) > 0.5 {
            contentInset = target
        }
    }

    func handleDoubleTap(at locationInImageView: CGPoint, animated: Bool) {
        if zoomScale > 1.01 {
            setZoomScale(1.0, animated: animated)
        } else {
            guard imageView.image != nil, bounds.width > 0, bounds.height > 0 else { return }
            let targetScale: CGFloat = 2.5
            let clampedX = min(max(locationInImageView.x, 0), imageView.bounds.width)
            let clampedY = min(max(locationInImageView.y, 0), imageView.bounds.height)
            let zoomWidth = bounds.width / targetScale
            let zoomHeight = bounds.height / targetScale
            let zoomRect = CGRect(
                x: clampedX - zoomWidth * 0.5,
                y: clampedY - zoomHeight * 0.5,
                width: zoomWidth,
                height: zoomHeight
            )
            zoom(to: zoomRect, animated: animated)
        }
    }
}

private struct MediaShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
