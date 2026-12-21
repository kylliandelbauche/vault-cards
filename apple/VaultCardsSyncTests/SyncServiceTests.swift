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

        let schema = Schema([StoredCard.self, StoredReview.self])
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
