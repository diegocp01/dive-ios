import XCTest
import AgentLoop
import CoreVideo
import CoreImage
import UIKit
import RunnerClient
import StardiveProtocol
@testable import Stardive

final class LiveTests: XCTestCase {
    func testAppSupportsBackgroundScreenAndAudio() throws {
        let modes = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])
        XCTAssertTrue(modes.contains("screen-capture"))
        XCTAssertTrue(modes.contains("audio"))
    }

    private func event(_ json: String) throws -> LiveEvent {
        try JSONDecoder().decode(LiveEvent.self, from: Data(json.utf8))
    }

    private var delegation: LiveEvent {
        get throws {
            try event(#"{"type":"session.delegation.created","offset_ms":1800,"delegation":{"target":"client","id":"d1"}}"#)
        }
    }

    func testClientCommandWaitsForSpeechAndConsumesItOnce() throws {
        var turns = LiveTurns()
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":"Open","start_ms":800,"end_ms":1200}"#), now: 1)
        XCTAssertTrue(turns.accept(try delegation, now: 1.3))
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":" Clock","start_ms":1200,"end_ms":1800}"#), now: 1.7)
        XCTAssertNil(turns.take(now: 2.1))
        XCTAssertEqual(turns.take(now: 2.5), .init(id: "d1", text: "Open Clock"))
        XCTAssertFalse(turns.accept(try delegation, now: 2.6))
        XCTAssertNil(turns.take(now: 3))
        XCTAssertTrue(turns.input.isEmpty)
    }

    func testAssistantOrScreenAloneCannotAct() throws {
        var turns = LiveTurns()
        turns.append(try event(#"{"type":"session.output_transcript.delta","delta":"Open Clock","start_ms":800,"end_ms":1800}"#), now: 1)
        XCTAssertTrue(turns.accept(try delegation, now: 1.2))
        XCTAssertNil(turns.take(now: 2))
        XCTAssertEqual(turns.take(now: 6)?.text, "")
        XCTAssertEqual(turns.output, "Open Clock")
        XCTAssertFalse(turns.accept(try event(#"{"type":"session.delegation.created","offset_ms":1800,"delegation":{"id":"b","target":"responses"}}"#), now: 6))
    }

    func testRejectsDelayedOrUnrelatedSpeech() throws {
        for (time, finish) in [(1, 1800), (6, 9000)] {
            var turns = LiveTurns()
            turns.append(try event(#"{"type":"session.input_transcript.delta","delta":"Tap","start_ms":1200,"end_ms":\#(finish)}"#), now: Double(time))
            XCTAssertTrue(turns.accept(try delegation, now: 6.2))
            XCTAssertEqual(turns.take(now: 7.2)?.text, "")
        }
    }

    func testNewTurnCannotInheritPendingDelegation() throws {
        var turns = LiveTurns()
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":"Open","start_ms":0,"end_ms":400}"#), now: 1)
        XCTAssertTrue(turns.accept(try delegation, now: 1.2))
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":"Tap","start_ms":1800,"end_ms":2200}"#), now: 1.8)
        XCTAssertEqual(turns.take(now: 2.6)?.text, "")
    }

    func testOnlyNewestFrameSurvivesAcrossResizes() throws {
        let frames = LiveFrames()
        func make(_ width: Int) throws -> CVPixelBuffer {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, 100, kCVPixelFormatType_32BGRA, nil, &buffer)
            return try XCTUnwrap(buffer)
        }
        let current = try make(60)
        frames.store(try make(60))
        frames.store(current)
        XCTAssertTrue(frames.next(now: 1) === current)
        XCTAssertNil(frames.next(now: 1.3))
        XCTAssertTrue(frames.next(now: 2) === current)
        let revision = frames.revision
        let next = try make(70)
        frames.store(next)
        XCTAssertTrue(frames.valid)
        XCTAssertNotEqual(frames.revision, revision)
        XCTAssertTrue(frames.next(now: 3) === next)
    }

    func testScreenSwitchRequiresFreshPixelsAndBlocksGestures() async throws {
        let frames = LiveFrames()
        let phone = FakeLivePhone()
        let lease = LivePhone(phone, frames: frames)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 60, 100, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = try XCTUnwrap(buffer)
        frames.store(frame, now: 1)
        let first = frames.revision
        let before = try await lease.observe(includeImage: false)
        frames.pause(now: 2)
        XCTAssertNil(frames.next(now: 3))
        XCTAssertNil(frames.revision)
        do { try await lease.perform(.home, decidedFrom: before); XCTFail() }
        catch is LivePhone.ChangedScreen {}
        let count = await phone.actions
        XCTAssertEqual(count, 0)
        frames.store(frame, now: 3)
        XCTAssertNotEqual(frames.revision, first)
        XCTAssertTrue(frames.ready)
        XCTAssertTrue(frames.next(now: 3) === frame)
        frames.pause(now: 4)
        frames.pause(now: 6)
        frames.expirePause(now: 7)
        XCTAssertEqual(frames.failure, .pauseTimeout)
        frames.store(frame, now: 8)
        XCTAssertFalse(frames.ready)
    }

    func testVoiceStopWinsOverDelegation() throws {
        var turns = LiveTurns()
        XCTAssertTrue(turns.accept(try delegation, now: 1))
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":" Stop listening.","start_ms":800,"end_ms":1800}"#), now: 1.3)
        XCTAssertTrue(turns.stopRequested)
        XCTAssertEqual(turns.take(now: 2)?.text, "")
    }

    private func speech(_ text: String, start: Int = 800, end: Int = 1800) -> LiveEvent {
        LiveEvent(type: "session.input_transcript.delta", delta: text, start_ms: start, end_ms: end,
                  offset_ms: nil, delegation: nil)
    }

    func testNaturalFarewellsWaitForTheWholeTurn() {
        for phrase in ["Thank you, goodbye!", "OK, thanks so much. Bye, Dive.", "GOOD-BYE", "Bye bye",
                       "Goodbye and thank you", "All right, see you later.", "Talk to you soon",
                       "Thanks, we’re done.", "That's all, thank you.", "That's all for now.", "Good night!", "Bye for now"] {
            var turns = LiveTurns()
            turns.append(speech(phrase), now: 1)
            XCTAssertFalse(turns.goodbyeReady(now: 1.6), phrase)
            XCTAssertTrue(turns.goodbyeReady(now: 2), phrase)
        }
    }

    func testThanksAndMentioningFarewellsStayConnected() {
        for phrase in ["Thank you.", "Thanks!", "Thank you so much, Dive.", "OK, thanks for your help.",
                       "Type thank you, goodbye", "Don't say goodbye", "When I say bye, what happens?",
                       "Send a message saying goodbye", "Play Goodbye", "Bye is the word to type",
                       "Bye, actually wait", "I’m done with this page", "See yesterday's timers"] {
            var turns = LiveTurns()
            turns.append(speech(phrase), now: 1)
            XCTAssertFalse(turns.goodbyeReady(now: 5), phrase)
            XCTAssertFalse(turns.stopRequested, phrase)
        }
    }

    func testFarewellCannotBeConsumedByActionOrTriggeredByReply() throws {
        var turns = LiveTurns()
        turns.append(try event(#"{"type":"session.output_transcript.delta","delta":"Thank you, goodbye!"}"#), now: 0)
        XCTAssertFalse(turns.goodbyeReady(now: 1))
        turns.append(speech("Thank you, good", end: 1200), now: 1)
        XCTAssertTrue(turns.accept(try delegation, now: 1.1))
        turns.append(speech("bye!", start: 1200), now: 1.2)
        XCTAssertNil(turns.preparation(now: 1.5))
        XCTAssertNil(turns.take(now: 1.95))
        XCTAssertTrue(turns.goodbyeReady(now: 2.2))
        turns.discardPendingSpeech()
        XCTAssertFalse(turns.goodbyeReady(now: 3))
    }

    func testOnlyGoodbyeEndsPairedAutomation() {
        XCTAssertTrue(LiveEnd.goodbye.endsAutomation(paired: true))
        XCTAssertFalse(LiveEnd.goodbye.endsAutomation(paired: false))
        for ending in [LiveEnd.stopped, .timeLimit, .failed(.connection), .failed(.locked)] {
            XCTAssertFalse(ending.endsAutomation(paired: true))
        }
        var turns = LiveTurns()
        turns.append(speech("Stop Live."), now: 1)
        XCTAssertTrue(turns.stopRequested)
        XCTAssertFalse(turns.goodbyeReady(now: 3))
    }

    func testContinuationCancelsPendingGoodbye() {
        var turns = LiveTurns()
        turns.append(speech("Bye"), now: 1)
        turns.append(speech(" is the word I want to translate.", start: 1810, end: 2600), now: 1.6)
        XCTAssertFalse(turns.goodbyeReady(now: 3))
        turns.append(speech("Thanks, bye.", start: 4200, end: 4900), now: 4)
        XCTAssertTrue(turns.goodbyeReady(now: 5))
    }

    func testFixedDestinationAndVideoAnswer() throws {
        let request = try LiveAPI.request(key: "test-only", offer: "example", actions: false)
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/live/sessions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-only")
        let body = try XCTUnwrap(request.httpBody)
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("test-only"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let session = try XCTUnwrap(json["session"] as? [String: Any])
        XCTAssertEqual(session["model"] as? String, "gpt-live-1.2")
        XCTAssertEqual(json["transport"] as? [String: String], ["type":"webrtc", "sdp":"example"])
        let video = "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 102\r\na=recvonly\r\na=rtpmap:102 H264/90000\r\n"
        func answer(_ sdp: String, _ status: Int = 201) throws -> String {
            try LiveAPI.answer(data: JSONSerialization.data(withJSONObject: ["transport":["sdp":sdp]]), status: status)
        }
        XCTAssertEqual(try answer(video), video)
        for code in [302, 401, 403, 429, 500] { XCTAssertThrowsError(try answer(video, code)) }
        for invalid in ["v=0", video.replacingOccurrences(of: "video 9", with: "video 0"),
                        video.replacingOccurrences(of: "recvonly", with: "inactive")] {
            XCTAssertThrowsError(try answer(invalid))
        }
    }

    @MainActor
    func testNativeOfferIsMutedWithSendOnlyH264AndEvents() async throws {
        let peer = LivePeer()
        defer { peer.close() }
        let sdp = try await peer.makeOffer()
        XCTAssertFalse(peer.enabled)
        for part in ["m=audio", "opus/48000", "m=video", "H264/90000", "a=sendonly", "m=application"] {
            XCTAssertTrue(sdp.contains(part), "Missing \(part)")
        }
        peer.close()
        XCTAssertFalse(peer.enabled)
    }

    func testLookupFailureDoesNotImplyLaunchOrLeakDetails() {
        let issue = RunnerError.rpc(code: -32602, message: "private data")
        XCTAssertEqual(LiveLaunch.Stage.lookup.failure(issue), "App lookup rejected (-32602)")
        XCTAssertEqual(LiveLaunch.Stage.launch.failure(issue), "App launch rejected (-32602)")
        XCTAssertEqual(LiveLaunch.Stage.verify.failure(RunnerError.timeout(method: "page_source", seconds: 1)),
                       "Foreground check timed out")
    }

    func testDirectLaunchNeedsACompleteRequestAndAnExactUniqueName() {
        let apps = [LiveLaunch.RunnerClientApp(name: "My Timer", id: "test.timer"),
                    .init(name: "My Timer Pro", id: "test.pro")]
        for line in ["Take me to My Timer.", "Hey, can you go to My Timer?", "Open the My Timer app"] {
            let name = LiveLaunch.name(in: line)
            XCTAssertEqual(name, "my timer")
            XCTAssertEqual(LiveLaunch.uniqueID(for: name ?? "", apps: apps), "test.timer")
        }
        XCTAssertNil(LiveLaunch.uniqueID(for: "Timer", apps: apps))
        XCTAssertNil(LiveLaunch.uniqueID(for: "My Timer", apps: apps + [.init(name: "My Timer", id: "other")]))
        for line in ["How do I open My Timer?", "Don't open My Timer", "Open My Timer and start it"] {
            XCTAssertNil(LiveLaunch.uniqueID(for: LiveLaunch.name(in: line) ?? "", apps: apps))
        }
    }

    func testLockStateCheckedAgainBeforeActing() async throws {
        for state: Bool? in [true, nil] {
            let phone = FakeLivePhone()
            let frames = LiveFrames()
            let lease = LivePhone(phone, frames: frames)
            let screen = try await lease.observe(includeImage: false)
            await phone.setLocked(state)
            do { try await lease.perform(.home, decidedFrom: screen); XCTFail() }
            catch let failure as LiveFailure {
                XCTAssertEqual(failure, state == true ? .locked : .unknownLock)
                XCTAssertEqual(frames.failure, failure)
            }
            let actions = await phone.actions
            XCTAssertEqual(actions, 0)
        }
    }

    func testRevocationAndScreenChangesBlockGestures() async throws {
        let phone = FakeLivePhone()
        let frames = LiveFrames()
        let lease = LivePhone(phone, frames: frames)
        var old = try await lease.observe(includeImage: false)
        try await lease.perform(.tapPoint(x: 1, y: 1), decidedFrom: old)
        XCTAssertEqual(lease.sentActions, 1)
        old.width += 1
        do { try await lease.perform(.tapPoint(x: 1, y: 1), decidedFrom: old); XCTFail() }
        catch is LivePhone.ChangedScreen {}
        lease.revoke()
        do { try await lease.perform(.home, decidedFrom: old); XCTFail() } catch is CancellationError {}
        let another = LivePhone(phone, frames: frames)
        frames.invalidate()
        do { try await another.perform(.home, decidedFrom: old); XCTFail() } catch is CancellationError {}
        let total = await phone.actions
        XCTAssertEqual(total, 1)
    }
}

private actor FakeLivePhone: PhoneControl, LiveLockChecking {
    var locked: Bool? = false
    func setLocked(_ value: Bool?) { locked = value }
    func liveLockState() async throws -> Bool? { locked }
    var actions = 0
    func observe(includeImage: Bool) async throws -> Observation {
        Observation(jpeg: nil, width: 300, height: 600, elements: [], appBundleID: "test")
    }
    func perform(_ action: Action, decidedFrom observation: Observation) async throws { actions += 1 }
}

private struct OfflinePlanner: ActionModel {
    let name = "offline"
    func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { stream in
            stream.yield(.action(.done(summary: "planner")))
            stream.finish()
        }
    }
}

private actor NamedPhone: PhoneControl, LiveLockChecking, LiveNativePaging, LiveLaunching {
    var launches = 0
    var reads = 0
    func liveAppID(named name: String) async throws -> String? { name == "x" ? "test.feed" : nil }
    func launchInForeground(_ id: String) async throws -> Bool {
        launches += 1
        return id == "test.feed"
    }
    var screen: Observation
    var failure = RunnerError.invalidResponse("dimensions disagree")
    func useMismatch() { failure = .displayMismatch }
    var taps = [ScreenElement]()
    var pages = [SwipeDirection]()
    var nativeOnly = false
    func page(_ direction: SwipeDirection, in screen: Observation, nativeOnly: Bool) async throws {
        pages.append(direction)
        self.nativeOnly = nativeOnly
        if failDispatch { throw RunnerError.timeout(method: "page_native", seconds: 1) }
    }
    var pointActions = 0
    var failDispatch = false
    func failNext() { failDispatch = true }
    init(_ screen: Observation) { self.screen = screen }
    func change(_ value: Observation) { screen = value }
    func liveLockState() async throws -> Bool? { false }
    func observe(includeImage: Bool) async throws -> Observation {
        reads += 1
        if includeImage && screen.jpeg == nil { throw failure }
        screen.capturedAt = Date()
        return screen
    }
    func tapNamed(_ element: ScreenElement, in bundleID: String) async throws {
        guard bundleID == screen.appBundleID else { throw CancellationError() }
        taps.append(element)
        if failDispatch { throw RunnerError.timeout(method: "tap_named_control", seconds: 1) }
        if element.kind == "Key", let index = screen.elements.firstIndex(where: { $0.kind == "StaticText" }) {
            screen.elements[index].label += element.label
        }
    }
    func perform(_ action: Action, decidedFrom observation: Observation) async throws { pointActions += 1 }
}

extension LiveTests {
    private var keypad: Observation {
        var keys = (0...9).map { digit in
            ScreenElement(index: digit, kind: "Key", label: String(digit), identifier: "key-\(digit)",
                          x: 10, y: Double(digit * 45), width: 60, height: 40)
        }
        keys.append(.init(index: 10, kind: "StaticText", label: "7", x: 120, y: 50, width: 80, height: 32))
        keys.append(.init(index: 11, kind: "Button", label: "Next", x: 120, y: 200, width: 70, height: 40))
        return Observation(jpeg: nil, width: 669, height: 951, elements: keys, appBundleID: "test.keypad")
    }

    func testNamedCommandsNeedOneLiteralControl() {
        func match(_ text: String, _ screen: Observation) -> Action? {
            LiveControlModel.selection(for: .init(instruction: text, observation: screen))
        }
        for text in ["Put number 7", "Please press seven.", "Can you tap on the digit seven?", "Enter 7"] {
            XCTAssertEqual(match(text, keypad), .tap(element: 7))
        }
        XCTAssertEqual(match("Tap Next", keypad), .tap(element: 11))
        for text in ["Tap seven twice", "Press 7 and go home", "Don't press 7", "Enter 77", "Tap 7+", "How do I tap 7?"] {
            XCTAssertNil(match(text, keypad))
        }
        var screen = keypad
        screen.keyboardVisible = true
        XCTAssertNil(match("Tap 7", screen))
        screen = keypad
        screen.elements.append(.init(index: 12, kind: "Button", label: "7", x: 90, y: 10, width: 50, height: 50))
        guard case .done = match("Tap 7", screen) else { return XCTFail("Ambiguous control") }
        screen = keypad
        screen.elements.append(.init(index: 12, kind: "SecureTextField", label: "", x: 90, y: 10, width: 50, height: 50))
        guard case .done = match("Enter 7", screen) else { return XCTFail("Secure screen") }
    }

    func testNamedTapAvoidsPointsAndCannotRepeat() async throws {
        let phone = NamedPhone(keypad)
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Put number seven")
        let screen = try await lease.observe(includeImage: true)
        try await lease.perform(.tap(element: 7), decidedFrom: screen)
        do { try await lease.perform(.tap(element: 7), decidedFrom: screen); XCTFail() } catch is CancellationError {}
        do { try await lease.perform(.tapPoint(x: 5, y: 5), decidedFrom: screen); XCTFail() } catch is LivePhone.ChangedScreen {}
        let sent = await phone.taps
        let raw = await phone.pointActions
        XCTAssertEqual(sent, [keypad.elements[7]])
        XCTAssertEqual(raw, 0)
    }

    func testNamedTapRechecksTargetAndRetainsVisualGuard() async throws {
        let phone = NamedPhone(keypad)
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Tap Next")
        var screen = try await lease.observe(includeImage: true)
        let old = screen
        screen.elements.removeLast()
        await phone.change(screen)
        do { try await lease.perform(.tap(element: 11), decidedFrom: old); XCTFail() } catch is LivePhone.ChangedScreen {}
        let other = LivePhone(phone, frames: LiveFrames(), instruction: "Press the top left corner")
        do { _ = try await other.observe(includeImage: true); XCTFail() } catch RunnerError.invalidResponse {}
        let sent = await phone.taps
        XCTAssertTrue(sent.isEmpty)
    }

    func testLiteralModelNeverRepeatsOrInventsSuccess() async throws {
        let model = LiveControlModel(planner: OfflinePlanner())
        func first(_ request: ModelRequest) async throws -> Action? {
            for try await event in model.actions(for: request) {
                if case let .action(step) = event { return step }
            }
            return nil
        }
        let complex = try await first(.init(instruction: "Press 7 then 8", observation: keypad))
        XCTAssertEqual(complex, .done(summary: "planner"))
        let tap = try await first(.init(instruction: "Press 7", observation: keypad))
        XCTAssertEqual(tap, .tap(element: 7))
        let next = try await first(.init(instruction: "Press 7", observation: keypad,
                                         history: [.init(action: .tap(element: 7), outcome: "not tapped: target changed")]))
        XCTAssertEqual(next, .done(summary: "The screen changed before the tap. No tap sent."))
        let sent = try await first(.init(instruction: "Press 7", observation: keypad,
                                         history: [.init(action: .tap(element: 7), outcome: "touch sent, controls unchanged")]))
        XCTAssertEqual(sent, .done(summary: "Tap sent once. The result is unverified."))
        let unknown = try await first(.init(instruction: "Press 7", observation: keypad,
                                            history: [.init(action: .tap(element: 7), outcome: "interrupted")]))
        XCTAssertEqual(unknown, .done(summary: "Tap not confirmed."))
    }
}

extension LiveTests {
    func testOnlyGeometryFailureCanRoutePlannerToNativeControls() async throws {
        let phone = NamedPhone(keypad)
        await phone.useMismatch()
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Go to the next step")
        let screen = try await lease.observe(includeImage: true)
        XCTAssertNil(screen.jpeg)
        for blocked in [Action.tapPoint(x: 5, y: 20), .tap(element: 10), .home] {
            do { try await lease.perform(blocked, decidedFrom: screen); XCTFail() } catch is LivePhone.ChangedScreen {}
        }
        try await lease.perform(.tap(element: 11), decidedFrom: screen)
        do { try await lease.perform(.tap(element: 11), decidedFrom: screen); XCTFail() } catch is CancellationError {}
        let sent = await phone.taps
        let raw = await phone.pointActions
        XCTAssertEqual(sent, [keypad.elements[11]])
        XCTAssertEqual(raw, 0)
    }

    func testMismatchNeverRoutesToSecureOrStaleControls() async throws {
        let phone = NamedPhone(keypad)
        await phone.useMismatch()
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Go to the next step")
        let screen = try await lease.observe(includeImage: true)
        var other = screen
        other.elements.removeFirst()
        await phone.change(other)
        do { try await lease.perform(.tap(element: 11), decidedFrom: screen); XCTFail() } catch is LivePhone.ChangedScreen {}
        other.keyboardVisible = true
        await phone.change(other)
        do { _ = try await lease.observe(includeImage: true); XCTFail() } catch is LivePhone.ChangedScreen {}
        XCTAssertEqual(lease.sentActions, 0)
    }
}

private struct SequencePlanner: ActionModel {
    let name = "sequence"
    func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { stream in
            if request.history.isEmpty {
                for index in [5, 12, 7, 13] { stream.yield(.action(.tap(element: index))) }
            } else {
                stream.yield(.action(.done(summary: "checked")))
            }
            stream.finish()
        }
    }
}

extension LiveTests {
    func testOneDelegationPerformsOrderedKeysWithChangingDisplay() async throws {
        var screen = keypad
        screen.elements.append(.init(index: 12, kind: "Key", label: "Multiply", x: 150, y: 250, width: 60, height: 40))
        screen.elements.append(.init(index: 13, kind: "Key", label: "Equals", x: 150, y: 300, width: 60, height: 40))
        let phone = NamedPhone(screen)
        await phone.useMismatch()
        let speech = "Multiply five by seven and tell me the result"
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: speech)
        var config = AgentLoopConfig(maxActions: 6, maxModelCalls: 3, startsWhileSpeaking: false, maxTapsTogether: 1)
        config.manualCommit = true
        config.verifyActions = true
        config.compareScreens = true
        let loop = AgentLoop(phone: lease, model: LiveControlModel(planner: SequencePlanner()), config: config)
        await loop.handle(utterance: speech)
        for await status in loop.statuses {
            if status.phase == .done || status.phase == .error {
                XCTAssertEqual(status.phase, .done, status.detail)
                break
            }
        }
        await loop.stop()
        let keys = await phone.taps.map(\.label)
        XCTAssertEqual(keys, ["5", "Multiply", "7", "Equals"])
        XCTAssertEqual(lease.sentActions, 4)
    }

    func testFoldRejectsPreFoldTargetEvenWithSameBufferSize() async throws {
        let phone = NamedPhone(keypad)
        let frames = LiveFrames()
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 60, 100, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = try XCTUnwrap(buffer)
        frames.store(frame, content: CGSize(width: 60, height: 100))
        let lease = LivePhone(phone, frames: frames, instruction: "Tap seven")
        let before = try await lease.observe(includeImage: true)
        frames.store(frame, content: CGSize(width: 60, height: 44))
        do { try await lease.perform(.tap(element: 7), decidedFrom: before); XCTFail() }
        catch is LayoutChangedBeforeDispatch {}
        XCTAssertEqual(lease.sentActions, 0)
        let fresh = try await lease.observe(includeImage: true)
        try await lease.perform(.tap(element: 7), decidedFrom: fresh)
        XCTAssertEqual(lease.sentActions, 1)
    }

    func testUnacknowledgedDispatchBlocksRemainingPlan() async throws {
        let phone = NamedPhone(keypad)
        await phone.useMismatch()
        await phone.failNext()
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Enter 57")
        let screen = try await lease.observe(includeImage: true)
        do { try await lease.perform(.tap(element: 5), decidedFrom: screen); XCTFail() } catch RunnerError.timeout {}
        do { try await lease.perform(.tap(element: 7), decidedFrom: screen); XCTFail() } catch is CancellationError {}
        let count = await phone.taps.count
        XCTAssertEqual(count, 1)
        XCTAssertEqual(lease.sentActions, 0)
    }
}

extension LiveTests {
    func testSolReceivesOnlyRecentSameAppContext() throws {
        let now = ProcessInfo.processInfo.systemUptime
        let context = LiveContext(bundleID: "test.keypad", turn: .init(request: "Try the next step", reply: "Should I retry?"), time: now)
        XCTAssertTrue(context.recent(in: "other", now: now).isEmpty)
        XCTAssertTrue(context.recent(in: "test.keypad", now: now + 46).isEmpty)
        let model = LiveSol(key: "test-only", context: context, session: .shared)
        let request = try model.makeRequest(.init(instruction: "Yes, please", observation: keypad))
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/responses")
        let body = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "gpt-6.2-sol")
        XCTAssertEqual(json["service_tier"] as? String, "ultrafast")
        XCTAssertEqual(json["store"] as? Bool, false)
        XCTAssertEqual((json["reasoning"] as? [String: String])?["effort"], "low")
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(text.contains("Should I retry?"))
        XCTAssertFalse(text.contains("test-only"))
        XCTAssertFalse(text.contains("input_image"))
    }

    func testSolRejectsPartialPlansAndReplayedPrefixBeforeDispatch() throws {
        func response(_ text: String, status: String = "completed") throws -> Data {
            try JSONSerialization.data(withJSONObject: ["status": status, "output": [
                ["type": "reasoning", "summary": []],
                ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": text]]]
            ]])
        }
        let request = ModelRequest(instruction: "Finish entering the sequence", observation: keypad, history: [
            .init(action: .tap(element: 5), target: "5"), .init(action: .tap(element: 6), target: "6")
        ])
        XCTAssertThrowsError(try LiveSol.plan(response("tap 7", status: "incomplete"), for: request))
        XCTAssertThrowsError(try LiveSol.plan(response("tap 7\ntap 99"), for: request))
        XCTAssertThrowsError(try LiveSol.plan(response("tap 5\ntap 6\ntap 7"), for: request))
        XCTAssertEqual(try LiveSol.plan(response("tap 7\ntap 8"), for: request), [.tap(element: 7), .tap(element: 8)])
    }

    func testReplyIsContextAndNeverBecomesAnActionByItself() throws {
        var turns = LiveTurns()
        turns.append(try event(#"{"type":"session.output_transcript.delta","delta":"Should I correct that?"}"#), now: 2)
        XCTAssertNil(turns.take(now: 3))
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":"Yes please","start_ms":1500,"end_ms":1800}"#), now: 4)
        XCTAssertTrue(turns.accept(try delegation, now: 4.1))
        XCTAssertEqual(turns.take(now: 5)?.text, "Yes please")
        XCTAssertEqual(turns.previousReply, "Should I correct that?")
        turns.discardPendingSpeech()
        XCTAssertTrue(turns.previousReply.isEmpty)
    }
}

extension LiveTests {
    func testCompoundLaunchRecognizesOnlyExplicitFirstStep() {
        XCTAssertEqual(LiveLaunch.firstStep(in: "Open Clock, go to Stopwatch, then open Timers."), "clock")
        XCTAssertEqual(LiveLaunch.firstStep(in: "Please open My Notes and then find a file"), "my notes")
        XCTAssertEqual(LiveLaunch.firstStep(in: "Go to Photos and show the albums"), "photos")
        for words in ["Do not open Clock and start over", "If I open Maps, what happens?", "Open Maps", "Open Clock and cancel that", "How do I open Clock, then select a tab?"] {
            XCTAssertNil(LiveLaunch.firstStep(in: words))
        }
    }

    private var feed: Observation {
        let tab = ScreenElement(index: 1, kind: "Button", label: "Notifications, 3 unread",
                                identifier: "tab.alerts", x: 16, y: 238, width: 48, height: 48)
        return Observation(jpeg: nil, width: 951, height: 669, elements: [tab], appBundleID: "test.feed")
    }

    func testUnfoldedLaunchAndBellUsesOneNamedTapWithoutPlannerOrImage() async throws {
        let words = "Go to X and then hit on the notifications bell."
        let phone = NamedPhone(feed)
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: words)
        await lease.prepare()
        let first = try XCTUnwrap(LiveLaunch.firstStep(in: words))
        let verified = try await lease.tryLaunch("Open " + first)
        XCTAssertEqual(verified, true)
        let model = LiveControlModel(planner: OfflinePlanner())
        model.recordLaunch(name: first, bundleID: lease.observedApp)
        var config = AgentLoopConfig(maxActions: 3, maxModelCalls: 3, startsWhileSpeaking: false, maxTapsTogether: 1)
        config.manualCommit = true
        config.verifyActions = true
        config.compareScreens = true
        let loop = AgentLoop(phone: lease, model: model, config: config)
        await loop.handle(utterance: words)
        for await status in loop.statuses where status.phase == .done || status.phase == .error {
            XCTAssertEqual(status.phase, .done, status.detail)
            XCTAssertFalse(status.detail.contains("planner"))
            break
        }
        await loop.stop()
        let launches = await phone.launches, taps = await phone.taps, raw = await phone.pointActions
        XCTAssertEqual(launches, 1)
        XCTAssertEqual(taps, feed.elements)
        XCTAssertEqual(raw, 0)
        XCTAssertEqual(lease.sentActions, 2)
    }

    func testNavigationWordsRequireOneExactAccessibleName() {
        func select(_ command: String, _ screen: Observation) -> Action? {
            LiveControlModel.selection(for: .init(instruction: command, observation: screen))
        }
        var tab = feed
        tab.elements[0].kind = "Tab"
        tab.elements[0].label = "Library"
        XCTAssertEqual(select("Click on the Library tab", tab), .tap(element: 1))
        XCTAssertEqual(select("Tap Notifications", feed), .tap(element: 1))
        for words in ["Hit the bell", "Press Library twice", "Tap Library then open Settings",
                      "Hit on the Library tab if available", "Click on Lib"] {
            XCTAssertNil(select(words, tab))
        }
        tab.elements.append(.init(index: 2, kind: "Button", label: "Library", x: 99, y: 200, width: 40, height: 40))
        guard case .done = select("Tap the Library icon", tab) else { return XCTFail("Ambiguous target") }
    }

    func testDynamicFeedCanRenumberButNotMoveOrReplaceTab() async throws {
        for change in ["index", "position", "id", "app", "secure"] {
            let phone = NamedPhone(feed)
            let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Tap the notifications bell")
            let old = try await lease.observe(includeImage: true)
            var fresh = old
            fresh.elements[0].index = 2
            fresh.elements.insert(.init(index: 1, kind: "StaticText", label: "New item", x: 120, y: 10, width: 90, height: 60), at: 0)
            switch change {
            case "position": fresh.elements[1].x += 8
            case "id": fresh.elements[1].identifier = "different"
            case "app": fresh.appBundleID = "other"
            case "secure": fresh.elements[0].kind = "SecureTextField"
            default: break
            }
            await phone.change(fresh)
            do {
                try await lease.perform(.tap(element: 1), decidedFrom: old)
                XCTAssertEqual(change, "index")
            } catch is LivePhone.ChangedScreen { XCTAssertNotEqual(change, "index") }
            let taps = await phone.taps
            XCTAssertEqual(taps.count, change == "index" ? 1 : 0)
        }
    }

    func testNestedIconRequiresEquivalentNameAndCenteredBounds() {
        let frame = CGRect(x: 48, y: 128, width: 48, height: 58)
        let icon = CGRect(x: 58, y: 143, width: 27, height: 27)
        XCTAssertTrue(NavigationTarget.matchesIcon(in: frame, label: "Saved Items", child: icon,
                                                   identifier: "tabBar.savedItemsButton"))
        for title in ["Library", "Search", "Notifications"] {
            XCTAssertTrue(NavigationTarget.matchesIcon(in: frame, label: title, child: icon, identifier: "tab.\(title).icon"))
            for wrong in ["", "delete.\(title)", "other", "\(title)History"] {
                XCTAssertFalse(NavigationTarget.matchesIcon(in: frame, label: title, child: icon, identifier: wrong))
            }
            for other in [frame, icon.offsetBy(dx: 50, dy: 0), CGRect(x: 48, y: 128, width: 18, height: 18)] {
                XCTAssertFalse(NavigationTarget.matchesIcon(in: frame, label: title, child: other, identifier: title))
            }
        }
    }

    func testLaunchWithSpeechFramingNeverNeedsAFeedRead() async throws {
        for words in ["Open X", "Open X.", "Hey, can you please open X?", "Okay. Open, X.",
                      "Open up X for me", "Launch “X”", "Dive, open X now"] {
            let phone = NamedPhone(feed)
            let lease = LivePhone(phone, frames: LiveFrames(), instruction: words)
            await lease.prepare()
            let result = try await lease.tryLaunch(words)
            let reads = await phone.reads, launches = await phone.launches
            XCTAssertEqual(result, true, words)
            XCTAssertEqual(reads, 0, words)
            XCTAssertEqual(launches, 1, words)
            XCTAssertEqual(lease.observedApp, "test.feed")
        }
        XCTAssertEqual(LiveLaunch.name(in: "Open App Store"), "app store")
        XCTAssertEqual(LiveLaunch.name(in: "Open B"), "b")
        for line in ["Do not open X", "How do I open X?", "If you open X, then stop", "Okay, don't open X"] {
            XCTAssertNil(LiveLaunch.name(in: line))
            XCTAssertNil(LiveLaunch.firstStep(in: line))
        }
    }

    func testActivePanelRotation() {
        let size = CGSize(width: 951, height: 669), p = CGPoint(x: 118, y: 42)
        XCTAssertEqual(TouchSpace.mainDisplay([(1, false), (2, true)]), 2)
        XCTAssertEqual(TouchSpace.mainDisplay([(1, true), (2, false)]), 1)
        XCTAssertNil(TouchSpace.mainDisplay([(1, true), (2, true)]))
        XCTAssertNil(TouchSpace.mainDisplay([(1, false), (2, false)]))
        let expected = [p, CGPoint(x: 833, y: 627), CGPoint(x: 627, y: 118), CGPoint(x: 42, y: 833)]
        for (offset, point) in expected.enumerated() {
            let turn = TouchSpace.turn(forInterfaceOrientation: offset + 1)
            XCTAssertEqual(TouchSpace.toNative(p, rotation: turn, screen: size), point)
        }
        let start = TouchSpace.toNative(CGPoint(x: 470, y: 500), rotation: .cw, screen: size)
        let end = TouchSpace.toNative(CGPoint(x: 470, y: 160), rotation: .cw, screen: size)
        XCTAssertEqual(end.x - start.x, 340)
        XCTAssertEqual(end.y, start.y)
    }

    func testNativePagingAfterDisplayMismatch() async throws {
        for local in [false, true] {
            for direction in [SwipeDirection.up, .down] {
                let phone = NamedPhone(feed)
                await phone.useMismatch()
                let words = local ? "Please scroll down" : "Scroll down and find my books"
                let lease = LivePhone(phone, frames: LiveFrames(), instruction: words)
                await lease.prepare()
                var old = Observation(jpeg: nil, width: 0, height: 0, elements: [])
                if !local { old = try await lease.observe(includeImage: true) }
                try await lease.perform(.swipe(direction), decidedFrom: old)
                let pages = await phone.pages, points = await phone.pointActions, native = await phone.nativeOnly
                XCTAssertEqual(pages, [direction])
                XCTAssertEqual(native, !local)
                XCTAssertEqual(points, 0)
                XCTAssertEqual(lease.sentActions, 1)
            }
        }
    }

    func testPagingRejectsStaleOrSensitiveScreensAndUncertainRetries() async throws {
        for change in ["keyboard", "secure", "fold", "switch", "timeout", "horizontal"] {
            let phone = NamedPhone(feed)
            await phone.useMismatch()
            let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Scroll down")
            await lease.prepare()
            var changed = feed
            switch change {
            case "keyboard": changed.keyboardVisible = true
            case "secure": changed.elements[0].kind = "SecureTextField"
            case "fold": changed.width = 410
            case "switch": changed.appBundleID = "different"
            case "timeout": await phone.failNext()
            default: break
            }
            await phone.change(changed)
            let old = Observation(jpeg: nil, width: 0, height: 0, elements: [])
            for _ in 0..<2 {
                do {
                    try await lease.perform(.swipe(change == "horizontal" ? .left : .up), decidedFrom: old)
                    XCTFail("Unexpected dispatch")
                } catch {}
            }
            let pages = await phone.pages, points = await phone.pointActions
            XCTAssertEqual(pages.count, change == "timeout" ? 1 : 0)
            XCTAssertEqual(points, 0)
            XCTAssertEqual(lease.sentActions, 0)
        }
    }

    func testPrimaryListRequiresVisibleCenterAcrossLayouts() {
        XCTAssertNil(NavigationTarget.singleList([]))
        XCTAssertEqual(NavigationTarget.singleList([(1, []), (3, [1, 2])]), 3)
        XCTAssertNil(NavigationTarget.singleList([(1, []), (3, [1]), (4, [1])]))
        for window in [CGRect(x: 0, y: 0, width: 960, height: 670), CGRect(x: 0, y: 0, width: 420, height: 880)] {
            let list = window.insetBy(dx: 16, dy: 90)
            let center = CGPoint(x: window.midX, y: window.midY)
            XCTAssertTrue(NavigationTarget.primaryList(list, in: window))
            for up in [true, false] {
                let path = NavigationTarget.path(hit: center, frame: list, window: window, up: up)
                XCTAssertEqual(path?.0, center)
                XCTAssertEqual(path?.1.x, center.x)
                XCTAssertEqual(path.map { $0.1.y < center.y }, up)
                XCTAssertTrue(path.map { list.contains($0.1) } ?? false)
            }
            let item = CGRect(x: window.maxX - 64, y: window.maxY - 90, width: 44, height: 44)
            let hit = CGPoint(x: item.midX + 3, y: item.midY)
            XCTAssertEqual(NavigationTarget.path(hit: hit, frame: item, window: window, up: nil)?.0, hit)
            XCTAssertNil(NavigationTarget.path(hit: hit, frame: item, window: window, up: true))
            XCTAssertNil(NavigationTarget.path(hit: center, frame: item, window: window, up: nil))
            XCTAssertNil(NavigationTarget.path(hit: .zero, frame: list, window: window, up: true))
            XCTAssertNil(NavigationTarget.path(hit: CGPoint(x: CGFloat.nan, y: 4), frame: list, window: window, up: nil))
            XCTAssertFalse(NavigationTarget.primaryList(window.offsetBy(dx: window.width, dy: 0), in: window))
            XCTAssertFalse(NavigationTarget.primaryList(window.insetBy(dx: window.width / 3, dy: 0), in: window))
            XCTAssertFalse(NavigationTarget.primaryList(window.insetBy(dx: 0, dy: window.height / 3), in: window))
        }
    }

    func testNestedButtonWithoutParentIdentifierRechecksChild() async throws {
        for changes in [false, true] {
            var screen = feed
            screen.jpeg = Data([1])
            screen.elements = [
                .init(index: 1, kind: "Button", label: "Library", x: 30, y: 100, width: 48, height: 58),
                .init(index: 2, kind: "Button", label: "", identifier: "tabBar.libraryIcon",
                      x: 40, y: 115, width: 27, height: 27)
            ]
            let phone = NamedPhone(screen)
            let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Show my saved books")
            let old = try await lease.observe(includeImage: true)
            if changes { screen.elements[1].identifier = "tabBar.removeIcon" }
            await phone.change(screen)
            do {
                try await lease.perform(.tap(element: 1), decidedFrom: old)
                XCTAssertFalse(changes)
            } catch is LivePhone.ChangedScreen { XCTAssertTrue(changes) }
            let taps = await phone.taps, points = await phone.pointActions
            XCTAssertEqual(taps, changes ? [] : [old.elements[0]])
            XCTAssertEqual(points, 0)
        }
    }

    func testPlannedNavigationSurvivesUnrelatedUpdatesAndRejectsOverlays() async throws {
        for visual in [false, true] {
            for change in ["feed", "overlay", "moved", "duplicate", "secure"] {
                var view = feed
                view.elements[0].label = "Library"
                view.elements[0].identifier = "library.item"
                if visual { view.jpeg = Data([1]) }
                let phone = NamedPhone(view)
                await phone.useMismatch()
                let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Find my saved items")
                let old = try await lease.observe(includeImage: true)
                var next = old
                next.elements[0].index = 2
                var other = ScreenElement(index: 1, kind: "StaticText", label: "New content",
                                          x: 150, y: 100, width: 140, height: 32)
                switch change {
                case "overlay": other.x = 20; other.y = 245
                case "moved": next.elements[0].x += 1
                case "duplicate": other = view.elements[0]; other.x = 140
                case "secure": other.kind = "SecureTextField"
                default: break
                }
                next.elements.insert(other, at: 0)
                await phone.change(next)
                do {
                    try await lease.perform(.tap(element: 1), decidedFrom: old)
                    XCTAssertEqual(change, "feed")
                } catch is LivePhone.ChangedScreen { XCTAssertNotEqual(change, "feed") }
                let named = await phone.taps, points = await phone.pointActions
                XCTAssertEqual(named, change == "feed" ? view.elements : [])
                XCTAssertEqual(points, 0)
            }
        }
    }

    func testLoadingViewGetsFreshControlsAndLaunchIsNotReplayed() async throws {
        var loading = feed
        loading.elements = []
        let phone = NamedPhone(loading)
        let words = "Open X, then tap Notifications"
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: words)
        let opened = try await lease.tryLaunch("Open X")
        XCTAssertEqual(opened, true)
        await phone.change(feed)
        let view = try await lease.observe(includeImage: true)
        XCTAssertEqual(view.elements, feed.elements)
        let reads = await phone.reads
        XCTAssertEqual(reads, 2)
        let launches = await phone.launches
        XCTAssertEqual(launches, 1)
    }

    func testLaunchCheckWillNotCacheControlsFromWrongApp() async throws {
        var other = feed
        other.appBundleID = "different"
        let phone = NamedPhone(other)
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Open X and tap Notifications")
        let opened = try await lease.tryLaunch("Open X")
        XCTAssertEqual(opened, false)
        let taps = await phone.taps
        XCTAssertTrue(taps.isEmpty)
    }

    func testPartialLaunchStatusOmitsScreenContents() {
        let failed = AgentStatus(phase: .error, label: "Phone Error", detail: "Screen changed. Sensitive text")
        XCTAssertEqual(LiveLaunch.outcome(failed, openedApp: true, sent: 1),
                       "App opened · No further action confirmed · Screen changed")
        let rejected = AgentStatus(phase: .error, label: "Phone Error",
                                   detail: "Private data. Control not hittable. No tap sent.")
        XCTAssertEqual(LiveLaunch.outcome(rejected, openedApp: true, sent: 1),
                       "App opened · No further action confirmed · Control unreachable · No tap sent")
        let issue = AgentStatus(phase: .error, label: "Model Error", detail: "Sensitive text")
        XCTAssertEqual(LiveLaunch.outcome(issue, openedApp: true, sent: 1),
                       "App opened · No further action confirmed · Planning failed")
    }

    func testCompoundRequestKeepsOriginalGoalAndVerifiedLaunch() async throws {
        struct CheckPlan: ActionModel {
            let name = "check"
            func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
                XCTAssertEqual(request.instruction, "Open Example, then tap Next and read the result")
                XCTAssertEqual(request.history.first?.action, .open(app: "example"))
                XCTAssertEqual(request.history.first?.outcome, "verified in foreground")
                return OfflinePlanner().actions(for: request)
            }
        }
        let model = LiveControlModel(planner: CheckPlan())
        model.recordLaunch(name: "example", bundleID: keypad.appBundleID)
        var request = ModelRequest(instruction: "Open Example, then tap Next and read the result", observation: keypad)
        for try await item in model.actions(for: request) {
            XCTAssertEqual(item, .action(.done(summary: "planner")))
        }
        request.observation.appBundleID = "different"
        for try await item in model.actions(for: request) {
            if case .action(let action) = item {
                XCTAssertEqual(action, .done(summary: "The foreground app changed. Stopped before continuing."))
            }
        }
    }
}

extension LiveTests {
    func testOverlapUsesExistingSilenceButStillWaitsForTrailingWords() throws {
        var turns = LiveTurns()
        turns.append(try event(#"{"type":"session.input_transcript.delta","delta":"Open Clock","start_ms":500,"end_ms":1800}"#), now: 1)
        XCTAssertNil(turns.preparation(now: 1.5))
        XCTAssertTrue(turns.accept(try delegation, now: 1.6))
        XCTAssertEqual(turns.preparation(now: 1.61)?.text, "Open Clock")
        XCTAssertNil(turns.take(now: 1.8))
        XCTAssertEqual(turns.take(now: 1.86)?.text, "Open Clock")

        var amended = LiveTurns()
        amended.append(try event(#"{"type":"session.input_transcript.delta","delta":"Tap","start_ms":500,"end_ms":1300}"#), now: 1)
        XCTAssertTrue(amended.accept(try delegation, now: 1.3))
        let provisional = amended.preparation(now: 1.5)
        XCTAssertNil(amended.take(now: 1.7))
        amended.append(try event(#"{"type":"session.input_transcript.delta","delta":" Next","start_ms":1300,"end_ms":1800}"#), now: 1.75)
        XCTAssertNil(amended.take(now: 2.1))
        let final = amended.take(now: 2.4)
        XCTAssertNotEqual(provisional, final)
        XCTAssertEqual(final?.text, "Tap Next")
    }

    func testPreparingCannotActAndDoesNotAuthorizeChangedControl() async throws {
        let phone = NamedPhone(keypad)
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Tap Next")
        await lease.prepare()
        XCTAssertEqual(lease.sentActions, 0)
        let old = try await lease.observe(includeImage: true)
        var changed = keypad
        changed.elements.removeLast()
        await phone.change(changed)
        do { try await lease.perform(.tap(element: 11), decidedFrom: old); XCTFail() }
        catch is LivePhone.ChangedScreen {}
        let count = await phone.taps.count
        XCTAssertEqual(count, 0)
    }

    func testGeneralNavigationControlsAndNoRawVideoCoordinates() async throws {
        for kind in ["Link", "Tab", "MenuItem", "Cell", "DisclosureTriangle"] {
            var screen = keypad
            screen.elements[11].kind = kind
            let phone = NamedPhone(screen)
            let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Tap Next")
            let controls = try await lease.observe(includeImage: true)
            try await lease.perform(.tap(element: 11), decidedFrom: controls)
            let received = await phone.taps.first
            XCTAssertEqual(received?.kind, kind)
            XCTAssertEqual(lease.sentActions, 1)
        }
    }

    func testPlanningImageNeverOutlivesPauseOrLayoutChange() throws {
        let frames = LiveFrames()
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 100, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = try XCTUnwrap(buffer)
        let started = Date()
        frames.store(frame)
        XCTAssertNotNil(frames.referenceImage(since: started))
        XCTAssertNil(frames.referenceImage(since: Date.distantFuture))
        XCTAssertTrue(frames.next(now: 1) === frame)
        frames.pause()
        XCTAssertNil(frames.referenceImage(since: started))
        frames.store(frame, content: CGSize(width: 64, height: 100))
        frames.store(frame, content: CGSize(width: 64, height: 44))
        XCTAssertNil(frames.referenceImage(since: started))
    }
}

extension LiveTests {
    func testLatencyOnlyCountsConfirmedInputAndStartsAfterTranscript() async throws {
        let phone = NamedPhone(keypad)
        let lease = LivePhone(phone, frames: LiveFrames(), instruction: "Tap Next")
        let end = ProcessInfo.processInfo.systemUptime
        await lease.prepare()
        XCTAssertNil(lease.elapsedFromTranscript(end))
        let screen = try await lease.observe(includeImage: true)
        try await lease.perform(.tap(element: 11), decidedFrom: screen)
        let delay = try XCTUnwrap(lease.elapsedFromTranscript(end))
        XCTAssertGreaterThanOrEqual(delay, 0)
        XCTAssertNil(lease.elapsedFromTranscript(.infinity))
    }
}

extension LiveTests {
    /// No names, ids, app hints or fixed target order. Render real pixels in
    /// both aspect ratios, then pass the synthetic display through LiveFrames.
    private func icons(_ names: [String], wide: Bool = true) throws -> (Observation, CVPixelBuffer) {
        let w = wide ? 951 : 466, h = wide ? 669 : 678
        let controls = names.indices.map { i in
            ScreenElement(index: i + 1, kind: "Button", label: "",
                          x: wide ? 24 : Double(i * 70 + 36), y: wide ? Double(140 + i * 70) : 596,
                          width: 56, height: 56)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for (e, name) in zip(controls, names) {
                let glyph = UIImage(systemName: name)?.withTintColor(.white, renderingMode: .alwaysOriginal)
                glyph?.draw(in: CGRect(x: e.x + 12, y: e.y + 12, width: 32, height: 32))
            }
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        let frame = try XCTUnwrap(buffer)
        CIContext().render(CIImage(cgImage: try XCTUnwrap(img.cgImage)), to: frame)
        return (Observation(jpeg: nil, width: Double(w), height: Double(h), elements: controls,
                            appBundleID: "test.feed"), frame)
    }

    func testIconOnlyRequestsUseRealTilesAndNativeDispatch() async throws {
        for (symbols, instruction, selected, wide) in [
            (["house", "magnifyingglass", "bell", "envelope"], "Tap the notifications bell", 3, true),
            (["bolt", "paperplane", "circle", "sparkles"], "Press the lightning bolt", 1, false)
        ] {
            let (screen, pixels) = try icons(symbols, wide: wide)
            let frames = LiveFrames()
            frames.store(pixels)
            let phone = NamedPhone(screen)
            let lease = LivePhone(phone, frames: frames, instruction: instruction)
            let read = try await lease.observe(includeImage: true)
            XCTAssertTrue(read.elements.allSatisfy { $0.label.isEmpty && $0.identifier.isEmpty })
            XCTAssertEqual(read.iconTiles.count, symbols.count)
            let input = ModelRequest(instruction: instruction, observation: read)
            let sol = LiveSol(key: "test-only", context: nil, session: .shared, frames: frames)
            let body = try XCTUnwrap(sol.makeRequest(input).httpBody)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let inputs = try XCTUnwrap(json["input"] as? [[String: Any]])
            let parts = try XCTUnwrap(inputs.first?["content"] as? [[String: String]])
            let url = try XCTUnwrap(parts.last?["image_url"])
            XCTAssertTrue(url.hasPrefix("data:image/png;base64,"))
            let grid = try XCTUnwrap(Data(base64Encoded: String(url.dropFirst("data:image/png;base64,".count))))
            let proof = XCTAttachment(data: grid, uniformTypeIdentifier: "public.png")
            proof.name = wide ? "Unfolded icon grid" : "Folded icon grid"
            proof.lifetime = .keepAlways
            add(proof)
            // Offline planner reply. Exercise parsing and dispatch without a network call.
            func response(_ text: String) throws -> Data {
                try JSONSerialization.data(withJSONObject: ["status": "completed", "output": [
                    ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": text]]]
                ]])
            }
            XCTAssertThrowsError(try LiveSol.plan(response("tap_xy 25 100"), for: input))
            XCTAssertThrowsError(try LiveSol.plan(response("tap 1\ntap 2"), for: input))
            let actions = try LiveSol.plan(response("tap \(selected)"), for: input)
            try await lease.perform(try XCTUnwrap(actions.first), decidedFrom: read)
            let taps = await phone.taps, raw = await phone.pointActions
            XCTAssertEqual(taps, [screen.elements[selected - 1]])
            XCTAssertEqual(raw, 0)
        }
    }

    func testDuplicateTilesAndMissingVisualEvidenceAreRejected() throws {
        let (base, buffer) = try icons(["bolt", "bell"])
        let frames = LiveFrames()
        frames.store(buffer)
        var view = base
        LiveIcons.attach(to: &view, image: frames.referenceImage(since: .distantPast))
        let target = try XCTUnwrap(view.element(2))
        XCTAssertTrue(LiveIcons.unchanged(target, from: view, to: view))
        XCTAssertFalse(LiveIcons.unchanged(target, from: view, to: base))
        var duplicate = view
        duplicate.iconTiles[1] = view.iconTiles[2]
        XCTAssertFalse(LiveIcons.unchanged(target, from: view, to: duplicate))
        XCTAssertFalse(LiveIcons.unchanged(target, from: duplicate, to: view))
    }

    func testChangedSymbolAtSameBoundsIsNeverTapped() async throws {
        let (screen, before) = try icons(["house", "bell"])
        let (_, after) = try icons(["house", "trash"])
        let frames = LiveFrames()
        frames.store(before)
        let phone = NamedPhone(screen)
        let lease = LivePhone(phone, frames: frames, instruction: "Tap the bell")
        let read = try await lease.observe(includeImage: true)
        frames.store(after)
        do { try await lease.perform(.tap(element: 2), decidedFrom: read); XCTFail("Changed icon") }
        catch is LivePhone.ChangedScreen {}
        let taps = await phone.taps
        XCTAssertTrue(taps.isEmpty)
    }

    func testIconsRequireMatchingGeometryAndNonSecureScreen() throws {
        let (base, frame) = try icons(["bell", "house"])
        let frames = LiveFrames()
        frames.store(frame)
        for kind in ["wrong geometry", "keyboard", "secure", "missing frame"] {
            var screen = base
            if kind == "wrong geometry" { screen.width = 466 }
            if kind == "keyboard" { screen.keyboardVisible = true }
            if kind == "secure" { screen.elements[0].kind = "SecureTextField" }
            if kind == "missing frame" { frames.pause() }
            LiveIcons.attach(to: &screen, image: frames.referenceImage(since: .distantPast))
            XCTAssertTrue(screen.iconTiles.isEmpty, kind)
        }
    }
}
