import XCTest
@testable import VaultCardsCore

final class AIFailureTests: XCTestCase {
    /// Réessayer n'est proposé que si cela peut marcher.
    func testRetryOnlyWhenItCanHelp() {
        let retried = AIFailure.allCases.filter { $0.message.left == .retry || $0.message.right == .retry }
        XCTAssertEqual(retried, [.offline, .busy, .impossible])
        XCTAssertEqual(AIFailure.badKey.message.right, .editKey)
        XCTAssertEqual(AIFailure.noCredit.message.right, .changeAI)
        XCTAssertEqual(AIFailure.modelUnavailable.message.right, .changeModel)
    }

    func testUnreadablePhotosAreCounted() {
        let one = AIFailure.unreadable(1, of: 8)
        XCTAssertEqual(one.title, "1 photo illisible")
        XCTAssertEqual(one.detail, "Les 7 autres ont donné des cartes.")
        XCTAssertEqual([one.left, one.right], [.seeCards, .changePhoto])
        XCTAssertEqual(AIFailure.unreadable(2, of: 8).title, "2 photos illisibles")
        XCTAssertEqual(AIFailure.unreadable(1, of: 2).detail, "L'autre a donné des cartes.")
        XCTAssertEqual(AIFailure.unreadable(2, of: 2), AIFailure.unreadablePhoto.message)
    }
}
