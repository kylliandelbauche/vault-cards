import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Lecture des fichiers choisis ou déposés par l'utilisateur.
enum DocumentReader {
    static let noteTypes: [UTType] = [UTType(filenameExtension: "md"), .plainText].compactMap { $0 }

    static func isNote(_ url: URL) -> Bool { matches(url, noteTypes) }
    static func isImage(_ url: URL) -> Bool { matches(url, [.image]) }

    private static func matches(_ url: URL, _ types: [UTType]) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return types.contains { type.conforms(to: $0) }
    }

    /// Lecture coordonnée (la note peut être dans iCloud Drive, pas encore téléchargée).
    static func note(_ url: URL) throws -> String {
        guard let text = String(data: try data(url), encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    static func data(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var data: Data?
        var failure: Error?
        var coordination: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordination) { u in
            do { data = try Data(contentsOf: u) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        guard let data else { throw CocoaError(.fileReadUnknown) }
        return data
    }

    /// Vignette d'aperçu, sans garder l'image entière décodée.
    static func thumbnail(_ data: Data, size: Int = 640) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
        ] as CFDictionary)
    }
}
