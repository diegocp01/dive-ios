import SwiftUI

/// Moves the form toward its current pose with a light spring, one frame at a time.
/// Reading a clock instead of running animations lets real audio levels drive it directly.
final class FormMotion {
    private(set) var pose: FormPose
    private(set) var time = 0.0
    private var velocity = [Double](repeating: 0, count: FormPose.fields.count)
    private var last: Date?

    init(_ mood: DiveMood) { pose = .resting(mood) }

    func advance(to target: FormPose, at now: Date) {
        // After a pause the clock has jumped. Continue from where the form was left.
        let elapsed = min(0.05, max(0, last.map { now.timeIntervalSince($0) } ?? 0))
        last = now
        var left = elapsed
        while left > 0.0001 {
            let step = min(left, 1.0 / 120)
            for (i, field) in FormPose.fields.enumerated() {
                let pull = (target[keyPath: field] - pose[keyPath: field]) * 90 - velocity[i] * 15.5
                velocity[i] += pull * step
                pose[keyPath: field] += velocity[i] * step
            }
            left -= step
        }
        time += pose.pace * elapsed
    }

    func settle(on target: FormPose) {
        pose = target
        velocity = velocity.map { _ in 0 }
    }
}

/// Dive's signature. At rest it is the "D" of the app icon. In a session it rounds into a
/// circle, and what happens at and below the waterline shows what Dive is doing.
struct LivingForm: View {
    let mood: DiveMood
    var level: Double = 0

    @State private var motion: FormMotion
    @State private var calming = false
    @State private var still = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene

    init(mood: DiveMood, level: Double = 0) {
        self.mood = mood
        self.level = level
        _motion = State(initialValue: FormMotion(mood))
    }

    /// These moods have nothing live to show, so the form comes to rest and stops drawing.
    private var restsAfter: Duration? {
        switch mood {
        case .idle: .seconds(9)
        case .confirming, .interrupted, .disconnected, .failed: .seconds(1)
        default: nil
        }
    }

    private var target: FormPose {
        var pose = FormPose.resting(mood, level: level)
        if calming { pose.pace = 0 }
        return pose
    }

    var body: some View {
        Group {
            if reduceMotion {
                Canvas { context, size in Self.draw(.resting(mood), time: 0.9, in: &context, size: size) }
                    .id(mood)
                    .transition(.opacity)
            } else {
                TimelineView(.animation(minimumInterval: mood == .idle ? 1 / 30 : 1 / 60, paused: still || scene == .background)) { clock in
                    Canvas { context, size in
                        motion.advance(to: target, at: clock.date)
                        Self.draw(motion.pose, time: motion.time, in: &context, size: size)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: reduceMotion ? mood : nil)
        .task(id: Rest(mood: mood, awake: scene == .active)) {
            calming = false
            still = false
            guard let restsAfter else { return }
            do {
                try await Task.sleep(for: restsAfter)
                calming = true
                try await Task.sleep(for: .seconds(1.5))
                still = true
            } catch {}
        }
        .accessibilityHidden(true)
    }

    private struct Rest: Equatable { let mood: DiveMood, awake: Bool }

    static func draw(_ pose: FormPose, time: Double, in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        let paths = FormGeometry.paths(pose, time: time, in: rect)
        context.fill(paths.surface, with: .color(DivePalette.ink.opacity(pose.surfaceOpacity)))
        let attention = min(1, max(0, pose.attention)), alert = min(1, max(0, pose.alert))
        let near = DivePalette.accent.mix(with: DivePalette.attention, by: attention).mix(with: DivePalette.alert, by: alert)
        let far = DivePalette.accentDeep.mix(with: DivePalette.attention, by: attention).mix(with: DivePalette.alert, by: alert)
        let reach = paths.depths.reduce(CGRect.null) { $0.union($1.boundingRect) }
        guard !reach.isNull else { return }
        let water = Gradient(colors: [near.opacity(pose.depthOpacity), far.opacity(pose.depthOpacity)])
        for depth in paths.depths {
            context.fill(depth, with: .linearGradient(water, startPoint: CGPoint(x: reach.midX, y: rect.midY),
                                                      endPoint: CGPoint(x: reach.midX, y: reach.maxY)))
        }
    }
}

#Preview("Every state") {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: Space.xl) {
        ForEach(DiveMood.allCases, id: \.self) { mood in
            VStack {
                LivingForm(mood: mood, level: 0.5).frame(height: 110)
                Text(mood.rawValue.capitalized).font(.caption)
            }
        }
    }.padding()
}
