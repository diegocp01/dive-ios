// Modified for Dive from Stardive. See NOTICE.
import Foundation
import StardiveProtocol

/// One short-lived preview. The snapshot stays in the app, only normalized positions
/// go to ActivityKit. Guidance never turns into a phone gesture.
public struct ScreenPointer: Sendable {
    public struct Target: Sendable, Equatable {
        public let x: Double
        public let y: Double
    }
    public let targets: [Target]
    public let jpeg: Data?
    public let caption: String
    public let guidance: Bool

    private static func target(_ action: Action, on screen: Observation) -> Target? {
        let x, y: Double
        switch action {
        case .tap(let index):
            guard let e = screen.element(index) else { return nil }
            (x, y) = (e.centerX, e.centerY)
        case .tapPoint(let px, let py): (x, y) = (px, py)
        default: return nil
        }
        guard x >= 0, y >= 0, x < screen.width, y < screen.height else { return nil }
        return Target(x: x / screen.width, y: y / screen.height)
    }

    init?(taps: [Action], on screen: Observation) {
        if case .gesture(let gesture)? = taps.first, let points = gesture.path(on: screen) {
            targets = points.map { Target(x: $0.x / screen.width, y: $0.y / screen.height) }
            jpeg = screen.jpeg
            guidance = false
            caption = taps[0].statusLabel
            return
        }
        targets = taps.compactMap { Self.target($0, on: screen) }
        guard !targets.isEmpty else { return nil }
        jpeg = screen.jpeg
        guidance = false
        caption = targets.count == 1 ? "Tap location" : "\(targets.count) taps in order"
    }

    init?(annotation: String, on screen: Observation) {
        let parts = annotation.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard parts.count == 2, parts[0].first == "@" else { return nil }
        let position = parts[0].dropFirst()
        let point = position.split(separator: ",", omittingEmptySubsequences: false)
        let action: Action
        if let n = Int(position) { action = .tap(element: n) }
        else if point.count == 2, let x = Double(point[0]), let y = Double(point[1]) {
            action = .tapPoint(x: x, y: y)
        } else { return nil }
        guard let target = Self.target(action, on: screen) else { return nil }
        targets = [target]
        jpeg = screen.jpeg
        caption = String(parts[1].prefix(500))
        guidance = true
    }
}
