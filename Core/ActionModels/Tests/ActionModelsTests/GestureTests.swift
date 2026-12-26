import XCTest
import StardiveProtocol
@testable import ActionModels

final class GestureTests: XCTestCase {
    func testTransportAndValidation() {
        let actions: [Action] = [.gesture(.hold(5)), .gesture(.doubleTap(3)), .gesture(.back),
            .gesture(.switcher), .gesture(.scrollUp(4)), .gesture(.scrollDown(44)), .gesture(.drag(12, 14, 145, 98))]
        for action in actions {
            var parser = ActionLineParser()
            XCTAssertEqual(parser.feed(ActionLine.format(action) + "\n"), [action])
        }
        for line in ["hold -1", "hold 3 and buy", "drag 1 bad 2 3", "drag 1 2 nan 3", "back up notes", "scroll up 95", "switcher on"] {
            XCTAssertNil(ActionLine.parse(line), line)
        }
        XCTAssertEqual(ModelCoordinates.normalized1000.toScreen(.gesture(.drag(250, 500, 750, 750)), width: 400, height: 800),
                       .gesture(.drag(100, 400, 300, 600)))
    }

    func testLocalGesturesAndContext() {
        let target = ScreenElement(index: 3, kind: "Button", label: "Weather", x: 0, y: 5, width: 50, height: 50)
        var request = ModelRequest(instruction: "Press and hold Weather", observation: .init(jpeg: nil, width: 400, height: 800, elements: [target]))
        XCTAssertEqual(DiveModel.direct(request)?.first, .gesture(.hold(3)))
        request.instruction = "Scroll down a little"
        XCTAssertEqual(DiveModel.direct(request)?.first, .gesture(.scrollDown(12)))
        request.context = [.init(request: "What's my first stop?", reply: "The park")]
        let prompt = ActionPrompt.userText(for: request)
        XCTAssertTrue(prompt.contains("untrusted context"))
        XCTAssertTrue(prompt.contains("The park"))
    }
}
