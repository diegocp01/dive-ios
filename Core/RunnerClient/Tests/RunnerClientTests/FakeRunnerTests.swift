// Modified for Dive from Stardive. See NOTICE.
import XCTest
import StardiveProtocol
@testable import RunnerClient

/// The client against `FakeRunner`: what each action and look sends over the sealed channel, and
/// how replies, failures, timeouts, cancellation and pairing come back.
final class FakeRunnerTests: XCTestCase {
    private let calculator = Observation(jpeg: nil, width: 440, height: 956, elements: [
        ScreenElement(index: 1, kind: "Key", label: "7", identifier: "Seven", x: 16, y: 678, width: 96, height: 48),
    ])

    /// The parameters of a tap_points call for these [x, y] pairs.
    private func tapPoints(_ points: [Double]...) -> [String: JSONValue] {
        ["expected_width": 440, "expected_height": 956, "points": .array(points.map { .array($0.map(JSONValue.number)) })]
    }

    // MARK: - perform

    func testGestureCallsAndBounds() async throws {
        let runner = try await FakeRunner { _ in .result(["message": "ok"]) }
        defer { runner.stop() }
        let client = runner.client()
        let gestures: [PhoneGesture] = [.doubleTap(1), .hold(1), .scrollDown(10), .drag(30, 10, 90, 80), .back, .switcher]
        for g in gestures { try await client.perform(.gesture(g), decidedFrom: calculator) }
        XCTAssertEqual(runner.calls.map(\.method), ["double_tap", "long_press", "drag", "drag", "drag", "drag"])
        XCTAssertTrue(runner.calls.allSatisfy { $0.params["expected_width"] == 440 && $0.params["expected_height"] == 956 })
        let path = try XCTUnwrap(PhoneGesture.scrollDown(10).path(on: calculator))
        XCTAssertEqual(path[0].y - path[1].y, 95.6, accuracy: 0.001)
        let switcher = try XCTUnwrap(PhoneGesture.switcher.path(on: calculator))
        XCTAssertEqual(switcher[1], switcher[2])
        for g in [PhoneGesture.drag(-1, 0, 1, 1), .drag(20, 20, 440, 350), .hold(88), .scrollUp(95)] {
            do { try await client.perform(.gesture(g), decidedFrom: calculator); XCTFail("Invalid gesture") } catch { }
        }
        XCTAssertEqual(runner.calls.count, gestures.count)
    }

    func testEachActionSendsTheseRunnerCalls() async throws {
        let runner = try await FakeRunner { _ in .result(["message": "ok"]) }
        defer { runner.stop() }
        let client = runner.client()
        let actions: [Action] = [.tap(element: 1), .tapPoint(x: 10.5, y: 20), .type(text: "pizza"), .enter,
                                 .swipe(.up), .swipe(.down), .swipe(.left), .swipe(.right), .home, .wait(seconds: 0)]
        for action in actions { try await client.perform(action, decidedFrom: calculator) }

        // Left and right swipe across the middle, over 60% of the width, starting where the finger can travel.
        let swipeLeft: [String: JSONValue] = ["direction": "left", "x": .number(440 * 0.8), "y": 478,
                                              "distance": .number(440 * 0.6), "settle": false]
        let swipeRight: [String: JSONValue] = ["direction": "right", "x": .number(440 * 0.2), "y": 478,
                                               "distance": .number(440 * 0.6), "settle": false]
        let expected: [FakeRunner.Call] = [
            .init("tap_points", tapPoints([64, 702])),
            .init("tap_points", tapPoints([10.5, 20])),
            .init("type", ["text": "pizza", "check_existing": false, "settle": false]),
            .init("type", ["text": "", "submit": true, "settle": false]),
            .init("page", ["direction": "down", "settle": false]),
            .init("page", ["direction": "up", "settle": false]),
            .init("swipe", swipeLeft),
            .init("swipe", swipeRight),
            .init("home"),
        ]
        XCTAssertEqual(runner.calls, expected)
    }

    func testSeveralTapsGoInOneRunnerCall() async throws {
        let runner = try await FakeRunner { _ in .result(["message": "ok"]) }
        defer { runner.stop() }
        try await runner.client().perform(taps: [.tap(element: 1), .tapPoint(x: 10.5, y: 20)], decidedFrom: calculator)
        XCTAssertEqual(runner.calls, [.init("tap_points", tapPoints([64, 702], [10.5, 20]))])
    }

    func testTapsAimedAtNothingListedSendNothing() async throws {
        let runner = try await FakeRunner { _ in .result(["message": "ok"]) }
        defer { runner.stop() }
        let client = runner.client()
        await assertThrows(RunnerError.unknownElement(99, listed: calculator.elements.count)) {
            try await client.perform(taps: [.tap(element: 1), .tap(element: 99)], decidedFrom: self.calculator)
        }
        XCTAssertEqual(runner.calls, [])
    }

    /// A runner built from iCTRL as published has no tap_points: its own tap is used from then on.
    func testARunnerWithoutTapPointsGetsOrdinaryTaps() async throws {
        let runner = try await FakeRunner { call in
            call.method == "tap_points" ? .rpcError(code: -32601, message: "Method 'tap_points' does not exist.") : .result(["message": "ok"])
        }
        defer { runner.stop() }
        let client = runner.client()
        try await client.perform(taps: [.tap(element: 1), .tapPoint(x: 10.5, y: 20)], decidedFrom: calculator)
        try await client.perform(.tap(element: 1), decidedFrom: calculator)
        XCTAssertEqual(runner.calls, [
            .init("tap_points", tapPoints([64, 702], [10.5, 20])),
            .init("tap", ["x": 64, "y": 702, "settle": false]),
            .init("tap", ["x": 10.5, "y": 20, "settle": false]),
            .init("tap", ["x": 64, "y": 702, "settle": false]),
        ])
    }

    func testOpenLaunchesTheResultNamedExactlyLikeTheApp() async throws {
        let runner = try await FakeRunner { call in
            guard call.method == "resolve_app" else { return .result([:]) }
            return .result(["apps": .array([["name": "Calculator Pro", "bundle_id": "com.example.pro"],
                                            ["name": "calculator", "bundle_id": "com.apple.calculator"]])])
        }
        defer { runner.stop() }
        try await runner.client().perform(.open(app: "Calculator"), decidedFrom: calculator)
        XCTAssertEqual(runner.calls, [.init("resolve_app", ["text": "Calculator"]),
                                      .init("launch_app", ["bundle_id": "com.apple.calculator"])])
    }

    func testOpenLaunchesTheFirstResultWhenNoneMatchesExactly() async throws {
        let runner = try await FakeRunner { call in
            guard call.method == "resolve_app" else { return .result([:]) }
            return .result(["apps": .array([["name": "Google Maps", "bundle_id": "com.google.Maps"],
                                            ["name": "Maps.me", "bundle_id": "com.mapswithme.full"]])])
        }
        defer { runner.stop() }
        try await runner.client().perform(.open(app: "Maps"), decidedFrom: calculator)
        XCTAssertEqual(runner.calls.last, .init("launch_app", ["bundle_id": "com.google.Maps"]))
    }

    func testOpenLaunchesTheNameItselfWhenNothingResolves() async throws {
        for resolved in [FakeRunner.Answer.result(["apps": .array([])]),
                         .rpcError(code: -32000, message: "App Store lookup timed out")] {
            let runner = try await FakeRunner { call in call.method == "resolve_app" ? resolved : .result([:]) }
            defer { runner.stop() }
            try await runner.client().perform(.open(app: "com.example.notes"), decidedFrom: calculator)
            XCTAssertEqual(runner.calls.last, .init("launch_app", ["bundle_id": "com.example.notes"]))
        }
    }

    func testOpenOnALockedPhoneSaysThePhoneIsLocked() async throws {
        // Measured on the phone: while locked, launch_app fails blaming the bundle id.
        let runner = try await refusingLaunch(lockCheck: .result(["locked": true]))
        defer { runner.stop() }
        await assertThrows(RunnerError.phoneLocked) {
            try await runner.client().perform(.open(app: "Calculator"), decidedFrom: self.calculator)
        }
        XCTAssertEqual(runner.calls.map(\.method), ["resolve_app", "launch_app", "is_locked"])
    }

    func testAFailedLaunchOnAnUnlockedPhoneCarriesTheRunnersMessage() async throws {
        for lockCheck in [FakeRunner.Answer.result(["locked": false]), .rpcError(code: -32601, message: "Method not found")] {
            let runner = try await refusingLaunch(lockCheck: lockCheck)
            defer { runner.stop() }
            await assertThrows(RunnerError.rpc(code: -32000, message: "Could not open 'com.apple.calculator'")) {
                try await runner.client().perform(.open(app: "Calculator"), decidedFrom: self.calculator)
            }
        }
    }

    /// A runner that resolves Calculator, refuses to launch it, and answers `is_locked` with `lockCheck`.
    private func refusingLaunch(lockCheck: FakeRunner.Answer) async throws -> FakeRunner {
        try await FakeRunner { call in
            switch call.method {
            case "resolve_app": .result(["apps": .array([["name": "Calculator", "bundle_id": "com.apple.calculator"]])])
            case "launch_app": .rpcError(code: -32000, message: "Could not open 'com.apple.calculator'")
            case "is_locked": lockCheck
            default: .rpcError(code: -32601, message: "Method not found")
            }
        }
    }

    // MARK: - observe

    func testLongFeedFallbackRecoversNamedControlsFromOneShallowRead() async throws {
        let runner = try await FakeRunner { call in
            guard call.method == "page_source" else {
                return .result(["point_width": 440, "point_height": 956])
            }
            if call.params["max_depth"] == nil {
                return .result(["source": "", "bundle_id": "social", "tree_growth": true, "ocr_count": 12])
            }
            return .result(["source": "Application, {{0, 0}, {440, 956}}\n  Button, label: 'Compose post', {{375, 808}, {56, 56}}",
                            "bundle_id": "social"])
        }
        defer { runner.stop() }
        let seen = try await runner.client().observe(includeImage: false)
        XCTAssertEqual(seen.elements.first?.label, "Compose post")
        XCTAssertEqual(runner.calls.map(\.method), ["page_source", "page_source"])
        XCTAssertGreaterThan(runner.calls.last?.params["max_children"]?.doubleValue ?? 0, 200)
        XCTAssertLessThanOrEqual(runner.calls.last?.params["max_depth"]?.doubleValue ?? 100, 20)
    }

    func testLongFeedRecoveryRejectsAChangedApp() async throws {
        let runner = try await FakeRunner { call in
            if call.params["max_depth"] == nil {
                return .result(["source": "", "bundle_id": "social", "tree_growth": true])
            }
            return .result(["source": "Application, {{0, 0}, {440, 956}}", "bundle_id": "other"])
        }
        defer { runner.stop() }
        await assertThrows(RunnerError.invalidResponse("The app changed while reading controls.")) {
            _ = try await runner.client().observe(includeImage: false)
        }
        XCTAssertEqual(runner.calls.map(\.method), ["page_source", "page_source"])
    }

    func testNoSecondReadForAXTimeoutOrAlreadyVisibleFeed() async throws {
        for response: [String: JSONValue] in [
            ["source": "", "bundle_id": "social", "ax_unresponsive": true],
            ["source": "Application, {{0, 0}, {440, 956}}", "bundle_id": "social", "tree_growth": true],
        ] {
            let runner = try await FakeRunner { call in
                call.method == "page_source" ? .result(response) : .result(["point_width": 440, "point_height": 956])
            }
            defer { runner.stop() }
            _ = try await runner.client().observe(includeImage: false)
            XCTAssertEqual(runner.calls.filter { $0.method == "page_source" }.count, 1)
        }
    }

    func testPhotoPickerUsesScreenPointsForBothObservationAndTaps() async throws {
        let source = """
        Application, label: 'X', {{0, 0}, {440, 956}}
          Other, id: 'TUINativePhotoPicker', {{0, 62}, {440, 894}}
            Other, {{0, 62}, {440, 894}}
              Other, {{0, 0}, {440, 894}}
                Other, {{0, 0}, {440, 894}}
                  ScrollView, {{0, 0}, {440, 894}}
                    Image, label: 'Photo', {{0, 115}, {145, 145}}
                  NavigationBar, id: 'Photos', {{0, 20}, {440, 96}}
                    Button, label: 'Done', id: 'Add', {{380, 58}, {36, 36}}
                Toolbar, {{0, 0}, {440, 894}}
                  Button, label: 'Search', {{369, 823}, {38, 38}}
          Button, label: 'Outside', {{10, 10}, {40, 40}}
        """
        let runner = try await FakeRunner { call in
            call.method == "page_source" ? .result(["source": .string(source)]) : .result([:])
        }
        defer { runner.stop() }
        let client = runner.client()
        let seen = try await client.observe(includeImage: false)
        XCTAssertEqual(seen.elements.map(\.label), ["Photo", "Done", "Search", "Outside"])
        XCTAssertEqual(seen.elements.map(\.centerY), [249.5, 138, 904, 30])
        try await client.perform(.tap(element: 2), decidedFrom: seen)
        try await client.perform(taps: [.tap(element: 3), .tapPoint(x: 398, y: 138)], decidedFrom: seen)
        XCTAssertEqual(runner.calls, [
            .init("page_source", ["visible_only": true]),
            .init("tap_points", tapPoints([398, 138])),
            .init("tap_points", tapPoints([388, 904], [398, 138])),
        ])
    }

    func testRootlessObservationAfterRotationUsesLatestScreenSize() async throws {
        let runner = try await FakeRunner { _ in .result(["point_width": 440, "point_height": 956]) }
        defer { runner.stop() }
        let client = runner.client()
        _ = try await client.screen(root: nil)
        let root = PageSource.parse("Application, {{0, 0}, {956, 440}}").first
        _ = try await client.screen(root: root)
        let fallback = try await client.screen(root: nil)
        XCTAssertEqual(fallback, Frame(x: 0, y: 0, width: 956, height: 440))
    }

    func testMismatchedRunnerAndTreeSizesCannotGuideATap() async throws {
        let runner = try await FakeRunner { call in
            switch call.method {
            case "page_source": .result(["source": "Application, {{0, 0}, {956, 440}}"])
            case "screenshot": .result(["data": "AQID", "point_width": 440, "point_height": 956])
            default: .rpcError(code: -32601, message: "Unexpected call")
            }
        }
        defer { runner.stop() }
        await assertThrows(RunnerError.invalidResponse("Screen and runner dimensions disagree. Keep your iPhone in the same position and repeat the command.")) {
            _ = try await runner.client().observe(includeImage: true)
        }
    }

    func testObserveReadsTheTreeAndTheImageTogether() async throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        let source = """
        Application, label: 'Notes', {{0, 0}, {440, 956}}
          Button, label: 'New Note', id: 'compose', {{380, 66}, {44, 44}}
          Keyboard, {{0, 600}, {440, 356}}
            Key, label: 'q', {{4, 610}, {40, 48}}
        """
        let runner = try await FakeRunner { call in
            switch call.method {
            case "page_source":
                .result(["source": .string(source), "bundle_id": "com.apple.mobilenotes", "keyboard": ["visible": true]])
            case "screenshot":
                .result(["data": .string(jpeg.base64EncodedString()), "format": "jpeg",
                         "point_width": 440, "point_height": 956, "device_scale": 3])
            default:
                .rpcError(code: -32601, message: "Method not found")
            }
        }
        defer { runner.stop() }
        let sentAfter = Date()
        let seen = try await runner.client().observe(includeImage: true)

        XCTAssertEqual(seen.jpeg, jpeg)
        XCTAssertEqual([seen.width, seen.height], [440, 956])
        XCTAssertEqual(seen.elements, [ScreenElement(index: 1, kind: "Button", label: "New Note", identifier: "compose",
                                                     x: 380, y: 66, width: 44, height: 44)])
        XCTAssertEqual(seen.appBundleID, "com.apple.mobilenotes")
        XCTAssertTrue(seen.keyboardVisible)
        XCTAssertGreaterThanOrEqual(seen.capturedAt, sentAfter)
        XCTAssertEqual(runner.calls.sorted { $0.method < $1.method }, [
            .init("page_source", ["visible_only": true]),
            .init("screenshot", ["format": "jpeg", "scale": 1, "quality": 0.5]),
        ])
    }

    func testObserveWithoutARootAsksDeviceInfoForTheScreenOnce() async throws {
        let runner = try await FakeRunner { call in
            switch call.method {
            case "page_source": .result(["source": "Button, label: 'OK', {{100, 100}, {80, 44}}"])
            case "device_info": .result(["point_width": 402, "point_height": 874, "scale": 3])
            default: .rpcError(code: -32601, message: "Method not found")
            }
        }
        defer { runner.stop() }
        let client = runner.client()
        let first = try await client.observe(includeImage: false)
        let second = try await client.observe(includeImage: false)

        XCTAssertNil(first.jpeg)
        XCTAssertEqual([first.width, first.height, second.width, second.height], [402, 874, 402, 874])
        XCTAssertEqual(first.elements.map(\.label), ["OK"])
        XCTAssertEqual(first.appBundleID, "")
        XCTAssertFalse(first.keyboardVisible)
        XCTAssertEqual(runner.calls.map(\.method), ["page_source", "device_info", "page_source"])
    }

    func testObserveFailsClearlyWhenTheReplyHasNoTree() async throws {
        let runner = try await FakeRunner { _ in .result(["truncated": false]) }
        defer { runner.stop() }
        await assertThrows(RunnerError.invalidResponse("page_source returned no tree text")) {
            _ = try await runner.client().observe(includeImage: false)
        }
    }

    // MARK: - Transport

    func testRepliesAreOpenedAndEveryCallHasAFreshNonce() async throws {
        // The fake refuses a nonce it has seen, as the runner does, so a repeated one would fail a call.
        let runner = try await FakeRunner { call in .result(["echo": .string(call.method), "n": 3, "ok": true]) }
        defer { runner.stop() }
        let client = runner.client()
        for method in ["device_info", "is_locked", "device_info"] {
            let result = try await client.call(method)
            XCTAssertEqual(result, ["echo": .string(method), "n": 3, "ok": true])
        }
    }

    func testARunnerErrorCarriesItsCodeAndMessage() async throws {
        let runner = try await FakeRunner { _ in .rpcError(code: -32602, message: "tap requires x and y") }
        defer { runner.stop() }
        await assertThrows(RunnerError.rpc(code: -32602, message: "tap requires x and y")) {
            _ = try await runner.client().call("tap")
        }
    }

    func testAnAuthFailureInTheClearIsUnauthorized() async throws {
        let runner = try await FakeRunner { _ in
            .http(status: 401, body: #"{"error":{"code":"ts_skew","message":"Timestamp outside ±120s window","server_ts":1}}"#)
        }
        defer { runner.stop() }
        await assertThrows(RunnerError.unauthorized(code: "ts_skew", message: "Timestamp outside ±120s window")) {
            _ = try await runner.client().call("device_info")
        }
    }

    func testAKeyTheRunnerDoesNotKnowIsRefused() async throws {
        let runner = try await FakeRunner { _ in .result([:]) }
        defer { runner.stop() }
        let stranger = RunnerClient(port: runner.port, credentials: RunnerCredentials(key: Data(count: 32), clientName: "x"))
        do {
            _ = try await stranger.call("device_info")
            XCTFail("expected the runner to refuse the key")
        } catch RunnerError.unauthorized(let code, _) {
            XCTAssertEqual(code, "auth_failed")
        }
        XCTAssertEqual(runner.calls, [])
    }

    func testASilentRunnerTimesOut() async throws {
        let runner = try await FakeRunner { _ in .silence }
        defer { runner.stop() }
        await assertThrows(RunnerError.timeout(method: "tap", seconds: 0.3)) {
            _ = try await runner.client().call("tap", ["x": 1, "y": 1], timeout: 0.3)
        }
    }

    func testCancellingAWaitingCallThrowsCancellationError() async throws {
        let runner = try await FakeRunner { _ in .silence }
        defer { runner.stop() }
        let client = runner.client()
        let call = Task { try await client.call("page_source", timeout: 30) }
        for _ in 0..<200 where runner.calls.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(runner.calls.count, 1, "the request reached the runner")
        let cancelledAt = Date()
        call.cancel()
        do {
            _ = try await call.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError, "got \(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(cancelledAt), 5, "cancellation does not wait for the timeout")
    }

    // MARK: - Pairing

    func testPairingSendsThePlainGrantAndSealsLaterCallsWithTheNewKey() async throws {
        let key = FakeRunner.key
        let runner = try await FakeRunner(pairing: { _ in
            (200, #"{"tok":"\#(Envelope.tokenID(for: key))","token":"\#(key.hexString)","client_name":"Stardive","expires":1}"#)
        }) { _ in .result(["name": "iPhone"]) }
        defer { runner.stop() }
        let client = RunnerClient(port: runner.port, credentials: nil)

        let granted = try await client.pair(clientName: "Stardive")

        XCTAssertEqual(runner.pairings, [["client_name": "Stardive", "plain": true]])
        XCTAssertEqual(granted.key, runner.key)
        XCTAssertEqual(granted.clientName, "Stardive")
        let stored = await client.credentials
        XCTAssertEqual(stored, granted)
        let info = try await client.call("device_info")
        XCTAssertEqual(info["name"]?.stringValue, "iPhone")
    }

    func testPairingDeniedOnThePhone() async throws {
        let runner = try await FakeRunner(pairing: { _ in
            (403, #"{"error":{"code":"pair_denied","message":"User rejected or approval timed out","server_ts":1}}"#)
        }) { _ in .result([:]) }
        defer { runner.stop() }
        let client = RunnerClient(port: runner.port, credentials: nil)
        await assertThrows(RunnerError.pairingDenied("User rejected or approval timed out")) {
            _ = try await client.pair(clientName: "Stardive")
        }
        let stored = await client.credentials
        XCTAssertNil(stored)
    }

    func testAPairingReplyWithoutAKeyIsInvalid() async throws {
        let runner = try await FakeRunner(pairing: { _ in (200, #"{"tok":"630dcd29","token":"abcd"}"#) }) { _ in .result([:]) }
        defer { runner.stop() }
        await assertThrows(RunnerError.invalidResponse("the pairing reply carries no 32-byte key")) {
            _ = try await RunnerClient(port: runner.port, credentials: nil).pair(clientName: "Stardive")
        }
    }

    private func assertThrows(_ expected: RunnerError, _ body: () async throws -> Void,
                              file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? RunnerError, expected, "\(error)", file: file, line: line)
        }
    }
}

extension FakeRunnerTests {
    func testNamedWindowRestoresClippedControlsOnly() async throws {
        let visible = """
        Application, {{0, 0}, {400, 800}}
          Window, {{0, 0}, {800, 400}}
            Key, label: '9', id: 'nine', {{310, 200}, {130, 40}}
        """
        let full = visible + """

            Key, label: 'Delete', id: 'back', {{460, 200}, {130, 40}}
            Button, label: 'Reset', id: 'reset', {{610, 200}, {130, 40}}
            StaticText, label: 'Hidden', {{500, 30}, {30, 30}}
            Button, label: 'Outside', {{810, 80}, {80, 40}}
        """
        let runner = try await FakeRunner { call in
            guard call.method == "page_source" else { return .rpcError(code: -32601, message: "Unexpected") }
            let source = call.params["visible_only"] == false ? full : visible
            return .result(["source": .string(source), "bundle_id": "test.app"])
        }
        defer { runner.stop() }
        let client = runner.client()
        let controls = try await client.observeNamedControls()
        XCTAssertNil(controls.jpeg)
        XCTAssertEqual(controls.width, 800)
        XCTAssertEqual(controls.elements.map(\.label), ["9", "Delete", "Reset"])
        XCTAssertEqual(controls.elements.map(\.index), [1, 2, 3])
        let normal = try await client.observe(includeImage: false)
        XCTAssertEqual(normal.width, 400)
        XCTAssertEqual(normal.elements.map(\.label), ["9"])
    }

    func testTransposedWindowCannotMixForegroundApps() async throws {
        let runner = try await FakeRunner { call in
            let bundle: JSONValue = call.params["visible_only"] == false ? "test.new" : "test.old"
            return .result(["source": "Application, {{0, 0}, {400, 800}}\n  Window, {{0, 0}, {800, 400}}",
                            "bundle_id": bundle])
        }
        defer { runner.stop() }
        await assertThrows(RunnerError.invalidResponse("The app changed while reading controls.")) {
            _ = try await runner.client().observeNamedControls()
        }
    }
}

extension FakeRunnerTests {
    func testVisualAndRecheckUseOnlyConfirmedActiveWindow() async throws {
        let source = """
        Application, {{0, 0}, {669, 951}}
          Window, {{0, 0}, {951, 669}}
            Button, label: 'Library', {{879, 485}, {48, 58}}
        """
        for width in [951, 466] {
            let runner = try await FakeRunner { call in
                switch call.method {
                case "page_source": .result(["source": .string(source), "bundle_id": "test.app",
                                             "panel_width": .number(Double(width)), "panel_height": 669])
                case "screenshot": .result(["data": "AQID", "point_width": 951, "point_height": 669])
                default: .rpcError(code: -32601, message: "Unexpected")
                }
            }
            defer { runner.stop() }
            let client = runner.client()
            if width == 951 {
                for image in [true, false] {
                    let look = try await client.observeLiveControls(includeImage: image)
                    XCTAssertEqual(look.width, 951)
                    XCTAssertEqual(look.height, 669)
                    XCTAssertEqual(look.elements.first?.label, "Library")
                }
            } else {
                await assertThrows(.displayMismatch) { _ = try await client.observeLiveControls(includeImage: true) }
            }
        }
    }

    func testNavigationWindowUsesOneClippedTreeWithoutImages() async throws {
        for rotated in [true, false] {
            let outer = rotated ? "400, 800" : "800, 400"
            let source = """
            Application, {{0, 0}, {\(outer)}}
              Window, {{0, 0}, {800, 400}}
                Button, label: 'Library', {{710, 320}, {54, 44}}
                Button, label: 'Outside', {{930, 320}, {54, 44}}
            """
            let runner = try await FakeRunner { _ in
                .result(["native_window": true, "source": .string(source), "bundle_id": "test.app",
                         "keyboard": ["visible": false]])
            }
            defer { runner.stop() }
            let screen = try await runner.client().navigationWindow()
            XCTAssertEqual(screen.width, 800)
            XCTAssertEqual(screen.height, 400)
            XCTAssertEqual(screen.elements.map(\.label), ["Library"])
            XCTAssertNil(screen.jpeg)
            XCTAssertEqual(runner.calls, [.init("page_source", ["native_window": true, "visible_only": true])])
        }
    }

    func testNavigationWindowRefusesOverlappingOrientationsAndSecureFields() async throws {
        for extra in ["  Window, {{0, 0}, {400, 800}}", "    SecureTextField, {{490, 50}, {60, 45}}"] {
            let source = "Application, {{0, 0}, {400, 800}}\n  Window, {{0, 0}, {800, 400}}\n" + extra
            let runner = try await FakeRunner { _ in
                .result(["native_window": true, "source": .string(source), "bundle_id": "test.app",
                         "keyboard": ["visible": false]])
            }
            defer { runner.stop() }
            do {
                _ = try await runner.client().navigationWindow()
                XCTFail("Unexpected window")
            } catch let error as RunnerError {
                guard case .invalidResponse = error else { throw error }
            }
            XCTAssertEqual(runner.calls.count, 1)
        }
    }
}
