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
            (KeyProvider.openAI, "https://api.openai.com/v1/models/gpt-6.1-terra")
        ] {
            let request = provider.request(key: "example-key")
            XCTAssertEqual(request.url?.absoluteString, endpoint)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-key")
        }
    }

    func testChecksRequireAnAuthenticatedProviderReply() {
        let data = Data(#"{"id":"gpt-6.1-terra"}"#.utf8)
        XCTAssertEqual(KeyProvider.openAI.result(status: 200, data: data), .accepted)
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
