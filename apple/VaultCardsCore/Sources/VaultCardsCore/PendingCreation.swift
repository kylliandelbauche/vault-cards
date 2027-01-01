import Foundation

/// Contenu d'une création avec l'IA : un texte, des photos ou des documents, jamais mélangés.
public struct PendingCreation: Codable, Equatable, Sendable {
    public struct Photo: Codable, Equatable, Identifiable, Sendable {
        public enum State: String, Codable, Sendable {
            case new
            /// Elle a déjà donné des cartes : ne pas la renvoyer, elle est payée.
            case done
            case unreadable
        }

        public let id: String
        public var jpeg: Data
        public var state = State.new

        public init(id: String = UUID().uuidString, jpeg: Data) { (self.id, self.jpeg) = (id, jpeg) }

        // La photo elle-même est un fichier à part.
        enum CodingKeys: CodingKey { case id, state }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            (id, state, jpeg) = (try c.decode(String.self, forKey: .id), try c.decode(State.self, forKey: .state), Data())
        }
    }

    public var text = ""
    public var photos: [Photo] = []
    public var files: [CardGeneration.Document] = []
    public var tags: [String] = []
    /// Un envoi est en cours. Encore vrai au lancement de l'app : elle a été fermée avant la fin.
    public var sending = false
    /// Pourquoi le dernier envoi n'a rien donné.
    public var failure: AIFailure?

    public init() {}

    public var isEmpty: Bool { text.isEmpty && photos.isEmpty && files.isEmpty }

    /// Photos à envoyer : toutes sauf celles qui ont déjà donné des cartes.
    public var photosToSend: [Photo] { photos.filter { $0.state != .done } }

    public var input: CardGeneration.Input {
        if !photos.isEmpty { .photos(photosToSend.map(\.jpeg)) } else if !files.isEmpty { .files(files) } else { .text(text) }
    }

    /// Ce qui manque ou dépasse, dit au toucher du bouton.
    public var problem: String? {
        if !photos.isEmpty { return photosToSend.count > CardGeneration.maxPhotos ? "\(CardGeneration.maxPhotos) photos au maximum." : nil }
        if !files.isEmpty {
            return files.reduce(0) { $0 + $1.text.count } > CardGeneration.maxNoteCharacters ? Self.tooLong : nil
        }
        if text.allSatisfy(\.isWhitespace) { return "Écris d'abord un texte." }
        return text.count > CardGeneration.maxNoteCharacters ? Self.tooLong : nil
    }

    private static let tooLong = "300 000 caractères au maximum."

    /// Après un envoi réussi : ce qui a été envoyé est vidé, pas un texte écrit avant d'ajouter des photos. `unreadable` :
    /// numéros parmi `photosToSend`, à partir de 1 ; les photos restent tant qu'il y en a à changer.
    public mutating func finish(unreadable: [Int]) {
        (sending, failure) = (false, nil)
        guard !photos.isEmpty, !unreadable.isEmpty else {
            if !photos.isEmpty { photos = [] } else if !files.isEmpty { files = [] } else { text = "" }
            if isEmpty { self = PendingCreation() }
            return
        }
        let sent = photosToSend.map(\.id), bad = Set(unreadable.filter { $0 >= 1 && $0 <= sent.count }.map { sent[$0 - 1] })
        for i in photos.indices where sent.contains(photos[i].id) { photos[i].state = bad.contains(photos[i].id) ? .unreadable : .done }
    }

    /// Retire une photo. S'il ne reste que des photos déjà traitées, il n'y a plus rien à envoyer.
    public mutating func removePhoto(_ id: String) {
        photos.removeAll { $0.id == id }
        if photosToSend.isEmpty { photos = [] }
    }

    /// Remplace les photos illisibles, à leur place ; celles en plus vont au début.
    public mutating func replaceUnreadable(with new: [Photo]) {
        var left = new[...]
        for i in photos.indices where photos[i].state == .unreadable {
            guard let photo = left.popFirst() else { break }
            photos[i] = photo
        }
        photos.insert(contentsOf: left, at: 0)
    }
}

/// Garde le contenu sur cet appareil pendant l'envoi, pour le retrouver si l'app est fermée. Jamais dans le dossier synchronisé.
public struct CreationStore: Sendable {
    let folder: URL

    public init(folder: URL) { self.folder = folder }

    private var list: URL { folder.appending(path: "contenu.json") }
    private func file(_ photo: PendingCreation.Photo) -> URL { folder.appending(path: "\(photo.id).jpg") }

    public func save(_ content: PendingCreation) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #if os(iOS)
        // Lisible écran verrouillé : la création continue hors de l'app.
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = .atomic
        #endif
        for photo in content.photos where !FileManager.default.fileExists(atPath: file(photo).path) {
            try photo.jpeg.write(to: file(photo), options: options)
        }
        try JSONEncoder().encode(content).write(to: list, options: options)
        let kept = Set(content.photos.map { file($0).lastPathComponent } + [list.lastPathComponent])
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !kept.contains(name) {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    public func load() -> PendingCreation? {
        guard let data = try? Data(contentsOf: list), var content = try? JSONDecoder().decode(PendingCreation.self, from: data) else { return nil }
        content.photos = content.photos.compactMap { photo in
            guard let jpeg = try? Data(contentsOf: file(photo)) else { return nil }
            var photo = photo
            photo.jpeg = jpeg
            return photo
        }
        return content.isEmpty ? nil : content
    }

    public func clear() { try? FileManager.default.removeItem(at: folder) }
}
