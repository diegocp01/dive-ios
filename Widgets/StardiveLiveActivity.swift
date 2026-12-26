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
            ExpandedCard(state: context.state)
                .padding(16)
                .activityBackgroundTint(.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PointerIcon(state: context.state, height: 40)
                        .font(.title2)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.label)
                        .font(.headline)
                        .lineLimit(1)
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
                PointerIcon(state: context.state, height: 24)
            } compactTrailing: {
                Text(context.state.countdown.map { "\(context.state.label) \($0)" } ?? context.state.label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: 92)
            } minimal: {
                PointerIcon(state: context.state, height: 24)
            }
            .keylineTint(phaseTint(for: context.state.phase))
        }
    }
}

private func phaseTint(for phase: StardiveActivityAttributes.Phase) -> Color {
    switch phase {
    case .listening: .cyan
    case .thinking: .indigo
    case .acting: .blue
    case .confirming: .orange
    case .done: .green
    case .error: .red
    }
}

private struct PointerIcon: View {
    let state: StardiveActivityAttributes.ContentState
    let height: CGFloat

    var body: some View {
        if let x = state.pointerX, let y = state.pointerY, state.phase != .error && state.phase != .confirming {
            let width = height * 0.60
            RoundedRectangle(cornerRadius: height * 0.16)
                .strokeBorder(.white.opacity(0.68), lineWidth: 1.2)
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    Circle().fill(.mint).frame(width: 6, height: 6)
                        .offset(x: (width - 6) * x, y: (height - 6) * y)
                }
                .accessibilityLabel("Last target, \(Int(100*x)) percent across, \(Int(100*y)) percent down")
        } else {
            PhaseIcon(phase: state.phase)
        }
    }
}

private struct PhaseIcon: View {
    let phase: StardiveActivityAttributes.Phase

    var body: some View {
        Image(systemName: phase.symbol)
            .foregroundStyle(phaseTint(for: phase))
            .contentTransition(.symbolEffect(.replace))
    }
}

/// Cancel while a risky action counts down; otherwise Stop, which ends the session.
private struct SessionButton: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        if let seconds = state.countdown {
            Button(intent: CancelConfirmationIntent()) {
                Label("Cancel (\(seconds))", systemImage: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .tint(.orange)
        } else {
            Button(intent: StopSessionIntent()) {
                Label("Stop", systemImage: "stop.fill")
                    .font(.caption.weight(.semibold))
            }
            .tint(.red)
        }
    }
}

private struct ExpandedCard: View {
    let state: StardiveActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            PhaseIcon(phase: state.phase)
                .font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.label)
                    .font(.headline)
                    .foregroundStyle(.white)
                if !state.heard.isEmpty {
                    Text(state.heard)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                }
            }
            Spacer()
            SessionButton(state: state)
        }
    }
}
