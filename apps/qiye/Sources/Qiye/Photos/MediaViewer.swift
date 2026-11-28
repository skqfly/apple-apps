import SwiftUI
import Photos
import UIKit

struct MediaViewerItem: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    var previewURL: URL? = nil
}

/// Present in a fullScreenCover. Supports pinch/double-tap zoom, vertical drag dismiss,
/// single-tap immersive chrome toggle, and a bottom thumbnail scrubber strip.
@MainActor
struct MediaViewer: View {
    let items: [MediaViewerItem]
    let actions: AnyView?
    let allowsDismissal: Bool
    var onIndexChange: ((Int) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.usesCollectionZoom) private var usesNativeZoom
    @State private var index: Int
    @State private var zoom: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1
    @GestureState private var isDragging = false
    @State private var pan: CGSize = .zero
    @State private var panOrigin: CGSize = .zero
    @State private var pageOffset: CGFloat = 0
    @State private var dismissOffset: CGFloat = 0
    @State private var dragAxis: DragAxis?
    @State private var showsChrome = true
    @State private var isSaving = false
    @State private var feedback: String?
    @State private var showsFeedback = false
    @State private var share: ShareAsset?
    @State private var isPreparingShare = false
    @State private var shareTask: Task<Void, Never>?

    init(items: [MediaViewerItem], initialIndex: Int = 0, actions: AnyView? = nil,
         allowsDismissal: Bool = true, onIndexChange: ((Int) -> Void)? = nil) {
        self.items = items
        self.actions = actions
        self.allowsDismissal = allowsDismissal
        self.onIndexChange = onIndexChange
        _index = State(initialValue: min(max(initialIndex, 0), max(items.count - 1, 0)))
    }

    private enum DragAxis { case horizontal, vertical, pan, ignored }
    private struct ShareAsset: Identifiable {
        let url: URL
        var id: URL { url }
    }
    private var current: MediaViewerItem? { items.indices.contains(index) ? offlineItem(items[index]) : nil }
    private var effectiveZoom: CGFloat { min(max(zoom * magnification, 1), 5) }
    private var chromeOpacity: Double {
        guard showsChrome else { return 0 }
        return Double(max(0, 1 - dismissOffset / 180))
    }
    private var nearbyItems: [MediaViewerItem] {
        items.enumerated().filter { abs($0.offset - index) <= 1 }.map(\.element)
    }

    private func offlineItem(_ item: MediaViewerItem) -> MediaViewerItem {
        let preview = item.previewURL.map { offlineWebsite?.imageURL(for: $0) ?? WebsiteMedia.currentURL($0) }
        let original = offlineWebsite?.imageURL(for: item.url) ?? WebsiteMedia.currentURL(item.url)
        return MediaViewerItem(id: item.id, url: original, previewURL: preview)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if current != nil {
                    imagePages(size: geometry.size)
                        .simultaneousGesture(dragGesture(size: geometry.size))
                        .simultaneousGesture(magnifyGesture)
                        .onTapGesture(count: 2, perform: toggleZoom)
                        .onTapGesture {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                showsChrome.toggle()
                            }
                        }
                        .accessibilityLabel("照片，第 \(index + 1) 张，共 \(items.count) 张")
                        .accessibilityHint("单击隐藏或显示工具栏，左右滑动切换，双击缩放，向下滑动关闭")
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
            .background { Color.black.ignoresSafeArea() }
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
                .opacity(chromeOpacity)
                .allowsHitTesting(showsChrome)
                .accessibilityIdentifier("media-viewer-close")
                .padding(20)
            }
            .overlay(alignment: .top) {
                if items.count > 1 {
                    Text("\(index + 1) / \(items.count)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.28), in: Capsule())
                        .padding(.top, 30)
                        .opacity(chromeOpacity)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                bottomBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 18)
                    .opacity(chromeOpacity)
                    .allowsHitTesting(showsChrome)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-viewer")
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .interactiveDismissDisabled(!allowsDismissal || effectiveZoom > 1)
        .alert("照片", isPresented: $showsFeedback) {
            Button("好", role: .cancel) { }
        } message: { Text(feedback ?? "") }
        .sheet(item: $share) { asset in
            MediaShareSheet(url: asset.url)
        }
        .onChange(of: index) { _, value in onIndexChange?(value) }
        .onChange(of: isDragging) { _, active in
            guard !active, dragAxis != nil else { return }
            dragAxis = nil
            animate {
                pageOffset = 0
                dismissOffset = 0
            }
        }
        .onDisappear { shareTask?.cancel() }
    }

    private func imagePages(size: CGSize) -> some View {
        ZStack {
            ForEach(nearbyItems) { item in
                let position = items.firstIndex(where: { $0.id == item.id }) ?? index
                MediaViewerImage(item: offlineItem(item))
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(position == index ? effectiveZoom : 1)
                    .offset(position == index ? pan : .zero)
                    .offset(x: CGFloat(position - index) * size.width + pageOffset)
                    .accessibilityHidden(position != index)
            }
        }
        .offset(y: dismissOffset)
        .scaleEffect(1 - min(dismissOffset / max(size.height, 1), 0.2))
        .opacity(1 - min(dismissOffset / max(size.height, 1), 0.5))
        .frame(width: size.width, height: size.height)
        .contentShape(.rect)
        .clipped()
    }

    private var bottomBar: some View {
        HStack(alignment: .center, spacing: 12) {
            if items.count > 1 {
                thumbnailStrip
            } else {
                Spacer(minLength: 0)
            }
            controls
        }
    }

    private var thumbnailStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { offset, rawItem in
                        let resolved = offlineItem(rawItem)
                        let active = offset == index
                        Button {
                            Haptics.selection()
                            animate {
                                index = offset
                                pageOffset = 0
                                dismissOffset = 0
                                resetZoom()
                            }
                        } label: {
                            thumbnailCell(for: resolved, isActive: active)
                        }
                        .buttonStyle(.plain)
                        .id(rawItem.id)
                        .accessibilityLabel("切换到第 \(offset + 1) 张")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
            .frame(maxWidth: .infinity, maxHeight: 48)
            .liquidGlassCapsule(interactive: false)
            .onChange(of: index, initial: true) { _, currentIdx in
                guard items.indices.contains(currentIdx) else { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                    proxy.scrollTo(items[currentIdx].id, anchor: .center)
                }
            }
        }
    }

    private func thumbnailCell(for item: MediaViewerItem, isActive: Bool) -> some View {
        let thumbURL = item.previewURL ?? item.url
        return Group {
            if thumbURL.isFileURL {
                LocalPhotoImage(url: thumbURL, maximumPixelSize: 160)
            } else {
                AsyncImage(url: thumbURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.14)
                    }
                }
            }
        }
        .frame(width: isActive ? 32 : 26, height: 36)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.white.opacity(isActive ? 0.95 : 0.18), lineWidth: isActive ? 1.5 : 0.6)
        }
        .opacity(isActive ? 1.0 : 0.62)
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
            .disabled(current == nil || isSaving)
            .accessibilityLabel("保存到系统相册")

            if let actions { actions }
        }
        .buttonStyle(CollectionPressStyle())
        .foregroundStyle(.white)
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .updating($magnification) { value, state, _ in state = value.magnification }
            .onEnded { value in
                zoom = min(max(zoom * value.magnification, 1), 5)
                if zoom <= 1 { resetZoom() }
                pageOffset = 0
                dismissOffset = 0
                dragAxis = nil
            }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($isDragging) { _, active, _ in active = true }
            .onChanged { value in
                guard magnification == 1 else { return }
                if dragAxis == nil {
                    if zoom > 1 {
                        dragAxis = .pan
                        panOrigin = pan
                    } else {
                        let translation = value.translation
                        guard abs(translation.width) + abs(translation.height) >= 16 else { return }
                        if abs(translation.width) > abs(translation.height) * 1.2 { dragAxis = .horizontal }
                        else if allowsDismissal { dragAxis = .vertical }
                        else { dragAxis = .ignored }
                    }
                }
                switch dragAxis {
                case .pan:
                    pan = CGSize(
                        width: clamped(panOrigin.width + value.translation.width, limit: size.width * (zoom - 1) / 2),
                        height: clamped(panOrigin.height + value.translation.height, limit: size.height * (zoom - 1) / 2)
                    )
                case .horizontal:
                    let atEdge = (index == 0 && value.translation.width > 0) || (index == items.count - 1 && value.translation.width < 0)
                    pageOffset = value.translation.width * (atEdge ? 0.25 : 1)
                case .vertical: dismissOffset = max(value.translation.height, 0)
                case .ignored, nil: break
                }
            }
            .onEnded { value in
                defer { dragAxis = nil }
                switch dragAxis {
                case .vertical:
                    if value.translation.height > 110 || (value.translation.height > 35 && value.predictedEndTranslation.height > 260) {
                        dismiss()
                    } else { animate { dismissOffset = 0 } }
                case .horizontal:
                    let distance = value.translation.width
                    let predicted = value.predictedEndTranslation.width
                    if abs(distance) > min(size.width * 0.22, 90) || abs(predicted) > size.width * 0.45 {
                        turnPage(by: distance < 0 ? 1 : -1)
                    } else { animate { pageOffset = 0 } }
                case .pan, .ignored, nil: break
                }
            }
    }

    private func clamped(_ value: CGFloat, limit: CGFloat) -> CGFloat { min(max(value, -limit), limit) }

    private func turnPage(by delta: Int) {
        let next = min(max(index + delta, 0), max(items.count - 1, 0))
        animate {
            index = next
            pageOffset = 0
            dismissOffset = 0
            resetZoom()
        }
    }

    private func toggleZoom() {
        animate {
            if zoom > 1 { resetZoom() } else { zoom = 2.5 }
        }
    }

    private func resetZoom() {
        zoom = 1
        pan = .zero
        panOrigin = .zero
    }

    private func animate(_ changes: () -> Void) {
        withAnimation(reduceMotion ? nil : CollectionStyle.spring, changes)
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
            report("已保存到系统相册。")
        } catch is CancellationError {
        } catch { report("保存失败：\(error.localizedDescription)") }
    }

    private func prepareShare() {
        guard let item = current, !isPreparingShare else { return }
        isPreparingShare = true
        shareTask = Task {
            defer { isPreparingShare = false }
            do {
                let file = try await Self.localFile(for: item)
                try Task.checkCancellation()
                share = ShareAsset(url: file)
            } catch is CancellationError {
            } catch { report("无法准备分享：\(error.localizedDescription)") }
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

@MainActor
private struct MediaViewerImage: View {
    let item: MediaViewerItem
    @State private var retry = 0

    var body: some View {
        if item.url.isFileURL {
            LocalPhotoImage(url: item.url, contentMode: .fit, maximumPixelSize: 4_096)
        } else {
            AsyncImage(url: item.url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit()
                case .empty:
                    ZStack {
                        preview
                        ProgressView().tint(.white)
                    }
                case .failure:
                    ZStack {
                        preview.opacity(0.4)
                        VStack(spacing: 12) {
                            Label("照片加载失败", systemImage: "wifi.exclamationmark")
                            Button("重试") { retry += 1 }.contentActionStyle()
                        }
                        .foregroundStyle(.white)
                    }
                @unknown default: ProgressView().tint(.white)
                }
            }
            .id(retry)
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let preview = item.previewURL, preview != item.url {
            if preview.isFileURL {
                LocalPhotoImage(url: preview, contentMode: .fit)
            } else {
                AsyncImage(url: preview) { image in image.resizable().scaledToFit() } placeholder: { Color.clear }
            }
        } else { Color.clear }
    }
}

private struct MediaShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
