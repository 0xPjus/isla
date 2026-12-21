import AppKit
import SwiftUI
import CoreGraphics
import ImageIO

/// Decodes artwork and picks an accent color from it, like the iPhone's Dynamic Island.
enum ArtworkColor {
    /// Decodes image data into a CGImage no larger than 600 px (album art is often huge).
    static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func image(from cgImage: CGImage) -> NSImage {
        NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    /// A bright, saturated color taken from the artwork, readable on black.
    static func accent(for image: CGImage) -> Color? {
        let width = 16
        let height = 16
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let raw = context.data else { return nil }
        let pixels = raw.bindMemory(to: UInt8.self, capacity: width * height * 4)

        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var totalWeight = 0.0
        for index in 0..<(width * height) {
            let r = Double(pixels[index * 4]) / 255
            let g = Double(pixels[index * 4 + 1]) / 255
            let b = Double(pixels[index * 4 + 2]) / 255
            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            // Favor colorful, bright pixels over black, white and gray ones.
            let weight = 0.15 + saturation * saturation * maxC * 3
            red += r * weight
            green += g * weight
            blue += b * weight
            totalWeight += weight
        }
        guard totalWeight > 0 else { return nil }

        let hsb = rgbToHSB(red / totalWeight, green / totalWeight, blue / totalWeight)
        if hsb.saturation < 0.12 {
            // Black and white artwork: use a soft white.
            return Color(white: 0.85)
        }
        let saturation = min(max(hsb.saturation * 1.15, 0.3), 0.85)
        let brightness = max(hsb.brightness, 0.8)
        return Color(hue: hsb.hue, saturation: saturation, brightness: brightness)
    }

    private static func rgbToHSB(_ r: Double, _ g: Double, _ b: Double) -> (hue: Double, saturation: Double, brightness: Double) {
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC
        var hue = 0.0
        if delta > 0 {
            if maxC == r {
                hue = (g - b) / delta
                if hue < 0 { hue += 6 }
            } else if maxC == g {
                hue = (b - r) / delta + 2
            } else {
                hue = (r - g) / delta + 4
            }
            hue /= 6
        }
        let saturation = maxC > 0 ? delta / maxC : 0
        return (hue, saturation, maxC)
    }
}
