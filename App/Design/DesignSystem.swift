import SwiftUI

/// Spacing on a four point grid.
enum Space {
    static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16
    static let xl: CGFloat = 24, xxl: CGFloat = 32, xxxl: CGFloat = 48
    /// Reading and control widths, so nothing stretches across an unfolded display.
    static let controls: CGFloat = 400, reading: CGFloat = 520
}

extension Font {
    /// For wide layouts, where the words sit beside the form.
    static let diveDisplay = Font.largeTitle.weight(.semibold)
    static let diveTitle = Font.title2.weight(.semibold)
    static let diveSpeech = Font.title3
    static let diveBody = Font.body
    static let diveNote = Font.footnote
}

extension Animation {
    /// Layout and text changes between session states.
    static let diveSettle = Animation.spring(duration: 0.5, bounce: 0.12)
    static let diveQuick = Animation.easeOut(duration: 0.18)
}

/// The one obvious thing to do on a screen.
struct PrimaryButton: View {
    let title: LocalizedStringKey
    var symbol: String?
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                if busy { ProgressView().tint(DivePalette.paper) }
                else if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(DivePalette.paper)
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(.capsule)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(DivePalette.ink)
    }
}

/// Ends a session. Always on screen while one runs, and never styled like anything else.
struct StopButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            HStack(spacing: Space.s) {
                Image(systemName: "stop.fill").imageScale(.small)
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(DivePalette.alert)
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(.capsule)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}

/// A round navigation control.
struct CornerButton<Label: View>: View {
    let name: LocalizedStringKey
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label.foregroundStyle(DivePalette.ink).frame(width: 24, height: 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(DivePalette.ink)
        .accessibilityLabel(name)
    }
}

/// A plain sentence with a symbol. No box: position and color carry the meaning.
struct Notice: View {
    enum Tone { case note, problem }
    let text: String
    var tone = Tone.note

    var body: some View {
        Label {
            Text(text).foregroundStyle(tone == .problem ? DivePalette.ink : .secondary)
        } icon: {
            Image(systemName: tone == .problem ? "exclamationmark.circle.fill" : "checkmark.circle")
                .foregroundStyle(tone == .problem ? DivePalette.attention : .secondary)
        }
        .font(.subheadline)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A symbol, a heading and a sentence, for explanations that must be read.
struct Explanation: View {
    let symbol: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.l))
        layout {
            Image(systemName: symbol).font(.title3).foregroundStyle(DivePalette.accent)
                .frame(minWidth: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The Dive Touch ring, drawn from the same geometry as its icon.
struct TouchGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let halves = DiveMark.touch()
        let box = halves.surface.boundingBox.union(halves.depth.boundingBox)
        let scale = min(rect.width / box.width, rect.height / box.height)
        var fit = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale)
            .translatedBy(x: -box.midX, y: -box.midY)
        var path = Path()
        for half in [halves.surface, halves.depth] {
            if let copy = half.copy(using: &fit) { path.addPath(Path(copy)) }
        }
        return path
    }
}
