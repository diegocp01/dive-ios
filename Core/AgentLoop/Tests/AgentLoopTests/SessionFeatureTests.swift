import Foundation
import XCTest
import CoreGraphics
import ImageIO
import StardiveProtocol
@testable import AgentLoop

final class SessionFeatureTests: XCTestCase {
    func testMemoryEvictionAndForget() async throws {
        let h = Harness { $0.sessionMemory = true }
        for index in 1...6 {
            h.model.reply(.done(summary: "result \(index)"))
            await h.say("question \(index)")
            await h.backToListening(index)
        }
        let req = try XCTUnwrap(h.model.requests.values.last)
        XCTAssertEqual(req.instruction, "question 6")
        XCTAssertEqual(req.context.map(\.request), ["question 2", "question 3", "question 4", "question 5"])
        XCTAssertEqual(req.context.last?.reply, "result 5")
        XCTAssertEqual(req.history, [])
        await h.say("clear session memory")
        await h.backToListening(7)
        h.model.reply(.done(summary: "OK"))
        await h.say("next question")
        await h.backToListening(8)
        XCTAssertEqual(h.model.requests.values.last?.context, [])
        XCTAssertEqual(h.model.requests.count, 7)
    }

    func testGestureIsRecheckedAndDoesNotCommit() async {
        let h = Harness(screen: Screens.compose) { $0.manualCommit = true }
        h.model.reply(.gesture(.hold(2)))
        await h.say("hold send")
        await h.backToListening()
        XCTAssertTrue(h.phone.performed.values.isEmpty)
        XCTAssertNotNil(RiskGate.risk(of: .gesture(.drag(30, 125, 30, 172)), in: Screens.compose))
        let other = Harness(screen: Screens.maps)
        other.phone.queue(elements: [Screens.maps.elements, Screens.home.elements])
        other.model.reply(.gesture(.hold(2)))
        other.model.reply(.done(summary: "Moved"))
        await other.say("long press Directions")
        await other.backToListening()
        XCTAssertTrue(other.phone.performed.values.isEmpty)
    }

    private func image(_ region: CGRect?) throws -> Data {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 400, height: 800, bitsPerComponent: 8, bytesPerRow: 400,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 800))
        if let region { ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(region) }
        let data = NSMutableData()
        let dst = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(dst, try XCTUnwrap(ctx.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dst))
        return data as Data
    }

    func testVisualChangesAndInvalidInput() throws {
        var a = Screens.maps
        a.jpeg = try image(nil)
        var b = a
        XCTAssertEqual(ScreenChange.compare(a, b), .unchanged)
        b.jpeg = try image(CGRect(x: 50, y: 770, width: 80, height: 15))
        XCTAssertEqual(ScreenChange.compare(a, b), .unchanged, "ignore status bar")
        b.jpeg = try image(CGRect(x: 50, y: 350, width: 24, height: 32))
        XCTAssertEqual(ScreenChange.compare(a, b), .changed)
        b.jpeg = Data([0,1,2])
        XCTAssertEqual(ScreenChange.compare(a, b), .unknown)
        b.width += 1
        XCTAssertEqual(ScreenChange.compare(a, b), .changed)
    }

    func testNoBlindRetryOnUnchangedScreen() async throws {
        var view = Screens.maps
        view.jpeg = try image(nil)
        let h = Harness(screen: view) { $0.compareScreens = true; $0.verifyActions = true }
        h.model.reply(.gesture(.hold(2)))
        h.model.reply(.gesture(.hold(2)))
        await h.say("Hold Directions")
        await h.backToListening()
        XCTAssertEqual(h.phone.performed.values, [.gesture(.hold(2))])
        XCTAssertTrue(h.model.requests.values.last?.history.last?.outcome.contains("no visible change") == true)
    }
}
