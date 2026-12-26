// Modified for Dive from Stardive. See NOTICE.
import SwiftUI
import AgentLoop

enum ModelStatus {
    static func label(online: Bool, running: Bool, liveActions: Bool?) -> String {
        if let liveActions {
            return liveActions
                ? "GPT-Live 1.2 · Screen + mic\nSol Ultrafast · Actions enabled"
                : "GPT-Live 1.2 · Screen + mic · Read only"
        }
        if running {
            return online ? "Talk · Terra · Screen and transcript sharing" : "Talk · On-device commands"
        }
        return online ? "GPT-Live 1.2 · Voice and screen\nSol Ultrafast · Optional phone actions" : "Save an OpenAI key and turn on Use OpenAI."
    }
}

struct ContentView: View {
    @EnvironmentObject private var session: SessionController
    @State private var liveSelection: Bool?
    @State private var typed = ""
    @FocusState private var typing: Bool
    private func sendText() {
        let text = typed
        typed = ""
        typing = false
        Task { await session.submit(text) }
    }
    private let mint = Color(red: 0.48, green: 0.97, blue: 0.84)
    private var active: Bool { session.isRunning || session.isStarting }

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        Text("Dive").font(.title2.bold())
                        Spacer()
                        Button("Settings", systemImage: "gearshape") { session.startSheet = .settings }
                            .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
                            .controlSize(.large).disabled(!session.canConfigure)
                    }
                    Spacer(minLength: 0)
                    if let pointer = session.pointer {
                        PointerView(pointer: pointer, dismiss: session.dismissPointer)
                    } else {
                    ZStack {
                        Circle().fill(mint.opacity(0.11)).blur(radius: 28)
                        ForEach(0..<4) { i in
                            Circle().stroke(mint.opacity(0.24 - Double(i) * 0.05), lineWidth: 1)
                                .padding(CGFloat(i) * 11)
                        }
                        HStack(spacing: 6) {
                            ForEach(0..<7) { i in
                                let scale = [0.24,0.55,0.86,0.46,1,0.65,0.30][i]
                                Capsule().fill(mint.gradient).frame(width: 7, height: (active ? 28 + CGFloat(session.level) * 90 : 60) * scale)
                            }
                        }
                        .animation(.easeOut(duration: 0.12), value: session.level)
                    }
                    .frame(width: 170, height: 170)
                    .accessibilityHidden(true)
                    }
                    VStack(spacing: 10) {
                        Text(active ? session.label : session.liveEntry == .setup ? "Welcome to Dive" : session.liveFailed ? "Live interrupted" : "Ready for Live")
                            .foregroundStyle(.white).font(.title.bold()).minimumScaleFactor(0.75)
                        if active {
                            Text(session.heard.isEmpty ? "Leave the app and speak normally." : session.heard)
                        } else if !session.paired {
                            Text("Ask about your screen with Live. For phone actions, open Dive Touch first, then connect below and approve the pairing notification.")
                        } else {
                            Text(session.online ? "“Open Clock and show me where to start a timer.”" : "Share your screen and speak naturally. You choose whether Dive can take actions.")
                        }
                    }
                    .foregroundStyle(.secondary)
                    if !session.problem.isEmpty {
                        Text(session.problem).font(.callout).foregroundStyle(.orange)
                    } else if !active && !session.touchStatus.isEmpty {
                        Text(session.touchStatus).font(.callout).foregroundStyle(mint)
                    }
                    if !session.liveProgress.isEmpty {
                        Text(session.liveProgress).font(.footnote.weight(.medium)).foregroundStyle(mint)
                    }
                    if !session.liveTiming.isEmpty && (!active || session.live != nil) {
                        Text(session.liveTiming).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if !session.lastReply.isEmpty {
                        Text(session.lastReply).font(.callout).foregroundStyle(mint)
                    }
                    Spacer(minLength: 8)
                    VStack(spacing: 14) {
                        if session.isRunning && session.live == nil {
                            HStack {
                                TextField("Type a request", text: $typed).focused($typing)
                                    .multilineTextAlignment(.leading).submitLabel(.send).onSubmit(sendText)
                                Button("Send", systemImage: "arrow.up.circle.fill", action: sendText)
                                    .labelStyle(.iconOnly).font(.title2)
                                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }.padding(12).background(.white.opacity(0.08), in: Capsule())
                        }
                        Label(ModelStatus.label(online: session.online, running: session.isRunning,
                                                liveActions: session.live?.allowsActions),
                              systemImage: session.online ? "cloud" : "iphone")
                            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            if active { Task { await session.stop() } }
                            else { session.requestLive() }
                        } label: {
                            Label(active ? (session.live == nil ? "Stop listening" : "Stop Live") : session.liveEntry.title,
                                  systemImage: active ? "stop.fill" : "waveform")
                                .font(.title3.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 13)
                        }
                        .accessibilityIdentifier(active ? "stop-button" : "live-button")
                        .buttonStyle(.borderedProminent).tint(active ? .red : mint)
                        .foregroundStyle(active ? .white : .black)
                        .disabled(session.isStopping || session.checking)
                        if session.offersTalk {
                            VStack(spacing: 4) {
                                Button("Use Talk instead") { Task { await session.startTalkFallback() } }
                                    .accessibilityIdentifier("talk-fallback")
                                Text(session.online
                                     ? "Talk sends screenshots and transcripts to Terra. Turn off Use OpenAI for local commands."
                                     : "On-device voice and text commands.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if active {
                            if session.speaking {
                                Button("Skip reply") { session.stopReply() }
                            } else {
                                Text("Say “Stop listening” to end voice input.").font(.footnote)
                            }
                            if session.live == nil && session.online && session.memoryEnabled {
                                Button("Clear session memory") { Task { await session.forget() } }
                                    .font(.footnote)
                            }
                        } else if session.paired {
                            HStack(spacing: 24) {
                                Button("Check link") { Task { await session.checkTouch() } }
                                Button("End Automation") { Task { await session.endAutomation() } }
                            }.font(.subheadline).disabled(session.checking)
                        } else {
                            Button(session.checking ? "Connecting…" : "Connect Dive Touch") {
                                Task { await session.checkTouch() }
                            }.disabled(!session.canConfigure)
                            Text("“Automation Running” is the iOS touch helper.").font(.footnote)
                        }
                    }
                }
                .frame(maxWidth: 450, minHeight: max(0,g.size.height - 44))
                .padding(.horizontal, 26).padding(.vertical, 22)
                .frame(maxWidth: .infinity)
            }
        }
        .multilineTextAlignment(.center)
        .background(LinearGradient(colors: [Color(red: 0.03,green: 0.11,blue: 0.14),.black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .tint(mint)
        .sheet(item: $session.startSheet, onDismiss: {
            guard let actions = liveSelection else { return }
            liveSelection = nil
            Task { await session.startLive(actions: actions) }
        }) { sheet in
            switch sheet {
            case .settings:
                SettingsView().disabled(!session.canConfigure)
            case .live:
                LiveConsent(paired: session.paired) { actions in
                    liveSelection = actions
                    session.startSheet = nil
                }
            }
        }
        .onChange(of: session.isRunning) { _, active in if !active { typed = "" } }
    }
}

private struct LiveConsent: View {
    let paired: Bool
    let choose: (Bool?) -> Void
    @State private var actions = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Screen and microphone", systemImage: "waveform.circle.fill").font(.headline)
                    Text("OpenAI receives live video of your entire display and microphone audio, even in other apps. Hide notifications and stop before opening private screens.")
                    Text("GPT-Live 1.2 replies aloud and remembers this call. Use headphones. Stop Live or end screen sharing to disconnect.")
                }
                Section {
                    Toggle("Allow phone actions", isOn: $actions).disabled(!paired)
                    Text(actions
                         ? "Dive Touch can tap, swipe and type. GPT-6.2 Sol Ultrafast receives spoken requests, recent context, screenshots and controls. Nearby voices can trigger actions. Stay present."
                         : paired ? "Read only. Ask questions about what you see." : "Read only. Connect Dive Touch first to enable actions.")
                }
                Section {
                    Text("About $0.07 per active minute plus separate Sol Ultrafast action charges. Live ends after 10 minutes.")
                    Button("Share screen and microphone") { choose(actions) }
                        .font(.headline).frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Start Live")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choose(nil) } } }
        }
    }
}

private struct PointerView: View {
    let pointer: ScreenPointer
    let dismiss: () -> Void
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label(pointer.guidance ? "Guide" : "Last target", systemImage: "cursorarrow.rays")
                    .font(.headline)
                Spacer()
                Button("Dismiss", systemImage: "xmark.circle.fill", action: dismiss)
                    .labelStyle(.iconOnly).font(.title2)
            }
            if scene == .active, let data = pointer.jpeg, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
                    .overlay {
                        GeometryReader { geometry in
                            ForEach(Array(pointer.targets.enumerated()), id: \.offset) { i, p in
                                let last = i == pointer.targets.count - 1
                                ZStack {
                                    Circle().fill(.mint.opacity(0.20))
                                    Circle().stroke(.black, lineWidth: 5)
                                    Circle().stroke(.mint, lineWidth: 3)
                                    if pointer.targets.count > 1 {
                                        Text("\(i+1)").font(.caption.bold()).foregroundStyle(.white)
                                            .padding(3).background(.black, in: Circle())
                                    } else {
                                        Image(systemName: "cursorarrow").foregroundStyle(.white)
                                            .shadow(color: .black, radius: 2).offset(x: 11, y: 11)
                                    }
                                }
                                .frame(width: last ? 34 : 25, height: last ? 34 : 25)
                                .position(x: p.x * geometry.size.width, y: p.y * geometry.size.height)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .frame(maxHeight: 380).privacySensitive()
            }
            Text(pointer.caption).font(.callout).foregroundStyle(.white)
            Text("Snapshot · Clears automatically").font(.caption).foregroundStyle(.secondary)
        }.padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
    }
}
