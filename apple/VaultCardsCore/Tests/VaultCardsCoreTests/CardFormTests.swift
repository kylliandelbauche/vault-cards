import XCTest
import VaultCardsCore

final class CardFormTests: XCTestCase {
    func testMissingFieldsFollowScreenOrder() {
        XCTAssertEqual(CardForm.missing(front: "", back: "", tags: []), [.front, .back, .tags])
        XCTAssertEqual(CardForm.missing(front: "Q", back: " \n ", tags: ["geo"]), [.back])
        XCTAssertEqual(CardForm.missing(front: "Q", back: "R", tags: [" "]), [.tags])
        XCTAssertEqual(CardForm.missing(front: "Q", back: "R", tags: ["geo"]), [])
    }

    func testSummaryNamesWhatIsMissing() {
        XCTAssertNil(CardForm.summary([]))
        XCTAssertEqual(CardForm.summary([.back]), "Pour enregistrer, il manque la réponse.")
        XCTAssertEqual(CardForm.summary([.front, .back, .tags]),
                       "Pour enregistrer, il manque la question, la réponse et un tag.")
    }
}
