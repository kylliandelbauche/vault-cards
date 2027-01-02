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
        XCTAssertEqual(out.incomingTags[0].tag.tint, TagTint(.automatic(for: "Art")))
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
        XCTAssertEqual(Tags.removing("web", replacements: [], in: ["Art", "Web"]), ["Art"])
        XCTAssertEqual(Tags.removing("Web", replacements: [], in: ["Web"]), [])
        XCTAssertEqual(Tags.removing("Web", replacements: ["Art", "Code"], in: ["Bio", "Web", "art"]), ["Bio", "Art", "Code"])
        XCTAssertEqual(Tags.removing("Web", replacements: ["Art"], in: ["Bio"]), ["Bio"])
    }

    func testChosenTagsComeFirst() {
        XCTAssertEqual(Tags.adding(["Bio", "Cours"], to: ["cours", "A", "B", "C", "D"]), ["Bio", "Cours", "A", "B", "C", "D"])
    }

    func testShelfPutsDueFirstAndKeepsEmptyTags() {
        let counts = [TagCount(name: "Art", total: 9, today: 0), TagCount(name: "Web", total: 2, today: 1),
                      TagCount(name: "Code", total: 1, today: 3)]
        let styles = [TagStyle(name: "web", color: "blue"), TagStyle(name: "Cuisine", color: "gray"),
                      TagStyle(name: "Ancien", color: "gray", deletedAt: 1)]
        XCTAssertEqual(Tags.shelf(counts, styles: styles).map(\.name), ["Code", "Web", "Art", "Cuisine"])
    }

    func testFreeColorAndMarkTravelInTheSameFields() throws {
        let folder = MemoryFolder()
        let tag = TagStyle(name: "Guitare", icon: TagMark.emoji("🎸").icon, color: RGB(0x123456).hex)
        _ = try FolderSync.run(folder, input(a, [TagEvent(device: a, at: 1, tag: tag)]))
        let read = try FolderSync.run(folder, input(b, []))
        XCTAssertEqual(read.incomingTags.map(\.tag), [tag])
        XCTAssertEqual(read.incomingTags[0].tag.mark, .emoji("🎸"))
        XCTAssertEqual(tag.tint, TagTint(custom: RGB(0x123456)))
    }

    func testMark() {
        XCTAssertEqual(TagStyle(name: "A", color: "blue").mark, .letter)
        XCTAssertEqual(TagStyle(name: "A", icon: "cart", color: "blue").mark, .symbol("cart"))
        XCTAssertEqual(TagMark.typed(" ABCD "), .text("ABC"))
        XCTAssertEqual(TagMark.typed("  "), .letter)
        XCTAssertEqual(TagStyle(name: "A", icon: "emoji:👩‍🔬👍", color: "blue").mark, .emoji("👩‍🔬"))
    }

    /// Texte noir sur le fond et icône blanche sur la pastille : au moins 4,5 pour toute couleur choisie.
    func testEveryFreeColorStaysReadable() {
        let steps = stride(from: 0.0, through: 1.0, by: 0.2)
        for r in steps { for g in steps { for b in steps {
            let tint = TagTint(custom: RGB(r: r, g: g, b: b))
            XCTAssertGreaterThan(tint.base.contrast(with: RGB(0x0D0D0F)), 4.5, tint.base.hex)
            XCTAssertGreaterThan(tint.deep.contrast(with: RGB(0xFFFFFF)), 4.5, tint.deep.hex)
        } } }
    }

    func testHex() {
        XCTAssertEqual(RGB(hex: "#7FA2FF")?.hex, "#7FA2FF")
        XCTAssertNil(RGB(hex: "7FA2FF"))
        XCTAssertNil(RGB(hex: "#7FA2F"))
        XCTAssertNil(RGB(hex: "#+12345"))
    }
}

final class AnswerTests: XCTestCase {
    func testTextKeepsItsLines() {
        XCTAssertEqual(AnswerText.display("\r\nUn.\r\n\r\nTrois :\n- A\n* B\n"), "Un.\n\nTrois :\n• A\n• B")
        XCTAssertEqual(AnswerText.display(" \n "), "")
    }

    /// Coins de rayon 32, couches d'au moins 72 de haut : entre les coins du bas et ceux du haut, rien ne dépasse.
    func testALayerStartsWhereTheOneAboveIsFullWidth() {
        XCTAssertGreaterThanOrEqual(AnswerSlide.tuck, 32)
        XCTAssertLessThanOrEqual(AnswerSlide.tuck, 72 - 32)
    }

    // Courte : 210 de haut, tout tient. Longue : 810 dans 400, il reste 394 à lire puis 369 à replier.
    private let short = AnswerSlide(answer: 210, room: 400), long = AnswerSlide(answer: 810, room: 400)

    func testBounds() {
        XCTAssertEqual(short.folded, 163)
        XCTAssertEqual(short.end, 0)
        XCTAssertEqual(long.end, 394)
        XCTAssertEqual(long.folded, 763)
        XCTAssertEqual(short.dragged(from: 163, by: 50), 163)
        XCTAssertEqual(short.dragged(from: 163, by: -500), 0)
    }

    func testClosedAnswerOpensPastFortyPointsOrWithAFlick() {
        XCTAssertFalse(short.release(at: 130, from: 163, wasOpen: false, velocity: 0).open)
        XCTAssertTrue(short.release(at: 120, from: 163, wasOpen: false, velocity: 0).open)
        XCTAssertEqual(long.release(at: 750, from: 763, wasOpen: false, velocity: -0.5),
                       .init(hidden: 0, open: true, duration: nil))
    }

    func testShortAnswerFoldsPastThirtyPercentOrWithAFlick() {
        XCTAssertEqual(short.release(at: 40, from: 0, wasOpen: true, velocity: 0), .init(hidden: 0, open: true, duration: nil))
        XCTAssertFalse(short.release(at: 60, from: 0, wasOpen: true, velocity: 0).open)
        XCTAssertFalse(short.release(at: 10, from: 0, wasOpen: true, velocity: 1).open)
    }

    func testFlickThroughALongAnswerStopsAtItsEnd() {
        XCTAssertEqual(long.release(at: 300, from: 0, wasOpen: true, velocity: 3), .init(hidden: 394, open: true, duration: 0.9))
        XCTAssertEqual(long.release(at: 600, from: 0, wasOpen: true, velocity: 3).hidden, 394)
        XCTAssertFalse(long.release(at: 420, from: 380, wasOpen: true, velocity: 1).open)
        XCTAssertEqual(long.release(at: 100, from: 0, wasOpen: true, velocity: 0), .init(hidden: 100, open: true, duration: 0))
        XCTAssertEqual(long.release(at: 100, from: 200, wasOpen: true, velocity: -1).hidden, 0)
    }
}

final class FoundTests: XCTestCase {
    func testRangesIgnoreAccentsAndCase() {
        let text = "Néerlandais et ANglais"
        XCTAssertEqual(Found.ranges(of: "an", in: text).map { String(text[$0]) }, ["an", "AN"])
        XCTAssertEqual(Found.ranges(of: "neer", in: text).map { String(text[$0]) }, ["Néer"])
        XCTAssertEqual(Found.ranges(of: " ", in: text), [])
    }

    func testExcerptShowsTheFoundWord() {
        let text = "Une hausse des taux trop forte\npeut entrer en récession."
        XCTAssertEqual(Found.excerpt(text, query: "recession"), "… peut entrer en récession.")
        XCTAssertEqual(Found.excerpt(text, query: "hausse"), "Une hausse des taux trop forte peut entrer en récession.")
        XCTAssertEqual(Found.excerpt("Rien ici", query: "x"), "Rien ici")
    }
}

final class DrawerTests: XCTestCase {
    func testEachCardIsInOneDrawer() {
        let day: Millis = 86_400_000
        let cards = ["neuve", "a", "b"].map { Card(id: $0, source: .manual, front: $0, back: "r", tags: []) }
        let reviews = [Review(id: "1", cardId: "a", rating: .good, reviewedAt: 0),
                       Review(id: "2", cardId: "b", rating: .good, reviewedAt: 0),
                       Review(id: "3", cardId: "b", rating: .good, reviewedAt: 20 * day)]
        let dueA = stateFromReviews([reviews[0]]).due, dueB = stateFromReviews([reviews[1], reviews[2]]).due
        func ids(_ now: Millis) -> [Drawer: [String]] { drawers(cards, reviews, now: now).mapValues { $0.map(\.id) } }
        XCTAssertEqual(ids(dueB - 8 * day), [.fresh: ["neuve"], .now: ["a"], .later: ["b"]])
        XCTAssertEqual(ids(dueB - 7 * day), [.fresh: ["neuve"], .now: ["a"], .week: ["b"]])
        XCTAssertEqual(ids(dueB), [.fresh: ["neuve"], .now: ["a", "b"]])
        XCTAssertLessThan(dueA, dueB)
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

final class ColorWheelTests: XCTestCase {
    private let green = RGB(0x6FD6B4), pink = RGB(0xFF9DB0), neutral = RGB(0xECEEF2)

    func testMiddleGoesThroughTheWheelBothWays() {
        let middles: [(UInt32, UInt32, String)] = [
            (0x6FD6B4, 0xFF9DB0, "#DCBB63"), (0x7FA2FF, 0xFFC27A, "#F798C8"), (0xC6A6FF, 0x6FD6B4, "#67C8FD"),
            (0xD3D7DF, 0xFFC27A, "#EECDA7"), (0xECEEF2, 0x7FA2FF, "#B4C9FB")
        ]
        for (a, b, middle) in middles {
            XCTAssertEqual(RGB(a).wheel(to: RGB(b), 0.5).hex, middle)
            XCTAssertEqual(RGB(b).wheel(to: RGB(a), 0.5).hex, middle)
        }
    }

    func testEndsAreTheExactColors() {
        XCTAssertEqual(green.wheel(to: pink, 0), green)
        XCTAssertEqual(green.wheel(to: pink, 1), pink)
        // Un ressort peut dépasser un peu.
        XCTAssertEqual(green.wheel(to: pink, 1.02), pink)
        XCTAssertEqual(PageTone(tag: green).toward(PageTone(tag: pink), 1), PageTone(tag: pink))
    }

    func testDarkPageKeepsTheTagHueFromAndToNeutral() {
        let (tag, none) = (PageTone(tag: green), PageTone(neutral: neutral))
        XCTAssertEqual(none.dark, PageTone.night)
        XCTAssertEqual(tag.dark, PageTone.night.mix(green, 0.24))
        for middle in [tag.toward(none, 0.5), none.toward(tag, 0.5)] {
            XCTAssertEqual(middle.dark.hex, PageTone.night.mix(green, 0.12).hex)
        }
    }

    func testTextStaysReadableAllTheWay() {
        let tags: [TagColor] = [.blue, .pink, .green, .orange, .purple, .gray]
        let tones = tags.map { PageTone(tag: TagTint($0).base) } + [PageTone(neutral: neutral)]
        for a in tones {
            for b in tones {
                for step in 0...20 {
                    let tone = a.toward(b, Double(step) / 20)
                    XCTAssertGreaterThan(tone.light.contrast(with: RGB(0x0D0D0F)), 7)
                    XCTAssertGreaterThan(tone.dark.contrast(with: RGB(0xFFFFFF)), 7)
                }
            }
        }
    }
}
