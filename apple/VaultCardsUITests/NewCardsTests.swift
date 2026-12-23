import XCTest

/// Parcours iPhone sans clé ni donnée à créer. L'éditeur est refermé sans enregistrer.
@MainActor
final class NewCardsTests: XCTestCase {
    private let app = XCUIApplication()
    private var menu: XCUIElement { app.navigationBars.buttons["Nouvelles cartes"] }

    private func launch() {
        continueAfterFailure = false
        app.launchArguments = ["-demo-empty"]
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

    func testRequiredFieldsAndCancel() {
        launch()
        app.buttons["Créer une carte à la main"].tap()
        let save = app.buttons["Enregistrer"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(app.staticTexts["Pour enregistrer, il manque la question, la réponse et un tag."].exists)

        // Selon la version d’iOS, un champ multiligne est vu comme TextField ou TextView.
        let answer = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Réponse' AND (elementType == %d OR elementType == %d)",
                                  XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue))
            .firstMatch
        answer.tap()
        XCTAssertTrue(app.staticTexts["Écris la question."].waitForExistence(timeout: 5))
        answer.typeText("Tokyo")
        XCTAssertTrue(app.staticTexts["Pour enregistrer, il manque la question et un tag."].waitForExistence(timeout: 5))

        app.buttons["Annuler"].tap()
        XCTAssertTrue(app.buttons["Abandonner"].waitForExistence(timeout: 5))
        app.buttons["Abandonner"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
    }

    func testDeletionCanBeUndone() {
        continueAfterFailure = false
        app.launchArguments = ["-demo"]
        app.launch()
        app.tabBars.buttons["Mes cartes"].tap()
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'capitale du Japon'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        app.buttons["Supprimer la carte"].tap()
        let undo = app.buttons["Annuler : Carte supprimée"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        undo.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    func testShortcutsWithoutKey() throws {
        launch()
        let home = app.tabBars.buttons["Accueil"]
        let settings = app.buttons["Ouvrir Réglages"]
        app.tabBars.buttons["Générer"].tap()
        try XCTSkipIf(app.buttons["Créer les brouillons"].exists, "Utiliser un simulateur sans clé Anthropic.")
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
