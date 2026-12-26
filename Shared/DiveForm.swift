import SwiftUI

/// What Dive is doing, reduced to what a person needs to see at a glance.
enum DiveMood: String, CaseIterable, Hashable {
    case idle, connecting, listening, speaking, thinking, acting, confirming, interrupted, disconnected, failed
}

/// One arrangement of the living form. Lengths are in units of its radius, so a pose
/// looks the same at 20 points in the Dynamic Island and at 300 on an unfolded display.
struct FormPose: Equatable {
    /// 0 is the "D" of the app icon, 1 is a full circle.
    var roundness = 1.0
    /// Width of the waterline.
    var gap = 0.09
    /// How far refraction displaces the submerged half.
    var shift = 0.10
    /// Sway travelling down through the depth.
    var ripple = 0.0
    /// Waves on the waterline itself.
    var swell = 0.0
    /// 0 is one solid depth, 1 separates it into three layers.
    var strata = 0.0
    /// Layers sliding against each other.
    var shear = 0.0
    /// Layers stepping away one after another.
    var cascade = 0.0
    /// Both halves searching for each other.
    var drift = 0.0
    var scale = 1.0
    var surfaceOpacity = 1.0
    var depthOpacity = 1.0
    var attention = 0.0
    var alert = 0.0
    /// Speed of time. At 0 the form is still.
    var pace = 0.0

    static let fields: [WritableKeyPath<FormPose, Double>] = [
        \.roundness, \.gap, \.shift, \.ripple, \.swell, \.strata, \.shear, \.cascade, \.drift,
        \.scale, \.surfaceOpacity, \.depthOpacity, \.attention, \.alert, \.pace,
    ]

    /// `level` is a real audio level from 0 to 1: the microphone while listening, the
    /// reply while speaking. Nothing here invents one.
    static func resting(_ mood: DiveMood, level: Double = 0) -> FormPose {
        let v = min(1, max(0, level))
        switch mood {
        case .idle:
            return FormPose(roundness: 0, gap: 0.11, shift: 0.22, drift: 0.022, pace: 0.55)
        case .connecting:
            return FormPose(gap: 0.26, shift: 0, drift: 0.24, scale: 0.94, depthOpacity: 0.6, pace: 1)
        case .listening:
            return FormPose(gap: 0.08 + v * 0.05, shift: 0.10, ripple: 0.02 + v * 0.03, swell: 0.012 + v * 0.11,
                            scale: 1 + v * 0.05, pace: 1 + v * 0.8)
        case .speaking:
            return FormPose(gap: 0.09, shift: 0.14, ripple: 0.035 + v * 0.095, swell: 0.012 + v * 0.035,
                            scale: 1 + v * 0.03, pace: 1.3 + v * 0.6)
        case .thinking:
            return FormPose(gap: 0.075, shift: 0, strata: 1, shear: 0.15, scale: 0.98, pace: 1)
        case .acting:
            return FormPose(gap: 0.075, shift: 0.05, strata: 1, cascade: 0.17, pace: 1.5)
        case .confirming:
            return FormPose(gap: 0.36, shift: 0, scale: 0.96, attention: 1)
        case .interrupted:
            return FormPose(gap: 0.045, shift: 0, scale: 0.94)
        case .disconnected:
            return FormPose(roundness: 0, gap: 0.11, shift: 0.22, scale: 0.96, surfaceOpacity: 0.24, depthOpacity: 0.28)
        case .failed:
            return FormPose(roundness: 0, gap: 0.11, shift: 0.40, scale: 0.96, alert: 1)
        }
    }
}

/// Outlines for a pose at a moment in time. Pure geometry, so it can be tested and reused in widgets.
enum FormGeometry {
    private static let rows = 26, columns = 22, softness = 0.085

    /// Returns the half above the waterline and the one or three layers below it, in `rect`.
    static func paths(_ pose: FormPose, time: Double, in rect: CGRect) -> (surface: Path, depths: [Path]) {
        let unit = min(rect.width / 2.75, rect.height / 2.2) * pose.scale
        let half = max(0.02, pose.gap / 2)
        let seek = pose.drift * sin(time * 2.1)
        let place = Placement(pose: pose, time: time, unit: unit, center: CGPoint(x: rect.midX, y: rect.midY))

        let surface = place.band(from: -1, to: -half, softTop: 0, softBottom: softness) { _ in -seek }

        let strata = min(1, max(0, pose.strata))
        let sway: (Double) -> Double = { y in
            let depth = y - half
            return pose.ripple * sin(depth * 5.2 - time * 2.6) * (0.35 + depth)
        }
        guard strata > 0.02 else {
            return (surface, [place.band(from: half, to: 1, softTop: softness, softBottom: 0) { pose.shift + seek + sway($0) }])
        }
        let cuts = [half, half + (1 - half) * 0.30, half + (1 - half) * 0.62, 1]
        let slit = strata * min(half, 0.05)
        let depths = (0..<3).map { i -> Path in
            let order = Double(i)
            let slide = pose.shear * sin(time * 1.7 + order * 1.25)
                + pose.cascade * (order + 1) * (0.55 + 0.45 * sin(time * 2.2 - order * 0.8))
            let soft = softness * strata * 0.7
            return place.band(from: cuts[i] + (i == 0 ? 0 : slit), to: cuts[i + 1] - (i == 2 ? 0 : slit),
                              softTop: i == 0 ? softness : soft, softBottom: i == 2 ? 0 : soft) {
                pose.shift + seek + sway($0) + slide * strata
            }
        }
        return (surface, depths)
    }

    private struct Placement {
        let pose: FormPose, time: Double, unit: Double, center: CGPoint
        private var stem: Double { 0.735 + 0.265 * min(1, max(0, pose.roundness)) }
        private var corner: Double { 0.17 + 0.83 * min(1, max(0, pose.roundness)) }

        /// The body between two depths. `offset` displaces each row sideways.
        func band(from top: Double, to bottom: Double, softTop: Double, softBottom: Double, offset: (Double) -> Double) -> Path {
            guard bottom > top else { return Path() }
            var left: [CGPoint] = [], right: [CGPoint] = []
            for i in 0...rows {
                // Cosine spacing puts rows where the outline curves most.
                let y = top + (bottom - top) * (1 - cos(.pi * Double(i) / Double(rows))) / 2
                let inset = Self.soften(y - top, softTop) + Self.soften(bottom - y, softBottom)
                let edge = extent(y), dx = offset(y)
                let l = min(edge.0 + inset, (edge.0 + edge.1) / 2), r = max(edge.1 - inset, (edge.0 + edge.1) / 2)
                left.append(point(l + dx, y))
                right.append(point(r + dx, y))
            }
            var path = Path()
            path.addLines(left)
            across(&path, from: left.last!, to: right.last!, y: bottom)
            for p in right.reversed() { path.addLine(to: p) }
            across(&path, from: right.first!, to: left.first!, y: top)
            path.closeSubpath()
            return path
        }

        private static func soften(_ distance: Double, _ radius: Double) -> Double {
            guard radius > 0, distance < radius else { return 0 }
            let d = radius - max(0, distance)
            return radius - max(0, radius * radius - d * d).squareRoot()
        }

        private func extent(_ y: Double) -> (Double, Double) {
            let depth = min(1, abs(y)), k = corner
            let over = depth - (1 - k)
            let left = over > 0 ? k - max(0, k * k - over * over).squareRoot() : 0
            let origin = -(stem + 1) / 2 - pose.shift / 2
            return (origin + left, origin + stem + max(0, 1 - depth * depth).squareRoot())
        }

        private func wave(_ x: Double, _ y: Double) -> Double {
            guard pose.swell > 0.0005 else { return 0 }
            let shape = sin(x * 3.4 + time * 3.1) * 0.65 + sin(x * 6.1 - time * 4.3) * 0.35
            return pose.swell * shape * exp(-abs(y) * 5) * max(0, 1 - x * x * 0.55)
        }

        private func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + x * unit, y: center.y + (y + wave(x, y)) * unit)
        }

        private func across(_ path: inout Path, from a: CGPoint, to b: CGPoint, y: Double) {
            guard pose.swell > 0.0005, abs(y) < 0.5 else { return }
            for i in 1..<columns {
                let x = (a.x + (b.x - a.x) * Double(i) / Double(columns) - center.x) / unit
                path.addLine(to: point(x, y))
            }
        }
    }
}

/// A motionless form for widgets, where the system draws one frame at a time.
struct DiveFormStill: View {
    var mood: DiveMood
    var surface: Color = .primary
    var depth: Color?

    var body: some View {
        let pose = FormPose.resting(mood)
        GeometryReader { g in
            let paths = FormGeometry.paths(pose, time: 0.9, in: CGRect(origin: .zero, size: g.size))
            paths.surface.fill(surface.opacity(pose.surfaceOpacity))
            ForEach(paths.depths.indices, id: \.self) { i in
                paths.depths[i].fill((depth ?? DivePalette.depth(for: mood)).opacity(pose.depthOpacity))
            }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
