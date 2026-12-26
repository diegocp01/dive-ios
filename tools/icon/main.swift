// Draws every Dive icon from Shared/DiveMark.swift. Run tools/icon.sh, not this file.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])

struct Paint {
    let ground: (String, String)   // top and bottom of the background
    let surface: String            // above the waterline
    let depth: (String, String)    // just below it, and deeper
}
let paper = Paint(ground: ("FFFFFF", "E9EBEF"), surface: "0C0D11", depth: ("2B57FF", "1536C9"))
let ink = Paint(ground: ("1B1E26", "07080B"), surface: "FFFFFF", depth: ("5B83FF", "2448F0"))

func color(_ hex: String) -> CGColor {
    let v = Int(hex, radix: 16)!
    return CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}
func composer(_ hex: String) -> String {
    "srgb:" + color(hex).components!.map { String(format: "%.5f", $0) }.joined(separator: ",")
}

func outline(_ path: CGPath) -> String {
    var d = ""
    func p(_ q: CGPoint) -> String { String(format: "%.2f %.2f", q.x, q.y) }
    path.applyWithBlock { e in
        let q = e.pointee.points
        switch e.pointee.type {
        case .moveToPoint: d += "M\(p(q[0]))"
        case .addLineToPoint: d += "L\(p(q[0]))"
        case .addQuadCurveToPoint: d += "Q\(p(q[0])) \(p(q[1]))"
        case .addCurveToPoint: d += "C\(p(q[0])) \(p(q[1])) \(p(q[2]))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

func svg(_ path: CGPath) -> String {
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 1024 1024\"><path fill=\"#000\" d=\"\(outline(path))\"/></svg>\n"
}

func write(_ text: String, _ name: String) throws {
    let url = root.appending(path: name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

/// An Icon Composer document. The system derives the clear and tinted appearances from its layers.
func document(_ name: String, mark: (surface: CGPath, depth: CGPath), light: Paint, dark: Paint) throws {
    try write(svg(mark.surface), "\(name)/Assets/surface.svg")
    try write(svg(mark.depth), "\(name)/Assets/depth.svg")
    func gradient(_ c: (String, String)) -> [String: Any] {
        ["linear-gradient": [composer(c.0), composer(c.1)], "orientation": ["start": ["x": 0.5, "y": 0], "stop": ["x": 0.5, "y": 1]]]
    }
    // Tinting follows brightness, so the surface has to be the brightest layer there.
    func layer(_ name: String, _ a: [String: Any], _ b: [String: Any], tinted: [String: Any]) -> [String: Any] {
        ["name": name, "image-name": "\(name).svg", "glass": true,
         "fill-specializations": [["value": a], ["appearance": "dark", "value": b], ["appearance": "tinted", "value": tinted]]]
    }
    let json: [String: Any] = [
        "fill-specializations": [["value": gradient(light.ground)], ["appearance": "dark", "value": gradient(dark.ground)]],
        "groups": [[
            "layers": [layer("surface", ["solid": composer(light.surface)], ["solid": composer(dark.surface)], tinted: ["solid": composer("FFFFFF")]),
                       layer("depth", gradient(light.depth), gradient(dark.depth), tinted: gradient(("B4B8C2", "8A8F9C")))],
            "shadow": ["kind": "neutral", "opacity": 0.35],
            "specular": true,
            "translucency": ["enabled": false, "value": 0.2],
        ] as [String: Any]],
        "supported-platforms": ["squares": ["iOS"]],
    ]
    let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try write(String(decoding: data, as: UTF8.self) + "\n", "\(name)/icon.json")
}

/// The mark as an SF Symbol template, because Control Center only draws symbols.
/// One outline serves every weight: the mark has a single correct proportion.
func symbol(_ mark: (surface: CGPath, depth: CGPath), to folder: String) throws {
    let box = mark.surface.boundingBox.union(mark.depth.boundingBox), scale = 88 / box.height, width = box.width * scale
    let place = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: -box.minX, y: -box.minY)
    var fit = place.concatenating(CGAffineTransform(translationX: 0, y: -35.2 - 44))
    let paths = [mark.surface, mark.depth].map { "<path d=\"\(outline($0.copy(using: &fit)!))\"/>" }.joined()
    let columns = [("Ultralight", 500.0), ("Regular", 1400.0), ("Black", 2700.0)], margin = 9.0
    var guides = "", symbols = ""
    for (size, base) in [("S", 696.0), ("M", 1126.0), ("L", 1556.0)] {
        guides += "<line id=\"Baseline-\(size)\" x1=\"263\" x2=\"3036\" y1=\"\(base)\" y2=\"\(base)\"/>"
        guides += "<line id=\"Capline-\(size)\" x1=\"263\" x2=\"3036\" y1=\"\(base - 70.459)\" y2=\"\(base - 70.459)\"/>"
    }
    for (weight, x) in columns {
        for (side, at) in [("left", x - margin), ("right", x + width + margin)] {
            guides += "<line id=\"\(side)-margin-\(weight)-S\" x1=\"\(at)\" x2=\"\(at)\" y1=\"600\" y2=\"720\"/>"
        }
        symbols += "<g id=\"\(weight)-S\" transform=\"matrix(1 0 0 1 \(x) 696)\">\(paths)</g>"
    }
    try write("""
    <?xml version="1.0" encoding="UTF-8"?>
    <svg xmlns="http://www.w3.org/2000/svg" width="3300" height="2200" viewBox="0 0 3300 2200">
    <g id="Notes"><text id="template-version" x="3036" y="1933">Template v.3.0</text></g>
    <g id="Guides" stroke="#27AAE1" fill="none">\(guides)</g>
    <g id="Symbols">\(symbols)</g>
    </svg>

    """, "\(folder)/mark.svg")
    try write("""
    {
      "info" : { "author" : "xcode", "version" : 1 },
      "symbols" : [ { "filename" : "mark.svg", "idiom" : "universal" } ]
    }

    """, "\(folder)/Contents.json")
}

/// A flat, opaque, unmasked square for places that cannot read an Icon Composer document.
func flat(_ mark: (surface: CGPath, depth: CGPath), _ paint: Paint, size: Int, to name: String) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let s = CGFloat(size) / DiveMark.canvas
    c.interpolationQuality = .high
    c.translateBy(x: 0, y: CGFloat(size)); c.scaleBy(x: s, y: -s)
    func fill(_ colors: (String, String), _ from: CGFloat, _ to: CGFloat) {
        let g = CGGradient(colorsSpace: space, colors: [color(colors.0), color(colors.1)] as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    fill(paint.ground, 0, DiveMark.canvas)
    c.setFillColor(color(paint.surface)); c.addPath(mark.surface); c.fillPath()
    c.saveGState(); c.addPath(mark.depth); c.clip()
    let box = mark.depth.boundingBox
    fill(paint.depth, box.minY, box.maxY)
    c.restoreGState()
    let url = root.appending(path: name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}

let dive = DiveMark.letter(), touch = DiveMark.touch()
try document("App/AppIcon.icon", mark: dive, light: paper, dark: ink)
// Dive Touch stays on ink in both appearances so the two apps never look alike in a list.
try document("vendor/iCTRL/Config/DiveTouch.icon", mark: touch, light: ink, dark: ink)
try flat(dive, paper, size: 1024, to: "Docs/Design/Icon/Dive-1024.png")
try flat(dive, ink, size: 1024, to: "Docs/Design/Icon/Dive-Dark-1024.png")
try flat(touch, ink, size: 1024, to: "Docs/Design/Icon/DiveTouch-1024.png")

try symbol(dive, to: "Widgets/Symbols.xcassets/dive.mark.symbolset")

// The XCTest runner has no asset catalog, so tools/dive-touch.sh copies these beside it.
for (name, size) in ["AppIcon20x20@2x": 40, "AppIcon20x20@3x": 60, "AppIcon20x20~ipad": 20, "AppIcon20x20@2x~ipad": 40,
                     "AppIcon29x29@2x": 58, "AppIcon29x29@3x": 87, "AppIcon29x29~ipad": 29, "AppIcon29x29@2x~ipad": 58,
                     "AppIcon40x40@2x": 80, "AppIcon40x40@3x": 120, "AppIcon40x40~ipad": 40, "AppIcon40x40@2x~ipad": 80,
                     "AppIcon60x60@2x": 120, "AppIcon60x60@3x": 180, "AppIcon76x76~ipad": 76, "AppIcon76x76@2x~ipad": 152,
                     "AppIcon83.5x83.5@2x~ipad": 167] {
    try flat(touch, ink, size: size, to: "vendor/iCTRL/Config/RunnerIcon/\(name).png")
}
