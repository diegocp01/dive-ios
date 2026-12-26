// Modified for Dive from Stardive. See NOTICE.
import XCTest
import StardiveProtocol
@testable import ActionModels
@testable import RunnerClient

/// Runs each preset against its real endpoint on the Calculator fixture. Skipped unless the
/// key is in the environment: `source tools/dev-keys.sh && swift test --filter LiveModelTests`.
/// Each test makes one request; mind the shared quotas.
final class LiveModelTests: XCTestCase {
    private struct RunnerClientJSON: Decodable { let source: String }

    func testDiveOpenAI() async throws {
        guard ProcessInfo.processInfo.environment["DIVE_LIVE_TEST"] == "1" else {
            throw XCTSkip("Explicit opt-in required for the billable OpenAI fixture test")
        }
        // Exercise the actual parser used by Dive Touch, including the missing-key grid.
        let url = FixtureScreens.directory.appendingPathComponent("calculator-page_source.json")
        let reply = try JSONDecoder().decode(RunnerClientJSON.self, from: Data(contentsOf: url))
        var screen = try FixtureScreens.calculator()
        screen.elements = ElementList.elements(from: PageSource.parse(reply.source),
            screen: Frame(x: 0, y: 0, width: screen.width, height: screen.height))
        try await assertWorksOutSevenTimesEight(.openAI(apiKey: key("OPENAI_API_KEY")), using: screen)
    }

    func testDiveOpenAIGuidance() async throws {
        guard ProcessInfo.processInfo.environment["DIVE_LIVE_TEST"] == "1" else {
            throw XCTSkip("Explicit opt-in required for billable fixture tests")
        }
        let screen = try FixtureScreens.clock()
        let target = try XCTUnwrap(screen.elements.first { $0.label == "Stopwatch" })
        let model = ChatCompletionsActionModel.openAI(apiKey: try key("OPENAI_API_KEY"))
        var actions: [Action] = []
        for try await event in model.actions(for: ModelRequest(instruction: "Show me where the Stopwatch tab is without touching it", observation: screen)) {
            if case .action(let action) = event { actions.append(action) }
        }
        XCTAssertTrue(actions.allSatisfy { !$0.touchesPhone })
        guard case .say(let text) = actions.first else { return XCTFail("Missing guidance") }
        XCTAssertTrue(text.hasPrefix("@\(target.index) "), text)
    }

    func testDeepSeekFlash() async throws {
        try await assertWorksOutSevenTimesEight(.deepSeekFlash(apiKey: key("OPENROUTER_API_KEY")))
    }

    func testTerraFast() async throws {
        try await assertWorksOutSevenTimesEight(.terraFast(apiKey: key("OPENROUTER_API_KEY")))
    }

    func testInkling() async throws {
        try await assertWorksOutSevenTimesEight(.inkling(apiKey: key("CEREBRAS_API_KEY")))
    }

    func testTerra() async throws {
        try await assertWorksOutSevenTimesEight(.terra(apiKey: key("GMI_API_KEY")))
    }

    func testFlashLite() async throws {
        try await assertWorksOutSevenTimesEight(.flashLite(apiKey: key("GMI_API_KEY")))
    }

    private func key(_ variable: String) throws -> String {
        guard let key = ProcessInfo.processInfo.environment[variable], !key.isEmpty else {
            throw XCTSkip("\(variable) is not set")
        }
        return key
    }

    /// The last tap must land inside the equals key, either by element or by coordinates.
    private func assertWorksOutSevenTimesEight(_ model: ChatCompletionsActionModel, using screen: Observation? = nil) async throws {
        let observation = try screen ?? FixtureScreens.calculator()
        func key(_ label: String) throws -> Int { try XCTUnwrap(observation.elements.first { $0.label == label }).index }

        var actions: [Action] = []
        var timing: ModelTiming?
        for try await event in model.actions(for: ModelRequest(instruction: "Work out 7 times 8", observation: observation)) {
            switch event {
            case .action(let action): actions.append(action)
            case .finished(let finished): timing = finished
            }
        }
        let summary = try XCTUnwrap(timing)
        print(String(
            format: "%@: first token %.0f ms, first action %.0f ms, total %.0f ms, tokens %d in %d out; %@",
            model.name, summary.firstTokenMs, summary.firstActionMs, summary.totalMs, summary.promptTokens,
            summary.completionTokens, actions.map(ActionLine.format).joined(separator: " | ")
        ))

        let taps = actions.filter(\.touchesPhone)
        XCTAssertEqual(Array(taps.prefix(3)), [.tap(element: try key("7")), .tap(element: try key("Multiply")), .tap(element: try key("8"))])
        XCTAssertEqual(taps.count, 4, "expected exactly four taps")
        guard taps.count == 4 else { return }
        let x: Double, y: Double
        switch taps[3] {
        case .tapPoint(let px, let py): (x, y) = (px, py)
        case .tap(let id):
            let element = try XCTUnwrap(observation.elements.first { $0.index == id })
            (x, y) = (element.centerX, element.centerY)
        default: return XCTFail("the fourth tap should hit equals")
        }
        XCTAssertEqual(x, 376, accuracy: 48, "equals x")
        XCTAssertEqual(y, 870, accuracy: 24, "equals y")
    }
}
