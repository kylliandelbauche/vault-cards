import XCTest
import VaultCardsCore

/// Règles du formulaire d'une carte.
final class CardFormTests: XCTestCase {
    func testOnlyQuestionAndAnswerAreRequired() {
        XCTAssertEqual(CardForm.missing(front: "", back: ""), [.front, .back])
        XCTAssertEqual(CardForm.missing(front: "Q", back: " \n "), [.back])
        XCTAssertEqual(CardForm.missing(front: "Q", back: "R"), [])
    }

    func testSummaryNamesWhatIsMissing() {
        XCTAssertNil(CardForm.summary([]))
        XCTAssertEqual(CardForm.summary([.back]), "Pour enregistrer, il manque la réponse.")
        XCTAssertEqual(CardForm.summary([.front, .back]), "Pour enregistrer, il manque la question et la réponse.")
    }
}
