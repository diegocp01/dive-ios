import Foundation
import ImageIO
import CoreGraphics
import StardiveProtocol

/// Inspired by Mobile Dive's ScreenPatch. Compare small luminance blocks in memory.
/// A difference is evidence of movement, never proof that the requested task succeeded.
enum ScreenChange {
    case unknown, unchanged, changed
    private static let columns = 80, rows = 160

    static func compare(_ old: Observation, _ new: Observation) -> Self {
        guard old.width == new.width, old.height == new.height,
              old.appBundleID == new.appBundleID else { return .changed }
        guard let a = sample(old.jpeg), let b = sample(new.jpeg) else { return .unknown }
        // Ignore the status area and Home indicator. Reject isolated sensor/compression noise.
        var count = 0
        for y in 12..<(rows-5) {
            var run = 0
            for x in 0..<columns {
                let i = y * columns + x
                if abs(Int(a[i]) - Int(b[i])) >= 32 {
                    count += 1
                    run += 1
                    if count >= 18 || run >= 4 { return .changed }
                } else { run = 0 }
            }
        }
        return .unchanged
    }

    private static func sample(_ bytes: Data?) -> [UInt8]? {
        guard let bytes, let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 320] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        var pixels = [UInt8](repeating: 0, count: columns * rows)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: columns, height: rows,
                bitsPerComponent: 8, bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return ok ? pixels : nil
    }
}
