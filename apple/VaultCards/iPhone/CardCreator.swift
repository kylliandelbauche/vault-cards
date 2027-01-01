#if os(iOS)
import BackgroundTasks
import Observation
import SwiftData
import UIKit
import UserNotifications
import VaultCardsCore

/// Création de cartes avec l'IA sur iPhone. Elle appartient à l'app, pas à la feuille « Nouvelle carte » : on peut réviser
/// ou quitter l'app pendant ce temps. Le contenu est enregistré sur l'appareil avant l'envoi, et effacé après un succès.
@MainActor @Observable
final class CardCreator: NSObject {
    /// Message en bas de la révision, jusqu'à ce qu'on le touche ou qu'on le glisse.
    enum News: Equatable { case ready(Int), failed }
    enum Destination { case form, sort }

    var content = PendingCreation()
    /// Carte à deux boutons, à la place de la ligne de l'IA.
    var problem: AIFailure.Message?
    private(set) var working = false
    var news: News?
    /// Écran à ouvrir : toucher un message ou une notification, ou fin d'une création qu'on regardait.
    var destination: Destination?
    /// L'écran d'attente est affiché.
    @ObservationIgnored var watching = false
    /// IA du dernier envoi.
    private(set) var used: AIChoice?
    /// Notifications permises. nil : pas encore demandé.
    private(set) var notifies: Bool?

    @ObservationIgnored private let store: CreationStore
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Le système a coupé la création.
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private var shortTime = UIBackgroundTaskIdentifier.invalid
    /// `BGContinuedProcessingTask`, à partir d'iOS 26.
    @ObservationIgnored private var longTime: BGTask?
    @ObservationIgnored private var longTimeID: String?
    private var found = 0

    override init() {
        var folder = URL.applicationSupportDirectory.appending(path: "Creation")
        #if DEBUG
        if DemoData.isActive {
            folder = URL.temporaryDirectory.appending(path: "Creation-demo")
            if !DemoData.keeps { try? FileManager.default.removeItem(at: folder) }
        }
        #endif
        store = CreationStore(folder: folder)
        super.init()
        if let saved = store.load() { content = saved }
        #if DEBUG
        if DemoData.isActive && content.isEmpty { content = DemoData.content }
        #endif
        if content.sending {
            content.sending = false
            problem = AIFailure.stopped(text: content.photos.isEmpty && content.files.isEmpty)
            destination = .form
        } else {
            problem = content.failure?.message
        }
        UNUserNotificationCenter.current().delegate = self
    }

    /// Vide le formulaire.
    func clear() {
        content = PendingCreation()
        problem = nil
        store.clear()
    }

    func openNews() {
        guard let news else { return }
        self.news = nil
        // Des cartes prêtes et une photo à changer : le formulaire dit les deux.
        destination = news == .failed || problem != nil ? .form : .sort
    }

    // MARK: Envoi

    func start(_ choice: AIChoice, _ ai: AISettings, _ context: ModelContext, _ sync: SyncService) {
        guard !working else { return }
        (problem, news, used, interrupted, found) = (nil, nil, choice, false, 0)
        (content.sending, content.failure) = (true, nil)
        try? store.save(content)
        working = true
        stayAlive()
        task = Task {
            await run(choice, ai, context, sync)
            working = false
            task = nil
            letGo()
        }
    }

    /// « Annuler » : retour au formulaire, avec son contenu.
    func cancel() { task?.cancel() }

    private func run(_ choice: AIChoice, _ ai: AISettings, _ context: ModelContext, _ sync: SyncService) async {
        let sent = content
        do {
            let result = try await propose(sent, choice, ai, context)
            try Task.checkCancellation()
            let now = Date.now
            for var card in result.drafts {
                card.tags = Tags.adding(sent.tags, to: card.tags)
                context.insert(StoredCard(card, updatedAt: now))
            }
            try context.save()
            sync.soon(context)
            content.finish(unreadable: result.unreadable)
            if !result.unreadable.isEmpty {
                problem = result.drafts.isEmpty ? AIFailure.unreadablePhoto.message
                    : AIFailure.unreadable(result.unreadable.count, of: sent.photosToSend.count)
            }
            if content.isEmpty { store.clear() } else { try? store.save(content) }
            tell(result.drafts.isEmpty ? .failed : .ready(result.drafts.count))
        } catch {
            content.sending = false
            if interrupted {
                problem = AIFailure.stopped(text: content.photos.isEmpty && content.files.isEmpty)
                tell(.failed)
            } else if !(error is CancellationError) && !Task.isCancelled {
                let failure = error as? AIFailure ?? .impossible
                content.failure = failure
                problem = failure.message
                tell(.failed)
            }
            try? store.save(content)
        }
    }

    private func propose(_ sent: PendingCreation, _ choice: AIChoice, _ ai: AISettings,
                         _ context: ModelContext) async throws -> (drafts: [Card], unreadable: [Int]) {
        let live = ((try? context.fetch(FetchDescriptor<StoredCard>())) ?? []).filter { $0.deletedAt == nil }
        var keys = Set<String>()
        let tags = live.filter { $0.status == CardStatus.active.rawValue }.flatMap(\.tags)
            .filter { keys.insert(Tags.key($0)).inserted }.sorted()
        // Les questions déjà posées ne partent que pour les documents dont elles viennent.
        let names = Set(sent.files.map(\.name))
        let asked = live.filter { $0.sourcePath.map(names.contains) ?? false }.map(\.front)
        let input = sent.input
        var generated: CardGeneration.Generated
        switch choice {
        case .apple:
            generated = try await AppleAI.generate(input, tags: tags, known: live.map(\.front)) { [weak self] in self?.found = $0 }
        case .online(let service):
            guard let key = APIKeyStore.read(service) else { throw AIFailure.badKey }
            generated = try await CardGeneration.generate(input, service: service, model: ai.modelID(service), apiKey: key,
                                                          existingTags: tags, asked: asked, known: live.map(\.front), send: AINetwork.send)
        }
        generated.title = sent.photos.isEmpty ? "Texte collé" : "Photo"
        return (CardGeneration.drafts(generated, from: input, now: Date.now.millis) { UUID().uuidString.lowercased() }, generated.unreadable)
    }

    private func tell(_ result: News) {
        if UIApplication.shared.applicationState != .active { notify(result) }
        if !watching { news = result } else if problem == nil { destination = .sort }
    }

    // MARK: Hors de l'app

    /// iOS 26 : la création continue, avec sa progression sur l'écran verrouillé. Avant, ou si le système refuse : un temps court.
    private func stayAlive() {
        shortTime = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.longTime == nil { self.interrupt() }
                self.endShortTime()
            }
        }
        #if compiler(>=6.2)
        guard #available(iOS 26, *) else { return }
        let id = "\(Bundle.main.bundleIdentifier ?? "").creation.\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, self.working, self.longTimeID == id, let task = task as? BGContinuedProcessingTask else {
                    return task.setTaskCompleted(success: true)
                }
                self.follow(task)
            }
        }
        guard registered else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Création de tes cartes", subtitle: "En cours")
        request.strategy = .fail
        longTimeID = id
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    #if compiler(>=6.2)
    /// Le système arrête une tâche dont la progression ne bouge plus. Un service en ligne n'en donne pas : la barre avance de
    /// moins en moins vite, sans jamais finir avant lui.
    @available(iOS 26, *)
    private func follow(_ task: BGContinuedProcessingTask) {
        longTime = task
        task.expirationHandler = { [weak self] in Task { @MainActor in self?.interrupt() } }
        task.progress.totalUnitCount = 1_000
        Task { [weak self] in
            while let self, self.longTime === task {
                let done = task.progress.completedUnitCount
                task.progress.completedUnitCount = done + max(1, (950 - done) / 40)
                task.updateTitle("Création de tes cartes", subtitle: self.found == 0 ? "En cours"
                    : self.found == 1 ? "1 carte prête" : "\(self.found) cartes prêtes")
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    #endif

    private func interrupt() {
        guard working else { return }
        interrupted = true
        task?.cancel()
    }

    private func letGo() {
        longTime?.setTaskCompleted(success: !interrupted)
        (longTime, longTimeID) = (nil, nil)
        endShortTime()
    }

    private func endShortTime() {
        guard shortTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(shortTime)
        shortTime = .invalid
    }

    // MARK: Notifications

    /// Demande la permission la première fois seulement, pendant l'attente.
    func askToNotify() async {
        #if DEBUG
        if let answer = DemoData.option("demo-notify") { return notifies = answer == "yes" }
        #endif
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: notifies = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied: notifies = false
        default: notifies = true
        }
    }

    private func notify(_ result: News) {
        let message = UNMutableNotificationContent()
        switch result {
        case .ready(let count):
            message.title = count > 1 ? "Tes \(count) cartes sont prêtes" : "Ta carte est prête"
            message.body = count > 1 ? "Touche pour les trier." : "Touche pour la trier."
        case .failed:
            message.title = "Tes cartes n'ont pas été créées"
            message.body = "Ton contenu est gardé. Touche pour voir."
        }
        message.userInfo = ["form": result == .failed || problem != nil]
        message.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "creation", content: message, trigger: nil))
    }
}

extension CardCreator: UNUserNotificationCenterDelegate {
    /// Pas la version `async` : elle répond à iOS hors du fil principal, et l'app plante.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let form = response.notification.request.content.userInfo["form"] as? Bool ?? false
        MainActor.assumeIsolated {
            news = nil
            destination = form ? .form : .sort
        }
        done()
    }
}
#endif
