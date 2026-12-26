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

    func testTalkRequiresPairingAndUnavailableLive() {
        for online in [true, false] {
            for failed in [true, false] {
                let entry = LiveEntry(online: online, failed: failed)
                XCTAssertFalse(entry.offersTalk(paired: false))
                XCTAssertEqual(entry.offersTalk(paired: true), !online || failed)
                XCTAssertEqual(entry.title, !online ? "Set Up Live" : failed ? "Retry Live" : "Start Live")
            }
        }
        XCTAssertTrue(LiveFailure.connection.offersTalk)
        XCTAssertTrue(LiveFailure.unavailable.offersTalk)
        XCTAssertFalse(LiveFailure.locked.offersTalk)
        XCTAssertFalse(LiveFailure.unknownLock.offersTalk)
    }

    @MainActor
    func testStartIntentsOnlyPresentLiveOrSetup() async throws {
        let session = SessionController.shared
        defer { session.startSheet = nil }
        XCTAssertTrue(StartListeningControlIntent.openAppWhenRun)
        XCTAssertTrue(StartSessionIntent.openAppWhenRun)
        _ = try await StartListeningControlIntent().perform()
        XCTAssertEqual(session.startSheet, session.online ? .live : .settings)
        session.startSheet = nil
        _ = try await StartSessionIntent().perform()
        XCTAssertEqual(session.startSheet, session.online ? .live : .settings)
        XCTAssertTrue(session.canConfigure)
        XCTAssertNil(session.live)
    }
}
