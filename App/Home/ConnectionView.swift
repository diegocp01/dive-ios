import SwiftUI

struct ConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SessionController

    var body: some View {
        NavigationStack {
            ConnectionView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") { dismiss() }.accessibilityIdentifier("connection-done")
                    }
                }
        }
        .tint(DivePalette.accent)
    }
}

/// Pairing, link checks and End Automation. Shared by the main screen and Settings.
struct ConnectionView: View {
    @EnvironmentObject private var session: SessionController

    var body: some View {
        ConnectionContent(paired: session.paired, checking: session.checking, status: session.touchStatus,
                          problem: session.problem,
                          check: { Task { await session.checkTouch() } },
                          end: { Task { await session.endAutomation() } })
    }
}

struct ConnectionContent: View {
    let paired: Bool, checking: Bool
    let status: String, problem: String
    let check: () -> Void, end: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                VStack(spacing: Space.m) {
                    TouchGlyph().fill(DivePalette.ink).frame(width: 76, height: 76)
                        .opacity(checking ? 0.35 : 1)
                        .padding(.bottom, Space.s)
                        .accessibilityHidden(true)
                    Text(paired ? "Dive Touch" : "Connect Dive Touch").font(.title2.bold()).multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("The companion app that taps, swipes and types for you. It runs only on this iPhone.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if !paired {
                    VStack(spacing: Space.xl) {
                        Explanation(symbol: "1.circle", title: "Open Dive Touch",
                                    text: "Allow notifications. iOS shows “Automation Running” while the helper is active.")
                        Explanation(symbol: "2.circle", title: "Come back and tap Connect", text: "Dive asks the helper for permission.")
                        Explanation(symbol: "3.circle", title: "Approve the request",
                                    text: "Press and hold the pairing notification, then choose Allow. Decline any request you did not expect.")
                    }
                }
                if !problem.isEmpty { Notice(text: problem, tone: .problem) }
                else if !status.isEmpty { Notice(text: status) }
                else if paired { Notice(text: "Paired with this iPhone.") }
                if type.isAccessibilitySize { decision }
            }
            .padding(.horizontal, Space.xl).padding(.vertical, Space.l)
            .frame(maxWidth: Space.reading)
            .frame(maxWidth: .infinity)
            .animation(.diveSettle, value: paired)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !type.isAccessibilitySize { decision.padding(.horizontal, Space.xl).padding(.vertical, Space.m) }
        }
        .background(DivePalette.paper)
    }

    private var decision: some View {
        VStack(spacing: Space.m) {
            PrimaryButton(title: checking ? "Connecting" : paired ? "Check Connection" : "Connect", busy: checking, action: check)
                .disabled(checking).accessibilityIdentifier("connect-touch")
            if paired {
                Button("End Automation", action: end).font(.headline).tint(DivePalette.alert)
                    .frame(minHeight: 44).disabled(checking).accessibilityIdentifier("end-automation")
                Text("End Automation shuts down the helper. Reopen Dive Touch to use it again.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: Space.controls)
        .frame(maxWidth: .infinity)
        .background(DivePalette.paper)
    }
}
