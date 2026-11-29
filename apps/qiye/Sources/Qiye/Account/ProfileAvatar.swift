import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Renders the user's actual GitHub avatar as a crisp circular `@3x` `UIImage` inside
/// the iOS 26 / 27 navigation bar button once signed in, with disk + memory caching so
/// it displays immediately across launches without square overflow or nested rings.
struct ProfileAvatar: View {
    let isSignedIn: Bool
    let avatarURL: URL?
    @State private var renderedAvatar: UIImage?

    private let pointSize: CGFloat = 28

    var body: some View {
        Group {
            if isSignedIn, let renderedAvatar {
                Image(uiImage: renderedAvatar)
                    .renderingMode(.original)
                    .accessibilityLabel("个人中心（已登录）")
            } else {
                ToolbarActionIcon("个人中心", systemImage: "person.crop.circle")
            }
        }
        .task(id: avatarTaskKey) {
            guard isSignedIn, let avatarURL else {
                renderedAvatar = nil
                return
            }
            if let cached = AvatarImageStore.shared.cachedCircularImage(for: avatarURL, pointSize: pointSize) {
                renderedAvatar = cached
            }
            if let fresh = await AvatarImageStore.shared.loadCircularImage(from: avatarURL, pointSize: pointSize) {
                renderedAvatar = fresh
            }
        }
    }

    private var avatarTaskKey: String {
        isSignedIn ? (avatarURL?.absoluteString ?? "signed-in") : "signed-out"
    }
}

final class AvatarImageStore: @unchecked Sendable {
    static let shared = AvatarImageStore()
    private let memory = NSCache<NSString, UIImage>()
    private let cacheFolder: URL

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheFolder = caches.appendingPathComponent("GitHubAvatars", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
    }

    func cachedCircularImage(for url: URL, pointSize: CGFloat) -> UIImage? {
        let key = cacheKey(for: url)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        let file = cacheFolder.appendingPathComponent(key)
        guard let data = try? Data(contentsOf: file),
              let raw = UIImage(data: data) else { return nil }
        let circle = Self.makeCircularAvatar(from: raw, pointSize: pointSize)
        memory.setObject(circle, forKey: key as NSString)
        return circle
    }

    func loadCircularImage(from url: URL, pointSize: CGFloat) async -> UIImage? {
        let key = cacheKey(for: url)
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let raw = UIImage(data: data) else {
                return cachedCircularImage(for: url, pointSize: pointSize)
            }
            let file = cacheFolder.appendingPathComponent(key)
            try? data.write(to: file, options: .atomic)
            let circle = Self.makeCircularAvatar(from: raw, pointSize: pointSize)
            memory.setObject(circle, forKey: key as NSString)
            return circle
        } catch {
            return cachedCircularImage(for: url, pointSize: pointSize)
        }
    }

    private func cacheKey(for url: URL) -> String {
        let safe = url.absoluteString.unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0) ? String($0) : "_"
        }.joined()
        return String(safe.suffix(96)) + ".dat"
    }

    private static func makeCircularAvatar(from source: UIImage, pointSize: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false
        let size = CGSize(width: pointSize, height: pointSize)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let rendered = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            UIBezierPath(ovalIn: rect).addClip()
            let srcSize = source.size
            let scale = max(size.width / max(srcSize.width, 1), size.height / max(srcSize.height, 1))
            let drawW = srcSize.width * scale
            let drawH = srcSize.height * scale
            let drawRect = CGRect(
                x: (size.width - drawW) / 2,
                y: (size.height - drawH) / 2,
                width: drawW,
                height: drawH
            )
            source.draw(in: drawRect)

            let stroke = UIBezierPath(ovalIn: rect.insetBy(dx: 0.4, dy: 0.4))
            stroke.lineWidth = 0.8
            UIColor.white.withAlphaComponent(0.28).setStroke()
            stroke.stroke()
        }
        return rendered.withRenderingMode(.alwaysOriginal)
    }
}
