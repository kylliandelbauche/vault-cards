import XCTest
@testable import VaultCardsCore

final class PendingCreationTests: XCTestCase {
    func photos(_ count: Int) -> PendingCreation {
        var content = PendingCreation()
        content.photos = (1...count).map { .init(id: "p\($0)", jpeg: Data([UInt8($0)])) }
        return content
    }

    func testProblems() {
        var content = PendingCreation()
        XCTAssertEqual(content.problem, "Écris d'abord un texte.")
        content.text = " \n"
        XCTAssertEqual(content.problem, "Écris d'abord un texte.")
        content.text = String(repeating: "a", count: 300_000)
        XCTAssertNil(content.problem)
        content.text += "a"
        XCTAssertEqual(content.problem, "300 000 caractères au maximum.")
        XCTAssertNil(photos(10).problem)
        XCTAssertEqual(photos(11).problem, "10 photos au maximum.")
    }

    /// Les photos lues sont déjà payées : seule celle qu'on change repart.
    func testOnlyTheChangedPhotoIsSentAgain() {
        var content = photos(3)
        content.finish(unreadable: [2, 9])
        XCTAssertEqual(content.photos.map(\.state), [.done, .unreadable, .done])
        content.replaceUnreadable(with: [.init(id: "new", jpeg: Data()), .init(id: "more", jpeg: Data())])
        XCTAssertEqual(content.photos.map(\.id), ["more", "p1", "new", "p3"])
        XCTAssertEqual(content.photosToSend.map(\.id), ["more", "new"])
        content.finish(unreadable: [2])
        XCTAssertEqual(content.photosToSend.map(\.id), ["new"])
        content.finish(unreadable: [])
        XCTAssertTrue(content.isEmpty)
    }

    func testTextWrittenBeforeThePhotosIsKept() {
        var content = photos(1)
        content.text = "Mon texte"
        guard case .photos = content.input else { return XCTFail("Les photos d'abord") }
        content.finish(unreadable: [])
        XCTAssertEqual(content.text, "Mon texte")
        XCTAssertTrue(content.photos.isEmpty)
        content.finish(unreadable: [])
        XCTAssertTrue(content.isEmpty)
    }

    func testRemovingTheLastUnreadablePhotoLeavesNothing() {
        var content = photos(3)
        content.finish(unreadable: [2])
        content.removePhoto("p1")
        XCTAssertEqual(content.photos.count, 2)
        content.removePhoto("p2")
        XCTAssertTrue(content.isEmpty)
    }

    func testContentSurvivesAClosedApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = CreationStore(folder: folder)
        defer { store.clear() }
        XCTAssertNil(store.load())
        var content = photos(3)
        content.tags = ["Langues"]
        content.sending = true
        try store.save(content)
        XCTAssertEqual(store.load(), content)
        content.removePhoto("p1")
        try store.save(content)
        XCTAssertEqual(store.load()?.photos.map(\.id), ["p2", "p3"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 3)
        store.clear()
        XCTAssertNil(store.load())
    }
}
