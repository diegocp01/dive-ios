// Modified for Dive from Stardive. See NOTICE.
import AppIntents
import Foundation

struct ControlFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Open the same consent screen as Start Dive without starting a recording.
struct StartListeningControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Dive"
    static var isDiscoverable: Bool = false
    static var openAppWhenRun: Bool = true
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @MainActor func perform() async throws -> some IntentResult {
        #if DIVE_APP
        SessionController.shared.requestLive()
        #endif
        return .result()
    }
}
