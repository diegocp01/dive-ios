// Modified for Dive from Stardive. See NOTICE.
import AppIntents
import SwiftUI

@main
struct StardiveApp: App {
    @StateObject private var session = SessionController.shared

    var body: some Scene {
        WindowGroup {
            root.environmentObject(session)
        }
    }
}

private extension StardiveApp {
    @ViewBuilder var root: some View {
        #if DEBUG
        if let scene = DemoScene.requested { DemoView(scene: scene) } else { ContentView() }
        #else
        ContentView()
        #endif
    }
}

/// Open setup or Live consent from the Action Button, Shortcuts or Siri.
struct StartSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Dive"
    static var description = IntentDescription("Open Dive to review Live sharing options.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        SessionController.shared.requestLive()
        return .result()
    }
}

struct StardiveShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSessionIntent(),
            phrases: ["Start \(.applicationName)"],
            shortTitle: "Start Dive",
            systemImageName: "waveform"
        )
    }
}
