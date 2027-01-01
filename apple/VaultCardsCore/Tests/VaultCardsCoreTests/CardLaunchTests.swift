import VaultCardsCore
import XCTest

final class CardLaunchTests: XCTestCase {
    func testAShortSlowGestureBringsTheCardBack() {
        XCTAssertNil(CardLaunch.release(at: 90, velocity: 0))
        XCTAssertNil(CardLaunch.release(at: -60, velocity: -100))
        XCTAssertNil(CardLaunch.release(at: 0, velocity: 2_000))
    }

    func testDistanceOrSpeedLaunchesTheCard() {
        XCTAssertEqual(CardLaunch.release(at: 91, velocity: 0), .right)
        XCTAssertEqual(CardLaunch.release(at: -30, velocity: -500), .left)
    }

    func testAThrowBackNeverRatesTheOtherSide() {
        XCTAssertNil(CardLaunch.release(at: 120, velocity: -2_000))
        XCTAssertNil(CardLaunch.release(at: 120, velocity: -400))
    }

    func testOnlyTheButtonOfThatSideRises() {
        XCTAssertEqual(CardLaunch.lift(at: 20, toward: .right), 0)
        XCTAssertEqual(CardLaunch.lift(at: 45, toward: .right), 0.5)
        XCTAssertEqual(CardLaunch.lift(at: 300, toward: .right), 1)
        XCTAssertEqual(CardLaunch.lift(at: 300, toward: .left), 0)
        XCTAssertNil(CardLaunch.aimed(at: 90))
        XCTAssertEqual(CardLaunch.aimed(at: -91), .left)
    }

    func testTheNextCardStopsHalfway() {
        XCTAssertEqual(CardLaunch.advance(at: 0), 0)
        XCTAssertEqual(CardLaunch.advance(at: -110), 0.55)
        XCTAssertEqual(CardLaunch.advance(at: 400), 0.55)
    }
}
