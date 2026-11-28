import UIKit
import ImageIO

/// Araç listelerindeki küçük resimler: küçültülerek çözülür ve sınırlı önbellekte tutulur.
/// Tam boy resim belleğe hiç açılmaz.
enum ThumbCache {
    private static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 12 * 1024 * 1024
        return c
    }()

    static func clear() { cache.removeAllObjects() }

    static func load(_ url: URL, maxPixel: CGFloat = 160, completion: @escaping (UIImage) -> Void) {
        if let img = cache.object(forKey: url as NSURL) { completion(img); return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let img = downsample(data, maxPixel: maxPixel) else { return }
            let cost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
            cache.setObject(img, forKey: url as NSURL, cost: cost)
            DispatchQueue.main.async { completion(img) }
        }.resume()
    }

    private static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
