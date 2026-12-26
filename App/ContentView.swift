// Modified for Dive from Stardive. See NOTICE.
import SwiftUI
import AgentLoop

struct ContentView: View {
    @EnvironmentObject private var session: SessionController
    @State private var settings = false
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
                        Button("Settings", systemImage: "gearshape") { settings = true }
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
                        Text(active ? session.label : session.paired ? "Ready to talk" : "Connect Dive Touch")
                            .foregroundStyle(.white).font(.title.bold()).minimumScaleFactor(0.75)
                        if active {
                            Text(session.heard.isEmpty ? "Leave the app and speak normally." : session.heard)
                        } else if !session.paired {
                            Text("Open Dive Touch and allow notifications. Come back and tap Connect. Press and hold the pairing notification, then choose Allow.")
                        } else {
                            Text(session.online ? "“Open Clock and show me where to start a timer.”" : "Say “Open Calculator”, then “Tap seven”.")
                        }
                    }
                    .foregroundStyle(.secondary)
                    if !session.problem.isEmpty {
                        Text(session.problem).font(.callout).foregroundStyle(.orange)
                    } else if !active && !session.touchStatus.isEmpty {
                        Text(session.touchStatus).font(.callout).foregroundStyle(mint)
                    }
                    if !session.lastReply.isEmpty {
                        Text(session.lastReply).font(.callout).foregroundStyle(mint)
                    }
                    Spacer(minLength: 8)
                    VStack(spacing: 14) {
                        if session.isRunning {
                            HStack {
                                TextField("Type a request", text: $typed).focused($typing)
                                    .multilineTextAlignment(.leading).submitLabel(.send).onSubmit(sendText)
                                Button("Send", systemImage: "arrow.up.circle.fill", action: sendText)
                                    .labelStyle(.iconOnly).font(.title2)
                                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }.padding(12).background(.white.opacity(0.08), in: Capsule())
                        }
                        Label(session.online ? "Terra · Screen and transcript sharing" : "On device · Basic commands",
                              systemImage: session.online ? "cloud" : "iphone")
                            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        Button {
                            Task {
                                if active { await session.stop() }
                                else if !session.paired { await session.checkTouch() }
                                else { await session.start() }
                            }
                        } label: {
                            Label(active ? "Stop listening" : session.checking ? "Connecting…" : session.paired ? "Talk" : "Connect",
                                  systemImage: active ? "stop.fill" : session.paired ? "waveform" : "link")
                                .font(.title3.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 13)
                        }
                        .accessibilityIdentifier("talk-button")
                        .buttonStyle(.borderedProminent).tint(active ? .red : mint)
                        .foregroundStyle(active ? .white : .black)
                        .disabled(session.isStopping || session.checking)
                        if active {
                            if session.speaking {
                                Button("Skip reply") { session.stopReply() }
                            } else {
                                Text("Say “Stop listening” to end voice input.").font(.footnote)
                            }
                            if session.online && session.memoryEnabled {
                                Button("Clear session memory") { Task { await session.forget() } }
                                    .font(.footnote)
                            }
                        } else if session.paired {
                            HStack(spacing: 24) {
                                Button("Check link") { Task { await session.checkTouch() } }
                                Button("End Automation") { Task { await session.endAutomation() } }
                            }.font(.subheadline).disabled(session.checking)
                        } else {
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
        .sheet(isPresented: $settings) { SettingsView().disabled(!session.canConfigure) }
        .onChange(of: session.isRunning) { _, active in if !active { typed = "" } }
        .onChange(of: session.canConfigure) { _, idle in if !idle { settings = false } }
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
