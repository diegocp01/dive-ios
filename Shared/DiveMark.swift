import CoreGraphics

/// Dive's identity in one place: a solid form crossing a waterline, with the submerged
/// half displaced the way water refracts it. The app icon, the helper icon, the living
/// form on the main screen and the Live Activity are all drawn from this file.
enum DiveMark {
    /// Proportions on a 1024 point canvas. `tools/icon.sh` compiles this file.
    static let canvas: CGFloat = 1024
    private static let radius: CGFloat = 272
    private static let stem: CGFloat = 200
    private static let gap: CGFloat = 30
    private static let shift: CGFloat = 60
    private static let corner: CGFloat = 46

    /// The two halves of the Dive "D".
    static func letter() -> (surface: CGPath, depth: CGPath) {
        let left = canvas / 2 - (stem + radius) / 2 - shift / 2
        let half = letterHalf()
        var up = CGAffineTransform(translationX: left, y: canvas / 2)
        var down = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: left + shift, ty: canvas / 2)
        return (half.copy(using: &up)!, half.copy(using: &down)!)
    }

    /// The Dive Touch ring and fingertip, crossing the same waterline by the same amount.
    static func touch() -> (surface: CGPath, depth: CGPath) {
        let half = touchHalf()
        var up = CGAffineTransform(translationX: canvas / 2 - shift / 2, y: canvas / 2)
        var down = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: canvas / 2 + shift / 2, ty: canvas / 2)
        return (half.copy(using: &up)!, half.copy(using: &down)!)
    }

    private static func letterHalf() -> CGPath {
        let g = gap / 2, q = corner / 2, r = radius
        let reach = ((r - q) * (r - q) - (g + q) * (g + q)).squareRoot()
        let turn = atan2(-(g + q), reach)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: corner, y: -r))
        path.addLine(to: CGPoint(x: stem, y: -r))
        path.addArc(center: CGPoint(x: stem, y: 0), radius: r, startAngle: -.pi / 2, endAngle: turn, clockwise: false)
        path.addArc(center: CGPoint(x: stem + reach, y: -(g + q)), radius: q, startAngle: turn, endAngle: .pi / 2, clockwise: false)
        path.addLine(to: CGPoint(x: q, y: -g))
        path.addArc(center: CGPoint(x: q, y: -(g + q)), radius: q, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
        path.addLine(to: CGPoint(x: 0, y: -r + corner))
        path.addArc(center: CGPoint(x: corner, y: -r + corner), radius: corner, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: false)
        path.closeSubpath()
        return path
    }

    private static func touchHalf() -> CGPath {
        let g = gap / 2, outer = radius, inner = outer - 76, dot: CGFloat = 112
        func angle(_ r: CGFloat) -> CGFloat { asin(g / r) }
        let path = CGMutablePath()
        path.addArc(center: .zero, radius: outer, startAngle: .pi + angle(outer), endAngle: 2 * .pi - angle(outer), clockwise: false)
        path.addArc(center: .zero, radius: inner, startAngle: 2 * .pi - angle(inner), endAngle: .pi + angle(inner), clockwise: true)
        path.closeSubpath()
        path.move(to: CGPoint(x: -(dot * dot - g * g).squareRoot(), y: -g))
        path.addArc(center: .zero, radius: dot, startAngle: .pi + angle(dot), endAngle: 2 * .pi - angle(dot), clockwise: false)
        path.closeSubpath()
        return path
    }
}
