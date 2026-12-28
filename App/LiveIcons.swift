import StardiveProtocol
import UIKit

extension ScreenElement {
    var isCompactButton: Bool {
        ["Button", "Tab", "ToolbarButton"].contains(kind) &&
            NavigationTarget.compact(CGRect(x: x, y: y, width: width, height: height))
    }
}

/// Show the planner the pixels *inside* real controls. Numbers come from
/// this observation alone. Neither model pixels nor tile positions are taps.
enum LiveIcons {
    static func candidate(_ e: ScreenElement) -> Bool {
        e.label.isEmpty && e.isCompactButton
    }

    static func attach(to screen: inout Observation, image: @autoclosure () -> Data?) {
        guard LiveControlModel.canUseControls(on: screen), screen.elements.contains(where: candidate),
              let data = image(), let source = UIImage(data: data)?.cgImage,
              screen.width > 0, screen.height > 0 else { return }
        let sx = Double(source.width) / screen.width, sy = Double(source.height) / screen.height
        // A full-display frame can have padding or the previous fold's geometry.
        guard abs(sx / sy - 1) < 0.008 else { return }
        let bounds = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        for e in screen.elements.filter(candidate).prefix(32) {
            let rect = CGRect(x: e.x * sx, y: e.y * sy, width: e.width * sx, height: e.height * sy).integral
            guard bounds.contains(rect), let crop = source.cropping(to: rect),
                  let pixels = samples(crop), let high = pixels.max(), let low = pixels.min(),
                  high - low > 32 else { continue }
            screen.iconTiles[e.index] = UIImage(cgImage: crop).pngData()
        }
    }

    /// Scale each icon independently. Include its original element number,
    /// not a new index that could get confused with the rest of the screen.
    static func sheet(_ tiles: [Int: Data]) -> Data? {
        guard !tiles.isEmpty else { return nil }
        let columns = min(6, tiles.count)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: columns * 96, height: ((tiles.count + columns - 1) / columns) * 106)
        return UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            for (slot, index) in tiles.keys.sorted().enumerated() {
                guard let bytes = tiles[index], let image = UIImage(data: bytes) else { continue }
                let x = CGFloat(slot % columns) * 96, y = CGFloat(slot / columns) * 106
                let scale = min(88 / image.size.width, 72 / image.size.height)
                let w = image.size.width * scale, h = image.size.height * scale
                image.draw(in: CGRect(x: x + 48 - w / 2, y: y + 40 - h / 2, width: w, height: h))
                let label = NSAttributedString(string: String(index), attributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 19, weight: .bold),
                    .foregroundColor: UIColor.black])
                label.draw(at: CGPoint(x: x + 48 - label.size().width / 2, y: y + 79))
            }
        }
    }

    private static func samples(_ image: CGImage) -> [UInt8]? {
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side)
        let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? bytes : nil
    }

    /// Re-read immediately before dispatch. A stationary button can change function.
    static func unchanged(_ target: ScreenElement, from old: Observation, to fresh: Observation) -> Bool {
        guard LiveControlModel.canUseControls(on: old), LiveControlModel.canUseControls(on: fresh),
              old.appBundleID == fresh.appBundleID, old.width == fresh.width, old.height == fresh.height,
              let before = old.iconTiles[target.index],
              old.iconTiles.values.filter({ $0 == before }).count == 1 else { return false }
        let matches = fresh.elements.filter {
            var copy = $0
            copy.index = target.index
            return copy == target
        }
        guard matches.count == 1, let current = matches.first, let after = fresh.iconTiles[current.index],
              fresh.iconTiles.values.filter({ $0 == after }).count == 1,
              let a = UIImage(data: before)?.cgImage.flatMap(samples),
              let b = UIImage(data: after)?.cgImage.flatMap(samples) else { return false }
        var differences = 0
        for (left, right) in zip(a, b) where abs(Int(left) - Int(right)) > 28 {
            differences += 1
            if differences > 8 { return false }
        }
        return true
    }
}
