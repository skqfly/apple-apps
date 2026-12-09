import SwiftUI
import Observation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Physics-Driven Photo Grid Reorder Controller

/// Open-source-inspired (visfitness/reorderable, Dragula, Apple Photos) interactive
/// grid reorder engine for SwiftUI `LazyVGrid`:
/// - Non-observed global frame registry via `.onGeometryChange` (zero scroll invalidations)
/// - Native UIKit `UILongPressGestureRecognizer` attached to the enclosing `UIScrollView`
///   so normal taps and 120Hz scrolling stay completely untouched while active drags can
///   never be stolen by the scroll view
/// - Floating lifted card anchored to the exact initial touch offset with spring lift/drop
/// - 72% inner hit-zone hysteresis + 75ms swap cooldown to eliminate border ping-pong
/// - Frame-rate-independent `CADisplayLink` edge auto-scroll (60Hz / 120Hz ProMotion)
/// - Single atomic persistence commit on drop (zero mid-drag disk I/O).
@Observable @MainActor
final class PhotoReorderController {
    private struct TileRecord {
        let photo: WebsitePhoto
        let sectionID: String
        let state: ContentStatusFilter
        let frame: CGRect
        let token: UUID
    }

    var activePhoto: WebsitePhoto?
    var isLifted: Bool = false
    var floatingCenterGlobal: CGPoint = .zero
    var floatingSize: CGSize = .zero
    var hiddenTileID: String?
    var liveOrderByState: [ContentStatusFilter: [String]] = [:]

    var isDragging: Bool {
        activePhoto != nil && isLifted
    }

    var shouldAllowTap: Bool {
        activePhoto == nil && (CFAbsoluteTimeGetCurrent() - lastDragEndTime) > 0.35
    }

    @ObservationIgnored private var tiles: [String: TileRecord] = [:]
    @ObservationIgnored private var activeSectionID: String?
    @ObservationIgnored private var activeState: ContentStatusFilter?
    @ObservationIgnored private var touchOffsetFromCenter: CGSize = .zero
    @ObservationIgnored private var lastSwapTime: TimeInterval = 0
    @ObservationIgnored private var lastDragEndTime: TimeInterval = 0
    @ObservationIgnored private var lastSwappedTargetID: String?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var originalOrder: [String] = []
    @ObservationIgnored private var pendingCommitState: ContentStatusFilter?
    @ObservationIgnored private var pendingCommitOrder: [String]?
    @ObservationIgnored private var pendingCommitHandler: ((ContentStatusFilter, [String]) -> Void)?

    // MARK: - O(1) Non-Observed Tile Frame Registry

    func registerTile(
        photo: WebsitePhoto,
        sectionID: String,
        state: ContentStatusFilter,
        frame: CGRect,
        token: UUID
    ) {
        guard frame.width > 1,
              frame.height > 1,
              frame.origin.x.isFinite,
              frame.origin.y.isFinite,
              frame.size.width.isFinite,
              frame.size.height.isFinite else { return }
        tiles[photo.id] = TileRecord(
            photo: photo,
            sectionID: sectionID,
            state: state,
            frame: frame,
            token: token
        )
    }

    func unregisterTile(id: String, token: UUID) {
        if tiles[id]?.token == token {
            tiles.removeValue(forKey: id)
        }
    }

    func tileID(atGlobalPoint point: CGPoint) -> String? {
        for (id, record) in tiles where record.frame.contains(point) {
            return id
        }
        return nil
    }

    /// Applies the in-memory live reorder sequence while a drag/landing is in flight,
    /// avoiding repeated disk writes until the user drops the tile.
    func orderedPhotos(_ photos: [WebsitePhoto], for state: ContentStatusFilter) -> [WebsitePhoto] {
        guard let liveOrder = liveOrderByState[state], !liveOrder.isEmpty else {
            return photos
        }
        var byID: [String: WebsitePhoto] = [:]
        byID.reserveCapacity(photos.count)
        for photo in photos {
            byID[photo.id] = photo
        }
        var result: [WebsitePhoto] = []
        result.reserveCapacity(photos.count)
        var emitted = Set<String>()
        emitted.reserveCapacity(photos.count)
        for id in liveOrder {
            if let photo = byID[id], emitted.insert(id).inserted {
                result.append(photo)
            }
        }
        for photo in photos where emitted.insert(photo.id).inserted {
            result.append(photo)
        }
        return result
    }

    // MARK: - Drag Lifecycle

    func beginDrag(
        photoID: String,
        atGlobalPoint point: CGPoint,
        initialOrderForState: (ContentStatusFilter) -> [String],
        reduceMotion: Bool
    ) -> Bool {
        flushPendingLandingIfNeeded()
        guard let record = tiles[photoID] else { return false }

        let initialOrder = initialOrderForState(record.state)
        guard initialOrder.contains(photoID) else { return false }
        originalOrder = initialOrder

        activeSectionID = record.sectionID
        activeState = record.state
        touchOffsetFromCenter = CGSize(
            width: record.frame.midX - point.x,
            height: record.frame.midY - point.y
        )
        lastSwapTime = 0
        lastSwappedTargetID = nil

        var seed = Transaction(animation: nil)
        seed.disablesAnimations = true
        withTransaction(seed) {
            activePhoto = record.photo
            hiddenTileID = photoID
            floatingSize = record.frame.size
            floatingCenterGlobal = CGPoint(x: record.frame.midX, y: record.frame.midY)
            isLifted = false
            liveOrderByState = [record.state: initialOrder]
        }

        Haptics.dragLift()
        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78)) {
            isLifted = true
        }
        return true
    }

    func updateDrag(atGlobalPoint point: CGPoint, reduceMotion: Bool) {
        guard let active = activePhoto,
              isLifted,
              let state = activeState,
              let sectionID = activeSectionID else { return }

        let nextCenter = CGPoint(
            x: point.x + touchOffsetFromCenter.width,
            y: point.y + touchOffsetFromCenter.height
        )

        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            floatingCenterGlobal = nextCenter
        }

        evaluateReorder(
            floatingCenter: nextCenter,
            activeID: active.id,
            sectionID: sectionID,
            state: state,
            reduceMotion: reduceMotion
        )
    }

    func endDrag(
        cancelled: Bool,
        reduceMotion: Bool,
        commit: @escaping (ContentStatusFilter, [String]) -> Void
    ) {
        guard let active = activePhoto, let state = activeState else { return }
        lastDragEndTime = CFAbsoluteTimeGetCurrent()

        if !cancelled, let order = liveOrderByState[state], order != originalOrder {
            pendingCommitState = state
            pendingCommitOrder = order
            pendingCommitHandler = commit
        }

        let destFrame = tiles[active.id]?.frame
        if !cancelled {
            Haptics.dragDrop()
        }

        let landingDuration: Double = reduceMotion ? 0.0 : 0.24
        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.86)) {
            if let destFrame, destFrame.width > 1, destFrame.height > 1 {
                floatingCenterGlobal = CGPoint(x: destFrame.midX, y: destFrame.midY)
                floatingSize = destFrame.size
            }
            isLifted = false
        }

        settleTask?.cancel()
        if landingDuration <= 0 {
            flushPendingLandingIfNeeded()
        } else {
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((landingDuration + 0.015) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.flushPendingLandingIfNeeded()
            }
        }
    }

    func flushPendingLandingIfNeeded() {
        settleTask?.cancel()
        settleTask = nil

        if let state = pendingCommitState,
           let order = pendingCommitOrder,
           let handler = pendingCommitHandler {
            pendingCommitState = nil
            pendingCommitOrder = nil
            pendingCommitHandler = nil
            handler(state, order)
        } else {
            pendingCommitState = nil
            pendingCommitOrder = nil
            pendingCommitHandler = nil
        }

        if activePhoto != nil {
            lastDragEndTime = CFAbsoluteTimeGetCurrent()
        }
        var cleanup = Transaction(animation: nil)
        cleanup.disablesAnimations = true
        withTransaction(cleanup) {
            activePhoto = nil
            hiddenTileID = nil
            isLifted = false
            liveOrderByState = [:]
        }
        activeSectionID = nil
        activeState = nil
        originalOrder = []
        lastSwappedTargetID = nil
    }

    // MARK: - Hysteresis Hit-Testing & Bidirectional Index Move

    private func evaluateReorder(
        floatingCenter: CGPoint,
        activeID: String,
        sectionID: String,
        state: ContentStatusFilter,
        reduceMotion: Bool
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastSwapTime >= 0.075 else { return }

        var matchedCandidate: TileRecord?
        for record in tiles.values {
            guard record.photo.id != activeID,
                  record.sectionID == sectionID,
                  record.state == state else { continue }
            let insetX = record.frame.width * 0.14
            let insetY = record.frame.height * 0.14
            let coreRect = record.frame.insetBy(dx: insetX, dy: insetY)
            if coreRect.contains(floatingCenter) {
                matchedCandidate = record
                break
            }
        }

        guard let target = matchedCandidate else {
            if let lastID = lastSwappedTargetID,
               let lastRect = tiles[lastID]?.frame,
               !lastRect.contains(floatingCenter) {
                lastSwappedTargetID = nil
            }
            return
        }

        guard target.photo.id != lastSwappedTargetID else { return }
        guard var order = liveOrderByState[state],
              let fromIndex = order.firstIndex(of: activeID),
              let toIndex = order.firstIndex(of: target.photo.id),
              fromIndex != toIndex else { return }

        let moved = order.remove(at: fromIndex)
        order.insert(moved, at: toIndex)

        lastSwapTime = now
        lastSwappedTargetID = target.photo.id

        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
            liveOrderByState[state] = order
        }
        Haptics.dragStep()
    }
}

// MARK: - Tile Frame Registration Modifier

private struct PhotoTileGeometrySnapshot: Equatable {
    let frame: CGRect
    let sectionID: String
    let state: ContentStatusFilter
}

private struct PhotoReorderTileModifier: ViewModifier {
    let controller: PhotoReorderController
    let photo: WebsitePhoto
    let sectionID: String
    let state: ContentStatusFilter

    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: PhotoTileGeometrySnapshot.self) { proxy in
                PhotoTileGeometrySnapshot(
                    frame: proxy.frame(in: .global),
                    sectionID: sectionID,
                    state: state
                )
            } action: { snapshot in
                controller.registerTile(
                    photo: photo,
                    sectionID: snapshot.sectionID,
                    state: snapshot.state,
                    frame: snapshot.frame,
                    token: token
                )
            }
            .onDisappear {
                controller.unregisterTile(id: photo.id, token: token)
            }
    }
}

extension View {
    func photoReorderTile(
        controller: PhotoReorderController,
        photo: WebsitePhoto,
        sectionID: String,
        state: ContentStatusFilter
    ) -> some View {
        modifier(
            PhotoReorderTileModifier(
                controller: controller,
                photo: photo,
                sectionID: sectionID,
                state: state
            )
        )
    }
}

// MARK: - Native ScrollView Long-Press & Edge Auto-Scroll Bridge

#if canImport(UIKit)
@MainActor
struct PhotoReorderScrollViewBridge: UIViewRepresentable {
    let controller: PhotoReorderController
    let isEnabled: Bool
    let reduceMotion: Bool
    let initialOrderForState: (ContentStatusFilter) -> [String]
    let onCommit: (ContentStatusFilter, [String]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            controller: controller,
            isEnabled: isEnabled,
            reduceMotion: reduceMotion,
            initialOrderForState: initialOrderForState,
            onCommit: onCommit
        )
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onAttachToWindow = { [weak coordinator = context.coordinator] anchor in
            coordinator?.attachIfNeeded(from: anchor)
        }
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.controller = controller
        coordinator.isEnabled = isEnabled
        coordinator.reduceMotion = reduceMotion
        coordinator.initialOrderForState = initialOrderForState
        coordinator.onCommit = onCommit
        coordinator.attachIfNeeded(from: uiView)
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        uiView.onAttachToWindow = nil
        coordinator.tearDown()
    }

    final class AnchorView: UIView {
        var onAttachToWindow: ((UIView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                onAttachToWindow?(self)
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if window != nil {
                onAttachToWindow?(self)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var controller: PhotoReorderController
        var isEnabled: Bool
        var reduceMotion: Bool
        var initialOrderForState: (ContentStatusFilter) -> [String]
        var onCommit: (ContentStatusFilter, [String]) -> Void

        private weak var scrollView: UIScrollView?
        private var longPress: UILongPressGestureRecognizer?
        private var displayLink: CADisplayLink?
        private var lastGlobalPoint: CGPoint = .zero
        private var isTrackingDrag = false

        init(
            controller: PhotoReorderController,
            isEnabled: Bool,
            reduceMotion: Bool,
            initialOrderForState: @escaping (ContentStatusFilter) -> [String],
            onCommit: @escaping (ContentStatusFilter, [String]) -> Void
        ) {
            self.controller = controller
            self.isEnabled = isEnabled
            self.reduceMotion = reduceMotion
            self.initialOrderForState = initialOrderForState
            self.onCommit = onCommit
            super.init()
        }

        func attachIfNeeded(from view: UIView) {
            guard let found = findEnclosingScrollView(from: view) else { return }
            if scrollView === found, longPress != nil { return }
            detachGesture()

            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            recognizer.minimumPressDuration = 0.28
            recognizer.allowableMovement = 14
            recognizer.cancelsTouchesInView = true
            recognizer.delegate = self
            found.addGestureRecognizer(recognizer)

            self.scrollView = found
            self.longPress = recognizer
        }

        func tearDown() {
            stopAutoScroll()
            if let scrollView {
                scrollView.panGestureRecognizer.isEnabled = true
            }
            if isTrackingDrag {
                isTrackingDrag = false
                controller.flushPendingLandingIfNeeded()
            }
            detachGesture()
        }

        private func detachGesture() {
            if let scrollView, let longPress {
                scrollView.removeGestureRecognizer(longPress)
            }
            longPress = nil
            scrollView = nil
        }

        private func findEnclosingScrollView(from view: UIView) -> UIScrollView? {
            var current = view.superview
            while let candidate = current {
                if let scroll = candidate as? UIScrollView {
                    return scroll
                }
                current = candidate.superview
            }

            // SwiftUI can host the representable alongside the native scroll view.
            guard let window = view.window else { return nil }
            let anchorFrame = view.convert(view.bounds, to: window)
            guard !anchorFrame.isEmpty else { return nil }

            func matchingScroll(in parent: UIView) -> UIScrollView? {
                for child in parent.subviews where !child.isHidden {
                    if let scroll = child as? UIScrollView {
                        let viewport = scroll.convert(scroll.bounds, to: window)
                        if viewport.intersects(anchorFrame),
                           abs(viewport.width - anchorFrame.width) <= 2 {
                            return scroll
                        }
                    }
                    if let nested = matchingScroll(in: child) { return nested }
                }
                return nil
            }

            current = view.superview
            while let candidate = current, candidate !== window {
                if let scroll = matchingScroll(in: candidate) { return scroll }
                current = candidate.superview
            }
            return nil
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let scrollView else { return false }
            let globalPoint = gestureRecognizer.location(in: scrollView.window)
            guard controller.tileID(atGlobalPoint: globalPoint) != nil else { return false }
            Haptics.prepareDrag()
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if otherGestureRecognizer === scrollView?.panGestureRecognizer ||
                otherGestureRecognizer === scrollView?.pinchGestureRecognizer {
                return false
            }
            if otherGestureRecognizer is UIPanGestureRecognizer,
               otherGestureRecognizer.view is UIScrollView {
                return false
            }
            return true
        }

        private func cancelChildPressRecognizers(in root: UIView, keeping active: UIGestureRecognizer) {
            for subview in root.subviews {
                for gesture in subview.gestureRecognizers ?? [] where gesture !== active {
                    if gesture.state == .began || gesture.state == .changed {
                        gesture.isEnabled = false
                        gesture.isEnabled = true
                    }
                }
                cancelChildPressRecognizers(in: subview, keeping: active)
            }
        }

        // MARK: Gesture Action

        @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let scrollView else { return }
            let globalPoint = recognizer.location(in: scrollView.window)
            lastGlobalPoint = globalPoint

            switch recognizer.state {
            case .began:
                guard let hitID = controller.tileID(atGlobalPoint: globalPoint) else {
                    recognizer.isEnabled = false
                    recognizer.isEnabled = true
                    return
                }
                if controller.beginDrag(
                    photoID: hitID,
                    atGlobalPoint: globalPoint,
                    initialOrderForState: initialOrderForState,
                    reduceMotion: reduceMotion
                ) {
                    isTrackingDrag = true
                    scrollView.panGestureRecognizer.isEnabled = false
                    cancelChildPressRecognizers(in: scrollView, keeping: recognizer)
                    startAutoScroll()
                }
            case .changed:
                guard isTrackingDrag else { return }
                controller.updateDrag(atGlobalPoint: globalPoint, reduceMotion: reduceMotion)
            case .ended, .cancelled, .failed:
                stopAutoScroll()
                scrollView.panGestureRecognizer.isEnabled = true
                guard isTrackingDrag else { return }
                isTrackingDrag = false
                if recognizer.state == .ended {
                    controller.updateDrag(atGlobalPoint: globalPoint, reduceMotion: reduceMotion)
                }
                controller.endDrag(
                    cancelled: recognizer.state != .ended,
                    reduceMotion: reduceMotion,
                    commit: onCommit
                )
            default:
                break
            }
        }

        // MARK: Frame-Rate-Normalized Edge Auto-Scroll

        private func startAutoScroll() {
            stopAutoScroll()
            let link = CADisplayLink(target: self, selector: #selector(handleAutoScrollTick(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        private func stopAutoScroll() {
            displayLink?.invalidate()
            displayLink = nil
        }

        @objc private func handleAutoScrollTick(_ link: CADisplayLink) {
            guard isTrackingDrag, let scrollView, let window = scrollView.window else {
                stopAutoScroll()
                return
            }

            let visibleFrame = scrollView.convert(scrollView.bounds, to: window)
            let insets = scrollView.adjustedContentInset
            let topEdge = visibleFrame.minY + insets.top
            let bottomEdge = visibleFrame.maxY - insets.bottom
            let zone: CGFloat = 84
            let maxSpeedPerSecond: CGFloat = 560

            let dt = CGFloat(min(max(link.targetTimestamp - link.timestamp, 1.0 / 120.0), 1.0 / 30.0))
            var velocity: CGFloat = 0

            if lastGlobalPoint.y < topEdge + zone {
                let proximity = min(max((topEdge + zone - lastGlobalPoint.y) / zone, 0), 1)
                velocity = -pow(proximity, 1.6) * maxSpeedPerSecond
            } else if lastGlobalPoint.y > bottomEdge - zone {
                let proximity = min(max((lastGlobalPoint.y - (bottomEdge - zone)) / zone, 0), 1)
                velocity = pow(proximity, 1.6) * maxSpeedPerSecond
            }

            guard abs(velocity) > 1 else { return }

            let minOffsetY = -insets.top
            let maxOffsetY = max(minOffsetY, scrollView.contentSize.height - scrollView.bounds.height + insets.bottom)
            let targetY = min(max(scrollView.contentOffset.y + velocity * dt, minOffsetY), maxOffsetY)
            guard abs(targetY - scrollView.contentOffset.y) > 0.25 else { return }

            scrollView.contentOffset.y = targetY
            controller.updateDrag(atGlobalPoint: lastGlobalPoint, reduceMotion: reduceMotion)
        }
    }
}
#endif
