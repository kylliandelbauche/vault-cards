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

    /// Dossier de synchro jetable, déjà choisi, et une base en mémoire avec une carte à écrire.
    @MainActor
    private func prepare() throws -> (folder: URL, defaults: UserDefaults, context: ModelContext) {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let folder = root.appending(path: "Partage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(try folder.bookmarkData(options: .withSecurityScope), forKey: "syncBookmark")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let config = ModelConfiguration(schema: LocalStore.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: LocalStore.schema, configurations: [config]))
        context.insert(StoredCard(Card(id: UUID().uuidString.lowercased(), source: .manual, front: "Question", back: "Réponse",
                                       tags: [], createdAt: Date.now.millis)))
        try context.save()
        return (folder, defaults, context)
    }

    @MainActor
    func testDeletedFolderIsReportedAndNeverRecreated() async throws {
        let (folder, defaults, context) = try prepare()
        let service = SyncService(defaults: defaults)
        try FileManager.default.removeItem(at: folder)
        await service.sync(context)
        XCTAssertEqual(service.trouble, .missing)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredCard>()).map(\.journaled), [false])
        // Après un redémarrage, ce n'est pas un premier lancement.
        let restarted = SyncService(defaults: defaults)
        XCTAssertTrue(restarted.hasFolder)
        XCTAssertEqual(restarted.trouble, .missing)
    }

    @MainActor
    func testFolderInTheTrashIsMissingAndLeftAlone() async throws {
        let (folder, defaults, context) = try prepare()
        let trash = folder.deletingLastPathComponent().appending(path: ".Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let moved = trash.appending(path: "Partage")
        try FileManager.default.moveItem(at: folder, to: moved)
        let service = SyncService(defaults: defaults)
        await service.sync(context)
        XCTAssertEqual(service.trouble, .missing)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: moved.path(percentEncoded: false)), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }

    @MainActor
    func testUnreachableFolderKeepsItsNameAndRecovers() async throws {
        let (folder, defaults, context) = try prepare()
        let path = folder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
        let service = SyncService(defaults: defaults)
        await service.sync(context)
        XCTAssertEqual(service.trouble, .unreachable)
        XCTAssertEqual(service.folderName, "Partage")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        await service.sync(context)
        XCTAssertNil(service.trouble)
        XCTAssertFalse(service.needsAttention)
    }

    @MainActor
    func testUnreadLinesStayUntilSeen() async throws {
        let (folder, defaults, context) = try prepare()
        let device = folder.appending(path: "VaultCards/devices/\(UUID().uuidString.lowercased())")
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        try Data("abîmé\nabîmé aussi\n".utf8).write(to: device.appending(path: "cards.jsonl"))
        let service = SyncService(defaults: defaults)
        await service.sync(context)
        // La synchro suivante ne relit pas ces lignes : elles restent signalées, même après un redémarrage.
        await service.sync(context)
        XCTAssertEqual(service.problems.count, 2)
        let restarted = SyncService(defaults: defaults)
        XCTAssertEqual(restarted.problems.count, 2)
        XCTAssertTrue(restarted.needsAttention)
        restarted.forgetSkipped()
        XCTAssertFalse(restarted.needsAttention)
        XCTAssertEqual(SyncService(defaults: defaults).problems, [])
    }

    @MainActor
    func testChangingFolderDuringASyncWritesEverythingInTheNewOne() async throws {
        let (folder, defaults, context) = try prepare()
        let other = folder.deletingLastPathComponent().appending(path: "Autre")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let service = SyncService(defaults: defaults)
        let first = Task { await service.sync(context) }
        while !service.isSyncing { await Task.yield() }
        service.choose(other, context: context)
        await first.value
        while service.isSyncing { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(service.folderName, "Autre")
        let journal = other.appending(path: "VaultCards/devices/\(Device.id)/cards.jsonl")
        XCTAssertTrue(FileManager.default.fileExists(atPath: journal.path(percentEncoded: false)))
        XCTAssertEqual(try context.fetch(FetchDescriptor<StoredCard>()).map(\.journaled), [true])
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
