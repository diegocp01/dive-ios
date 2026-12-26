// Modified for Dive from Stardive. See NOTICE.
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct StardiveWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StardiveLiveActivity()
        StartDiveControl()
        StopDiveControl()
    }
}

struct StardiveLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StardiveActivityAttributes.self) { context in
            LockScreenCard(state: context.state)
                .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SessionMark(state: context.state, height: 40).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.shortLabel).font(.headline).lineLimit(1).frame(minHeight: 44)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SessionButton(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.heard.isEmpty ? "Say what you want done." : context.state.heard)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                SessionMark(state: context.state, height: 22)
            } compactTrailing: {
                CompactStatus(state: context.state)
            } minimal: {
                SessionMark(state: context.state, height: 22)
            }
            .keylineTint(DivePalette.depth(for: context.state.phase.mood))
        }
    }
}

private extension StardiveActivityAttributes.Phase {
    var mood: DiveMood {
        switch self {
        case .listening: .listening
        case .thinking: .thinking
        case .acting: .acting
        case .confirming: .confirming
        case .done: .idle
        case .error: .failed
        }
    }
}

private extension StardiveActivityAttributes.ContentState {
    /// The mark already says this is Dive, so "Live · Tapping" becomes "Tapping" where space is short.
    var shortLabel: String { label.replacing("Live · ", with: "") }
}

/// Words where the island is wide enough. Some displays hold it upright and only a symbol fits.
private struct CompactStatus: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(state.countdown.map { "\(state.shortLabel) \($0)" } ?? state.shortLabel)
                .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
            narrow
        }
        .frame(maxWidth: 92)
    }

    @ViewBuilder private var narrow: some View {
        if let seconds = state.countdown {
            Text("\(seconds)").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(DivePalette.attention)
        } else {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).accessibilityLabel(state.shortLabel)
        }
    }

    private var symbol: String {
        switch state.phase {
        case .listening: "waveform"
        case .thinking: "ellipsis"
        case .acting: "hand.tap.fill"
        case .confirming: "exclamationmark"
        case .done: "checkmark"
        case .error: "xmark"
        }
    }
}

/// The same form as the main screen. While Dive points at something, a small outline of the
/// display takes its place and shows where.
private struct SessionMark: View {
    let state: StardiveActivityAttributes.ContentState
    let height: CGFloat

    var body: some View {
        if let x = state.pointerX, let y = state.pointerY, state.phase != .error && state.phase != .confirming {
            let width = height * 0.60, dot = max(6, height * 0.2)
            RoundedRectangle(cornerRadius: height * 0.18, style: .continuous)
                .strokeBorder(.primary.opacity(0.7), lineWidth: 1.5)
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    Circle().fill(DivePalette.accent).frame(width: dot, height: dot)
                        .offset(x: (width - dot) * x, y: (height - dot) * y)
                }
                .accessibilityElement()
                .accessibilityLabel("Last target, \(Int(100*x)) percent across, \(Int(100*y)) percent down")
        } else {
            DiveFormStill(mood: state.phase.mood).frame(height: height)
        }
    }
}

/// Cancel while a risky action counts down. Otherwise Stop, which ends the session.
private struct SessionButton: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        if let seconds = state.countdown {
            Button(intent: CancelConfirmationIntent()) { face("Cancel \(seconds)", nil, DivePalette.attention) }
                .buttonStyle(.plain)
        } else {
            Button(intent: StopSessionIntent()) { face("Stop", "stop.fill", DivePalette.alert) }
                .buttonStyle(.plain)
        }
    }

    private func face(_ title: String, _ symbol: String?, _ tint: Color) -> some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(title).lineLimit(1)
        }
            .fixedSize()
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.primary.opacity(0.1), in: .capsule)
    }
}

private struct LockScreenCard: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            SessionMark(state: state, height: 44).frame(width: 55)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.label).font(.headline)
                if !state.heard.isEmpty {
                    Text(state.heard).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            SessionButton(state: state)
        }
    }
}
