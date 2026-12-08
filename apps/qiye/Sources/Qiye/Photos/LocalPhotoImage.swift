import SwiftUI
import ImageIO

final class ImageThumbnailCache: @unchecked Sendable {
    static let shared = ImageThumbnailCache()
    private let cache = NSCache<NSString, CGImage>()

    private init() {
        cache.countLimit = 240
    }

    func image(for url: URL, pixelSize: Int) -> CGImage? {
        cache.object(forKey: key(for: url, pixelSize: pixelSize))
    }

    func anyCachedImage(for url: URL, preferredPixelSize: Int) -> CGImage? {
        if let exact = image(for: url, pixelSize: preferredPixelSize) {
            return exact
        }
        for size in [4_096, 1_600, 1_200, 900, 600] where size != preferredPixelSize {
            if let hit = image(for: url, pixelSize: size) {
                return hit
            }
        }
        return nil
    }

    func setImage(_ image: CGImage, for url: URL, pixelSize: Int) {
        cache.setObject(image, forKey: key(for: url, pixelSize: pixelSize))
    }

    /// Decodes a local image file with EXIF orientation applied and downsampled to
    /// `maximumPixelSize` without upscaling smaller originals.
    nonisolated static func decode(_ sourceURL: URL, maximumPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else { return nil }
        return decode(source: source, maximumPixelSize: maximumPixelSize)
    }

    /// Decodes raw image bytes with EXIF orientation applied and downsampled to
    /// `maximumPixelSize` without upscaling smaller originals.
    nonisolated static func decode(data: Data, maximumPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return decode(source: source, maximumPixelSize: maximumPixelSize)
    }

    nonisolated private static func decode(source: CGImageSource, maximumPixelSize: Int) -> CGImage? {
        var targetMaxPixelSize = max(maximumPixelSize, 64)
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let pixelWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let pixelHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue {
            let longestSide = max(pixelWidth, pixelHeight)
            if longestSide > 0 {
                targetMaxPixelSize = min(targetMaxPixelSize, longestSide)
            }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: targetMaxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumbnail
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func key(for url: URL, pixelSize: Int) -> NSString {
        "\(pixelSize):\(url.absoluteString)" as NSString
    }
}

struct LocalPhotoImage: View {
    let url: URL
    var fallbackURL: URL? = nil
    var contentMode: ContentMode = .fill
    var maximumPixelSize = 600
    @State private var image: CGImage?
    @State private var failed = false

    init(
        url: URL,
        fallbackURL: URL? = nil,
        contentMode: ContentMode = .fill,
        maximumPixelSize: Int = 600
    ) {
        self.url = url
        self.fallbackURL = fallbackURL
        self.contentMode = contentMode
        self.maximumPixelSize = maximumPixelSize
        let cached = ImageThumbnailCache.shared.anyCachedImage(for: url, preferredPixelSize: maximumPixelSize)
            ?? fallbackURL.flatMap { ImageThumbnailCache.shared.anyCachedImage(for: $0, preferredPixelSize: maximumPixelSize) }
        _image = State(initialValue: cached)
    }

    private var taskKey: String {
        "\(url.absoluteString)#\(maximumPixelSize)"
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                VStack(spacing: 8) {
                    Image(systemName: "photo.badge.exclamationmark").font(.title2)
                    Text("无法读取本地照片").font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: taskKey) {
            // Check in-memory thumbnail cache first for instant 0ms render
            if let cached = ImageThumbnailCache.shared.image(for: url, pixelSize: maximumPixelSize) {
                image = cached
                failed = false
                return
            }
            if let fallback = fallbackURL,
               let cached = ImageThumbnailCache.shared.image(for: fallback, pixelSize: maximumPixelSize) {
                image = cached
                failed = false
                return
            }
            // Keep any warm cached resolution visible while upgrading pixel size (avoids spinner flash on layout switch).
            if let warm = ImageThumbnailCache.shared.anyCachedImage(for: url, preferredPixelSize: maximumPixelSize)
                ?? fallbackURL.flatMap({ ImageThumbnailCache.shared.anyCachedImage(for: $0, preferredPixelSize: maximumPixelSize) }) {
                image = warm
            } else {
                image = nil
            }
            failed = false
            let sourceURL = url
            let fallback = fallbackURL
            let pixelSize = maximumPixelSize
            let decoded = await Task.detached(priority: .userInitiated) {
                ImageThumbnailCache.decode(sourceURL, maximumPixelSize: pixelSize)
                    ?? fallback.flatMap { ImageThumbnailCache.decode($0, maximumPixelSize: pixelSize) }
            }.value
            guard !Task.isCancelled else { return }
            if let decoded {
                ImageThumbnailCache.shared.setImage(decoded, for: sourceURL, pixelSize: pixelSize)
                image = decoded
                failed = false
            } else {
                image = nil
                failed = true
            }
        }
    }
}
