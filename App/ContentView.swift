// Modified for Dive from Stardive. See NOTICE.
import SwiftUI

/// Connects the running session to the main screen and owns its sheets.
struct ContentView: View {
    @EnvironmentObject private var session: SessionController
    @State private var liveSelection: Bool?
    /// "Set Up Live" goes straight to the key. The gear opens Settings at the top.
    @State private var settingUp = false

    private var active: Bool { session.isRunning || session.isStarting }

    var body: some View {
        HomeView(state: HomeState(session), actions: actions)
            .tint(DivePalette.accent)
            .sheet(item: $session.startSheet, onDismiss: startChosenLive) { sheet in
                switch sheet {
                case .settings:
                    SettingsView(start: settingUp ? .openAI : nil).disabled(!session.canConfigure)
                case .connection:
                    ConnectionSheet()
                case .live:
                    LiveConsent(paired: session.paired) { choice in
                        liveSelection = choice
                        session.startSheet = nil
                    }
                }
            }
            .onChange(of: active) { _, active in if active { session.startSheet = nil } }
    }

    private var actions: HomeActions {
        HomeActions(
            startLive: {
                settingUp = session.liveEntry == .setup
                session.requestLive()
            },
            startTalk: { Task { await session.startTalkFallback() } },
            connect: { session.startSheet = .connection },
            settings: { settingUp = false; session.startSheet = .settings },
            stop: { Task { await session.stop() } },
            send: { text in Task { await session.submit(text) } },
            skipReply: { session.stopReply() },
            forget: { Task { await session.forget() } },
            dismissPointer: { session.dismissPointer() })
    }

    /// Live begins only here, after its consent sheet has closed with an explicit choice.
    private func startChosenLive() {
        settingUp = false
        guard let actions = liveSelection else { return }
        liveSelection = nil
        Task { await session.startLive(actions: actions) }
    }
}

extension HomeState {
    @MainActor init(_ session: SessionController) {
        self.init(running: session.isRunning, starting: session.isStarting, stopping: session.isStopping,
                  checking: session.checking, paired: session.paired, online: session.online, memory: session.memoryEnabled,
                  entry: session.liveEntry, offersTalk: session.offersTalk,
                  liveActions: session.live?.allowsActions, activity: session.liveActivity,
                  phase: session.phase, label: session.label, heard: session.heard, reply: session.lastReply,
                  progress: session.liveProgress, timing: session.live == nil ? "" : session.liveTiming,
                  problem: session.problem, touchStatus: session.touchStatus, speaking: session.speaking,
                  level: Double(session.level), replyLevel: session.replyLevel, pointer: session.pointer.map(Snapshot.init))
    }
}
