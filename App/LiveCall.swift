import AgentLoop
import ActionModels
import AVFoundation
import RunnerClient
import enum RunnerClient.JSONValue
import StardiveProtocol
import UIKit

/// Only the paired helper supplies lock state. A missing reply is distinct
/// from a locked phone. Both must stop the request.
protocol LiveLockChecking: Sendable {
    func liveLockState() async throws -> Bool?
}

protocol LiveNamedTapping: PhoneControl {
    func observeNamedControls() async throws -> Observation
    func tapNamed(_ element: ScreenElement, in bundleID: String) async throws
}

extension LiveNamedTapping {
    func observeNamedControls() async throws -> Observation { try await observe(includeImage: false) }
}

protocol LiveNativePaging: LiveNamedTapping {
    func page(_ direction: SwipeDirection, in screen: Observation, nativeOnly: Bool) async throws
}

extension RunnerClient: LiveLockChecking, LiveNativePaging {
    func page(_ direction: SwipeDirection, in screen: Observation, nativeOnly: Bool) async throws {
        guard direction == .up || direction == .down else { throw LivePhone.ChangedScreen() }
        if !nativeOnly {
            let size = try await call("device_info")
            try Task.checkCancellation()
            if size["point_width"]?.doubleValue == screen.width, size["point_height"]?.doubleValue == screen.height {
                _ = try await call("page", [
                    "direction": .string(direction == .up ? "down" : "up"), "settle": false,
                    "bundle_id": .string(screen.appBundleID),
                    "expected_width": .number(screen.width), "expected_height": .number(screen.height)
                ])
                return
            }
        }
        let reply = try await call("page_native", [
            "bundle_id": .string(screen.appBundleID), "direction": .string(direction.rawValue),
            "expected_width": .number(screen.width), "expected_height": .number(screen.height)
        ])
        guard reply["swiped"]?.boolValue == true else { throw RunnerError.invalidResponse("Scroll unconfirmed.") }
    }

    func tapNamed(_ element: ScreenElement, in bundleID: String) async throws {
        var params: [String: JSONValue] = [
            "bundle_id": .string(bundleID), "element_kind": .string(element.kind),
            "label": .string(element.label), "identifier": .string(element.identifier)
        ]
        if element.isCompactButton {
            params[element.label.isEmpty ? "icon_frame" : "control_frame"] = .array([element.x, element.y, element.width, element.height].map(JSONValue.number))
        }
        let result = try await call("tap_named_control", params)
        guard result["tapped"]?.boolValue == true else {
            throw RunnerError.invalidResponse("Named tap unconfirmed.")
        }
    }

    func liveLockState() async throws -> Bool? {
        try await call("is_locked", timeout: 2)["locked"]?.boolValue
    }
}

/// Only a launch clause with a unique local app name can skip visual
/// planning. The rest of a compound request still needs the action loop.
enum LiveLaunch {
    enum Stage: String {
        case lookup = "App lookup"
        case launch = "App launch"
        case verify = "Foreground check"

        func failure(_ error: Error) -> String {
            guard let issue = error as? RunnerError else { return "\(rawValue) failed" }
            switch issue {
            case .unreachable: return "Dive Touch offline · Reopen helper"
            case .unauthorized, .notPaired: return "Pairing expired · Check link"
            case .timeout: return "\(rawValue) timed out"
            case .rpc(let code, _): return "\(rawValue) rejected (\(code))"
            default: return "\(rawValue) failed"
            }
        }
    }

    // Mobile Dive's local command approach. Strip only speech framing,
    // never look for a command embedded inside a question or a negative.
    private static func normalized(_ speech: String) -> String {
        speech.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacing(#/^(?:(?:okay|ok|hey|um|uh|dive)[,.]? )+/#, with: "")
            .replacing(#/^(?:(?:can|could|would) you,? )?(?:please,? )?/#, with: "")
            .replacing(#/^(open|launch|go to|take me to|switch to), /#) { String($0.1) + " " }
    }

    static func name(in speech: String) -> String? {
        let text = normalized(speech)
        let launch = #/^(?:take me to|go to|open(?: up)?|launch|switch to) (?:the )?["“]?([\p{L}\p{N}][\p{L}\p{N} .'&+-]{0,60}?)["”]?(?: app)?(?:,? for me)?(?:,? (?:please|now))?$/#
        guard let match = text.wholeMatch(of: launch) else { return nil }
        return String(match.1)
    }

    /// Recognize the boundary of an explicit opening step. Never search
    /// arbitrary text for a launch or act on a negated/conditional request.
    static func firstStep(in speech: String) -> String? {
        steps(in: speech)?.app
    }

    static func steps(in speech: String) -> (app: String, remainder: String)? {
        let line = normalized(speech)
        guard !line.contains(#/\b(if|unless|instead|except|don't|don’t|never|not|cancel|stop)\b/#),
              let boundary = line.firstMatch(of: #/(?:[,.;] +(?:and )?(?:then )?| (?:and then|and|then) )(?=[\p{L}\p{N}])/#)
        else { return nil }
        let clause = String(line[..<boundary.range.lowerBound])
        guard let app = name(in: clause) else { return nil }
        return (app, String(line[boundary.range.upperBound...]))
    }

    static func uniqueID(for name: String, apps: [RunnerClientApp]) -> String? {
        let ids = Set(apps.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            .map(\.id).filter { !$0.isEmpty })
        return ids.count == 1 ? ids.first : nil
    }

    /// Safe to keep in Settings. Exclude screen text, transcript and raw errors.
    static func outcome(_ status: AgentStatus, openedApp: Bool, sent: Int) -> String {
        let summary = openedApp && sent == 1 ? "App opened · No further action confirmed"
            : sent == 0 ? "No action confirmed" : "Actions sent · \(sent)"
        guard status.phase == .error else { return summary }
        let reason: String
        switch status.label {
        case "Model Error": reason = "Planning failed"
        case "Phone Error" where status.detail.hasPrefix("Screen changed"): reason = "Screen changed"
        case "Phone Error" where status.detail.hasSuffix("Window not ready."):
            reason = "Window not ready"
        case "Phone Error" where status.detail.hasSuffix("Incomplete navigation snapshot."):
            reason = "Incomplete screen layout"
        case "Phone Error" where status.detail.hasSuffix("No unique scrolling area. No scroll sent."):
            reason = "No single list · No scroll sent"
        case "Phone Error" where status.detail.hasSuffix("Window changed. No scroll sent."):
            reason = "Window changed · No scroll sent"
        case "Phone Error" where status.detail.hasSuffix("List changed or covered. No scroll sent."):
            reason = "List unreachable · No scroll sent"
        case "Phone Error" where status.detail.hasSuffix("Navigation lookup expired. No tap sent."):
            reason = "Control lookup timed out · No tap sent"
        case "Phone Error" where status.detail.hasSuffix("No unique matching control. No tap sent."):
            reason = "No unique control · No tap sent"
        case "Phone Error" where status.detail.hasSuffix("Control not hittable. No tap sent."):
            reason = "Control unreachable · No tap sent"
        case "Phone Error" where status.detail.hasSuffix("No tap sent."):
            reason = "Control changed · No tap sent"
        case "Phone Error" where status.detail.hasSuffix("No scroll sent."):
            reason = "Scrolling area unavailable · No scroll sent"
        case "Phone Error": reason = "Control check or action failed"
        case "Step Limit": reason = "Step limit reached"
        default: reason = "Request stopped"
        }
        return summary + " · " + reason
    }

    struct RunnerClientApp {
        let name: String
        let id: String
    }
}

protocol LiveLaunching: Sendable {
    func liveAppID(named name: String) async throws -> String?
    func launchInForeground(_ id: String) async throws -> Bool
}

extension RunnerClient: LiveLaunching {
    func launchInForeground(_ id: String) async throws -> Bool {
        let result = try await call("launch_app", ["bundle_id": .string(id)])
        if result["foreground_app"]?.stringValue == id { return true }
        // Cold launches can outlast the initial reply. Only poll identity,
        // never retry the launch or inspect the feed to prove it opened.
        for _ in 0..<2 {
            try await Task.sleep(for: .milliseconds(250))
            try await LivePhone.requireUnlocked(self)
            let info = try await call("device_info")
            if info["system"]?["foreground_app"]?.stringValue == id { return true }
        }
        return false
    }

    func liveAppID(named name: String) async throws -> String? {
        let response: [String: JSONValue]
        do {
            response = try await call("list_apps", ["element_type": "all", "text": .string(name)])
        } catch RunnerError.rpc(code: -32602, message: _) {
            // Older helpers reject the all-apps filter. Retry only this read.
            try Task.checkCancellation()
            response = try await call("list_apps", ["text": .string(name)])
        }
        let apps = response["apps"]?.arrayValue?.compactMap { entry -> LiveLaunch.RunnerClientApp? in
            guard let name = entry["name"]?.stringValue, let id = entry["bundle_id"]?.stringValue else { return nil }
            return .init(name: name, id: id)
        } ?? []
        if apps.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return LiveLaunch.uniqueID(for: name, apps: apps)
        }
        // iOS may return only previously opened apps. Ask for an exact
        // catalog match locally. Never launch a partial App Store result.
        guard response["source"]?.stringValue == "opened_history", response["local_catalog"]?.boolValue == true else { return nil }
        let local = try await call("resolve_app", ["text": .string(name), "local_only": true])
        guard local["local_only"]?.boolValue == true else { return nil }
        return LiveLaunch.uniqueID(for: name, apps: local["apps"]?.arrayValue?.compactMap { entry in
            guard let name = entry["name"]?.stringValue, let id = entry["bundle_id"]?.stringValue else { return nil }
            return .init(name: name, id: id)
        } ?? [])
    }
}

/// A new lease for every utterance. Revoke synchronously before cancelling
/// the loop, including if a runner read is still in flight.
final class LivePhone: PhoneControl, @unchecked Sendable {
    private let lock = NSLock()
    private var revoked = false
    private var stage = LiveLaunch.Stage.lookup
    var launchStage: LiveLaunch.Stage { lock.withLock { stage } }
    private var lastApp = ""
    var observedApp: String { lock.withLock { lastApp } }
    private var sent = 0
    private var firstDispatch: TimeInterval?

    private func markDispatch() {
        lock.withLock {
            if firstDispatch == nil { firstDispatch = ProcessInfo.processInfo.systemUptime }
        }
    }

    func elapsedFromTranscript(_ lastInput: TimeInterval) -> TimeInterval? {
        lock.withLock {
            guard sent > 0, let firstDispatch, lastInput.isFinite, firstDispatch >= lastInput else { return nil }
            return firstDispatch - lastInput
        }
    }

    var sentActions: Int { lock.withLock { sent } }
    private let phone: any PhoneControl & LiveLockChecking
    private let frames: LiveFrames

    private let instruction: String
    private var launchedAt = Date.distantPast
    private var verifiedTap: String?
    private var controlInstruction: String { lock.withLock { verifiedTap ?? instruction } }
    private enum Route { case undecided, named, visual, controls }
    private var route = Route.undecided
    private var preparedLook: (Observation, Int)?
    private var preparedApp: (name: String, id: String)?
    private var dispatchBlocked = false
    private var lastNamed: (element: ScreenElement, screen: Observation)?

    init(_ phone: any PhoneControl & LiveLockChecking, frames: LiveFrames, instruction: String = "") {
        self.instruction = instruction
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

    /// Run only after a client delegation, while waiting for trailing speech.
    /// No model call or mutating RPC is permitted during preparation.
    func prepare() async {
        guard let revision = frames.revision else { return }
        do {
            if let runner = phone as? any LiveLaunching,
               let name = LiveLaunch.firstStep(in: instruction) ?? LiveLaunch.name(in: instruction) {
                try await checkUnlock()
                if let id = try await runner.liveAppID(named: name) {
                    try check()
                    lock.withLock { preparedApp = (name, id) }
                }
            } else if phone is any LiveNativePaging, AgentLoop.isLocalPage(instruction) {
                // Always compare native window bounds with native window bounds.
                // A visual read can be in the app root's portrait coordinate space.
                try await checkUnlock()
                let look = try await readNamed(revision)
                lock.withLock { preparedLook = (look, revision) }
            } else {
                let look = try await readScreen(includeImage: true)
                try check()
                lock.withLock { preparedLook = (look, revision) }
            }
        } catch {
            // The normal path rechecks the lock and obtains its own read.
        }
    }

    func tryLaunch(_ speech: String) async throws -> Bool? {
        guard let runner = phone as? any LiveLaunching, let name = LiveLaunch.name(in: speech) else { return nil }
        guard let revision = frames.revision else { throw ChangedScreen() }
        let id: String
        if let cached = lock.withLock({ preparedApp }), cached.name == name {
            id = cached.id
        } else {
            try await checkUnlock()
            guard let match = try await runner.liveAppID(named: name) else { return nil }
            id = match
        }
        try await checkUnlock()
        guard frames.revision == revision else { throw ChangedScreen() }
        lock.withLock { stage = .launch }
        markDispatch()
        lock.withLock { launchedAt = Date() }
        let inFront = try await runner.launchInForeground(id)
        lock.withLock { sent += 1; stage = .verify }
        try await checkUnlock()
        guard inFront else { return false }
        lock.withLock { lastApp = id }
        // Reuse the foreground check as the first control lookup. The named read
        // recovers columns clipped on a rotated display. A loading view gets a
        // fresh read in the loop. No tap is sent during app verification.
        if let steps = LiveLaunch.steps(in: instruction), steps.app == name,
           LiveControlModel.command(steps.remainder) != nil,
           lock.withLock({ route == .undecided }), phone is any LiveNamedTapping {
            try await checkUnlock()
            guard let version = frames.revision else { throw ChangedScreen() }
            let screen = try await readNamed(version, instruction: steps.remainder)
            guard screen.appBundleID == id else { return false }
            let match = LiveControlModel.selection(for: .init(instruction: steps.remainder, observation: screen))
            lock.withLock {
                lastApp = id
                verifiedTap = steps.remainder
                if match != nil || !screen.iconTiles.isEmpty {
                    route = match != nil ? .named : .controls
                    preparedLook = (screen, version)
                }
            }
            return true
        }
        // A confirmed launch needs no screen tree. The action loop takes
        // its own fresh observation before any further input.
        return true
    }

    func observe(includeImage: Bool) async throws -> Observation {
        let result: Observation
        let prepared = lock.withLock {
            defer { preparedLook = nil }
            return preparedLook
        }
        if let (look, version) = prepared, includeImage, frames.revision == version,
           Date().timeIntervalSince(look.capturedAt) < 0.7 {
            try await checkUnlock()
            guard frames.revision == version else { throw ChangedScreen() }
            result = look
        } else {
            result = try await readScreen(includeImage: includeImage)
        }
        lock.withLock { lastApp = result.appBundleID }
        return result
    }

    private func readScreen(includeImage: Bool) async throws -> Observation {
        try check()
        try await checkUnlock()
        guard let revision = frames.revision else { throw ChangedScreen() }
        // A named control can be resolved entirely by XCTest. Keep the
        // screenshot geometry check for every visual planning request.
        let mode = lock.withLock { route }
        if !includeImage && (mode == .named || mode == .controls) {
            return try await readNamed(revision)
        }
        // A fresh planning pass can regain normal visual support on a
        // different display or in a new app. Never reuse a previous size.
        if includeImage, (mode == .undecided || mode == .named), phone is any LiveNamedTapping,
           LiveControlModel.command(controlInstruction) != nil {
            let controls = try await readNamed(revision)
            let hasMatch = selection(on: controls) != nil
            let named = lock.withLock {
                if route == .undecided {
                    route = hasMatch ? .named : controls.iconTiles.isEmpty ? .visual : .controls
                }
                return route == .named || route == .controls
            }
            if named { return controls }
            try await checkUnlock()
        }
        do {
            var screen: Observation
            if let runner = phone as? RunnerClient {
                screen = try await runner.observeLiveControls(includeImage: includeImage)
            } else {
                screen = try await phone.observe(includeImage: includeImage)
            }
            if includeImage, let image = screen.jpeg {
                LiveIcons.attach(to: &screen, image: image)
            }
            guard frames.revision == revision else { throw ChangedScreen() }
            try check()
            if includeImage && screen.jpeg != nil { lock.withLock { route = .visual } }
            return screen
        } catch let error as RunnerError where error == .displayMismatch && includeImage && phone is any LiveNamedTapping {
            // Discard the incompatible observation. Only a fresh, numbered
            // list can guide the planner now. No points from this observation.
            try await checkUnlock()
            return try await controlsOnly(revision)
        }
    }

    private func readNamed(_ revision: Int, instruction: String? = nil) async throws -> Observation {
        guard let native = phone as? any LiveNamedTapping else { throw ChangedScreen() }
        let command = instruction ?? controlInstruction
        var screen: Observation
        if let runner = phone as? RunnerClient {
            if AgentLoop.isLocalPage(command) || LiveControlModel.command(command) != nil {
                screen = try await runner.navigationWindow()
            } else {
                screen = try await runner.observeLiveControls(includeImage: false, namedOnly: true)
            }
        } else {
            screen = try await native.observeNamedControls()
        }
        if !AgentLoop.isLocalPage(command), LiveControlModel.selection(for: .init(instruction: command, observation: screen)) == nil {
            let since = max(lock.withLock { launchedAt }, screen.capturedAt.addingTimeInterval(-4))
            LiveIcons.attach(to: &screen, image: frames.referenceImage(since: since))
        }
        try check()
        guard frames.revision == revision, screen.jpeg == nil else { throw ChangedScreen() }
        return screen
    }

    private func controlsOnly(_ revision: Int) async throws -> Observation {
        let screen = try await readNamed(revision)
        guard LiveControlModel.canUseControls(on: screen), !screen.elements.isEmpty else { throw ChangedScreen() }
        lock.withLock { route = .controls }
        return screen
    }

    private func selection(on screen: Observation) -> Action? {
        LiveControlModel.selection(for: .init(instruction: controlInstruction, observation: screen))
    }

    func perform(_ action: Action, decidedFrom old: Observation) async throws {
        try check()
        guard let revision = frames.revision else { throw ChangedScreen() }
        let mode = lock.withLock { route }
        if frames.layoutChanged(since: old.capturedAt) || (mode == .visual && old.jpeg == nil && old.width > 0) {
            throw LayoutChangedBeforeDispatch()
        }
        // A literal local scroll has no observation. Preparation may already
        // have discovered a display mismatch, or it may not have run at all.
        if case .swipe(let direction) = action, direction == .up || direction == .down,
           let pager = phone as? any LiveNativePaging, old.width == 0 || mode == .controls {
            let prepared = lock.withLock { preparedLook }
            let basis = old.width == 0 ? prepared?.0 : old
            if old.width == 0, let prepared, prepared.1 != revision { throw ChangedScreen() }
            try await checkUnlock()
            let current = try await readNamed(revision)
            guard LiveControlModel.canUseControls(on: current), current.width > 0, current.height > 0 else {
                throw ChangedScreen()
            }
            if let basis {
                guard basis.appBundleID == current.appBundleID, basis.width == current.width,
                      basis.height == current.height, LiveControlModel.canUseControls(on: basis) else {
                    throw ChangedScreen()
                }
            }
            try await checkUnlock()
            guard frames.revision == revision else { throw ChangedScreen() }
            try lock.withLock {
                guard !revoked, !dispatchBlocked else { throw CancellationError() }
                dispatchBlocked = true
            }
            markDispatch()
            try await pager.page(direction, in: current, nativeOnly: mode == .controls)
            lock.withLock { sent += 1; dispatchBlocked = false; lastApp = current.appBundleID }
            return
        }
        let icon: Bool
        if case let .tap(index) = action { icon = old.iconTiles[index] != nil }
        else { icon = false }
        // A planner-selected navigation item can be a native target even
        // when the planner saw a screenshot. Do not aim at its old center.
        let navigation: Bool
        if case let .tap(index) = action, let item = old.element(index),
           phone is any LiveNamedTapping, (mode == .controls || mode == .visual),
           !icon, !item.label.isEmpty,
           (["Tab", "ToolbarButton"].contains(item.kind) ||
            (item.kind == "Button" && (!item.identifier.isEmpty || Self.hasNestedIcon(item, on: old)))),
           LiveControlModel.unique(item, on: old) {
            navigation = true
        } else { navigation = false }
        let named = mode == .named || mode == .controls || icon || navigation
        if named {
            guard old.jpeg == nil || icon || navigation else { throw LayoutChangedBeforeDispatch() }
            switch action {
            case .tap: break
            case .open where mode == .controls: break
            default: throw ChangedScreen()
            }
        }
        var target: ScreenElement?
        var checked: Observation?
        switch action {
        case .home, .wait: break
        case .swipe(let direction) where old.width == 0:
            guard direction == .up || direction == .down else { throw ChangedScreen() }
        default:
            let current = try await observe(includeImage: icon && mode == .visual)
            guard !old.appBundleID.isEmpty, current.appBundleID == old.appBundleID,
                  current.keyboardVisible == old.keyboardVisible else { throw ChangedScreen() }
            guard current.width == old.width, current.height == old.height else {
                if mode == .controls || mode == .visual { throw LayoutChangedBeforeDispatch() }
                throw ChangedScreen()
            }
            switch action {
            case .tap(let index):
                guard let element = old.element(index) else { throw ChangedScreen() }
                if icon {
                    guard LiveIcons.unchanged(element, from: old, to: current) else { throw ChangedScreen() }
                    target = element
                    checked = current
                } else if element.label.isEmpty && element.identifier.isEmpty {
                    throw ChangedScreen()
                } else if named {
                    guard LiveControlModel.unique(element, on: old), LiveControlModel.unique(element, on: current) else {
                        throw ChangedScreen()
                    }
                    if mode == .named {
                        // A feed can insert rows before a fixed tab. Resolve the
                        // command again and tolerate only a changed list number.
                        guard selection(on: old) == action,
                              case let .tap(freshIndex) = selection(on: current),
                              var fresh = current.element(freshIndex) else { throw ChangedScreen() }
                        fresh.index = index
                        guard fresh == element, Self.sameTargetArea(element, old, current) else { throw ChangedScreen() }
                    } else if navigation {
                        guard Self.sameTargetArea(element, old, current) else { throw ChangedScreen() }
                    } else if old.elements != current.elements {
                        // An earlier key may update the display and renumber
                        // controls. Only continue on the same stable key grid.
                        guard let prior = lock.withLock({ lastNamed }), prior.element.kind == "Key",
                              prior.screen.appBundleID == old.appBundleID, element.kind == "Key",
                              Self.stableGrid(old, current, target: element) else { throw ChangedScreen() }
                    }
                    target = element
                    checked = current
                } else if current.element(index) != element { throw ChangedScreen() }
            case .open where named:
                guard LiveControlModel.canUseControls(on: current) else {
                    throw ChangedScreen()
                }
            case .tapPoint, .gesture, .type, .enter:
                guard current.elements == old.elements else { throw ChangedScreen() }
            default: break
            }
        }
        try await checkUnlock()
        guard frames.revision == revision else { throw ChangedScreen() }
        if named, case .open(let app) = action {
            guard try await tryLaunch("Open " + app) == true else { throw ChangedScreen() }
            return
        }
        if named {
            guard let target, let checked, let native = phone as? any LiveNamedTapping else { throw ChangedScreen() }
            try lock.withLock {
                guard !dispatchBlocked, !revoked else { throw CancellationError() }
                if let lastNamed, lastNamed.screen.appBundleID == checked.appBundleID,
                   lastNamed.element.kind == target.kind, lastNamed.element.identifier == target.identifier,
                   lastNamed.element.label == target.label {
                    if icon {
                        if lastNamed.element.x == target.x && lastNamed.element.y == target.y {
                            throw CancellationError()
                        }
                    } else if lastNamed.screen.elements == checked.elements { throw CancellationError() }
                }
                dispatchBlocked = true
            }
            // A thrown RPC may already have dispatched its event. Only
            // acknowledge progress and allow a next step on success.
            markDispatch()
            try await native.tapNamed(target, in: old.appBundleID)
            lock.withLock {
                lastNamed = (target, checked)
                dispatchBlocked = mode == .named
            }
        } else {
            if case .wait = action { } else { markDispatch() }
            try await phone.perform(action, decidedFrom: old)
        }
        if case .wait = action { return }
        lock.withLock { sent += 1 }
    }

    private static func hasNestedIcon(_ item: ScreenElement, on screen: Observation) -> Bool {
        let frame = CGRect(x: item.x, y: item.y, width: item.width, height: item.height)
        return screen.elements.contains { child in
            child.kind == "Button" && child.label.isEmpty &&
                NavigationTarget.matchesIcon(in: frame, label: item.label,
                    child: CGRect(x: child.x, y: child.y, width: child.width, height: child.height),
                    identifier: child.identifier)
        }
    }

    /// Keep the same control and every overlapping element. A feed
    /// updating elsewhere may change indices without moving the target.
    private static func sameTargetArea(_ target: ScreenElement, _ old: Observation, _ fresh: Observation) -> Bool {
        func region(_ screen: Observation) -> [ScreenElement] {
            screen.elements.filter {
                $0.x < target.x + target.width && $0.x + $0.width > target.x &&
                $0.y < target.y + target.height && $0.y + $0.height > target.y
            }.map { element in
                var item = element
                item.index = 0
                return item
            }
        }
        let before = region(old)
        return !before.isEmpty && before == region(fresh)
    }

    private static func stableGrid(_ old: Observation, _ fresh: Observation, target: ScreenElement) -> Bool {
        func grid(_ screen: Observation) -> Set<[Double]> {
            Set(screen.elements.filter { $0.kind == "Key" }.map { [$0.x, $0.y, $0.width, $0.height] })
        }
        let keys = grid(old)
        guard keys.count >= 2, keys == grid(fresh) else { return false }
        return fresh.elements.contains { candidate in
            var renumbered = candidate
            renumbered.index = target.index
            return renumbered == target
        }
    }

    struct ChangedScreen: LocalizedError {
        var errorDescription: String? { "Screen changed. Please repeat the request." }
    }
}

/// What a Live call is doing, for display only. Nothing in the call depends on it.
enum LiveActivity { case connecting, ready, thinking, acting, interrupted }

@MainActor
final class LiveCall {
    private let peer = LivePeer()
    private let screen = LiveScreen()
    private let phone: (any PhoneControl & LiveLockChecking)?
    private let key: String
    private var turns = LiveTurns()
    private let planning = URLSession(configuration: .ephemeral)
    private var prior: (request: String, app: String, finished: TimeInterval)?
    private var connecting: Task<Void, Never>?
    private var videoCheck: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var interrupt: NSObjectProtocol?
    private var closed = false
    private var ready = false
    private var selectedAt: TimeInterval?
    private var startedAt: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var preparing: (request: LiveTurns.Request, lease: LivePhone, task: Task<Void, Never>)?
    private var action: (id: String, lease: LivePhone, loop: AgentLoop, task: Task<Void, Never>)?

    var activity: ((LiveActivity) -> Void)?
    var levels: ((Double, Double) -> Void)?
    private var metering: Task<Void, Never>?
    var progress: ((String) -> Void)?
    var timing: ((String) -> Void)?
    var outcome: ((String) -> Void)?
    var update: ((String, String, String) -> Void)?
    var preview: ((ScreenPointer) -> Void)?
    var finished: ((LiveEnd) -> Void)?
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
        screen.frames.expirePause(now: now)
        if let failure = screen.frames.failure { end(failure); return }
        guard let selectedAt else {
            if now - startedAt > 90 { end(.timeout) }
            return
        }
        guard ready else {
            if now - selectedAt > 30 { end(.timeout) }
            return
        }
        if turns.goodbyeReady(now: now) { finish(.goodbye); return }
        if now - selectedAt >= 600 { finish(.timeLimit); return }
        guard screen.capturing else { end(.capture); return }
        guard screen.frames.ready else {
            cancelPreparation()
            turns.discardPendingSpeech()
            return
        }
        if let frame = screen.frames.next(now: now) { peer.frame(frame) }
        if let request = turns.take(now: now) {
            guard let phone, action == nil, !request.text.isEmpty else {
                cancelPreparation()
                progress?("No matching speech · Repeat the request")
                peer.report(request.id, "No action taken. Ask for a fresh spoken command.")
                return
            }
            run(request, phone: phone)
        } else if let phone, action == nil, let candidate = turns.preparation(now: now),
                  !candidate.text.isEmpty, preparing?.request != candidate {
            cancelPreparation()
            let lease = LivePhone(phone, frames: screen.frames, instruction: candidate.text)
            preparing = (candidate, lease, Task { await lease.prepare() })
        }
    }

    /// Audio levels drive the form while Dive is on screen. In other apps nothing is measured.
    private func meter() {
        metering = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard let self, !closed else { return }
                guard UIApplication.shared.applicationState == .active else { continue }
                let level = await peer.levels()
                guard !Task.isCancelled, !closed else { return }
                levels?(level.microphone, level.reply)
            }
        }
    }

    private func cancelPreparation() {
        preparing?.lease.revoke()
        preparing?.task.cancel()
        preparing = nil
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
            activity?(.ready)
            meter()
            update?("Live", allowsActions ? "Ask me to open an app." : "Ask about your screen.", "")
        case "session.closed": end(nil)
        case "error", "session.error": end(.connection)
        case "session.input_transcript.delta", "session.output_transcript.delta":
            guard ready else { return }
            if event.type == "session.input_transcript.delta", event.delta?.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty == false {
                cancelAction(report: true)
            }
            turns.append(event, now: now)
            if event.type == "session.input_transcript.delta" { cancelPreparation() }
            if turns.stopRequested { end(nil); return }
            update?(action == nil ? "Live" : "Live · Acting", turns.input, turns.output)
        case "session.delegation.created":
            guard ready, screen.frames.ready else { return }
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
        activity?(.thinking)
        if preparing?.request != request { cancelPreparation() }
        let pending = preparing
        preparing = nil
        let lease = pending?.lease ?? LivePhone(phone, frames: screen.frames, instruction: request.text)
        var config = AgentLoopConfig()
        config.manualCommit = true
        config.verifyActions = true
        config.compareScreens = true
        config.startsWhileSpeaking = false
        config.maxTapsTogether = 1
        config.showPointer = { [weak self] pin in
            await self?.show(pin, for: request.id)
        }
        let context = prior.map {
            LiveContext(bundleID: $0.app, turn: .init(request: $0.request, reply: turns.previousReply), time: $0.finished)
        }
        prior = nil
        let planner = LiveSol(key: key, context: context, session: planning, frames: screen.frames)
        let model = LiveControlModel(planner: planner)
        let loop = AgentLoop(phone: lease, model: model, config: config)
        let task = Task { [weak self] in
            if let pending {
                await withTaskCancellationHandler { await pending.task.value } onCancel: { pending.task.cancel() }
            }
            guard !Task.isCancelled else { return }
            var openedApp = false
            do {
                let first = LiveLaunch.firstStep(in: request.text)
                if let verified = try await lease.tryLaunch(first.map { "Open " + $0 } ?? request.text) {
                    guard verified, let first else {
                        self?.finish(request, result: verified ? "The requested app is in front." : "Launch sent. Couldn't verify the foreground app.",
                                     status: verified ? "App opened · Verified" : "Launch unverified")
                        return
                    }
                    openedApp = true
                    model.recordLaunch(name: first, bundleID: lease.observedApp)
                    self?.progress?("App opened · Continuing")
                }
            } catch {
                let message = lease.launchStage.failure(error)
                self?.finish(request, result: "\(message). Check the phone before retrying.", status: message)
                return
            }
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
                    let label = LiveLaunch.outcome(status, openedApp: openedApp, sent: lease.sentActions)
                    finish(request, result: "\(label). \(result)", status: label)
                    return
                }
                if status.phase == .acting { progress?("Dive Touch · Acting") }
                activity?(status.phase == .acting ? .acting : .thinking)
                update?("Live · \(status.label)", request.text, turns.output)
            }
        }
        action = (request.id, lease, loop, task)
    }

    private func finish(_ request: LiveTurns.Request, result: String, status: String) {
        guard !Task.isCancelled, let active = action, active.id == request.id else { return }
        prior = (request.text, active.lease.observedApp, now)
        cancelAction(report: false)
        if let failure = screen.frames.failure { end(failure); return }
        outcome?(status)
        if let delay = active.lease.elapsedFromTranscript(turns.lastInput) {
            timing?(String(format: "Transcript to first action · %.2f s", delay))
        } else {
            timing?("")
        }
        progress?(status)
        activity?(.ready)
        peer.report(request.id, "Phone status: \(result)")
        update?("Live", request.text, result)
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
        if report {
            progress?("Interrupted by speech")
            activity?(.interrupted)
            peer.report(previous.id, "Interrupted. No further steps requested.")
        }
    }

    private func end(_ reason: LiveFailure?) {
        finish(reason.map(LiveEnd.failed) ?? .stopped)
    }

    private func finish(_ ending: LiveEnd) {
        guard !closed else { return }
        close()
        finished?(ending)
    }

    func close() {
        guard !closed else { return }
        closed = true
        cancelPreparation()
        cancelAction(report: false)
        connecting?.cancel()
        timer?.cancel()
        videoCheck?.cancel()
        metering?.cancel()
        if let interrupt { NotificationCenter.default.removeObserver(interrupt) }
        screen.stop()
        planning.invalidateAndCancel()
        prior = nil
        peer.close()
        turns = LiveTurns()
    }
}
