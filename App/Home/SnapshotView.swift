import AgentLoop
import SwiftUI

/// The part of a `ScreenPointer` the interface needs.
struct Snapshot {
    struct Target { let x: Double, y: Double }
    let targets: [Target]
    let jpeg: Data?
    let caption: String
    let guidance: Bool

    init(targets: [Target], jpeg: Data?, caption: String, guidance: Bool) {
        self.targets = targets; self.jpeg = jpeg; self.caption = caption; self.guidance = guidance
    }
    init(_ pointer: ScreenPointer) {
        self.init(targets: pointer.targets.map { Target(x: $0.x, y: $0.y) }, jpeg: pointer.jpeg,
                  caption: pointer.caption, guidance: pointer.guidance)
    }
}

/// Where Dive touched or is pointing, on the screen as it looked when Dive decided.
struct SnapshotView: View {
    let pointer: Snapshot
    let height: CGFloat
    let dismiss: () -> Void
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(spacing: Space.m) {
            if scene != .background, let data = pointer.jpeg, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
                    .overlay {
                        GeometryReader { g in
                            ForEach(Array(pointer.targets.enumerated()), id: \.offset) { i, target in
                                TargetMark(number: pointer.targets.count > 1 ? i + 1 : nil, latest: i == pointer.targets.count - 1)
                                    .position(x: target.x * g.size.width, y: target.y * g.size.height)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 20, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.primary.opacity(0.12)) }
                    .overlay(alignment: .topTrailing) {
                        Button(action: dismiss) {
                            Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 18, height: 18)
                        }
                        .buttonStyle(.glass).buttonBorderShape(.circle).tint(DivePalette.ink)
                        .padding(Space.s)
                        .accessibilityLabel("Dismiss snapshot")
                    }
                    .frame(maxHeight: height)
                    .privacySensitive()
            }
            VStack(spacing: 2) {
                Text(pointer.caption).font(.subheadline)
                Text(pointer.guidance ? "Guide. Clears on its own." : "Last target. Clears on its own.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// The Dive Touch ring at the point of contact. White on ink so it reads over any screen.
private struct TargetMark: View {
    let number: Int?
    let latest: Bool

    var body: some View {
        ZStack {
            Circle().fill(DivePalette.accent.opacity(0.22))
            Circle().strokeBorder(.black.opacity(0.55), lineWidth: 5)
            Circle().inset(by: 1).strokeBorder(.white, lineWidth: 3)
            if let number {
                Text("\(number)").font(.caption.bold()).foregroundStyle(.white).shadow(color: .black, radius: 2)
            } else {
                Circle().fill(.white).padding(11).shadow(color: .black.opacity(0.5), radius: 1)
            }
        }
        .frame(width: latest ? 36 : 26, height: latest ? 36 : 26)
        .accessibilityHidden(true)
    }
}
