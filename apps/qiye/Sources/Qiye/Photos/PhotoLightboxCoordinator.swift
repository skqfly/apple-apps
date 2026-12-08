import SwiftUI
import Observation

// MARK: - WeChat-Style Hero Source & Root Lightbox Coordinator

struct PhotoHeroSourceInfo: Equatable, Sendable {
    let frame: CGRect
    let cornerRadius: CGFloat
    let contentMode: ContentMode
    let token: UUID
}

struct PhotoLightboxPresentation: Identifiable {
    let id = UUID()
    let initialSourceID: String
    let content: () -> AnyView
}

/// Coordinates source thumbnail frames, single-instance source hiding (no duplicate ghosting),
/// and root-level transparent presentation so images expand directly out of their thumbnail,
/// follow the finger freely in 2D during drag-to-dismiss over the live underlying feed,
/// and fly straight back into the exact thumbnail of the current page.
@Observable @MainActor
final class PhotoLightboxCoordinator {
    /// Non-observed anchor map so scrolling grids/lists updates live global frames
    /// in O(1) without triggering SwiftUI view invalidations.
    @ObservationIgnored private var sourceAnchors: [String: PhotoHeroSourceInfo] = [:]

    var presentation: PhotoLightboxPresentation?
    var hiddenSourceID: String?
    var dismissRequestNonce: Int = 0

    func registerSource(
        id: String,
        frame: CGRect,
        cornerRadius: CGFloat,
        contentMode: ContentMode,
        token: UUID
    ) {
        guard frame.width > 1,
              frame.height > 1,
              frame.origin.x.isFinite,
              frame.origin.y.isFinite,
              frame.size.width.isFinite,
              frame.size.height.isFinite else { return }
        sourceAnchors[id] = PhotoHeroSourceInfo(
            frame: frame,
            cornerRadius: cornerRadius,
            contentMode: contentMode,
            token: token
        )
    }

    func unregisterSource(id: String, token: UUID) {
        if sourceAnchors[id]?.token == token {
            sourceAnchors.removeValue(forKey: id)
        }
    }

    /// Returns the live source anchor only if it is valid and visible near the screen bounds,
    /// ensuring off-screen thumbnails fall back cleanly to shrink-and-fade instead of flying off-screen.
    func sourceInfo(for id: String, within visibleBounds: CGRect) -> PhotoHeroSourceInfo? {
        guard let info = sourceAnchors[id],
              info.frame.width > 1,
              info.frame.height > 1 else { return nil }
        guard visibleBounds.insetBy(dx: -48, dy: -48).intersects(info.frame) else { return nil }
        return info
    }

    func isSourceHidden(_ id: String) -> Bool {
        presentation != nil && hiddenSourceID == id
    }

    func present(
        items: [MediaViewerItem],
        initialIndex: Int = 0,
        onIndexChange: ((Int) -> Void)? = nil
    ) {
        guard !items.isEmpty else { return }
        let safeIndex = min(max(initialIndex, 0), items.count - 1)
        let initialID = items[safeIndex].id
        presentation = PhotoLightboxPresentation(initialSourceID: initialID) {
            AnyView(
                MediaViewer(
                    items: items,
                    initialIndex: safeIndex,
                    onIndexChange: onIndexChange
                )
            )
        }
    }

    func presentCustom<Content: View>(
        initialSourceID: String,
        @ViewBuilder content: @escaping () -> Content
    ) {
        presentation = PhotoLightboxPresentation(initialSourceID: initialSourceID) {
            AnyView(content())
        }
    }

    func requestAnimatedDismiss() {
        guard presentation != nil else { return }
        dismissRequestNonce &+= 1
    }

    func finishDismiss() {
        hiddenSourceID = nil
        presentation = nil
    }
}

extension EnvironmentValues {
    @Entry var photoLightbox: PhotoLightboxCoordinator? = nil
}

// MARK: - Source Frame Registration & Ghost-Free Hiding Modifier

private struct PhotoHeroSourceModifier: ViewModifier {
    let id: String
    let cornerRadius: CGFloat
    let contentMode: ContentMode

    @Environment(\.photoLightbox) private var lightbox
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .opacity(lightbox?.isSourceHidden(id) == true ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                lightbox?.registerSource(
                    id: id,
                    frame: newFrame,
                    cornerRadius: cornerRadius,
                    contentMode: contentMode,
                    token: token
                )
            }
            .onDisappear {
                lightbox?.unregisterSource(id: id, token: token)
            }
    }
}

extension View {
    /// Marks a thumbnail as a hero transition source for the WeChat-style lightbox.
    /// Tracks its live global screen rect without causing scroll invalidations and
    /// hides the tile while it is lifted into the viewer so no duplicate ghost appears.
    func photoHeroSource(
        id: String,
        cornerRadius: CGFloat = 0,
        contentMode: ContentMode = .fill
    ) -> some View {
        modifier(PhotoHeroSourceModifier(id: id, cornerRadius: cornerRadius, contentMode: contentMode))
    }
}

// MARK: - Root Transparent Lightbox Overlay

@MainActor
struct PhotoLightboxOverlay: View {
    let coordinator: PhotoLightboxCoordinator

    var body: some View {
        if let presentation = coordinator.presentation {
            presentation.content()
                .environment(\.photoLightbox, coordinator)
                .id(presentation.id)
                .transition(.identity)
                .accessibilityAddTraits(.isModal)
                .zIndex(900)
        }
    }
}
