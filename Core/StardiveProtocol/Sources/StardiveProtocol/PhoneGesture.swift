/// Independent implementation inspired by PallavAg/mobile-dive's PhoneMove.
/// Only this mapping turns model gestures into physical screen points.
public enum PhoneGesture: Equatable, Sendable {
    case hold(Int)
    case doubleTap(Int)
    case drag(Double, Double, Double, Double)
    /// Direction of content to reveal, with distance as a percentage of screen height.
    case scrollDown(Int)
    case scrollUp(Int)
    case back, switcher

    public struct Point: Equatable, Sendable {
        public let x, y: Double
        init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    public func path(on screen: Observation) -> [Point]? {
        let w = screen.width, h = screen.height
        guard w.isFinite, h.isFinite, w >= 2, h >= 2 else { return nil }
        let points: [Point]
        switch self {
        case .hold(let n), .doubleTap(let n):
            guard let e = screen.element(n) else { return nil }
            points = [Point(e.centerX, e.centerY)]
        case .drag(let x, let y, let u, let v):
            guard abs(x-u) + abs(y-v) >= 4 else { return nil }
            points = [Point(x, y), Point(u, v)]
        case .scrollDown(let percent), .scrollUp(let percent):
            guard (1...70).contains(percent) else { return nil }
            let dy = h * Double(percent) / 200 * (self == .scrollDown(percent) ? 1 : -1)
            points = [Point(w/2, h/2 + dy), Point(w/2, h/2 - dy)]
        case .back:
            points = [Point(1, h/2), Point(w * 0.76, h/2)]
        case .switcher:
            let pause = Point(w/2, h * 0.49)
            points = [Point(w/2, h-1), pause, pause]
        }
        guard points.allSatisfy({ $0.x >= 0 && $0.x < w && $0.y >= 0 && $0.y < h }) else { return nil }
        return points
    }
}
