import Foundation
import CoreImage

// MARK: - Wallpaper Palette Extraction

func extractWallpaperPalette() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Get current wallpaper image
    guard let wallpaper = getCurrentWallpaper() else {
        return result
    }
    
    // Extract dominant colors using k-means clustering
    let colors = extractDominantColors(from: wallpaper)
    
    // Calculate temperature
    let temperature = calculateTemperature(from: colors)
    
    result["dominantColors"] = colors
    result["colorFrequencies"] = colorFrequencies
    result["temperature"] = temperature
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func getCurrentWallpaper() -> CIImage? {
    // Get the current screen
    guard let screen = NSScreen.main else {
        return nil
    }
    
    // Get the backing store of the screen
    guard let backingCF = screen.backingStore() else {
        return nil
    }
    
    let backing = backingCF as? CGImageSource ?? CGImageSourceCreateWithData(
        CFDataCreate(kCFAllocatorDefault, backingCF.data(), backingCF.length),
        nil
    )
    
    guard let cgImage = CGImageSourceCreateImageAtIndex(backing, 0, nil) else {
        return nil
    }
    
    // Convert to CIImage
    return CIImage(cgImage: cgImage)
}

func extractDominantColors(from image: CIImage) -> [Double] {
    // Sample pixels from the image
    let pixelData = samplePixels(from: image)
    
    // Run k-means clustering with k=8
    let clusterCount = 8
    let colors = kMeansClustering(
        pixels: pixelData,
        clusterCount: clusterCount,
        maxIterations: 50
    )
    
    // Convert to 0.0-1.0 range
    return colors.map { rgb in
        Double(rgb) / 255.0
    }
}

func samplePixels(from image: CIImage) -> [(r: UInt8, g: UInt8, b: UInt8)] {
    let context = CIContext(options: nil)
    
    // Get image bounds
    guard let extent = image.extent, let size = extent.size else {
        return []
    }
    
    // Sample at regular intervals
    let sampleWidth = Int(size.width / 4)
    let sampleHeight = Int(size.height / 4)
    
    var sampledPixels: [(r: UInt8, g: UInt8, b: UInt8)] = []
    
    for y in stride(from: 0, through: sampleHeight, by: sampleHeight / 4) {
        for x in stride(from: 0, through: sampleWidth, by: sampleWidth / 4) {
            let sampleRect = CGRect(
                x: CGFloat(x) * (extent.width / sampleWidth),
                y: CGFloat(y) * (extent.height / sampleHeight),
                width: extent.width / sampleWidth,
                height: extent.height / sampleHeight
            )
            
            // Extract pixel data
            if let buffer = context.createCGImage(
                from: image,
                rect: sampleRect
            ) {
                if let data = CGDataProvider(data: buffer as CFData) {
                    if let cfData = CFDataCreate(kCFAllocatorDefault, data.data(), data.dataLength()) {
                        if let ciImage = CIImage(cvPixelBuffer: CFDataCreate(kCFAllocatorDefault, cfData, cfData.length)) {
                            if let cgImage = context.createCGImage(from: ciImage, rect: sampleRect) {
                                sampledPixels.append(getPixelFromCGImage(cgImage, at: sampleRect))
                            }
                        }
                    }
                }
            }
        }
    }
    
    return sampledPixels
}

func getPixelFromCGImage(_ image: CGImage, at rect: CGRect) -> (r: UInt8, g: UInt8, b: UInt8) {
    let context = CGContext(
        data: nil,
        width: rect.width,
        height: rect.height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
    
    context?.draw(image, in: rect)
    
    guard let data = context?.data else {
        return (128, 128, 128)
    }
    
    let pixelIndex = 0
    let offset = pixelIndex * 3
    
    let r = data[offset]
    let g = data[offset + 1]
    let b = data[offset + 2]
    
    return (r, g, b)
}

func kMeansClustering(pixels: [(r: UInt8, g: UInt8, b: UInt8)], clusterCount: Int, maxIterations: Int) -> [(r: UInt8, g: UInt8, b: UInt8)] {
    guard !pixels.isEmpty else { return [] }
    
    // Initialize centroids randomly
    var centroids = pixels[0...min(clusterCount - 1, pixels.count - 1)]
    
    for _ in 0..<maxIterations {
        // Assign pixels to nearest centroid
        var assignments: [Int] = []
        
        for pixel in pixels {
            let distances = centroids.map { centroid in
                let dr = Double(pixel.r - centroid.r)
                let dg = Double(pixel.g - centroid.g)
                let db = Double(pixel.b - centroid.b)
                return dr * dr + dg * dg + db * db
            }
            
            assignments.append(distances.min() ?? 0)
        }
        
        // Calculate new centroids
        var newCentroids: [(r: UInt8, g: UInt8, b: UInt8)] = []
        
        for i in 0..<clusterCount {
            let assignedPixels = pixels.enumerated().filter { assignments[$0.offset] == i }
            
            if !assignedPixels.isEmpty {
                var rSum: UInt8 = 0, gSum: UInt8 = 0, bSum: UInt8 = 0
                var count = 0
                
                for (_, pixel) in assignedPixels {
                    rSum += pixel.r
                    gSum += pixel.g
                    bSum += pixel.b
                    count += 1
                }
                
                newCentroids.append((
                    r: rSum / UInt8(count),
                    g: gSum / UInt8(count),
                    b: bSum / UInt8(count)
                ))
            } else {
                newCentroids.append(centroids[i])
            }
        }
        
        // Check for convergence
        var converged = true
        
        for i in 0..<clusterCount {
            if centroids[i].r != newCentroids[i].r ||
               centroids[i].g != newCentroids[i].g ||
               centroids[i].b != newCentroids[i].b {
                converged = false
                break
            }
        }
        
        if converged {
            break
        }
        
        centroids = newCentroids
    }
    
    return centroids
}

func calculateTemperature(from colors: [(r: UInt8, g: UInt8, b: UInt8)]) -> String {
    let avgR = colors.map { $0.r }.reduce(0, +) / colors.count
    let avgG = colors.map { $0.g }.reduce(0, +) / colors.count
    let avgB = colors.map { $0.b }.reduce(0, +) / colors.count
    
    // Simple temperature heuristic
    if avgR > avgB + 20 {
        return "warm"
    } else if avgB > avgR + 20 {
        return "cool"
    } else {
        return "neutral"
    }
}

extension Date {
    func toIso8601String() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-ddTHH:mm:ssZ"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: self)
    }
}

// MARK: - Entry Point

if #file != mainFilePath {
    print("WallpaperThemeMonitor running in background")
} else {
    let palette = extractWallpaperPalette()
    print(palette.toJSON())
}
