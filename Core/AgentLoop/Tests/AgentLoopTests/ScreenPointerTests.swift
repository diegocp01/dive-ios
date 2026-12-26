import XCTest
import StardiveProtocol
@testable import AgentLoop

final class ScreenPointerTests: XCTestCase {
    func testGuideStopsWithoutTappingEvenWithTrailingActions() async {
        let pins = Log<ScreenPointer>()
        let h = Harness(screen: Screens.maps) {
            $0.verifyActions = true
            $0.showPointer = { pins.append($0) }
        }
        h.model.reply(.say(text: "@2 Directions is here"), .tap(element: 2), .done(summary: "Directions"))
        await h.say("Point to Directions")
        await h.backToListening()
        XCTAssertTrue(h.phone.performed.values.isEmpty)
        XCTAssertEqual(pins.values.first?.caption, "Directions is here")
        XCTAssertEqual(pins.values.first?.targets.first?.x, 0.5)
        XCTAssertEqual(pins.values.first?.guidance, true)
    }

    func testCoordinatesRespectEachDisplay() {
        for width in [320.0, 390, 440, 740] {
            let screen = Observation(jpeg: nil, width: width, height: 800, elements: [])
            let pin = ScreenPointer(annotation: "@\(width/2),600 text", on: screen)
            XCTAssertEqual(pin?.targets.first?.x, 0.5)
            XCTAssertEqual(pin?.targets.first?.y, 0.75)
            XCTAssertNil(ScreenPointer(annotation: "@9999,100 bad", on: screen))
            XCTAssertNil(ScreenPointer(annotation: "@-1,100 bad", on: screen))
            XCTAssertNil(ScreenPointer(annotation: "@3 bad", on: screen))
        }
    }

    func testRechecksActualResultAfterOptimisticDone() async {
        let pins = Log<ScreenPointer>()
        let h = Harness(screen: Screens.home) {
            $0.verifyActions = true
            $0.showPointer = { pins.append($0) }
        }
        h.phone.react { $0 == .tap(element: 1) ? Screens.maps : nil }
        h.model.reply(.tap(element: 1), .done(summary: "Premature"))
        h.model.reply(.done(summary: "Map visible"))
        await h.say("Tap Maps")
        await h.backToListening()
        XCTAssertEqual(h.model.requests.count, 2)
        XCTAssertEqual(h.model.requests.values.last?.observation.appBundleID, Screens.maps.appBundleID)
        XCTAssertEqual(h.phone.performed.values, [.tap(element: 1)])
        XCTAssertEqual(pins.values.first?.guidance, false)
        XCTAssertFalse(h.statusLines.contains("done Done|Premature"))
    }

    func testTypeThenCheckDraftWithoutSending() async {
        let h = Harness(screen: Screens.search) { $0.verifyActions = true }
        let after = Screens.screen(app: "com.apple.mobilesafari", keyboardVisible: true,
                                   Screens.column([("SearchField", "spring gardens", "")]))
        h.phone.react { $0 == .type(text: "spring gardens") ? after : nil }
        h.model.reply(.type(text: "spring gardens"), .done(summary: "Typed"))
        h.model.reply(.done(summary: "Text visible"))
        await h.say("Type spring gardens in the search field")
        await h.backToListening()
        XCTAssertEqual(h.phone.performed.values, [.type(text: "spring gardens")])
        XCTAssertEqual(h.model.requests.values.last?.observation.elements, after.elements)
    }
}
