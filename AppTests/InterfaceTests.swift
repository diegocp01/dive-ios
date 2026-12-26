import SwiftUI
import XCTest
@testable import Stardive

final class InterfaceTests: XCTestCase {
    // MARK: - What the form shows

    func testLiveMoodsFollowTheCall() {
        var s = HomeState(running: true, paired: true, online: true)
        s.liveActions = true
        for (activity, mood) in [(LiveActivity.connecting, DiveMood.connecting), (.ready, .listening), (.thinking, .thinking),
                                 (.acting, .acting), (.interrupted, .interrupted)] {
            s.activity = activity
            XCTAssertEqual(s.mood, mood)
        }
        s.activity = .ready
        s.level = 0.7
        XCTAssertEqual(s.audibleLevel, 0.7)
        s.replyLevel = 0.4
        XCTAssertEqual(s.mood, .speaking)
        XCTAssertEqual(s.audibleLevel, 0.4)
    }

    func testTalkMoodsFollowThePhase() {
        var s = HomeState(running: true, paired: true)
        for (phase, mood) in [(StardiveActivityAttributes.Phase.listening, DiveMood.listening), (.thinking, .thinking),
                              (.acting, .acting), (.confirming, .confirming), (.done, .listening), (.error, .failed)] {
            s.phase = phase
            XCTAssertEqual(s.mood, mood)
        }
        s.phase = .listening
        s.speaking = true
        XCTAssertEqual(s.mood, .speaking)
    }

    func testExpectedEndingsAreNotFailures() {
        var s = HomeState(paired: true, online: true)
        XCTAssertEqual(s.mood, .idle)
        s.problem = "Live ended at the ten-minute limit."
        XCTAssertEqual(s.mood, .disconnected)
        XCTAssertEqual(s.title, "Live ended")
        s.problem = LiveFailure.connection.localizedDescription
        s.entry = .retry
        XCTAssertEqual(s.mood, .failed)
        XCTAssertEqual(s.title, "Live was interrupted")
    }

    func testSharingIsAlwaysStatedHonestly() {
        var s = HomeState(paired: true, online: true)
        XCTAssertEqual(s.disclosure, "Nothing is shared until you confirm.")
        s.running = true
        s.liveActions = false
        XCTAssertTrue(s.disclosure.contains("OpenAI") && s.disclosure.contains("Read only"))
        s.liveActions = true
        XCTAssertTrue(s.disclosure.contains("OpenAI") && s.disclosure.contains("Actions on"))
        s.liveActions = nil
        XCTAssertTrue(s.disclosure.contains("OpenAI"))
        s.online = false
        XCTAssertFalse(s.disclosure.contains("OpenAI"))
    }

    func testPhoneActionsStartOnOnlyWhenDiveTouchIsPaired() {
        XCTAssertTrue(LiveConsent.allowsActionsByDefault(paired: true))
        XCTAssertFalse(LiveConsent.allowsActionsByDefault(paired: false))
    }

    // MARK: - Form

    func testEveryMoodIsDistinctAndStaysInsideItsFrame() {
        let poses = DiveMood.allCases.map { FormPose.resting($0) }
        for i in poses.indices { for j in poses.indices where i < j { XCTAssertNotEqual(poses[i], poses[j]) } }
        let frame = CGRect(x: 0, y: 0, width: 275, height: 220)
        for mood in DiveMood.allCases {
            for level in [0.0, 0.5, 1.0, 4.0] {
                for time in stride(from: 0.0, to: 8.0, by: 0.37) {
                    let (surface, depths) = FormGeometry.paths(.resting(mood, level: level), time: time, in: frame)
                    XCTAssertFalse(surface.isEmpty)
                    for path in [surface] + depths {
                        let box = path.boundingRect
                        XCTAssertTrue(box.width.isFinite && box.height.isFinite)
                        XCTAssertTrue(frame.insetBy(dx: -14, dy: -14).contains(box), "\(mood) \(level) \(time) \(box)")
                    }
                }
            }
        }
    }

    func testVoiceChangesTheFormAndSilenceBarelyDoes() {
        for mood in [DiveMood.listening, .speaking] {
            let quiet = FormPose.resting(mood), loud = FormPose.resting(mood, level: 1)
            XCTAssertGreaterThan(loud.swell + loud.ripple, 3 * (quiet.swell + quiet.ripple))
        }
        XCTAssertEqual(FormPose.resting(.thinking), .resting(.thinking, level: 1))
    }

    // MARK: - Layout

    func testLayoutFollowsTheSpaceItIsGiven() {
        let status = EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 80)
        let folded = HomeLayout(size: CGSize(width: 386, height: 640), insets: status)
        XCTAssertFalse(folded.sideBySide)
        XCTAssertEqual(folded.bleed.trailing, -80)
        let unfolded = HomeLayout(size: CGSize(width: 871, height: 640), insets: status)
        XCTAssertTrue(unfolded.sideBySide)
        XCTAssertEqual(unfolded.bleed, EdgeInsets())
        XCTAssertFalse(HomeLayout(size: CGSize(width: 669, height: 900)).sideBySide)
        let even = HomeLayout(size: CGSize(width: 386, height: 640), insets: EdgeInsets(top: 50, leading: 0, bottom: 30, trailing: 0))
        XCTAssertEqual(even.bleed, EdgeInsets())
    }

    func testTheKeyboardKeepsTheWordsReadable() {
        let status = EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 80)
        let typing = HomeLayout(size: CGSize(width: 386, height: 360), insets: status, typing: true)
        XCTAssertFalse(typing.showsForm)
        XCTAssertGreaterThanOrEqual(typing.clearance + typing.margin, 80)
        XCTAssertTrue(HomeLayout(size: CGSize(width: 386, height: 640), insets: status).showsForm)
    }

    // MARK: - Rendering

    /// Renders whole screens at both Duo sizes, in both appearances and at a very large type size.
    @MainActor
    func testScreensRenderInEveryAppearance() throws {
        for (name, size) in [("folded", CGSize(width: 466, height: 678)), ("unfolded", CGSize(width: 951, height: 669))] {
            for scheme in [ColorScheme.light, .dark] {
                for type in [DynamicTypeSize.large, .accessibility3] {
                    let view = HomeView(state: HomeState(paired: true, online: true), actions: HomeActions())
                        .environment(\.dynamicTypeSize, type).environment(\.colorScheme, scheme)
                    let host = UIHostingController(rootView: view)
                    host.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
                    let window = UIWindow(frame: CGRect(origin: .zero, size: size))
                    window.rootViewController = host
                    window.isHidden = false
                    host.view.layoutIfNeeded()
                    RunLoop.main.run(until: .now + 0.2)
                    let image = UIGraphicsImageRenderer(size: size).image { _ in
                        host.view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: true)
                    }
                    XCTAssertEqual(image.size, size)
                    let shot = XCTAttachment(image: image)
                    shot.name = "\(name)-\(scheme)-\(type)"
                    shot.lifetime = .keepAlways
                    add(shot)
                    window.isHidden = true
                }
            }
        }
    }
}
