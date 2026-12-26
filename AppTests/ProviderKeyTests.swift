// Modified for Dive from Stardive. See NOTICE.
import XCTest
@testable import Stardive

final class ProviderKeyTests: XCTestCase {
    func testKeyInput() {
        XCTAssertEqual(KeyProvider.cleaned("  example-key\n"), "example-key")
        for input in ["", " \n", "two words", "value\r\nHeader: other", "bad\u{0}key"] {
            XCTAssertNil(KeyProvider.cleaned(input))
        }
    }

    func testConnectionRequestsOnlySendTheKeyToItsProvider() {
        for (provider, endpoint) in [
            (KeyProvider.openAI, "https://api.openai.com/v1/models/gpt-live-1.2")
        ] {
            let request = provider.request(key: "example-key")
            XCTAssertEqual(request.url?.absoluteString, endpoint)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-key")
        }
    }

    func testChecksRequireAnAuthenticatedProviderReply() {
        let data = Data(#"{"id":"gpt-live-1.2"}"#.utf8)
        XCTAssertEqual(KeyProvider.openAI.result(status: 200, data: data), .accepted)
        let fallback = Data(#"{"id":"gpt-6.1-terra"}"#.utf8)
        XCTAssertNotEqual(KeyProvider.openAI.result(status: 200, data: fallback), .accepted)
        XCTAssertNotEqual(KeyProvider.openAI.result(status: 200, data: Data("{}".utf8)), .accepted)
        for provider in KeyProvider.allCases {
            XCTAssertNotEqual(provider.result(status: 200, data: Data("Login".utf8)), .accepted)
            for code in [301, 401, 403, 429, 500] {
                let result = provider.result(status: code, data: Data("sensitive response".utf8))
                XCTAssertNotEqual(result, .accepted)
                XCTAssertFalse(result.message.contains("sensitive"))
            }
        }
    }
}

extension ProviderKeyTests {
    func testModelStatusDistinguishesAvailableModesFromActiveSharing() {
        let idle = ModelStatus.label(online: true, running: false, liveActions: nil)
        XCTAssertFalse(idle.contains("Terra"))
        XCTAssertFalse(idle.contains("Talk"))
        XCTAssertTrue(idle.contains("GPT-Live 1.2"))
        XCTAssertTrue(idle.contains("Sol Ultrafast"))
        XCTAssertFalse(idle.contains("sharing"))
        for running in [false, true] {
            let local = ModelStatus.label(online: false, running: running, liveActions: nil)
            XCTAssertEqual(local.contains("Talk"), running)
            let readOnly = ModelStatus.label(online: true, running: running, liveActions: false)
            XCTAssertTrue(readOnly.contains("Read only"))
            XCTAssertFalse(readOnly.contains("Sol"))
            let actions = ModelStatus.label(online: true, running: running, liveActions: true)
            XCTAssertTrue(actions.contains("Sol Ultrafast"))
            XCTAssertFalse(actions.contains("Terra"))
        }
        let talk = ModelStatus.label(online: true, running: true, liveActions: nil)
        XCTAssertTrue(talk.contains("Terra"))
        XCTAssertFalse(talk.contains("Sol"))
    }
}
