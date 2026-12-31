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

    private func drag(_ from: CGFloat, _ to: CGFloat) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
    }

    private var good: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Très bien'")).firstMatch }

    func testAnswerOpensAndFoldsUnderTheQuestion() {
        launch("-demo")
        review(tag: "Philosophie")
        XCTAssertFalse(good.exists)
        // Tirer vers le bas ouvre, glisser vers le haut fait défiler puis replie. Rien n'est noté.
        drag(0.25, 0.6)
        XCTAssertTrue(good.waitForExistence(timeout: 5))
        see("obligation morale")
        for _ in 0..<6 where good.exists { drag(0.65, 0.3) }
        XCTAssertTrue(app.buttons["Voir la réponse"].waitForExistence(timeout: 5))
        see("Carte 1 sur 1")
        tap("Voir la réponse")
        XCTAssertTrue(good.waitForExistence(timeout: 5))
    }

    func testReviewScopeFollowsATagTouchedOnTheCard() {
        launch("-demo")
        review(tag: "Philosophie")
        tap("Tag Bac")
        tap("Voir ses cartes")
        XCTAssertTrue(app.navigationBars["Bac"].waitForExistence(timeout: 5))
        tap("Fermer")
        see("Carte 1 sur 1")
    }

    func testSwipeRatesAndUndoGivesTheCardBack() {
        launch("-demo")
        see("Carte 1 sur 10")
        tap("Voir la réponse")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.35)))
        see("Carte 2 sur 10")
        tap("Annuler la dernière note")
        see("Carte 1 sur 10")
        XCTAssertTrue(good.waitForExistence(timeout: 5))
    }

    func testCreateCardWithNewTag() {
        launch("-demo-empty")
        tap("Créer une carte")
        // Le bouton n'est jamais grisé : il dit ce qui manque.
        tap("Suivant")
        see("Écris la question.")
        field("Question").typeText("Que vaut 2 + 2 ?")
        tap("Suivant")
        tap("Ajouter la carte")
        see("Écris la réponse.")
        field("Réponse").typeText("4")
        tap("Fermer le clavier")
        tap("Ajouter un tag")
        let search = app.textFields["Chercher ou créer un tag"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Calcul")
        tap("Créer « Calcul »")
        tap("Vert")
        tap("Créer le tag")
        tap("Terminé")
        XCTAssertTrue(app.buttons["Retirer Calcul"].waitForExistence(timeout: 5))
        tap("Ajouter la carte")
        XCTAssertTrue(app.buttons["Créer une autre : Carte ajoutée"].waitForExistence(timeout: 5))
        see("Carte 1 sur 1")
        see("Calcul")
    }

    func testCardCreatedFromAnOpenTagGoesThere() {
        launch("-demo")
        openDeck("Web")
        app.tabBars.buttons["Créer"].tap()
        tap("À la main")
        XCTAssertTrue(app.buttons["Retirer Web"].waitForExistence(timeout: 5))
        tap("Ajouter la carte")
        field("Question").typeText("Que veut dire URL ?")
        tap("Suivant")
        field("Réponse").typeText("Uniform Resource Locator")
        tap("Ajouter la carte")
        let another = app.buttons["Créer une autre : Carte ajoutée"]
        XCTAssertTrue(another.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Web"].exists)
        see("3 cartes")
        another.tap()
        XCTAssertTrue(app.buttons["Retirer Web"].waitForExistence(timeout: 5))
    }

    func testLeavingUnsavedCardAsksFirst() {
        launch("-demo-empty")
        tap("Créer une carte")
        XCTAssertTrue(field("Question").waitForExistence(timeout: 5))
        field("Question").typeText("Tokyo")
        tap("Fermer")
        tap("Continuer à écrire")
        tap("Fermer")
        tap("Abandonner")
        see("Retiens ce que tu apprends")
    }

    func testDeletionCanBeUndone() {
        launch("-demo")
        openDeck("Géographie")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Maintenant'")).firstMatch.tap()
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

    func testDeletingATagCanReplaceIt() {
        launch("-demo")
        openDeck("Géographie")
        tap("Modifier le tag")
        tap("Supprimer le tag")
        see("3 cartes ont ce tag")
        tap("Choisir des tags")
        XCTAssertTrue(app.navigationBars["Tags de remplacement"].waitForExistence(timeout: 5))
        tap("Remplacer et supprimer")
        see("Choisis un tag.")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Europe'")).firstMatch.tap()
        tap("Remplacer et supprimer")
        XCTAssertTrue(app.buttons["Annuler : Tag supprimé"].waitForExistence(timeout: 5))
        XCTAssertFalse(band("Géographie").exists)
        see("Europe, 4 cartes")
        app.buttons["Annuler : Tag supprimé"].tap()
        XCTAssertTrue(band("Géographie").waitForExistence(timeout: 5))
        see("Europe, 2 cartes")
    }

    func testMergingATagEndsOnTheKeptOne() {
        launch("-demo")
        openDeck("Performance")
        tap("Modifier le tag")
        tap("Fusionner avec un autre tag")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Web'")).firstMatch.tap()
        see("« Performance » disparaîtra.")
        tap("Fusionner")
        XCTAssertTrue(app.navigationBars["Web"].waitForExistence(timeout: 5))
    }

    func testCardsWithoutTagGetOneTogether() {
        launch("-demo")
        openDeck("Sans tag")
        tap("Ajouter un tag")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Histoire'")).firstMatch.tap()
        tap("Ajouter à 1 carte")
        XCTAssertTrue(band("Histoire").waitForExistence(timeout: 5))
        XCTAssertFalse(band("Sans tag").exists)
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
