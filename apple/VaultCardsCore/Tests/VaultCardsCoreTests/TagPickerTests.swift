import XCTest
@testable import VaultCardsCore

/// Règles de « Ajouter des tags » (AddTagsScreen.tsx, src/lib/tags.ts).
final class TagPickerTests: XCTestCase {
    func card(_ id: String, _ tags: [String], status: CardStatus = .active) -> Card {
        Card(id: id, source: .manual, status: status, front: id, back: id, tags: tags)
    }

    func testChoicesCountLiveCardsOncePerCardAZ() {
        let choices = Tags.choices([card("a", ["IA", "ia", "Dev"]), card("b", ["ia"]), card("d", ["Brouillon"], status: .draft)])
        XCTAssertEqual(choices, [TagChoice(name: "Dev", cards: 1), TagChoice(name: "IA", cards: 2)])
    }

    func testIndexLetter() {
        XCTAssertEqual(Tags.indexLetter("écologie"), "E")
        XCTAssertEqual(Tags.indexLetter("swift"), "S")
        XCTAssertEqual(Tags.indexLetter("3D"), "#")
    }

    func testNoMaximum() {
        var s = TagSelection([])
        for i in 0..<12 { s.toggle("tag \(i)") }
        XCTAssertEqual(s.selected.count, 12)
        s.toggle("TAG 3")
        XCTAssertFalse(s.contains("tag 3"))
    }

    func testFirstTagStaysMainWhenOthersAreAdded() {
        var s = TagSelection(["Géographie"])
        s.toggle("Anglais")
        XCTAssertEqual(s.ordered, ["Géographie", "Anglais"])
    }

    func testSeveralTagsOnAnUntaggedCardAreAlphabetical() {
        var s = TagSelection([])
        for name in ["Musique", "Économie", "Anglais"] { s.toggle(name) }
        XCTAssertEqual(s.ordered, ["Anglais", "Économie", "Musique"])
    }

    func testTouchingATagAddsItThenMakesItMain() {
        XCTAssertEqual(Tags.touching("Musique", in: ["Géo"]), ["Géo", "Musique"])
        XCTAssertEqual(Tags.touching("musique", in: ["Géo", "Musique", "Art"]), ["Musique", "Géo", "Art"])
        XCTAssertEqual(Tags.touching("Géo", in: ["Géo", "Musique"]), ["Géo", "Musique"])
    }

    func testCreatedTagIsCheckedAndFirstInTheList() {
        var s = TagSelection(["IA"])
        let choices = [TagChoice(name: "Cuisine", cards: 1), TagChoice(name: "IA", cards: 3)]
        XCTAssertNil(s.create("  Zoologie   marine "))
        XCTAssertEqual(s.ordered, ["IA", "Zoologie marine"])
        XCTAssertEqual(s.rows(choices, query: "").map(\.name), ["Zoologie marine", "Cuisine", "IA"])
        XCTAssertEqual(s.create(String(repeating: "x", count: 41))?.hasPrefix("Nom de tag trop long"), true)
        s.replace("zoologie marine", with: ["Mer"])
        XCTAssertEqual(s.selected, ["IA", "Mer"])
        XCTAssertEqual(s.rows(choices, query: "").first?.name, "Mer")
    }

    func testSearchIgnoresAccentsAndOffersToCreateOnlyMissingNames() {
        let s = TagSelection(["Nouveau"])
        let choices = [TagChoice(name: "Géographie", cards: 3), TagChoice(name: "Cuisine", cards: 1)]
        XCTAssertEqual(s.rows(choices, query: "geo").map(\.name), ["Géographie"])
        XCTAssertTrue(s.canCreate(choices, query: "géo"))
        XCTAssertFalse(s.canCreate(choices, query: "GÉOGRAPHIE"))
        XCTAssertFalse(s.canCreate(choices, query: "nouveau"))
        XCTAssertFalse(s.canCreate(choices, query: "  "))
    }

    func testATagReplacedFromTheListKeepsItsPlace() {
        var s = TagSelection(["Web", "Art"])
        s.toggle("Bio")
        s.replace("Web", with: ["Code"])
        XCTAssertEqual(s.ordered, ["Code", "Art", "Bio"])
        s.replace("Code", with: [])
        XCTAssertEqual(s.ordered, ["Art", "Bio"])
    }

    func testScopeCanKeepOnlyCardsWithoutTag() {
        let cards = [card("a", []), card("b", ["Web"]), card("c", ["Art"])]
        XCTAssertEqual(inScope(cards, tags: [], untagged: true).map(\.id), ["a"])
        XCTAssertEqual(inScope(cards, tags: ["web"], untagged: true).map(\.id), ["a", "b"])
        XCTAssertEqual(inScope(cards, tags: []).count, 3)
    }

    func testRecentTagsFollowTheNewestCards() {
        var old = card("a", ["Art", "Web"]), new = card("b", ["web", "Géo"]), draft = card("c", ["Bio"], status: .draft)
        (old.createdAt, new.createdAt, draft.createdAt) = (1, 2, 3)
        XCTAssertEqual(Tags.recent([old, new, draft]), ["web", "Géo", "Art"])
    }
}
