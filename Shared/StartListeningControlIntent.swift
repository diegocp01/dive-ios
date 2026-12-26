// Modified for Dive from Stardive. See NOTICE.
import AppIntents
import Foundation

struct ControlFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Recording intents execute in the app process. The extension only describes the button.
struct StartListeningControlIntent: AudioRecordingIntent {
    static var title: LocalizedStringResource = "Start listening"
    static var isDiscoverable: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @MainActor func perform() async throws -> some IntentResult {
        try await start()
        return .result()
    }

    @MainActor private func start() async throws {
        #if DIVE_APP
        try await SessionController.shared.startFromControl()
        #else
        throw ControlFailure(message: "Open Dive to start listening.")
        #endif
    }
}
