import SwiftUI
import Photos
import UIKit

struct MediaViewerItem: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    var previewURL: URL? = nil
    var fallbackPreviewURL: URL? = nil
}

/// Present in a fullScreenCover. Supports native UIScrollView pinch/double-tap zoom,
/// interactive pull-down dismiss, optional pull-up drawer trigger, horizontal paging,
/// and single-tap immersive chrome toggle.
@MainActor
struct MediaViewer: View {
    let items: [MediaViewerItem]
    let actions: AnyView?
    let allowsDismissal: Bool
    var isBackdropReceded: Bool = false
    var onIndexChange: ((Int) -> Void)?
    var onSwipeUp: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.usesCollectionZoom) private var usesCollectionZoom

    @State private var index: Int
    @State private var hasEnteredPreview = false
    @State private var previewOpacityVisible = false
    @State private var isZoomed = false
    @State private var zoomResetToken = 0
    @GestureState private var isDragging = false
    @State private var pageOffset: CGFloat = 0
    @State private var dismissOffset: CGFloat = 0
    @State private var pullUpOffset: CGFloat = 0
    @State private var dragAxis: DragAxis?
    @State private var showsChrome = true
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
        isBackdropReceded: Bool = false,
        onIndexChange: ((Int) -> Void)? = nil,
        onSwipeUp: (() -> Void)? = nil
    ) {
        self.items = items
        self.actions = actions
        self.allowsDismissal = allowsDismissal
        self.isBackdropReceded = isBackdropReceded
        self.onIndexChange = onIndexChange
        self.onSwipeUp = onSwipeUp
        _index = State(initialValue: min(max(initialIndex, 0), max(items.count - 1, 0)))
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

    private var chromeOpacity: Double {
        guard showsChrome else { return 0 }
        let downFade = max(0, 1 - dismissOffset / 140)
        let upFade = max(0, 1 - abs(pullUpOffset) / 90)
        return Double(min(downFade, upFade))
    }

    private var backdropOpacity: Double {
        Double(max(0.18, 1 - dismissOffset / 280))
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

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if current != nil {
                    imagePages(size: geometry.size)
                        .motionBackdropRecede(isBackdropReceded)
                        .simultaneousGesture(
                            dragGesture(size: geometry.size),
                            including: isZoomed ? .subviews : .all
                        )
                        .accessibilityLabel("照片，第 \(index + 1) 张，共 \(items.count) 张")
                        .accessibilityHint(
                            onSwipeUp != nil
                                ? "单击隐藏或显示工具栏，左右滑动切换，双击缩放，向上滑动查看详情，向下滑动关闭"
                                : "单击隐藏或显示工具栏，左右滑动切换，双击缩放，向下滑动关闭"
                        )
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: turnPage(by: 1)
                            case .decrement: turnPage(by: -1)
                            @unknown default: break
                            }
                        }
                } else {
                    ContentUnavailableView("暂无照片", systemImage: "photo")
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .background {
                Color.black.opacity(backdropOpacity).ignoresSafeArea()
            }
            .overlay(alignment: .topLeading) {
                Button {
                    dismiss()
                } label: {
                    ActionIcon("关闭", systemImage: "xmark")
                        .foregroundStyle(.white)
                        .liquidGlassCircle()
                }
                .buttonStyle(CollectionPressStyle())
                .disabled(!allowsDismissal || !showsChrome)
                .motionPreviewChrome(isShown: showsChrome, edgeOffsetY: -3)
                .opacity(chromeOpacity)
                .allowsHitTesting(showsChrome)
                .accessibilityLabel("关闭")
                .accessibilityIdentifier("media-viewer-close")
                .padding(20)
            }
            .overlay(alignment: .top) {
                if items.count > 1 {
                    counterPill
                        .padding(.top, 28)
                        .motionPreviewChrome(isShown: showsChrome, edgeOffsetY: -3)
                        .opacity(chromeOpacity)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                controls
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .motionPreviewChrome(isShown: showsChrome, edgeOffsetY: 3)
                    .opacity(chromeOpacity)
                    .allowsHitTesting(showsChrome)
            }
        }
        .presentationBackground(.clear)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-viewer")
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .interactiveDismissDisabled(!allowsDismissal || isZoomed)
        .alert("照片", isPresented: $showsFeedback) {
            Button("好", role: .cancel) { }
        } message: { Text(feedback ?? "") }
        .sheet(item: $share) { asset in
            MediaShareSheet(url: asset.url)
        }
        .onChange(of: index) { _, value in
            isZoomed = false
            onIndexChange?(value)
        }
        .onChange(of: isDragging) { _, active in
            guard !active, dragAxis != nil else { return }
            dragAxis = nil
            animate {
                pageOffset = 0
                dismissOffset = 0
                pullUpOffset = 0
            }
        }
        .onAppear {
            playPreviewEntrance(resetFirst: false)
        }
        .onChange(of: MotionTokens.shared.replayNonce) { _, _ in
            if MotionTokens.shared.lastReplayKind == .preview {
                playPreviewEntrance(resetFirst: true)
            }
        }
        .onDisappear { shareTask?.cancel() }
    }

    private func playPreviewEntrance(resetFirst: Bool) {
        let tokens = MotionTokens.shared
        if usesCollectionZoom && !resetFirst {
            hasEnteredPreview = true
            previewOpacityVisible = true
            return
        }
        if resetFirst || !hasEnteredPreview {
            hasEnteredPreview = false
            previewOpacityVisible = false
            withAnimation(tokens.previewSpring(reduceMotion: reduceMotion)) {
                hasEnteredPreview = true
            }
            withAnimation(tokens.previewOpacityAnimation()) {
                previewOpacityVisible = true
            }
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

    private func imagePages(size: CGSize) -> some View {
        let pageStride = size.width + 16
        let dismissScale: CGFloat = reduceMotion ? 1.0 : (1 - min(dismissOffset / max(size.height * 2.2, 1), 0.24))
        let entranceScale: CGFloat = (reduceMotion || hasEnteredPreview) ? 1.0 : CGFloat(MotionTokens.shared.previewStartScale)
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
                    onSingleTap: toggleChrome
                )
                .frame(width: size.width, height: size.height)
                .offset(x: CGFloat(entry.position - index) * pageStride + pageOffset)
                .accessibilityHidden(!isCurrent)
            }
        }
        .offset(y: dismissOffset + pullUpOffset)
        .scaleEffect(dismissScale * entranceScale)
        .opacity(previewOpacityVisible ? 1 : 0)
        .frame(width: size.width, height: size.height)
        .contentShape(.rect)
        .clipped()
    }

    private var controls: some View {
        GlassActionGroup {
            Button(action: prepareShare) {
                if isPreparingShare {
                    ProgressView().tint(.white).modifier(ActionHitArea())
                } else {
                    ActionIcon("分享照片", systemImage: "square.and.arrow.up")
                }
            }
            .motionToolbarButton(index: 0)
            .disabled(current == nil || isPreparingShare)
            .accessibilityLabel("分享照片")

            Button {
                Task { await saveToPhotos() }
            } label: {
                if isSaving {
                    ProgressView().tint(.white).modifier(ActionHitArea())
                } else {
                    ActionIcon("保存到系统相册", systemImage: "square.and.arrow.down")
                }
            }
            .motionToolbarButton(index: 1)
            .disabled(current == nil || isSaving)
            .accessibilityLabel("保存到系统相册")

            if let actions {
                actions
                    .motionToolbarButton(index: 2)
            }
        }
        .buttonStyle(CollectionPressStyle())
        .foregroundStyle(.white)
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($isDragging) { _, active, _ in active = true }
            .onChanged { value in
                guard !isZoomed else { return }
                let translation = value.translation
                if dragAxis == nil {
                    guard abs(translation.width) + abs(translation.height) >= 12 else { return }
                    if abs(translation.width) > abs(translation.height) * 1.15, items.count > 1 {
                        dragAxis = .horizontal
                    } else if translation.height > 0, allowsDismissal {
                        dragAxis = .verticalDown
                    } else if translation.height < 0, onSwipeUp != nil {
                        dragAxis = .verticalUp
                    } else {
                        dragAxis = .ignored
                    }
                }
                switch dragAxis {
                case .horizontal:
                    let atEdge = (index == 0 && translation.width > 0) || (index == items.count - 1 && translation.width < 0)
                    pageOffset = translation.width * (atEdge ? 0.24 : 1)
                case .verticalDown:
                    dismissOffset = max(translation.height, 0)
                    pullUpOffset = 0
                case .verticalUp:
                    dismissOffset = 0
                    pullUpOffset = -min(abs(min(translation.height, 0)) * 0.35, 52)
                case .ignored, nil:
                    break
                }
            }
            .onEnded { value in
                let finishedAxis = dragAxis
                dragAxis = nil
                switch finishedAxis {
                case .verticalDown:
                    if value.translation.height > 100
                        || (value.translation.height > 32 && value.predictedEndTranslation.height > 240) {
                        dismiss()
                    } else {
                        animate { dismissOffset = 0 }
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
                    animate {
                        pageOffset = 0
                        dismissOffset = 0
                        pullUpOffset = 0
                    }
                }
            }
    }

    private func turnPage(by delta: Int) {
        let next = min(max(index + delta, 0), max(items.count - 1, 0))
        animate {
            index = next
            pageOffset = 0
            dismissOffset = 0
            pullUpOffset = 0
            isZoomed = false
            zoomResetToken += 1
        }
    }

    private func toggleChrome() {
        let tokens = MotionTokens.shared
        let next = !showsChrome
        let anim = next
            ? tokens.easeOutCurve(duration: tokens.duration(tokens.toolbarSurfaceSettle, for: .toolbar))
            : tokens.exitAnimation(for: .toolbar, reduceMotion: reduceMotion)
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : anim) {
            showsChrome = next
        }
    }

    private func animate(_ changes: () -> Void) {
        let tokens = MotionTokens.shared
        withAnimation(reduceMotion ? nil : tokens.easeOutCurve(duration: tokens.duration(0.22, for: .preview)), changes)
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

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onZoomStateChange: onZoomStateChange,
            onSingleTap: onSingleTap,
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
            reduceMotion: Bool
        ) {
            self.onZoomStateChange = onZoomStateChange
            self.onSingleTap = onSingleTap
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
                return
            }

            let warmPreview = RemoteImageCache.shared.anyCachedImage(for: item.url, preferredPixelSize: 4_096)
                ?? item.previewURL.flatMap { RemoteImageCache.shared.anyCachedImage(for: $0, preferredPixelSize: 1_600) }
                ?? item.fallbackPreviewURL.flatMap { RemoteImageCache.shared.anyCachedImage(for: $0, preferredPixelSize: 1_600) }

            if let warmPreview {
                scrollView.displayImage(warmPreview, animated: false)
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
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if self.scrollView?.imageView.image == nil,
                       let fallback = item.fallbackPreviewURL,
                       let fallbackImage = try? await RemoteImageCache.shared.loadImage(from: fallback, maximumPixelSize: 1_600) {
                        guard !Task.isCancelled else { return }
                        self.scrollView?.displayImage(fallbackImage, animated: shouldAnimate)
                    }
                    let hasPreview = self.scrollView?.imageView.image != nil
                    if item.url.isFileURL && hasPreview {
                        return
                    }
                    self.scrollView?.showFailure(keepPreview: hasPreview)
                }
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
