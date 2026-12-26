import Foundation

/// Everything the main screen shows, as plain values. `ContentView` fills it from the
/// running session, previews and tests fill it by hand.
struct HomeState {
    var running = false
    var starting = false
    var stopping = false
    var checking = false
    var paired = false
    var online = false
    var memory = true
    var entry = LiveEntry.ready
    /// Talk is an explicit fallback. The session decides when it may be offered.
    var offersTalk = false

    /// Set while a Live call exists. `true` when the person allowed phone actions.
    var liveActions: Bool?
    var activity = LiveActivity.connecting
    var phase = StardiveActivityAttributes.Phase.listening
    var label = ""
    var heard = ""
    var reply = ""
    var progress = ""
    var timing = ""
    var problem = ""
    var touchStatus = ""
    var speaking = false
    var level = 0.0
    var replyLevel = 0.0
    var pointer: Snapshot?

    var active: Bool { running || starting }
    var isLive: Bool { liveActions != nil }
    var canConfigure: Bool { !checking && !running && !starting && !stopping }

    var mood: DiveMood {
        guard active else {
            if checking { return .connecting }
            if problem.isEmpty { return .idle }
            return Self.endedNormally(problem) ? .disconnected : .failed
        }
        if starting { return .connecting }
        if isLive {
            switch activity {
            case .connecting: return .connecting
            case .thinking: return .thinking
            case .acting: return .acting
            case .interrupted: return .interrupted
            case .ready: return replyLevel > 0.03 ? .speaking : .listening
            }
        }
        if speaking { return .speaking }
        switch phase {
        case .listening, .done: return label == "Mic paused" ? .disconnected : .listening
        case .thinking: return label == "Mic paused" ? .disconnected : .thinking
        case .acting: return .acting
        case .confirming: return .confirming
        case .error: return .failed
        }
    }

    /// The loudness worth showing: the reply while Dive speaks, otherwise the microphone.
    var audibleLevel: Double { mood == .speaking ? replyLevel : level }

    /// Sessions also stop on a timer or because the person ended sharing. Those are not faults.
    static func endedNormally(_ message: String) -> Bool {
        ["Live ended", "Stopped after", "Screen sharing stopped"].contains { message.hasPrefix($0) }
    }

    var title: String {
        guard active else {
            if checking { return "Connecting to Dive Touch" }
            switch entry {
            case .setup: return "Welcome to Dive"
            case .ready: return Self.endedNormally(problem) ? "Live ended" : "Show Dive your screen and talk"
            case .retry: return Self.endedNormally(problem) ? "Sharing stopped" : "Live was interrupted"
            }
        }
        if isLive {
            switch mood {
            case .listening: return "Listening"
            case .speaking: return "Speaking"
            case .interrupted: return "Go ahead"
            default: return label.replacing("Live · ", with: "")
            }
        }
        return label
    }

    /// One sentence about what happens next. A problem replaces it, so there is never a stack of messages.
    var subtitle: String {
        guard !active, problem.isEmpty else { return "" }
        if checking { return touchStatus }
        return entry == .setup ? "Share your screen, talk naturally and let Dive help in any app. Start by adding your OpenAI key."
            : "It sees your screen, answers aloud and can act."
    }

    /// What leaves the phone, stated before anything is shared and for as long as it is.
    var disclosure: String {
        if let liveActions {
            return liveActions ? "Sharing screen and mic with OpenAI. Actions on." : "Sharing screen and mic with OpenAI. Read only."
        }
        if active { return online ? "Transcript and screenshots go to OpenAI." : "Speech and commands stay on this iPhone." }
        return entry == .setup ? "" : "Nothing is shared until you confirm."
    }

    var talkDisclosure: String {
        online ? "Talk sends screenshots and transcripts to Terra. Turn off Use OpenAI for local commands."
            : "On-device voice and text commands."
    }
}

/// What the person can do from the main screen.
struct HomeActions {
    var startLive: () -> Void = {}
    var startTalk: () -> Void = {}
    var connect: () -> Void = {}
    var settings: () -> Void = {}
    var stop: () -> Void = {}
    var send: (String) -> Void = { _ in }
    var skipReply: () -> Void = {}
    var forget: () -> Void = {}
    var dismissPointer: () -> Void = {}
}
