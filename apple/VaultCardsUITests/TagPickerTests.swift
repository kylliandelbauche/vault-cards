import XCTest

/// Le tag reste dans le formulaire. L'éditeur est fermé sans enregistrer la carte.
@MainActor
final class TagPickerTests: XCTestCase {
    func testCreatingATagRestoresValidationWithoutClosingSearchByHand() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo-empty"]
        app.launch()
        let cards = app.tabBars.buttons["Mes cartes"]
        XCTAssertTrue(cards.waitForExistence(timeout: 10))
        cards.tap()
        app.navigationBars.buttons["Nouvelle carte"].tap()
        app.buttons["Ajouter des tags"].tap()

        let search = app.searchFields["Rechercher ou créer un tag"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        let name = "Essai" + UUID().uuidString.prefix(6)
        search.typeText(name)
        let create = app.buttons["Créer « \(name) »"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        XCTAssertTrue(app.buttons["Retirer \(name)"].waitForExistence(timeout: 5))
        let confirm = app.buttons["Valider"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["Modifier les tags"].waitForExistence(timeout: 5))
        app.buttons["Annuler"].tap()
    }
}
