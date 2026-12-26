#if DEBUG
import SwiftUI

/// Design states without a microphone, a network or a helper. Launch a debug build with
/// `-DiveDemo listening`. Nothing here can start a session or make a request.
enum DemoScene: String, CaseIterable {
    case welcome, live, offline, connecting, listening, speaking, thinking, acting, interrupted
    case confirming, disconnected, failed, typing, snapshot, checking
    case consent, pairing, paired, settings, openai, about, advanced, privacy, moods, activity

    static var requested: DemoScene? { UserDefaults.standard.string(forKey: "DiveDemo").flatMap(DemoScene.init) }

    func state(level: Double) -> HomeState {
        var s = HomeState(paired: true, online: true)
        func live(_ activity: LiveActivity, _ label: String, heard: String = "", reply: String = "", progress: String = "") {
            s.running = true; s.liveActions = true; s.activity = activity; s.label = label
            s.heard = heard; s.reply = reply; s.progress = progress
            s.timing = "Transcript to first action · 0.84 s"
        }
        switch self {
        case .welcome: s.paired = false; s.online = false; s.entry = .setup
        case .offline: s.online = false; s.entry = .setup; s.offersTalk = true
        case .checking: s.checking = true; s.touchStatus = "Hold the Dive Touch notification and choose Allow if asked."
        case .connecting: live(.connecting, "Connecting", heard: "Keep Dive open until Live is ready."); s.running = false; s.starting = true
        case .listening: live(.ready, "Live", heard: "What’s on my calendar this afternoon"); s.level = level
        case .speaking:
            live(.ready, "Live", heard: "What’s on my calendar this afternoon?", reply: "Two things. A design review at three, then dinner with Sam at seven.")
            s.replyLevel = max(0.05, level)
        case .thinking: live(.thinking, "Live · Thinking", heard: "Open Clock and start a ten minute timer", progress: "Checking with Dive Touch")
        case .acting: live(.acting, "Live · Tapping", heard: "Open Clock and start a ten minute timer", progress: "Dive Touch · Acting")
        case .interrupted: live(.interrupted, "Live", heard: "Wait, make it fifteen", progress: "Interrupted by speech")
        case .confirming: s.running = true; s.phase = .confirming; s.label = "Confirming"; s.heard = "Send “On my way” to Sam"
        case .disconnected: s.problem = "Live ended at the ten-minute limit."
        case .failed: s.problem = "Live disconnected. Check your network and try again."; s.entry = .retry; s.offersTalk = true
        case .typing: s.running = true; s.phase = .listening; s.label = "Listening"; s.level = level
        case .snapshot:
            s.running = true; s.phase = .acting; s.label = "Tapping"; s.heard = "Start a ten minute timer"; s.pointer = Self.pointer
        default: break
        }
        return s
    }

    private static var pointer: Snapshot? {
        let size = CGSize(width: 420, height: 300)
        let image = UIGraphicsImageRenderer(size: size).image { c in
            UIColor.systemGray6.setFill(); c.fill(CGRect(origin: .zero, size: size))
            UIColor.systemGray4.setFill()
            for i in 0..<3 { UIBezierPath(roundedRect: CGRect(x: 30, y: 40 + i * 80, width: 360, height: 56), cornerRadius: 14).fill() }
        }
        return Snapshot(targets: [.init(x: 0.79, y: 0.49)], jpeg: image.jpegData(compressionQuality: 0.9),
                             caption: "Tap Start", guidance: false)
    }
}

struct DemoView: View {
    let scene: DemoScene

    var body: some View {
        switch scene {
        case .consent: home(.live).sheet(isPresented: .constant(true)) { LiveConsent(paired: true) { _ in } }
        case .pairing, .paired:
            home(.live).sheet(isPresented: .constant(true)) {
                NavigationStack {
                    ConnectionContent(paired: scene == .paired, checking: false, status: scene == .paired ? "Connected and unlocked." : "",
                                      problem: "", check: {}, end: {})
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") {} } }
                }.tint(DivePalette.accent)
            }
        case .settings: home(.live).sheet(isPresented: .constant(true)) { SettingsView() }
        case .openai: home(.live).sheet(isPresented: .constant(true)) { SettingsView(start: .openAI) }
        case .about: home(.live).sheet(isPresented: .constant(true)) { SettingsView(start: .about) }
        case .advanced: home(.live).sheet(isPresented: .constant(true)) { SettingsView(start: .advanced) }
        case .privacy: home(.live).sheet(isPresented: .constant(true)) { SettingsView(start: .privacy) }
        case .moods: moods
        case .activity: home(.live).task { await Self.showActivity() }
        default: home(scene)
        }
    }

    /// A made-up voice. The real app only ever shows measured levels.
    private func home(_ scene: DemoScene) -> some View {
        TimelineView(.animation(minimumInterval: 0.1)) { clock in
            let t = clock.date.timeIntervalSinceReferenceDate
            HomeView(state: scene.state(level: abs(sin(t * 3.1) * sin(t * 1.3)) * 0.8 + 0.1), actions: HomeActions())
        }
        .tint(DivePalette.accent)
    }

    /// Puts a sample Live Activity on the Lock Screen. `-DiveDemoPhase acting` picks its phase.
    private static func showActivity() async {
        let phase = UserDefaults.standard.string(forKey: "DiveDemoPhase").flatMap(StardiveActivityAttributes.Phase.init) ?? .listening
        let state: IslandController.State = switch phase {
        case .listening: .init(phase: phase, label: "Listening", heard: "What’s on my calendar this afternoon")
        case .thinking: .init(phase: phase, label: "Thinking", heard: "Open Clock and start a ten minute timer")
        case .acting: .init(phase: phase, label: "Tapping", heard: "Open Clock and start a ten minute timer", pointerX: 0.7, pointerY: 0.4)
        case .confirming: .init(phase: phase, label: "Confirming", heard: "Send “On my way” to Sam", countdown: 5)
        case .done: .init(phase: phase, label: "Done", heard: "Your timer is running.")
        case .error: .init(phase: phase, label: "Stopped", heard: "Dive Touch disconnected.")
        }
        await island.start(state)
    }
    private static let island = IslandController()

    private var moods: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: Space.xl) {
                ForEach(DiveMood.allCases, id: \.self) { mood in
                    VStack(spacing: Space.m) {
                        LivingForm(mood: mood, level: 0.6).frame(height: 120)
                        Text(mood.rawValue.capitalized).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.padding(Space.xl)
        }.background(DivePalette.paper)
    }
}
#endif
