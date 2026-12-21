import XCTest

/// Parcours iPhone sans clé ni donnée à créer. L'éditeur est refermé sans enregistrer.
@MainActor
final class NewCardsTests: XCTestCase {
    private let app = XCUIApplication()
    private var menu: XCUIElement { app.navigationBars.buttons["Nouvelles cartes"] }

    private func launch() {
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
    }

    func testManualEditorFromHomeAndMenu() {
        launch()
        app.buttons["Créer une carte à la main"].tap()
        XCTAssertTrue(app.navigationBars["Nouvelle carte"].waitForExistence(timeout: 5))
        app.buttons["Annuler"].tap()
        menu.tap()
        app.buttons["À la main"].tap()
        XCTAssertTrue(app.navigationBars["Nouvelle carte"].waitForExistence(timeout: 5))
        app.buttons["Annuler"].tap()
    }

    func testShortcutsWithoutKey() throws {
        launch()
        let home = app.tabBars.buttons["Accueil"]
        let settings = app.buttons["Ouvrir Réglages"]
        app.tabBars.buttons["Générer"].tap()
        try XCTSkipIf(app.buttons["Choisir une note"].exists, "Utiliser un simulateur sans clé Anthropic.")
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        home.tap()

        for (title, label) in [
            ("Fichier", "Générer des cartes depuis un fichier"),
            ("Photo", "Générer des cartes depuis une photo"),
            ("Texte", "Saisir un texte pour générer des cartes"),
            ("Vocal", "Dicter un message vocal pour générer des cartes"),
        ] {
            app.buttons[label].tap()
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            XCTAssertTrue(settings.isHittable)
            home.tap()

            menu.tap()
            app.buttons[title].tap()
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            XCTAssertTrue(settings.isHittable)
            home.tap()
        }
    }
}
