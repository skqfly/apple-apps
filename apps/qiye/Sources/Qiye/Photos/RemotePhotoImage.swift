import SwiftUI
import UIKit

/// Memory-bounded, thread-safe image cache shared across Photos, Talks, Blog,
/// and `MediaViewer` so tapped thumbnails transition straight into the fullscreen
/// zoom canvas without a black flash.
final class RemoteImageCache: @unchecked Sendable {
    static let shared = RemoteImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    private var inFlight: [String: Task<UIImage, Error>] = [:]

    private init() {
        cache.countLimit = 140
        cache.totalCostLimit = 112 * 1024 * 1024
    }

    func image(for url: URL, maximumPixelSize: Int) -> UIImage? {
        let resolved = WebsiteMedia.currentURL(url)
        return cache.object(forKey: key(for: resolved, maximumPixelSize: maximumPixelSize))
    }

    func anyCachedImage(for url: URL, preferredPixelSize: Int) -> UIImage? {
        let resolved = WebsiteMedia.currentURL(url)
        if let exact = cache.object(forKey: key(for: resolved, maximumPixelSize: preferredPixelSize)) {
            return exact
        }
        for size in [4_096, 2_048, 1_600, 1_200, 900, 600] where size != preferredPixelSize {
            if let hit = cache.object(forKey: key(for: resolved, maximumPixelSize: size)) {
                return hit
            }
        }
        if resolved.isFileURL,
           let cg = ImageThumbnailCache.shared.anyCachedImage(for: resolved, preferredPixelSize: preferredPixelSize) {
            return UIImage(cgImage: cg)
        }
        return nil
    }

    func setImage(_ image: UIImage, for url: URL, maximumPixelSize: Int) {
        let resolved = WebsiteMedia.currentURL(url)
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let cost = max(Int(pixelWidth * pixelHeight * 4), 1)
        cache.setObject(image, forKey: key(for: resolved, maximumPixelSize: maximumPixelSize), cost: cost)
    }

    func loadImage(from url: URL, maximumPixelSize: Int = 1_600) async throws -> UIImage {
        let resolved = WebsiteMedia.currentURL(url)
        if let cached = image(for: resolved, maximumPixelSize: maximumPixelSize) {
            return cached
        }

        let cacheKey = "\(maximumPixelSize):\(resolved.absoluteString)"
        let sharedTask: Task<UIImage, Error> = lock.withLock {
            if let existing = inFlight[cacheKey] {
                return existing
            }
            let created = Task.detached(priority: .userInitiated) { [self] () throws -> UIImage in
                defer {
                    self.lock.withLock {
                        _ = self.inFlight.removeValue(forKey: cacheKey)
                    }
                }
                if resolved.isFileURL {
                    let cg: CGImage?
                    if let cachedCG = ImageThumbnailCache.shared.image(for: resolved, pixelSize: maximumPixelSize) {
                        cg = cachedCG
                    } else {
                        cg = ImageThumbnailCache.decode(resolved, maximumPixelSize: maximumPixelSize)
                        if let cg {
                            ImageThumbnailCache.shared.setImage(cg, for: resolved, pixelSize: maximumPixelSize)
                        }
                    }
                    guard let cg else { throw URLError(.cannotDecodeContentData) }
                    let raw = UIImage(cgImage: cg)
                    let prepared = raw.preparingForDisplay() ?? raw
                    self.setImage(prepared, for: resolved, maximumPixelSize: maximumPixelSize)
                    return prepared
                }

                var request = URLRequest(url: resolved)
                request.cachePolicy = .returnCacheDataElseLoad
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                let decoded: UIImage?
                if let cg = ImageThumbnailCache.decode(data: data, maximumPixelSize: maximumPixelSize) {
                    let raw = UIImage(cgImage: cg)
                    decoded = raw.preparingForDisplay() ?? raw
                } else if let raw = UIImage(data: data) {
                    decoded = raw.preparingForDisplay() ?? raw
                } else {
                    decoded = nil
                }
                guard let decoded else { throw URLError(.cannotDecodeContentData) }
                self.setImage(decoded, for: resolved, maximumPixelSize: maximumPixelSize)
                return decoded
            }
            inFlight[cacheKey] = created
            return created
        }

        let result = try await sharedTask.value
        try Task.checkCancellation()
        return result
    }

    private func key(for url: URL, maximumPixelSize: Int) -> NSString {
        "\(maximumPixelSize):\(url.absoluteString)" as NSString
    }
}

@MainActor
struct RemotePhotoImage: View {
    let url: URL
    var contentMode: ContentMode = .fill
    var allowsRetry = true
    var bundledPreviewID: String?
    var prefersBundledPreview = false
    var maximumPixelSize = 1_600

    @Environment(\.offlineWebsite) private var offlineWebsite
    @Environment(\.localMediaResolver) private var localMediaResolver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedImage: UIImage?
    @State private var loadedURL: URL?
    @State private var failed = false
    @State private var attempt = 0

    init(
        url: URL,
        contentMode: ContentMode = .fill,
        allowsRetry: Bool = true,
        bundledPreviewID: String? = nil,
        prefersBundledPreview: Bool = false,
        maximumPixelSize: Int = 1_600
    ) {
        self.url = url
        self.contentMode = contentMode
        self.allowsRetry = allowsRetry
        self.bundledPreviewID = bundledPreviewID
        self.prefersBundledPreview = prefersBundledPreview
        self.maximumPixelSize = maximumPixelSize
        let resolved = WebsiteMedia.currentURL(url)
        let cached = RemoteImageCache.shared.anyCachedImage(for: resolved, preferredPixelSize: maximumPixelSize)
        _loadedImage = State(initialValue: cached)
        _loadedURL = State(initialValue: cached != nil ? resolved : nil)
    }

    private var bundledURL: URL? {
        guard let bundledPreviewID else { return nil }
        return Bundle.main.url(forResource: bundledPreviewID, withExtension: "jpg", subdirectory: "PhotoPreviews")
            ?? Bundle.main.url(forResource: bundledPreviewID, withExtension: "jpg")
    }

    private var loadTaskID: String {
        "\(WebsiteMedia.currentURL(url).absoluteString)#\(maximumPixelSize)#\(attempt)"
    }

    var body: some View {
        if let local = localMediaResolver(url) ?? offlineWebsite?.imageURL(for: url) {
            LocalPhotoImage(url: local, contentMode: contentMode, maximumPixelSize: maximumPixelSize)
        } else if prefersBundledPreview, let bundledURL {
            LocalPhotoImage(url: bundledURL, contentMode: contentMode, maximumPixelSize: maximumPixelSize)
        } else {
            remoteImage
        }
    }

    private var remoteImage: some View {
        Group {
            if let loadedImage {
                Image(uiImage: loadedImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                if let bundledURL {
                    LocalPhotoImage(url: bundledURL, contentMode: contentMode, maximumPixelSize: 1_600)
                        .overlay(alignment: .bottom) {
                            if allowsRetry {
                                Button("正在显示预览，重试原图", systemImage: "arrow.clockwise") {
                                    failed = false
                                    attempt += 1
                                }
                                .font(.caption)
                                .contentActionStyle(.prominent, size: .large)
                                .padding()
                            }
                        }
                } else {
                    failurePlaceholder
                }
            } else {
                if let bundledURL {
                    LocalPhotoImage(url: bundledURL, contentMode: contentMode, maximumPixelSize: 1_600)
                        .overlay(alignment: .bottomTrailing) {
                            ProgressView().padding()
                        }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task(id: loadTaskID) {
            let resolved = WebsiteMedia.currentURL(url)
            if let exact = RemoteImageCache.shared.image(for: resolved, maximumPixelSize: maximumPixelSize) {
                loadedImage = exact
                loadedURL = resolved
                failed = false
                return
            }
            if loadedURL != resolved {
                let warm = RemoteImageCache.shared.anyCachedImage(for: resolved, preferredPixelSize: maximumPixelSize)
                loadedImage = warm
                loadedURL = warm != nil ? resolved : nil
            }
            failed = false
            let startedAt = ContinuousClock.now
            do {
                let image = try await RemoteImageCache.shared.loadImage(from: resolved, maximumPixelSize: maximumPixelSize)
                guard !Task.isCancelled else { return }
                let elapsed = ContinuousClock.now - startedAt
                if reduceMotion || loadedImage != nil || elapsed < .milliseconds(45) {
                    loadedImage = image
                    loadedURL = resolved
                } else {
                    withAnimation(.easeOut(duration: 0.14)) {
                        loadedImage = image
                        loadedURL = resolved
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                if loadedImage == nil {
                    failed = true
                }
            }
        }
    }

    private var failurePlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.badge.exclamationmark").font(.title2)
            Text("图像加载失败").font(.caption)
            if allowsRetry {
                Button("重新加载") {
                    failed = false
                    attempt += 1
                }
                .font(.caption)
                .contentActionStyle()
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
