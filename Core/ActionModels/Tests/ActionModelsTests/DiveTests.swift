// Modified for Dive from Stardive. See NOTICE.
import XCTest
import StardiveProtocol
@testable import ActionModels

final class DiveTests: XCTestCase {
    let seven = ScreenElement(index: 1, kind: "Key", label: "7", x: 0, y: 0, width: 50, height: 50)
    func testLocal() {
        var request = ModelRequest(instruction: "Tap seven.", observation: .init(jpeg: nil, width: 440, height: 956, elements: [seven]))
        XCTAssertEqual(DiveModel.direct(request)?.first, .tap(element: 1))
        request.observation.elements.append(seven)
        XCTAssertEqual(DiveModel.direct(request)?.count, 1)
        request.instruction = "Open Calculator"
        XCTAssertEqual(DiveModel.direct(request)?.first, .open(app: "Calculator"))
        request.sentenceUnfinished = true
        XCTAssertNil(DiveModel.direct(request))
        request.sentenceUnfinished = false
        request.instruction = "Open Calculator and multiply 23 by 5"
        XCTAssertNil(DiveModel.direct(request))
    }

    func testSpokenCalculatorCommandsPreferKeyOverResult() {
        let result = ScreenElement(index: 2, kind: "StaticText", label: "7", x: 0, y: 0, width: 80, height: 80)
        let observation = Observation(jpeg: nil, width: 400, height: 800, elements: [seven, result], appBundleID: "com.apple.calculator")
        for phrase in ["Tap seven", "Press the number 7", "Tap on 7.", "Hit seven!"] {
            XCTAssertEqual(DiveModel.direct(.init(instruction: phrase, observation: observation))?.first,
                           .tap(element: 1))
        }
        XCTAssertNil(DiveModel.direct(.init(instruction: "Do not press 7", observation: observation)))
    }

    func testLockContextOnlyForGuardedRequests() throws {
        for enabled in [true, false] {
            var config = ChatCompletionsActionModel.openAI(apiKey: "test-only").configuration
            config.checksLockBeforeObservation = enabled
            let request = try ChatCompletionsActionModel(config).makeURLRequest(
                for: .init(instruction: "Open an app", observation: .init(jpeg: nil, width: 440, height: 956, elements: [])))
            let body = try XCTUnwrap(request.httpBody)
            XCTAssertEqual(String(decoding: body, as: UTF8.self).contains("helper reported an unlocked phone"), enabled)
        }
    }

    func testProviderIsolation() throws {
        let request = try ChatCompletionsActionModel.openAI(apiKey: "test-only").makeURLRequest(
            for: .init(instruction: "Tap seven", observation: .init(jpeg: Data([1]), width: 440, height: 956, elements: [seven])))
        XCTAssertEqual(request.url?.host, "api.openai.com")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String:Any])
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertNil(body["provider"])
    }
}
