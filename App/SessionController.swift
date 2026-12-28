// Modified for Dive from Stardive. See NOTICE.
import ActionModels
import AgentLoop
import AVFoundation
import Combine
import Foundation
import RunnerClient
import UIKit
import StardiveProtocol

enum LiveEntry {
    case setup, ready, retry

    init(online: Bool, failed: Bool) {
        self = !online ? .setup : failed ? .retry : .ready
    }

    var title: String {
        switch self {
        case .setup: "Set Up Live"
        case .ready: "Start Live"
        case .retry: "Retry Live"
        }
    }

    func offersTalk(paired: Bool) -> Bool { paired && self != .ready }
}

/// One voice session: microphone and speech in, actions on the phone, Dynamic Island out.
@MainActor
final class SessionController: ObservableObject {
    typealias Phase = StardiveActivityAttributes.Phase

    enum Failure: Error, CustomStringConvertible {
        case microphoneDenied
        var description: String {
            switch self {
            case .microphoneDenied: "Microphone access was denied."
            }
        }
    }

    static let shared = SessionController()

    @Published private(set) var hasKey = SecretStore.get(.openai) != nil
    @Published private(set) var paired = SecretStore.get(.runner) != nil
    @Published private(set) var checking = false
    @Published private(set) var touchStatus = ""
    /// The display size Dive Touch last reported, for diagnostics.
    @Published private(set) var touchScreen = ""
    @Published private(set) var lastReply = ""
    @Published var useCloud = UserDefaults.standard.bool(forKey: "duoCloud") {
        didSet { UserDefaults.standard.set(useCloud, forKey: "duoCloud") }
    }
    @Published var speakReplies = UserDefaults.standard.bool(forKey: "speakReplies") {
        didSet { UserDefaults.standard.set(speakReplies, forKey: "speakReplies") }
    }
    @Published var memoryEnabled = UserDefaults.standard.object(forKey: "sessionMemory") as? Bool ?? true {
        didSet { UserDefaults.standard.set(memoryEnabled, forKey: "sessionMemory") }
    }
    @Published private(set) var speaking = false
    private let speaker = ReplySpeaker()
    var online: Bool { hasKey && useCloud }

    enum StartSheet: String, Identifiable {
        case settings, live, connection
        var id: String { rawValue }
    }
    @Published var startSheet: StartSheet?
    @Published private(set) var liveFailed = false
    var liveEntry: LiveEntry { LiveEntry(online: online, failed: liveFailed) }
    var offersTalk: Bool { canConfigure && liveEntry.offersTalk(paired: paired) }

    @Published private(set) var isStarting = false
    @Published private(set) var isStopping = false
    @Published private(set) var isRunning = false
    var canConfigure: Bool { !checking && !isRunning && !isStarting && !isStopping }
    @Published private(set) var phase: Phase = .listening
    @Published private(set) var label = "Idle"
    @Published private(set) var heard = ""
    @Published private(set) var utterances: [String] = []
    @Published private(set) var problem = ""
    @Published private(set) var level: Float = 0

    @Published private(set) var pointer: ScreenPointer?
    private var clearPreview: Task<Void, Never>?

    func dismissPointer() {
        clearPreview?.cancel()
        pointer = nil
        show(phase, label, heard: heard)
    }

    private func preview(_ pin: ScreenPointer) {
        guard isRunning else { return }
        clearPreview?.cancel()
        pointer = pin
        show(phase, label, heard: heard)
        clearPreview = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(pin.guidance ? 45 : 20)) } catch { return }
            self?.dismissPointer()
        }
    }

    @Published private(set) var liveProgress = ""
    @Published private(set) var liveTiming = ""
    @Published private(set) var liveOutcome = ""
    @Published private(set) var live: LiveCall?
    @Published private(set) var liveActivity = LiveActivity.connecting
    @Published private(set) var replyLevel = 0.0
    private var calm: Task<Void, Never>?

    /// An interruption is a moment, not a state. Return to listening unless something new began.
    private func follow(_ activity: LiveActivity) {
        calm?.cancel()
        liveActivity = activity
        guard activity == .interrupted else { return }
        calm = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
            self?.liveActivity = .ready
        }
    }
    private let mic = MicCapture()
    private var appleSpeech: SpeechPipeline?
    private var inputMonitor: AudioInputMonitor?
    private var speechName = "off"
    private let island = IslandController()
    private var loop: AgentLoop?
    private var phone: RunnerClient?
    private var work: [Task<Void, Never>] = []
    private var meter: Timer?
    private var startup: Task<Void, Error>?
    private var lastSpeech = Date()
    private var modelName = ""
    private var lastTask: TaskMetrics?
    private var log = SessionLog()

    private init() {
        DiveProvisioning.prepare()
        settingsDidChange()
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.stop() }
        }
        NotificationCenter.default.addObserver(forName: .stardiveStopRequested, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.stop() }
        }
        NotificationCenter.default.addObserver(forName: .stardiveCancelRequested, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.loop?.cancelPendingConfirmation() }
        }
    }

    // MARK: - Lifecycle

    func settingsDidChange() {
        if canConfigure {
            hasKey = SecretStore.get(.openai) != nil
            liveFailed = false
            if !hasKey { useCloud = false }
            problem = ""
        }
    }

    /// All entry points require foreground consent, even after a previous Live call.
    func requestLive() {
        guard canConfigure, startSheet == nil else { return }
        startSheet = online ? .live : .settings
    }

    func startTalkFallback() async {
        guard offersTalk, startSheet == nil, UIApplication.shared.isProtectedDataAvailable else { return }
        isStarting = true
        defer {
            startup = nil
            isStarting = false
        }
        problem = ""
        utterances = []
        liveTiming = ""
        liveOutcome = ""
        lastReply = ""
        lastTask = nil
        log.add("session started")
        phase = .thinking
        label = "Starting"
        heard = ""
        let startup = Task { [self] in
            let model = DiveModel(key: online ? SecretStore.get(.openai) : nil)
            try prepareSpeech()
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.microphoneDenied }
            try Task.checkCancellation()
            await island.start(.init(phase: .thinking, label: "Starting", heard: ""))
            try Task.checkCancellation()
            let phone = try await connectRunner()
            try Task.checkCancellation()
            self.phone = phone
            var config = AgentLoopConfig()
            config.manualCommit = true
            config.verifyActions = online
            config.sessionMemory = online && memoryEnabled
            config.compareScreens = true
            config.showPointer = { [weak self] pin in await self?.preview(pin) }
            config.startsWhileSpeaking = online
            config.correctionWindow = 0
            config.maxEarlyModelCalls = 2
            let loop = AgentLoop(phone: LoggedPhone(phone: phone, log: log), model: model, config: config)
            self.loop = loop
            modelName = model.name
            try await startListening(loop: loop)
            follow(loop)
        }
        self.startup = startup
        do {
            try await startup.value
            if startup.isCancelled { throw CancellationError() }
        } catch {
            if !startup.isCancelled { problem = describe(error) }
            await teardown()
            await island.end()
            label = "Idle"
            return
        }

        isRunning = true
        monitorInput()
        lastSpeech = .now
        if !island.lastError.isEmpty { problem = island.lastError }
        meter = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                if Date().timeIntervalSince(self.lastSpeech) > 180, self.phase == .listening {
                    await self.stop()
                    self.problem = "Stopped after three minutes without a command."
                    return
                }
                let stats = self.mic.stats
                self.inputMonitor?.check(buffers: stats.buffers)
                if self.inputMonitor?.paused == false, self.level != stats.level {
                    self.level = stats.level
                }
            }
        }
    }

    /// Only the foreground consent sheet calls this.
    func startLive(actions: Bool) async {
        guard canConfigure, online, UIApplication.shared.isProtectedDataAvailable,
              let key = SecretStore.get(.openai) else { return }
        isStarting = true
        defer { startup = nil; isStarting = false }
        problem = ""
        liveTiming = ""
        liveOutcome = ""
        liveFailed = false
        label = "Preparing Live"
        let startup = Task { [self] in
            guard await AVAudioApplication.requestRecordPermission() else { throw Failure.microphoneDenied }
            try Task.checkCancellation()
            let runner = actions ? try await connectRunner() : nil
            if let runner { try await LivePhone.requireUnlocked(runner) }
            try Task.checkCancellation()
            await island.start(.init(phase: .thinking, label: "Preparing Live", heard: ""))
            try Task.checkCancellation()
            guard island.isShowing else {
                throw ControlFailure(message: "Enable Live Activities for Dive so you can stop sharing from other apps.")
            }
            let call = LiveCall(key: key, phone: runner)
            live = call
            call.outcome = { [weak self, weak call] value in
                guard let self, let call, self.live === call else { return }
                self.liveOutcome = value
            }
            call.timing = { [weak self, weak call] value in
                guard let self, let call, self.live === call else { return }
                self.liveTiming = value
            }
            liveActivity = .connecting
            call.activity = { [weak self, weak call] activity in
                guard let self, let call, self.live === call else { return }
                self.follow(activity)
            }
            call.levels = { [weak self, weak call] microphone, reply in
                guard let self, let call, self.live === call else { return }
                // Speech rarely passes half scale. Match the gain of the Talk meter.
                let input = Float(min(1, microphone * 3)), output = min(1, reply * 3)
                if self.level != input { self.level = input }
                // Fall gently, so a pause between words still reads as speaking.
                let held = max(output, self.replyLevel * 0.72)
                let next = held < 0.01 ? 0 : held
                if self.replyLevel != next { self.replyLevel = next }
            }
            call.progress = { [weak self, weak call] progress in
                guard let self, let call, self.live === call else { return }
                self.liveProgress = progress
            }
            call.update = { [weak self, weak call] title, speech, reply in
                guard let self, let call, self.live === call else { return }
                self.lastReply = reply
                self.show(.listening, title, heard: speech)
            }
            call.preview = { [weak self, weak call] pin in
                guard let call, self?.live === call else { return }
                self?.preview(pin)
            }
            call.finished = { [weak self, weak call] ending in
                guard let self, let call, self.live === call else { return }
                // Live has closed the microphone and capture. Keep the local shutdown
                // request alive briefly if another app is in front.
                let shutdown = ending.endsAutomation(paired: self.paired)
                let background = shutdown
                    ? UIApplication.shared.beginBackgroundTask(withName: "End Dive Touch")
                    : UIBackgroundTaskIdentifier.invalid
                Task { @MainActor in
                    defer {
                        if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
                    }
                    guard self.live === call else { return }
                    self.problem = ending.message
                    self.liveFailed = ending.failure?.offersTalk == true
                    await self.stop()
                    if shutdown { await self.endAutomation() }
                }
            }
            show(.thinking, "Choose your screen", heard: "Approve sharing in the iOS picker.")
            try call.start()
        }
        self.startup = startup
        do {
            try await startup.value
            guard !startup.isCancelled else { throw CancellationError() }
            isRunning = true
            island.watchForEnd { [weak self] in await self?.stop() }
        } catch {
            if !startup.isCancelled {
                problem = describe(error)
                liveFailed = (error as? LiveFailure)?.offersTalk == true || error is ControlFailure
            }
            await teardown()
            await island.end()
            label = "Idle"
        }
    }

    func stop() async {
        if let startup {
            startup.cancel()
            return
        }
        guard isRunning else { return }
        isStopping = true
        defer { isStopping = false }
        isRunning = false
        await teardown()
        level = 0
        label = "Idle"
        await island.end()
    }

    private func teardown() async {
        liveProgress = ""
        live?.close()
        live = nil
        calm?.cancel()
        liveActivity = .connecting
        replyLevel = 0
        dismissPointer()
        log.clear()
        utterances.removeAll()
        lastTask = nil
        lastReply = ""
        heard = ""
        meter?.invalidate()
        meter = nil
        inputMonitor?.stop()
        inputMonitor = nil
        work.forEach { $0.cancel() }
        work = []
        detachInput()
        speechName = "off"
        let previous = loop
        loop = nil
        phone = nil
        await previous?.stop()
    }

    private func detachInput() {
        speaker.cancel()
        speaking = false
        mic.stop()
        appleSpeech?.stop()
        appleSpeech = nil
    }

    private func monitorInput() {
        inputMonitor = AudioInputMonitor(engine: { [weak self] in self?.mic.engine }, pause: { [weak self] in
            guard let self, let loop = self.loop else { return }
            // Never join the start of a command from the old route to speech after the gap.
            self.detachInput()
            self.level = 0
            self.show(.thinking, "Mic paused", heard: "Waiting for microphone input.")
            Task {
                await loop.stop()
            }
        }, resume: { [weak self] in
            guard let self, self.isRunning, let loop = self.loop else { throw CancellationError() }
            try self.prepareSpeech()
            try await self.startListening(loop: loop)
            self.show(.listening, "Listening", heard: "")
        }, fail: { [weak self] message in
            guard let self, let loop = self.loop else { return }
            self.problem = message
            Task { [weak self] in
                guard self?.loop === loop else { return }
                await self?.stop()
            }
        })
    }

    // MARK: - Parts

    func checkTouch() async {
        guard canConfigure else { return }
        checking = true
        defer { checking = false }
        problem = ""
        touchStatus = "Hold the Dive Touch notification and choose Allow if asked."
        do {
            let client = try await connectRunner()
            try await LivePhone.requireUnlocked(client)
            let info = try await client.call("device_info")
            let w = Int(info["point_width"]?.doubleValue ?? 0)
            let h = Int(info["point_height"]?.doubleValue ?? 0)
            touchStatus = "Connected and unlocked."
            touchScreen = w > 0 && h > 0 ? "\(w) × \(h) pt" : ""
        } catch {
            touchStatus = ""
            problem = describe(error)
        }
    }

    func endAutomation() async {
        guard canConfigure, let stored = SecretStore.get(.runner),
              let credentials = try? JSONDecoder().decode(RunnerCredentials.self, from: Data(stored.utf8)) else { return }
        checking = true
        touchStatus = "Ending automation…"
        defer { checking = false }
        do {
            let response = try await RunnerClient(credentials: credentials).call("config", ["stop_server": true], timeout: 5)
            guard response["stopping"]?.boolValue == true else {
                throw RunnerError.invalidResponse("Dive Touch did not acknowledge shutdown.")
            }
            touchScreen = ""
            touchStatus = "Automation stopped. Reopen Dive Touch to reconnect."
            problem = ""
        } catch {
            touchStatus = ""
            problem = "Couldn’t confirm that Dive Touch stopped. Check the Automation Running banner."
        }
    }

    /// Uses the stored pairing with the on-phone runner, or asks the user to approve a new one.
    private func connectRunner() async throws -> RunnerClient {
        if let stored = SecretStore.get(.runner),
           let credentials = try? JSONDecoder().decode(RunnerCredentials.self, from: Data(stored.utf8)) {
            let client = RunnerClient(credentials: credentials)
            do {
                _ = try await client.call("device_info")
                return client
            } catch RunnerError.unauthorized {
                // The runner no longer knows this key; pair again below.
                SecretStore.remove(.runner)
                paired = false
            }
        }
        show(.confirming, "Pairing", heard: "Allow the pairing request notification from the runner.")
        let client = RunnerClient(credentials: nil)
        let credentials = try await client.pair(clientName: "Dive")
        paired = SecretStore.set(String(decoding: try JSONEncoder().encode(credentials), as: UTF8.self), for: .runner)
        show(.thinking, "Starting", heard: "")
        return client
    }

    private func prepareSpeech() throws {
        speechName = "apple"
    }

    private func startListening(loop: AgentLoop) async throws {
        do {
            try await SpeechPipeline.requestPermissions()
            try Task.checkCancellation()
            let appleSpeech = SpeechPipeline()
            self.appleSpeech = appleSpeech
            appleSpeech.onPartial = { [weak self, weak appleSpeech] text in
                Task { @MainActor in
                    guard let appleSpeech, self?.appleSpeech === appleSpeech else { return }
                    await self?.receive(.partial(text), from: loop)
                }
            }
            appleSpeech.onUtterance = { [weak self, weak appleSpeech] text in
                Task { @MainActor in
                    guard let appleSpeech, self?.appleSpeech === appleSpeech else { return }
                    await self?.receive(.utterance(text), from: loop)
                }
            }
            try mic.start(.native(appleSpeech.append))
            try appleSpeech.start()
            return
        }
    }

    private func follow(_ loop: AgentLoop) {
        work.append(Task { [weak self] in
            for await status in loop.statuses {
                guard !Task.isCancelled else { break }
                self?.apply(status)
            }
        })
        work.append(Task { [weak self] in
            for await metrics in loop.metrics {
                guard !Task.isCancelled else { break }
                self?.lastTask = metrics
                let early = metrics.startedEarlyBy > 0
                    ? String(format: ", started %.2f s before the sentence ended (%d early calls)", metrics.startedEarlyBy, metrics.earlyModelCalls)
                    : ""
                self?.log.add("task \(metrics.outcome): \(metrics.actions) actions, \(metrics.modelCalls) model calls, \(String(format: "%.2f", metrics.totalTime)) s after the sentence\(early)")
            }
        })
    }

    // MARK: - Events

    private func receive(_ event: SpeechEvent, from loop: AgentLoop) async {
        guard self.loop === loop, !speaking else { return }
        lastSpeech = .now
        switch event {
        case .partial(let text):
            let words = text.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if !words.isEmpty, ["clear session memory", "forget this conversation"].contains(where: { $0.hasPrefix(words) }) { return }
            if ["stop", "stop listening", "end session", "stop dive"].contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters)) {
                await loop.stop()
                return
            }
            if phase == .listening { show(.listening, "Listening", heard: text) }
            await loop.handle(partial: text)
        case .utterance(let text):
            if ["stop listening", "end session", "stop dive"].contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters)) {
                await stop()
                return
            }
            if ["forget this conversation", "clear session memory"].contains(text.lowercased().trimmingCharacters(in: .punctuationCharacters)) {
                await forget()
                return
            }
            utterances.append(text)
            log.add("heard: \(text)")
            await loop.handle(utterance: text)
        case .failed(let reason):
            log.add("speech failed: \(reason)")
            problem = reason
            await stop()
        }
    }

    /// Submit a typed instruction in the active voice session.
    func submit(_ text: String) async {
        guard isRunning, let loop else { return }
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        if speaking { stopReply() }
        await receive(.utterance(line), from: loop)
    }

    /// Sends text through the loop as if it had been spoken. For tests.
    func inject(utterance text: String) async {
        guard let loop, !text.isEmpty else { return }
        utterances.append(text)
        log.add("injected: \(text)")
        await loop.handle(utterance: text)
    }

    /// Sends an unfinished transcript through the loop as if the user were still speaking. For tests.
    func inject(partial text: String) async {
        guard let loop, !text.isEmpty else { return }
        if phase == .listening { show(.listening, "Listening", heard: text) }
        await loop.handle(partial: text)
    }

    /// What the session sees on the phone right now: the numbered element list the model would
    /// get, and how long the read took. For tests.
    func look() async -> [String: Any] {
        guard let phone else { return ["error": "no session is running"] }
        let began = Date()
        do {
            let seen = try await phone.observe(includeImage: true)
            return [
                "took_ms": Int(Date().timeIntervalSince(began) * 1000),
                "app": seen.appBundleID,
                "size": [seen.width, seen.height],
                "image_bytes": seen.jpeg?.count ?? 0,
                "elements": seen.elements.map { "\($0.index) \($0.kind) \"\($0.label)\" at \(Int($0.x + $0.width / 2)),\(Int($0.y + $0.height / 2))" },
            ]
        } catch {
            return ["error": String(describing: error)]
        }
    }

    func cancelConfirmation() async {
        await loop?.cancelPendingConfirmation()
    }

    func forget() async {
        if speaking { stopReply() }
        utterances.removeAll()
        lastReply = ""
        lastTask = nil
        log.clear()
        dismissPointer()
        await loop?.forgetConversation()
    }

    func stopReply() {
        guard speaking else { return }
        speaker.cancel()
        resumeListening()
    }

    private func resumeListening() {
        speaking = false
        guard isRunning, let appleSpeech, inputMonitor?.paused != true else { return }
        do {
            try appleSpeech.start()
            show(.listening, "Listening", heard: "")
        } catch {
            problem = describe(error)
            Task { await self.stop() }
        }
    }

    private func apply(_ status: AgentStatus) {
        guard inputMonitor?.paused != true else { return }
        if speaking && status.phase == .listening { return }
        if status.phase == .error || status.phase == .done { lastReply = status.detail }
        if isRunning, speakReplies, status.phase == .done, status.label == "Done",
           !ReplySpeaker.phrase(status.detail).isEmpty, let appleSpeech {
            speaking = true
            appleSpeech.stop()
            show(.done, "Speaking", heard: status.detail)
            speaker.speak(status.detail) { [weak self] in self?.resumeListening() }
            return
        }
        let phase = Phase(rawValue: status.phase.rawValue) ?? .listening
        let detail = status.detail.isEmpty ? (utterances.last ?? "") : status.detail
        show(phase, status.label, heard: detail, countdown: status.countdown.map { Int($0.rounded(.up)) })
    }

    private func show(_ phase: Phase, _ label: String, heard: String, countdown: Int? = nil) {
        self.phase = phase
        self.label = label
        self.heard = heard
        let pin = pointer?.targets.last
        let guidance = pointer?.guidance == true && (phase == .listening || phase == .done)
        if let live {
            island.set(.init(phase: phase, label: label, heard: live.allowsActions ? "Screen + mic · Actions on" : "Screen + mic · Read only",
                             pointerX: pin?.x, pointerY: pin?.y))
            return
        }
        island.set(.init(phase: phase, label: guidance ? "Pointing" : label,
                         heard: guidance ? (pointer?.caption ?? heard) : heard, countdown: countdown,
                         pointerX: pin?.x, pointerY: pin?.y))
    }

    private func describe(_ error: Error) -> String {
        if let runner = error as? RunnerError, case .unreachable = runner {
            return "Open Dive Touch first. Allow notifications, then return here and try again."
        }
        return (error as? LocalizedError)?.errorDescription ?? "\(error)"
    }

    // MARK: - Status

    var recentTaps: [String] { log.recentTaps }

    func clearTaps() { log.clearTaps() }

}
