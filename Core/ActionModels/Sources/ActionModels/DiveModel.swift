// Modified for Dive from Stardive. See NOTICE.
import Foundation
import StardiveProtocol

/// The local interpreter also works without a key. An ambiguous tap never guesses.
public struct DiveModel: ActionModel {
    private let cloud: ChatCompletionsActionModel?
    public var name: String { cloud?.name ?? "On device" }

    public init(key: String?) {
        cloud = key.map { .openAI(apiKey: $0) }
    }

    public func actions(for request: ModelRequest) -> AsyncThrowingStream<ModelEvent, Error> {
        let steps: [Action]
        if cloud == nil, let direct = Self.direct(request) {
            steps = direct
        } else if let cloud {
            return cloud.actions(for: request)
        } else {
            steps = [.done(summary: "Try Open Calculator, Tap seven or Scroll down. Add OpenAI for more.")]
        }
        return AsyncThrowingStream { stream in
            for step in steps { stream.yield(.action(step)) }
            stream.yield(.finished(.init(firstTokenMs: 0, firstActionMs: 0, totalMs: 0)))
            stream.finish()
        }
    }

    static func direct(_ request: ModelRequest) -> [Action]? {
        guard !request.sentenceUnfinished, request.history.isEmpty else { return nil }
        let words = request.instruction.lowercased()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let apps = ["calculator", "clock", "calendar", "maps", "notes", "settings", "safari",
                    "music", "photos", "weather", "reminders", "camera", "messages", "mail"]
        if let app = apps.first(where: { words == "open " + $0 }) {
            return [.open(app: app.capitalized), .done(summary: "Opened " + app.capitalized)]
        }
        if words == "swipe left" { return [.swipe(.left), .done(summary: "Swiped left")] }
        if words == "swipe right" { return [.swipe(.right), .done(summary: "Swiped right")] }
        switch words {
        case "go back", "swipe back": return [.gesture(.back), .done(summary: "Swiped back")]
        case "open app switcher", "show app switcher", "show the app switcher":
            return [.gesture(.switcher), .done(summary: "Swiped up and held")]
        case "scroll down a little": return [.gesture(.scrollDown(12)), .done(summary: "Scrolled down")]
        case "scroll up a little": return [.gesture(.scrollUp(12)), .done(summary: "Scrolled up")]
        default: break
        }
        if let verb = ["long press ", "press and hold ", "double tap ", "tap on ", "tap ", "press ", "hit "].first(where: words.hasPrefix) {
            var target = String(words.dropFirst(verb.count))
            if target.hasPrefix("the number ") { target.removeFirst("the number ".count) }
            let digits = ["zero","one","two","three","four","five","six","seven","eight","nine"]
            if let index = digits.firstIndex(of: target) { target = String(index) }
            guard !target.isEmpty else { return nil }
            var matches = request.observation.elements.filter { $0.label.lowercased() == target }
            if request.observation.elements.contains(where: { $0.kind == "Key" }),
               let digit = Int(target), digits.indices.contains(digit), target == String(digit) {
                // The display can have the same label as a keypad key.
                matches = request.observation.elements.filter {
                    ($0.kind == "Key" || $0.kind == "Button") &&
                    ($0.label == target || $0.identifier.lowercased() == digits[digit] ||
                     $0.label.lowercased() == digits[digit])
                }
            }
            if matches.count > 1 { return [.done(summary: "Several matches. Say which one.")] }
            if let match = matches.first {
                if verb == "double tap " {
                    return [.gesture(.doubleTap(match.index)), .done(summary: "Double tapped " + target)]
                }
                if verb == "long press " || verb == "press and hold " {
                    return [.gesture(.hold(match.index)), .done(summary: "Held " + target)]
                }
                return [.tap(element: match.index), .done(summary: "Tapped " + target)]
            }
        }
        return nil
    }
}

extension ChatCompletionsActionModel {
    public static func openAI(apiKey: String) -> Self {
        Self(.init(endpoint: URL(string: "https://api.openai.com/v1/chat/completions")!,
                   apiKey: apiKey, model: "gpt-6.1-terra",
                   extraBody: ["reasoning_effort": "none", "store": false,
                               "max_completion_tokens": 600, "stream_options": ["include_usage": true]],
                   timeout: 18))
    }
}
