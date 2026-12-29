import XCTest
@testable import VaultCardsCore

final class TagStyleTests: XCTestCase {
    private let a = "aaaaaaaa-0000-4000-8000-000000000001", b = "bbbbbbbb-0000-4000-8000-000000000002"

    private func input(_ device: String, _ tags: [TagEvent], offsets: [String: Int] = [:]) -> SyncInput {
        SyncInput(device: device, deviceName: "Test", now: 0, pendingCards: [], pendingReviews: [], pendingTags: tags,
                  offsets: offsets)
    }

    func testAutomaticColorIsStableAndIgnoresCase() {
        XCTAssertEqual(TagColor.automatic(for: "Philosophie"), TagColor.automatic(for: "  philosophie "))
        let used = Set((0..<200).map { TagColor.automatic(for: "Sujet \($0)") })
        XCTAssertEqual(used, [.blue, .pink, .green, .orange, .purple])
    }

    func testStyleTravelsBetweenDevicesOnce() throws {
        let folder = MemoryFolder()
        let tag = TagStyle(name: "Vente en ligne", icon: "cart", color: "orange")
        _ = try FolderSync.run(folder, input(a, [TagEvent(device: a, at: 1_000, tag: tag)]))
        XCTAssertEqual(folder.text("devices/\(a)/tags.jsonl"),
                       #"{"at":"1970-01-01T00:00:01.000Z","color":"orange","deleted_at":null,"icon":"cart","name":"Vente en ligne","v":1}"# + "\n")
        let first = try FolderSync.run(folder, input(b, []))
        XCTAssertEqual(first.incomingTags, [TagEvent(device: a, at: 1_000, tag: tag)])
        XCTAssertEqual(first.problems, [])
        XCTAssertEqual(try FolderSync.run(folder, input(b, [], offsets: first.offsets)).incomingTags, [])
    }

    func testUnreadableLineIsReportedAndUnknownColorKept() throws {
        let folder = MemoryFolder()
        folder.files["devices/\(a)/tags.jsonl"] = Data("""
        {"v":1,"name":"","at":"1970-01-01T00:00:01.000Z","icon":null,"color":"blue","deleted_at":null}
        {"v":1,"name":"Art","at":"1970-01-01T00:00:01.000Z","icon":null,"color":"turquoise","deleted_at":null}

        """.utf8)
        let out = try FolderSync.run(folder, input(b, []))
        XCTAssertEqual(out.problems.count, 1)
        XCTAssertEqual(out.incomingTags.map(\.tag.color), ["turquoise"])
        XCTAssertEqual(out.incomingTags[0].tag.tagColor, TagColor.automatic(for: "Art"))
    }

    func testLastWriteWins() {
        let e = TagEvent(device: a, at: 5, tag: TagStyle(name: "Art", color: "blue"))
        XCTAssertTrue(e.wins(overAt: 4, device: b))
        XCTAssertFalse(e.wins(overAt: 5, device: b))
        XCTAssertFalse(e.wins(overAt: 5, device: a))
    }

    func testRenameMergeAndRemove() {
        XCTAssertEqual(Tags.replacing("web", with: "Internet", in: ["Art", "Web", "Code"]), ["Art", "Internet", "Code"])
        XCTAssertEqual(Tags.replacing("Web", with: "Art", in: ["Art", "Web"]), ["Art"])
        XCTAssertEqual(Tags.removing("web", replacement: nil, in: ["Art", "Web"]), ["Art"])
        XCTAssertNil(Tags.removing("Web", replacement: nil, in: ["Web"]))
        XCTAssertEqual(Tags.removing("Web", replacement: "Art", in: ["Web"]), ["Art"])
        XCTAssertEqual(Tags.removing("Web", replacement: "Art", in: []), [])
    }

    func testChosenTagsComeFirst() {
        XCTAssertEqual(Tags.adding(["Bio", "Cours"], to: ["cours", "A", "B", "C", "D"]), ["Bio", "Cours", "A", "B", "C"])
    }

    func testShelfPutsDueFirstAndKeepsEmptyTags() {
        let counts = [TagCount(name: "Art", total: 9, today: 0), TagCount(name: "Web", total: 2, today: 1)]
        let styles = [TagStyle(name: "web", color: "blue"), TagStyle(name: "Cuisine", color: "gray"),
                      TagStyle(name: "Ancien", color: "gray", deletedAt: 1)]
        XCTAssertEqual(Tags.shelf(counts, styles: styles).map(\.name), ["Web", "Art", "Cuisine"])
    }
}

final class AnswerLayersTests: XCTestCase {
    func testParagraphs() {
        XCTAssertEqual(AnswerLayers.split("Un.\n\nDeux,\nsuite.\r\n\r\n\r\nTrois."), ["Un.", "Deux,\nsuite.", "Trois."])
        XCTAssertEqual(AnswerLayers.split("Un.\nDeux."), ["Un.", "Deux."])
    }

    func testListStaysWithItsIntroduction() {
        XCTAssertEqual(AnswerLayers.split("Trois couches :\n- A\n- B\nFin."), ["Trois couches :\n• A\n• B", "Fin."])
        XCTAssertEqual(AnswerLayers.split("Étapes\n1. A\n2) B"), ["Étapes\n1. A\n2) B"])
    }

    func testLongTextWithoutParagraphStaysWhole() {
        let long = String(repeating: "Une phrase. ", count: 200)
        XCTAssertEqual(AnswerLayers.split(long).count, 1)
        XCTAssertFalse(AnswerLayers.isShort(AnswerLayers.split(long)))
    }

    func testShort() {
        XCTAssertTrue(AnswerLayers.isShort(["En fait"]))
        XCTAssertFalse(AnswerLayers.isShort(["En fait", "Suite"]))
        XCTAssertFalse(AnswerLayers.isShort(["Une réponse qui fait plus de quelques mots."]))
        XCTAssertEqual(AnswerLayers.split(" \n "), [])
    }
}

final class LiveSessionTests: XCTestCase {
    private func card(_ id: String, _ tags: [String] = ["T"], deleted: Bool = false) -> Card {
        Card(id: id, source: .manual, front: id, back: "r", tags: tags, deletedAt: deleted ? 1 : nil, createdAt: 0)
    }

    func testSeveralTagsGiveEachCardOnce() {
        let cards = [card("1", ["Art", "Web"]), card("2", ["web"]), card("3", ["Code"])]
        let queue = buildQueue(inScope(cards, tags: ["Web", "art"]), [], now: 0)
        XCTAssertEqual(queue.map(\.card.id), ["1", "2"])
        XCTAssertEqual(inScope(cards, tags: []).count, 3)
    }

    func testRefreshDropsAddsAndKeeps() {
        let before = buildQueue([card("1"), card("2"), card("3")], [], now: 0)
        // 1 vient d'être notée ailleurs mais reste affichée, 2 est supprimée, 3 est notée ailleurs, 4 est nouvelle.
        let cards = [card("1"), card("2", deleted: true), card("3"), card("4")]
        let reviews = ["1", "3"].map { Review(id: "r\($0)", cardId: $0, rating: .good, reviewedAt: 10) }
        let due = buildQueue(cards, reviews, now: 20)
        let after = refreshed(before, with: due, cards: cards, reviews, keep: ["1"])
        XCTAssertEqual(after.map(\.card.id), ["1", "4"])
        XCTAssertEqual(after[0].state, stateFromReviews([reviews[0]]))
    }
}
