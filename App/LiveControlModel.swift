import Foundation
import StardiveProtocol

/// One instance per delegated utterance. A literal control name can select
/// a single tap. AgentLoop still gates, rechecks and observes the action.
final class LiveControlModel: ActionModel, @unchecked Sendable {
    private let planner: any ActionModel
    private let lock = NSLock()
    private var proposedTap = false
    private var launch: (name: String, bundleID: String)?

    func recordLaunch(name: String, bundleID: String) {
        lock.withLock { launch = (name, bundleID) }
    }

    init(planner: any ActionModel) { self.planner = planner }
    var name: String { planner.name }

    func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
        guard !request.sentenceUnfinished else { return planner.actions(for: request) }
        if lock.withLock({ proposedTap }) {
            // A second look must never repeat a one-tap request, even if
            // the target is still present and the display hasn't changed.
            let sent = request.history.contains {
                $0.action.isTap && ($0.outcome == "ok" || $0.outcome.hasPrefix("touch sent") || $0.outcome.hasPrefix("no visible change") ||
                                    $0.outcome.hasPrefix("screen changed;"))
            }
            let withheld = request.history.contains {
                $0.action.isTap && ($0.outcome.hasPrefix("not tapped: target changed") ||
                                    $0.outcome.hasPrefix("not performed: layout changed"))
            }
            let unchanged = request.history.contains {
                $0.action.isTap && ($0.outcome.contains("no visible change") ||
                                    $0.outcome.hasPrefix("touch sent, controls unchanged"))
            }
            let result: String
            if sent { result = unchanged ? "Tap sent once. The result is unverified." : "Tap sent once." }
            else if withheld { result = "The screen changed before the tap. No tap sent." }
            else { result = "Tap not confirmed." }
            return Self.emit(.done(summary: result))
        }
        if let launch = lock.withLock({ launch }) {
            guard !request.history.isEmpty || (!launch.bundleID.isEmpty && launch.bundleID == request.observation.appBundleID) else {
                return Self.emit(.done(summary: "The foreground app changed. Stopped before continuing."))
            }
            if request.history.isEmpty, request.observation.jpeg == nil,
               let steps = LiveLaunch.steps(in: request.instruction), steps.app == launch.name,
               let action = Self.selection(for: .init(instruction: steps.remainder, observation: request.observation)) {
                if action.isTap { lock.withLock { proposedTap = true } }
                return Self.emit(action)
            }
            var next = request
            next.history.insert(.init(action: .open(app: launch.name), outcome: "verified in foreground"), at: 0)
            return planner.actions(for: next)
        }
        guard request.history.isEmpty, let step = Self.selection(for: request) else {
            return planner.actions(for: request)
        }
        if step.isTap { lock.withLock { proposedTap = true } }
        return Self.emit(step)
    }

    private static func emit(_ action: Action) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { stream in
            stream.yield(.action(action))
            stream.yield(.finished(.init(firstTokenMs: 0, firstActionMs: 0, totalMs: 0)))
            stream.finish()
        }
    }

    static func command(_ instruction: String) -> (target: String, entry: Bool)? {
        let text = instruction.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,?!")))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let command = #/^(?:now,? )?(?:(?:can|could|would) you )?(?:please )?(tap on|tap|press on|press|hit on|hit|click on|click|put in|put|enter) (.+?)(?:,? please)?$/#
        guard let match = text.wholeMatch(of: command) else { return nil }
        guard !match.2.contains(#/\b(then|and|unless|instead|except|twice|again|if|before|after|or)\b/#) else { return nil }
        return (String(match.2), ["put", "put in", "enter"].contains(String(match.1)))
    }

    static func canUseControls(on screen: Observation) -> Bool {
        let sensitive = #/\b(passcode|password|verification code|security code|one.time code|pin|unlock|sign in)\b/#
        return !screen.appBundleID.isEmpty && screen.appBundleID != "com.apple.springboard" &&
            !screen.keyboardVisible && !screen.elements.contains {
                $0.kind == "SecureTextField" || $0.label.lowercased().contains(sensitive)
            }
    }

    static func unique(_ target: ScreenElement, on screen: Observation) -> Bool {
        guard canUseControls(on: screen), target.supportsNamedTap,
              !target.label.isEmpty || !target.identifier.isEmpty else { return false }
        return screen.elements.filter {
            $0.kind == target.kind && $0.identifier == target.identifier && $0.label == target.label
        }.count == 1
    }

    static func selection(for request: ModelRequest) -> Action? {
        let screen = request.observation
        guard let (target, entry) = command(request.instruction) else { return nil }
        let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
        let number = target.replacing(#/^(?:the )?(?:number|digit) /#, with: "")
        let digit = digits.firstIndex(of: number) ?? (number.count == 1 ? Int(number) : nil)
        guard !entry || digit != nil else { return nil }
        guard !screen.keyboardVisible else { return nil }
        guard canUseControls(on: screen) else {
            return .done(summary: "Please complete secure input by hand.")
        }
        let controls = screen.elements.filter(\.supportsNamedTap)
        var matches = controls.filter { element in
            let label = element.label.lowercased()
            guard let digit, digits.indices.contains(digit) else { return label == target }
            let value = label.isEmpty ? element.identifier.lowercased() : label
            return value == String(digit) || value == digits[digit]
        }
        if matches.isEmpty, !entry, digit == nil {
            // Spoken descriptions often include visual words absent from the
            // accessibility name. Only normalize a single named navigation
            // control, never text content, a generic bell or a partial label.
            let name = target.replacing(#/^the /#, with: "")
                .replacing(#/ (?:bell(?: icon)?|button|tab|icon)$/#, with: "")
            guard !name.isEmpty else { return nil }
            matches = controls.filter { control in
                guard ["Button", "Tab", "ToolbarButton", "MenuButton", "MenuItem"].contains(control.kind) else { return false }
                let label = control.label.lowercased().replacing(
                    #/(?:, | \()\d+\+?(?: (?:new|unread)(?: notifications?| messages?| items?)?)?\)?$/#, with: "")
                return label == name
            }
        }
        if entry {
            let keys = controls.filter {
                let key = $0.label.isEmpty ? $0.identifier : $0.label
                return (key.count == 1 && Int(key) != nil) || digits.contains(key.lowercased())
            }
            guard keys.count >= 8 else { return nil }
        }
        guard let only = matches.first else { return nil }
        guard matches.count == 1 else { return .done(summary: "Several controls match. Which one?") }
        return .tap(element: only.index)
    }
}
