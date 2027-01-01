import XCTest
@testable import VaultCardsCore

final class CardGenerationTests: XCTestCase {
    func testCleanKeepsOnlyValidDistinctCards() {
        let kept = CardGeneration.clean([
            .init(front: "  Pourquoi A ?  ", back: " Parce que. ", tags: [" ia  &  agents ", "IA & AGENTS", "Swift"]),
            .init(front: "pourquoi a ?", back: "doublon", tags: ["IA"]),
            .init(front: "Déjà posée ?", back: "r", tags: ["IA"]),
            .init(front: "Sans tag ?", back: "r", tags: ["", String(repeating: "x", count: 41)]),
            .init(front: "", back: "r", tags: ["IA"]),
            .init(front: String(repeating: "q", count: 501), back: "r", tags: ["IA"]),
            .init(front: "Six tags ?", back: "r", tags: ["a", "b", "c", "d", "e", "f"]),
        ], existingQuestions: ["déjà posée ?"])
        XCTAssertEqual(kept, [
            .init(front: "Pourquoi A ?", back: "Parce que.", tags: ["ia & agents", "Swift"]),
            .init(front: "Sans tag ?", back: "r", tags: []),
            .init(front: "Six tags ?", back: "r", tags: ["a", "b", "c", "d", "e", "f"]),
        ])
    }

    func testDraftsComeFromTheNoteAndAreNotLive() {
        var n = 0
        let cards = CardGeneration.drafts([.init(front: "Q", back: "R", tags: ["IA"])], sourcePath: "agents.md",
                                          sourceTitle: "Agents", now: 5) { n += 1; return "id\(n)" }
        XCTAssertEqual(cards, [Card(id: "id1", source: .vault, status: .draft, front: "Q", back: "R", tags: ["IA"], createdAt: 5,
                                    sourcePath: "agents.md", sourceTitle: "Agents")])
        XCTAssertFalse(cards[0].isLive)
    }

    func testSentPhotoKeepsUnsentText() {
        let image = Data([1, 2])
        var photo: Data? = image
        var text = "Texte dicté\nà relire"
        CardGeneration.Input.photos([image]).clearSentContent(text: &text, photo: &photo)
        XCTAssertNil(photo)
        XCTAssertEqual(text, "Texte dicté\nà relire")
    }

    func testSentTextKeepsPendingPhoto() {
        var photo: Data? = Data([1, 2])
        var text = "Texte envoyé"
        CardGeneration.Input.text(text).clearSentContent(text: &text, photo: &photo)
        XCTAssertEqual(text, "")
        XCTAssertEqual(photo, Data([1, 2]))
    }

    func testCompletionKeepsContentChangedDuringTheRequest() {
        var photo: Data? = Data([3])
        var text = "Nouvelle saisie"
        CardGeneration.Input.text("Saisie initiale").clearSentContent(text: &text, photo: &photo)
        CardGeneration.Input.photos([Data([1])]).clearSentContent(text: &text, photo: &photo)
        XCTAssertEqual(text, "Nouvelle saisie")
        XCTAssertEqual(photo, Data([3]))
    }

    func testNoteDoesNotClearTheInbox() {
        var text = "Mes notes"
        var photo: Data? = Data([1])
        CardGeneration.Input.note(text: text, title: "Exemple").clearSentContent(text: &text, photo: &photo)
        XCTAssertEqual(text, "Mes notes")
        XCTAssertEqual(photo, Data([1]))
    }

    func testInboxDraftsHaveNoNoteAndAFallbackTitle() {
        var n = 0
        let id: () -> String = { n += 1; return "id\(n)" }
        let cards = CardGeneration.inboxDrafts([.init(front: "Q", back: "R", tags: ["IA"])], title: "  ", now: 7, newID: id)
        XCTAssertEqual(cards, [Card(id: "id1", source: .inbox, status: .draft, front: "Q", back: "R", tags: ["IA"], createdAt: 7,
                                    sourceTitle: "Boîte de réception")])
        XCTAssertFalse(cards[0].isLive)
        let long = CardGeneration.inboxDrafts([.init(front: "Q", back: "R", tags: ["IA"])],
                                              title: String(repeating: "t", count: 300), now: 7, newID: id)
        XCTAssertEqual(long[0].sourceTitle?.count, 200)
        XCTAssertTrue(long[0].sourceTitle?.hasSuffix("…") == true)
    }
}
