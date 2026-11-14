import AppKit
import ImageIO

struct WallpaperPalette: Codable {
    let ink: String
    let paper: String
    let paper2: String
    let white: String
}

/// Extracts a dashboard color palette from the current desktop wallpaper.
/// Downsampling the wallpaper to a few dozen pixels and running a tiny
/// k-means gives dominant + vibrant colors, which are then mapped onto the
/// dashboard's four palette variables (always in a dark, high-contrast form).
final class WallpaperTheme {
    private struct RGB { var r: Double = 0; var g: Double = 0; var b: Double = 0 }
    private struct Cluster { var r: Double = 0; var g: Double = 0; var b: Double = 0; var n: Double = 0 }

    private var cache: (url: URL, palette: WallpaperPalette)?

    /// Used when the wallpaper can't be read (solid-color wallpapers,
    /// missing file, …): a deep navy/violet palette.
    static let fallback = WallpaperPalette(
        ink: "#f4ecff", paper: "#241145", paper2: "#0d0722", white: "#33205e"
    )

    func palette() -> WallpaperPalette {
        guard
            let screen = NSScreen.main ?? NSScreen.screens.first,
            let url = NSWorkspace.shared.desktopImageURL(for: screen)
        else { return Self.fallback }

        if let cached = cache, cached.url == url { return cached.palette }

        guard let extracted = extract(from: url) else { return Self.fallback }
        cache = (url, extracted)
        return extracted
    }

    // MARK: - Extraction

    private func extract(from url: URL) -> WallpaperPalette? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 40
        ] as CFDictionary

        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return nil }

        let width = max(1, image.width)
        let height = max(1, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        guard
            let context = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }

        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var samples: [RGB] = []
        samples.reserveCapacity(width * height)
        var i = 0
        while i < pixels.count {
            if pixels[i + 3] >= 40 {
                samples.append(RGB(r: Double(pixels[i]), g: Double(pixels[i + 1]), b: Double(pixels[i + 2])))
            }
            i += 4
        }
        guard !samples.isEmpty else { return nil }

        // k-means, k = 5, a handful of iterations — plenty for a 40px thumbnail.
        var seeds: [RGB] = (0..<5).map { index in
            samples[min(samples.count - 1, Int((Double(index) + 0.5) / 5 * Double(samples.count)))]
        }
        var clusters = [Cluster](repeating: Cluster(), count: 5)

        for _ in 0..<8 {
            var sums = [Cluster](repeating: Cluster(), count: 5)
            for sample in samples {
                var best = 0
                var bestDistance = Double.infinity
                for (ci, seed) in seeds.enumerated() {
                    let dr = sample.r - seed.r
                    let dg = sample.g - seed.g
                    let db = sample.b - seed.b
                    let d = dr * dr + dg * dg + db * db
                    if d < bestDistance { bestDistance = d; best = ci }
                }
                sums[best].r += sample.r
                sums[best].g += sample.g
                sums[best].b += sample.b
                sums[best].n += 1
            }
            for ci in 0..<5 where sums[ci].n > 0 {
                let mean = RGB(
                    r: sums[ci].r / sums[ci].n,
                    g: sums[ci].g / sums[ci].n,
                    b: sums[ci].b / sums[ci].n
                )
                seeds[ci] = mean
                clusters[ci] = Cluster(r: mean.r, g: mean.g, b: mean.b, n: sums[ci].n)
            }
        }

        let total = Double(samples.count)
        let significant = clusters.filter { $0.n > total * 0.04 }
        guard !significant.isEmpty else { return nil }

        // The darkest significant cluster becomes the background family. For
        // the accent tint, prefer a saturated cluster that also covers a lot
        // of the wallpaper, so the dashboard hue matches the dominant mood.
        let background = significant.min { lum($0) < lum($1) } ?? significant[0]
        let vibrant = significant
            .filter { sat($0) >= 0.30 }
            .max { $0.n < $1.n }
            ?? significant.max { sat($0) < sat($1) }
            ?? background

        let paper2 = scaled(background, targetLum: 0.11, satMul: 0.75)
        let paper = scaled(background, targetLum: 0.17, satMul: 0.70)
        let white = scaled(background, targetLum: 0.26, satMul: 0.60)
        let ink = sat(vibrant) >= 0.15
            ? scaled(vibrant, targetLum: 0.87, satMul: 0.42)
            : scaled(background, targetLum: 0.86, satMul: 0.30)

        return WallpaperPalette(
            ink: hex(ink),
            paper: hex(paper),
            paper2: hex(paper2),
            white: hex(white)
        )
    }

    // MARK: - Color math

    private func lum(_ c: Cluster) -> Double {
        (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) / 255
    }

    private func sat(_ c: Cluster) -> Double {
        let mx = max(c.r, max(c.g, c.b))
        let mn = min(c.r, min(c.g, c.b))
        return mx > 0 ? (mx - mn) / mx : 0
    }

    /// Rescales a cluster color to a target luminance while keeping its hue,
    /// then pulls it toward neutral by (1 - satMul).
    private func scaled(_ c: Cluster, targetLum: Double, satMul: Double) -> RGB {
        let l = max(lum(c), 0.02)
        let f = min(max(targetLum / l, 0.2), 5)

        var r = c.r * f
        var g = c.g * f
        var b = c.b * f

        let gray = targetLum * 255
        r = r * satMul + gray * (1 - satMul)
        g = g * satMul + gray * (1 - satMul)
        b = b * satMul + gray * (1 - satMul)

        return RGB(
            r: min(255, max(0, r)),
            g: min(255, max(0, g)),
            b: min(255, max(0, b))
        )
    }

    private func hex(_ c: RGB) -> String {
        String(format: "#%02x%02x%02x", Int(c.r.rounded()), Int(c.g.rounded()), Int(c.b.rounded()))
    }
}
