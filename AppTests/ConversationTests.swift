import XCTest
import AppIntents
@testable import Stardive

final class ConversationTests: XCTestCase {
    func testReplyIsShortAndTrimmed() {
        XCTAssertEqual(ReplySpeaker.phrase("   Hello \n"), "Hello")
        XCTAssertEqual(ReplySpeaker.phrase(String(repeating: "A", count: 300)).count, 240)
        XCTAssertTrue(ReplySpeaker.phrase(" \n").isEmpty)
    }

    func testClearSessionDropsLogAndTapHistory() {
        let log = SessionLog()
        log.add("a transient request")
        XCTAssertFalse(log.recent.isEmpty)
        log.clear()
        XCTAssertTrue(log.recent.isEmpty)
        XCTAssertTrue(log.recentTaps.isEmpty)
    }

    func testStopControlIsSafeWhenIdle() async throws {
        _ = try await StopSessionIntent().perform()
        let running = await MainActor.run { SessionController.shared.isRunning }
        XCTAssertFalse(running)
    }
}
