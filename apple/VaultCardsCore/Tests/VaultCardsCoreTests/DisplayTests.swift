import XCTest
@testable import VaultCardsCore

/// Mêmes cas que src/features/review/CardView.test.tsx (titre et tags) et DoneScreen (bilan).
final class DisplayTests: XCTestCase {
    func card(_ tags: [String], _ title: String?, source: CardSource = .vault) -> Card {
        Card(id: "c", source: source, front: "Q", back: "R", tags: tags, deck: source == .vault ? "mon-deck" : nil,
             sourcePath: source == .vault ? "3-Resources/veille/prompt-caching-synthese.md" : nil, sourceTitle: title)
    }

    func testTitleIsTheSourceTitleNeverThePath() {
        XCTAssertEqual(card(["ia"], "Prompt caching : mesurer le gain").displayTitle, "Prompt caching : mesurer le gain")
    }

    func testMissingTitleFallsBackToTheHumanizedFileName() {
        for t in [nil, "", "   "] { XCTAssertEqual(card(["ia"], t).displayTitle, "Prompt caching") }
    }

    func testManualCardHasANeutralLabel() {
        XCTAssertEqual(card(["ia"], nil, source: .manual).displayTitle, "Carte perso")
    }

    func testTagsAsIsWithoutDuplicatesOrBlanks() {
        XCTAssertEqual(card(["IA & agents", "Sécurité"], nil).displayTags, ["IA & agents", "Sécurité"])
        XCTAssertEqual(card(["IA & agents", "ia & AGENTS"], nil).displayTags, ["IA & agents"])
        XCTAssertEqual(card(["", " ", "Cuisine"], nil).displayTags, ["Cuisine"])
    }

    func testTallyCountsEachRating() {
        var t = SessionTally()
        for r in [Rating.again, .good, .good, .hard] { t.add(r) }
        XCTAssertEqual([t.again, t.hard, t.good, t.total], [1, 1, 2, 4])
    }
}

final class SyncDateTests: XCTestCase {
    func testLabelFollowsTheDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Brussels"))
        func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        let now = at(2027, 1, 2, 9, 41)
        func label(_ date: Date) -> String { syncDateLabel(date, now: now, calendar: calendar) }
        XCTAssertEqual(label(now.addingTimeInterval(-59)), "À l'instant")
        XCTAssertEqual(label(now.addingTimeInterval(-60)), "Aujourd'hui, 9:40")
        // Hier se compte en jours du calendrier, pas en 24 heures.
        XCTAssertEqual(label(at(2027, 1, 1, 23, 59)), "Hier, 23:59")
        XCTAssertEqual(label(at(2027, 1, 1, 0, 5)), "Hier, 0:05")
        XCTAssertEqual(label(at(2026, 12, 31, 21, 12)), "31 décembre 2026, 21:12")
        XCTAssertEqual(syncDateLabel(at(2027, 1, 2, 9, 41), now: at(2027, 3, 4, 8, 0), calendar: calendar), "2 janvier, 9:41")
    }
}
