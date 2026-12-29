import SwiftData
import VaultCardsCore
import XCTest

final class SyncServiceTests: XCTestCase {
    @MainActor
    func testFailedSaveKeepsProgressAndReplaysAfterRestart() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "Partage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(try folder.bookmarkData(options: .withSecurityScope), forKey: "syncBookmark")

        let schema = LocalStore.schema
        func open(writable: Bool) throws -> ModelContext {
            let config = ModelConfiguration(schema: schema, url: root.appending(path: "base.sqlite"),
                                            allowsSave: writable, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            context.autosaveEnabled = false
            return context
        }

        let remote = UUID().uuidString.lowercased()
        try await Self.publish(to: folder, device: remote, number: 1)
        let service = SyncService(defaults: defaults)
        do {
            let context = try open(writable: true)
            await service.sync(context)
            XCTAssertNil(service.error)
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<StoredCard>()), 1)
        }
        let date = try XCTUnwrap(service.lastSync)
        let positions = try XCTUnwrap(defaults.dictionary(forKey: "syncOffsets") as? [String: Int])
        XCTAssertFalse(positions.isEmpty)

        try await Self.publish(to: folder, device: remote, number: 2)
        do {
            let context = try open(writable: false)
            let local = try XCTUnwrap(context.fetch(FetchDescriptor<StoredCard>()).first)
            local.back = "Modification en cours"
            await service.sync(context)
            XCTAssertNotNil(service.error)
            XCTAssertEqual(local.back, "Modification en cours")
            XCTAssertEqual(service.lastSync, date)
            XCTAssertEqual(defaults.dictionary(forKey: "syncOffsets") as? [String: Int], positions)
        }

        let restarted = SyncService(defaults: defaults)
        XCTAssertEqual(try XCTUnwrap(restarted.lastSync).timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.001)
        let context = try open(writable: true)
        await restarted.sync(context)
        XCTAssertNil(restarted.error)
        XCTAssertNotEqual(defaults.dictionary(forKey: "syncOffsets") as? [String: Int], positions)
        await restarted.sync(context)
        let saved = ModelContext(context.container)
        XCTAssertEqual(try saved.fetchCount(FetchDescriptor<StoredCard>()), 2)
        XCTAssertEqual(try saved.fetchCount(FetchDescriptor<StoredReview>()), 2)
    }

    /// Une base d'avant les tags réglables s'ouvre sans perte, puis reçoit la nouvelle table.
    @MainActor
    func testOlderDatabaseOpensWithoutLoss() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appending(path: "base.sqlite")
        func open(_ schema: Schema) throws -> ModelContext {
            ModelContext(try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none),
            ]))
        }
        do {
            let old = try open(Schema([StoredCard.self, StoredReview.self]))
            old.insert(StoredCard(Card(id: "1", source: .manual, front: "Q", back: "R", tags: ["Art"], createdAt: 1_000)))
            old.insert(StoredReview(Review(id: "r", cardId: "1", rating: .good, reviewedAt: 2_000)))
            try old.save()
        }
        let context = try open(LocalStore.schema)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredCard>()).map(\.card.tags), [["Art"]])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<StoredReview>()), 1)
        context.insert(StoredTag(TagStyle(name: "Art", icon: "paintpalette", color: "pink")))
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<StoredTag>()), 1)
    }

    /// Le réglage d'un tag arrive d'un autre appareil sans toucher aux cartes. Une note encore annulable n'est pas
    /// écrite dans le journal, qui est en ajout seul.
    @MainActor
    func testTagStylesAndHeldReview() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(try root.bookmarkData(options: .withSecurityScope), forKey: "syncBookmark")

        let remote = UUID().uuidString.lowercased(), at = Date.now.millis
        let tag = TagStyle(name: "Art", icon: "paintpalette", color: "pink")
        let files = FileSyncFolder(root: root.appending(path: SyncFormat.rootFolder))
        try files.makeDirectory("")
        _ = try FolderSync.run(files, SyncInput(device: remote, deviceName: "Autre", now: at, pendingCards: [],
                                                pendingReviews: [], pendingTags: [TagEvent(device: remote, at: at, tag: tag)],
                                                offsets: [:]))

        let config = ModelConfiguration(schema: LocalStore.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: LocalStore.schema, configurations: [config]))
        let card = StoredCard(Card(id: "1", source: .manual, front: "Q", back: "R", tags: ["Art"], createdAt: at))
        let review = StoredReview(Review(id: "r", cardId: "1", rating: .good, reviewedAt: at))
        context.insert(card)
        context.insert(review)
        try context.save()
        let before = card.updatedAt

        let service = SyncService(defaults: defaults)
        service.heldReview = "r"
        await service.sync(context)
        XCTAssertNil(service.error)
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredTag>()).map(\.style), [tag])
        XCTAssertEqual(card.updatedAt, before)
        XCTAssertFalse(review.journaled)
        service.heldReview = nil
        await service.sync(context)
        XCTAssertTrue(review.journaled)
    }

    private static func publish(to folder: URL, device: String, number: Int) async throws {
        let files = FileSyncFolder(root: folder.appending(path: SyncFormat.rootFolder))
        try files.makeDirectory("")
        let date = Date.now.millis
        let card = Card(id: UUID().uuidString.lowercased(), source: .manual, front: "Question \(number)",
                        back: "Réponse", tags: ["Test"], createdAt: date)
        let review = Review(id: UUID().uuidString.lowercased(), cardId: card.id, rating: .good, reviewedAt: date)
        let input = SyncInput(device: device, deviceName: "Téléphone de test", now: date,
                              pendingCards: [CardEvent(device: device, at: date, card: card)],
                              pendingReviews: [review], offsets: [:])
        _ = try FolderSync.run(files, input)
    }
}
