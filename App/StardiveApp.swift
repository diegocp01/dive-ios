// Modified for Dive from Stardive. See NOTICE.
import AppIntents
import SwiftUI

@main
struct StardiveApp: App {
    @StateObject private var session = SessionController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
        }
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
