import SwiftUI
import UIKit
import ImageIO
import CryptoKit

/// Loads avatars, custom emoji and file thumbnails.
/// - memory cache of decoded, downsampled bitmaps (keyed by URL + pixel size)
/// - disk cache of the original bytes (Caches/relay-images, trimmed to ~120 MB)
/// - one download per URL no matter how many views ask for it
/// - decoding and downsampling off the main thread, at the size the image is shown at
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    /// Set by the store; added as a Bearer header for files.slack.com (private files).
    var token: String?
    /// Captured on the main thread at launch.
    var scale: CGFloat = 2

    private let memory: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()
    private let lock = NSLock()
    private var inflight: [String: Task<Data?, Never>] = [:]
    private let session: URLSession
    private let diskDir: URL

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 30
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = nil   // our own disk cache is cheaper to look up
        session = URLSession(configuration: cfg)
        diskDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("relay-images", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
        DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + 8) { [diskDir] in
            ImagePipeline.trimDisk(diskDir, limit: 120 * 1024 * 1024)
        }
    }

    private func memoryKey(_ url: URL, _ points: CGFloat) -> NSString {
        "\(url.absoluteString)@\(Int(points * scale))" as NSString
    }

    /// Synchronous memory lookup, for drawing without a placeholder flash.
    func cached(_ url: URL, points: CGFloat) -> UIImage? {
        memory.object(forKey: memoryKey(url, points))
    }

    /// Bitmap no larger than `points` (longest side) at screen scale.
    func image(_ url: URL, points: CGFloat) async -> UIImage? {
        let key = memoryKey(url, points)
        if let hit = memory.object(forKey: key) { return hit }
        guard let data = await bytes(url) else { return nil }
        let scale = self.scale
        let maxPixel = points * scale
        let img = await Task.detached(priority: .utility) {
            ImagePipeline.downsample(data, maxPixel: maxPixel, scale: scale)
        }.value
        if let img {
            let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
            memory.setObject(img, forKey: key, cost: cost)
        }
        return img
    }

    /// Original bytes: disk cache, else one shared download.
    func bytes(_ url: URL) async -> Data? {
        let id = url.absoluteString
        let task: Task<Data?, Never> = locked {
            if let running = inflight[id] { return running }
            let file = diskDir.appendingPathComponent(ImagePipeline.hash(id))
            let session = self.session
            let token = self.token
            let t = Task.detached(priority: .utility) { () -> Data? in
                if let data = try? Data(contentsOf: file) { return data }
                var req = URLRequest(url: url)
                if let token, url.host?.hasSuffix("slack.com") == true {
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
                guard let result = try? await session.data(for: req) else { return nil }
                let (data, resp) = result
                guard (resp as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
                try? data.write(to: file, options: .atomic)
                return data
            }
            inflight[id] = t
            return t
        }
        let data = await task.value
        locked { inflight[id] = nil }
        return data
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func clearMemory() { memory.removeAllObjects() }

    // MARK: Helpers

    static func downsample(_ data: Data, maxPixel: CGFloat, scale: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        let opts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixel))
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }

    static func hash(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private static func trimDisk(_ dir: URL, limit: Int) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentAccessDateKey, .totalFileAllocatedSizeKey]
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
        var entries: [(URL, Date, Int)] = files.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, v.contentAccessDate ?? .distantPast, v.totalFileAllocatedSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        guard total > limit else { return }
        entries.sort { $0.1 < $1.1 }
        for (url, _, size) in entries where total > limit * 3 / 4 {
            try? fm.removeItem(at: url)
            total -= size
        }
    }
}

/// Image view backed by `ImagePipeline`. Shows `placeholder` until the bitmap is ready.
struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    let points: CGFloat
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var loaded: (URL, UIImage)?

    var body: some View {
        Group {
            if let image = current {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url, current == nil else { return }
            if let img = await ImagePipeline.shared.image(url, points: points), !Task.isCancelled {
                loaded = (url, img)
            }
        }
    }

    private var current: UIImage? {
        guard let url else { return nil }
        if let loaded, loaded.0 == url { return loaded.1 }
        return ImagePipeline.shared.cached(url, points: points)
    }
}
