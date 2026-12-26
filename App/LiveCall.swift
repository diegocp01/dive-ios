import AgentLoop
import ActionModels
import AVFoundation
import RunnerClient
import StardiveProtocol

/// Only the paired helper supplies lock state. A missing reply is distinct
/// from a locked phone. Both must stop the request.
protocol LiveLockChecking: Sendable {
    func liveLockState() async throws -> Bool?
}

extension RunnerClient: LiveLockChecking {
    func liveLockState() async throws -> Bool? {
        try await call("is_locked", timeout: 2)["locked"]?.boolValue
    }
}

/// A new lease for every utterance. Revoke synchronously before cancelling
/// the loop, including if a runner read is still in flight.
final class LivePhone: PhoneControl, @unchecked Sendable {
    private let lock = NSLock()
    private var revoked = false
    private let phone: any PhoneControl & LiveLockChecking
    private let frames: LiveFrames

    init(_ phone: any PhoneControl & LiveLockChecking, frames: LiveFrames) {
        self.phone = phone
        self.frames = frames
    }

    func revoke() { lock.withLock { revoked = true } }

    private func check() throws {
        guard !lock.withLock({ revoked }), frames.valid else { throw CancellationError() }
        try Task.checkCancellation()
    }

    static func requireUnlocked(_ runner: any LiveLockChecking) async throws {
        let value = try? await runner.liveLockState()
        try Task.checkCancellation()
        guard let value else { throw LiveFailure.unknownLock }
        if value { throw LiveFailure.locked }
    }

    private func checkUnlock() async throws {
        try check()
        do {
            try await Self.requireUnlocked(phone)
        } catch let reason as LiveFailure {
            try check()
            frames.invalidate(reason)
            throw reason
        }
        try check()
    }

    func observe(includeImage: Bool) async throws -> Observation {
        try check()
        try await checkUnlock()
        let screen = try await phone.observe(includeImage: includeImage)
        try check()
        return screen
    }

    func perform(_ action: Action, decidedFrom old: Observation) async throws {
        try check()
        switch action {
        case .home, .wait: break
        case .swipe where old.width == 0: break // Local paging, no screen target.
        default:
            let current = try await observe(includeImage: false)
            guard !old.appBundleID.isEmpty, current.appBundleID == old.appBundleID,
                  current.width == old.width, current.height == old.height,
                  current.keyboardVisible == old.keyboardVisible else { throw ChangedScreen() }
            switch action {
            case .tap(let index):
                guard let element = old.element(index), current.element(index) == element else { throw ChangedScreen() }
            case .tapPoint, .gesture, .type, .enter:
                guard current.elements == old.elements else { throw ChangedScreen() }
            default: break
            }
        }
        try await checkUnlock()
        try await phone.perform(action, decidedFrom: old)
    }

    struct ChangedScreen: LocalizedError {
        var errorDescription: String? { "Screen changed. Please repeat the request." }
    }
}

@MainActor
final class LiveCall {
    private let peer = LivePeer()
    private let screen = LiveScreen()
    private let phone: (any PhoneControl & LiveLockChecking)?
    private let key: String
    private var turns = LiveTurns()
    private var connecting: Task<Void, Never>?
    private var videoCheck: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var interrupt: NSObjectProtocol?
    private var closed = false
    private var ready = false
    private var selectedAt: TimeInterval?
    private var startedAt: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var action: (id: String, lease: LivePhone, loop: AgentLoop, task: Task<Void, Never>)?

    var progress: ((String) -> Void)?
    var update: ((String, String, String) -> Void)?
    var preview: ((ScreenPointer) -> Void)?
    var finished: ((String) -> Void)?
    var allowsActions: Bool { phone != nil }

    init(key: String, phone: (any PhoneControl & LiveLockChecking)?) {
        self.key = key
        self.phone = phone
    }

    func start() throws {
        startedAt = now
        peer.onFailure = { [weak self] in self?.end(.connection) }
        peer.onEvent = { [weak self] event in self?.receive(event) }
        screen.ended = { [weak self] reason in self?.end(reason) }
        screen.selected = { [weak self] in
            guard let self, !closed else { return }
            selectedAt = now
            update?("Connecting", "Keep Dive open until Live is ready.", "")
            connecting = Task { [weak self] in
                guard let self else { return }
                do {
                    try Task.checkCancellation()
                    try await screen.start()
                    while !screen.frames.ready {
                        guard screen.frames.valid else { throw LiveFailure.capture }
                        try await Task.sleep(for: .milliseconds(80))
                    }
                    try Task.checkCancellation()
                    try await peer.connect(key: key, actions: allowsActions)
                } catch {
                    if !Task.isCancelled { end(error as? LiveFailure ?? .connection) }
                }
            }
        }
        interrupt = NotificationCenter.default.addObserver(forName: AVAudioSession.didBecomeInactiveNotification,
                                                            object: nil, queue: .main) { [weak self] note in
            guard let context = note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext,
                  context.source == .system else { return }
            Task { @MainActor in self?.end(.connection) }
        }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            }
        }
        try screen.present()
    }

    private func tick() {
        guard !closed else { return }
        if let failure = screen.frames.failure { end(failure); return }
        guard let selectedAt else {
            if now - startedAt > 90 { end(.timeout) }
            return
        }
        guard ready else {
            if now - selectedAt > 30 { end(.timeout) }
            return
        }
        if now - selectedAt >= 600 { close(); finished?("Live ended at the ten-minute limit."); return }
        if let frame = screen.frames.next(now: now) { peer.frame(frame) }
        if let request = turns.take(now: now) {
            guard let phone, action == nil, !request.text.isEmpty else {
                progress?("No matching speech · Repeat the request")
                peer.report(request.id, "No action taken. Ask for a fresh spoken command.")
                return
            }
            run(request, phone: phone)
        }
    }

    private func receive(_ event: LiveEvent) {
        guard !closed else { return }
        switch event.type {
        case "session.started":
            guard !ready, screen.frames.ready else { end(.capture); return }
            ready = true
            peer.enableMedia()
            videoCheck = Task { [weak self] in
                var previous = 0
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                    guard let self, !closed else { return }
                    let bytes = await peer.sentVideoBytes()
                    guard !Task.isCancelled else { return }
                    guard bytes > previous else { end(.video); return }
                    previous = bytes
                }
            }
            if allowsActions { progress?("Dive Touch ready") }
            update?("Live", allowsActions ? "Ask me to open an app." : "Ask about your screen.", "")
        case "session.closed": end(nil)
        case "error", "session.error": end(.connection)
        case "session.input_transcript.delta", "session.output_transcript.delta":
            guard ready else { return }
            if event.type == "session.input_transcript.delta", event.delta?.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty == false {
                cancelAction(report: true)
            }
            turns.append(event, now: now)
            if turns.stopRequested { end(nil); return }
            update?(action == nil ? "Live" : "Live · Acting", turns.input, turns.output)
        case "session.delegation.created":
            guard ready else { return }
            if !allowsActions {
                if let item = event.delegation, item.target == "client" {
                    peer.report(item.id, "Read-only. Give spoken guidance only.")
                }
            } else {
                if turns.accept(event, now: now) {
                    progress?("Action requested · Matching speech")
                }
            }
        default: break
        }
    }

    private func run(_ request: LiveTurns.Request, phone: any PhoneControl & LiveLockChecking) {
        progress?("Checking with Dive Touch")
        let lease = LivePhone(phone, frames: screen.frames)
        var config = AgentLoopConfig()
        config.manualCommit = true
        config.verifyActions = true
        config.compareScreens = true
        config.startsWhileSpeaking = false
        config.maxTapsTogether = 1
        config.showPointer = { [weak self] pin in
            await self?.show(pin, for: request.id)
        }
        let loop = AgentLoop(phone: lease, model: DiveModel(key: key), config: config)
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            await loop.handle(utterance: request.text)
            var began = false
            for await status in loop.statuses {
                guard let self, !Task.isCancelled, action?.id == request.id else { return }
                if status.phase == .listening && !began { continue }
                began = true
                if status.phase == .done || status.phase == .error || status.phase == .listening {
                    let result = status.phase == .listening ? "Gesture issued. Check the current screen."
                        : "\(status.label). \(status.detail)"
                    cancelAction(report: false)
                    if let failure = screen.frames.failure { end(failure); return }
                    progress?(status.phase == .error ? "Action stopped" : "Action request finished")
                    peer.report(request.id, "Phone status: \(result)")
                    update?("Live", request.text, result)
                    return
                }
                if status.phase == .acting { progress?("Dive Touch · Acting") }
                update?("Live · \(status.label)", request.text, turns.output)
            }
        }
        action = (request.id, lease, loop, task)
    }

    private func show(_ pin: ScreenPointer, for id: String) {
        if action?.id == id { preview?(pin) }
    }

    private func cancelAction(report: Bool) {
        guard let previous = action else { return }
        action = nil
        previous.lease.revoke()
        previous.task.cancel()
        Task { await previous.loop.stop() }
        if report { progress?("Interrupted by speech"); peer.report(previous.id, "Interrupted. No further steps requested.") }
    }

    private func end(_ reason: LiveFailure?) {
        guard !closed else { return }
        close()
        finished?(reason?.localizedDescription ?? "")
    }

    func close() {
        guard !closed else { return }
        closed = true
        cancelAction(report: false)
        connecting?.cancel()
        timer?.cancel()
        videoCheck?.cancel()
        if let interrupt { NotificationCenter.default.removeObserver(interrupt) }
        screen.stop()
        peer.close()
        turns = LiveTurns()
    }
}
