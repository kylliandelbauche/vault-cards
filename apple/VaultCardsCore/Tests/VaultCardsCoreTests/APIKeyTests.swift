import XCTest
@testable import VaultCardsCore

final class APIKeyTests: XCTestCase {
    func testNormalizedTrimsPastedKey() throws {
        XCTAssertEqual(try APIKey.normalized("  sk-ant-api03-abcd1234\n", for: .claude), "sk-ant-api03-abcd1234")
        XCTAssertEqual(try APIKey.normalized("sk-proj-abcd", for: .openAI), "sk-proj-abcd")
        XCTAssertEqual(try APIKey.normalized("abcdEFGH", for: .mistral), "abcdEFGH")
        XCTAssertEqual(try APIKey.normalized("sk-or-v1-abcd", for: .openRouter), "sk-or-v1-abcd")
    }

    /// Une clé collée au mauvais endroit ne part jamais vers un autre service.
    func testNormalizedRefusesBadKeys() {
        let cases: [(String, AIService, APIKey.Invalid)] = [
            (" \n", .openAI, .empty),
            ("sk-ant-api03 abcd", .claude, .spaces),
            ("sk-proj-abcd", .claude, .wrongService(.claude)),
            ("sk-ant-abcd", .openAI, .wrongService(.openAI)),
            ("sk-or-v1-abcd", .mistral, .wrongService(.mistral)),
            ("sk-ant-" + String(repeating: "a", count: 600), .claude, .tooLong),
        ]
        for (input, service, expected) in cases {
            XCTAssertThrowsError(try APIKey.normalized(input, for: service)) { XCTAssertEqual($0 as? APIKey.Invalid, expected) }
        }
    }

    func testAKeyIsNeverShownWhole() {
        XCTAssertEqual(APIKey.hint("sk-ant-api03-secretWXYZ"), "…WXYZ")
        XCTAssertEqual(APIKey.masked("sk-proj-secretx7Qa\n"), "sk-••••••••••••x7Qa")
        XCTAssertEqual(APIKey.masked("secretsecretWXYZ"), "••••••••••••WXYZ")
        XCTAssertEqual(APIKey.masked("court"), "••••••••••••")
    }

    func testCheckStatus() {
        for service in AIService.allCases {
            XCTAssertEqual(APIKey.check(service, status: 200), .valid)
            XCTAssertEqual(APIKey.check(service, status: 401), .refused)
            XCTAssertEqual(APIKey.check(service, status: 529), .unverified)
            XCTAssertEqual(APIKey.check(service, status: 0), .unverified)
        }
        XCTAssertEqual(APIKey.check(.claude, status: 403), .refused)
        XCTAssertEqual(APIKey.check(.openAI, status: 403), .unverified)
    }

    func testOldIPhones() {
        for old in ["iPhone11,8", "iPhone14,7", "iPhone15,5"] { XCTAssertTrue(AppleDevice.isTooOld(old), old) }
        for good in ["iPhone16,1", "iPhone16,2", "iPhone17,3", "iPhone19,1", "iPad14,1", "arm64"] { XCTAssertFalse(AppleDevice.isTooOld(good), good) }
        XCTAssertEqual(AppleDevice.name("iPhone15,5"), "iPhone 15 Plus")
        XCTAssertNil(AppleDevice.name("iPhone99,1"))
    }
}
