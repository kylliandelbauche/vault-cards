import XCTest

/// Parcours iPhone sur les exemples fictifs, gardés en mémoire.
@MainActor
final class PhoneFlowTests: XCTestCase {
    private let app = XCUIApplication()

    private func launch(_ arguments: String...) {
        continueAfterFailure = false
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Réviser"].waitForExistence(timeout: 20))
    }

    private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "« \(label) » introuvable", file: file, line: line)
        button.tap()
    }

    private func see(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 5), "« \(text) » introuvable", file: file, line: line)
    }

    /// Selon la version d'iOS, un champ multiligne est vu comme TextField ou TextView.
    private func field(_ label: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)", label,
                                  XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue))
            .firstMatch
    }

    private func review(tag: String) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tags à réviser'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", tag)).firstMatch.tap()
        tap("Réviser 1 carte")
        see("Carte 1 sur 1")
    }

    func testLongAnswerOpensOnePartAtATime() {
        launch("-demo")
        review(tag: "Philosophie")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Très bien'")).firstMatch.exists)
        tap("Voir la réponse")
        see("obligation morale")
        see("Touche pour voir la suite, 3 parties")
        for left in ["2 parties", "1 partie"] {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Touche pour voir la suite'"))
                .firstMatch.tap()
            see("Touche pour voir la suite, \(left)")
        }
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Touche pour voir la suite'")).firstMatch.tap()
        see("Pour tester une action")
    }

    func testSwipeRatesAndUndoGivesTheCardBack() {
        launch("-demo")
        see("Carte 1 sur 8")
        tap("Voir la réponse")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.35)))
        see("Carte 2 sur 8")
        tap("Annuler la dernière note")
        see("Carte 1 sur 8")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Très bien'")).firstMatch.exists)
    }

    func testCreateCardWithNewTag() {
        launch("-demo-empty")
        app.tabBars.buttons["Créer"].tap()
        let add = app.buttons["Ajouter la carte"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(add.isEnabled)
        field("Question").tap()
        field("Question").typeText("Que vaut 2 + 2 ?")
        field("Réponse").tap()
        field("Réponse").typeText("4")
        tap("Ajouter un tag")
        tap("Nouveau tag")
        let name = app.textFields["Nom du tag"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Calcul\n")
        tap("Vert")
        tap("atome")
        tap("Créer le tag")
        tap("Terminé")
        XCTAssertTrue(app.buttons["Retirer Calcul"].waitForExistence(timeout: 5))
        XCTAssertTrue(add.isEnabled)
        add.tap()
        see("Carte 1 sur 1")
        see("Calcul")
    }

    func testLeavingUnsavedCardAsksFirst() {
        launch("-demo-empty")
        tap("Créer une carte")
        field("Réponse").tap()
        XCTAssertTrue(field("Réponse").waitForExistence(timeout: 5))
        field("Réponse").typeText("Tokyo")
        see("il manque la question et un tag")
        tap("Fermer")
        tap("Abandonner")
        see("Retiens ce que tu apprends")
    }

    func testDeletionCanBeUndone() {
        launch("-demo")
        openDeck("Géographie")
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'capitale du Japon'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        tap("Supprimer la carte")
        let undo = app.buttons["Annuler : Carte supprimée"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)
        undo.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
    }

    func testDeletingATagAsksForAReplacementFirst() {
        launch("-demo")
        openDeck("Géographie")
        tap("Modifier le tag")
        // Le bouton du bas flotte au-dessus de la liste : la ligne doit être passée au-dessus de lui.
        let footer = app.buttons["Enregistrer"].frame.minY
        for _ in 0..<12 {
            let row = app.buttons["Supprimer le tag"]
            if row.exists, row.frame.maxY < footer { break }
            app.swipeUp(velocity: .fast)
        }
        tap("Supprimer le tag")
        XCTAssertTrue(app.navigationBars["Tag de remplacement"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Europe'")).firstMatch.tap()
        see("auront « Europe »")
        tap("Supprimer")
        XCTAssertTrue(app.buttons["Annuler : Tag supprimé"].waitForExistence(timeout: 5))
        XCTAssertFalse(band("Géographie").exists)
        see("Europe, 4 cartes")
        app.buttons["Annuler : Tag supprimé"].tap()
        XCTAssertTrue(band("Géographie").waitForExistence(timeout: 5))
        see("Europe, 2 cartes")
    }

    func testSortingKeepsAndDiscards() {
        launch("-demo")
        app.tabBars.buttons["Cartes"].tap()
        tap("2 cartes à trier")
        see("2 cartes proposées")
        tap("Garder")
        see("1 carte proposée")
        tap("Jeter")
        XCTAssertTrue(band("Biologie").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["1 carte à trier"].exists)
    }

    func testWithoutKeyNothingIsSent() throws {
        launch("-demo-empty")
        app.tabBars.buttons["Créer"].tap()
        tap("Avec l'IA")
        try XCTSkipIf(app.buttons["Créer les cartes"].waitForExistence(timeout: 2), "Utiliser un simulateur sans clé Anthropic.")
        tap("Ouvrir Réglages")
        XCTAssertTrue(app.navigationBars["Réglages"].waitForExistence(timeout: 5))
    }

    private func band(_ tag: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(tag), ")).firstMatch
    }

    private func openDeck(_ tag: String) {
        app.tabBars.buttons["Cartes"].tap()
        XCTAssertTrue(band(tag).waitForExistence(timeout: 5))
        band(tag).tap()
        XCTAssertTrue(app.navigationBars[tag].waitForExistence(timeout: 5))
    }
}
