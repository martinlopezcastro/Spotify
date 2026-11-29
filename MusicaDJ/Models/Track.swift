import Foundation

struct Track: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let file: String
    let duration: Int
    let cover: String?
    let genre: String?
    let mood: String?
}

struct Catalog: Codable {
    var version: Int
    var baseURL: String
    var tracks: [Track]
}

extension Track {
    /// URL de la portada (baseURL + ruta de portada), si existe y la nube ya está configurada.
    var coverURL: URL? {
        guard let c = cover, !c.isEmpty else { return nil }
        let base = CatalogStore.currentBaseURL
        guard !base.isEmpty, !base.contains("TU-DOMINIO"), let baseURL = URL(string: base) else { return nil }
        return baseURL.appendingPathComponent(c)
    }

    /// URL de streaming: baseURL + nombre de archivo (Fase 3/4).
    func streamURL(base: String) -> URL? {
        URL(string: base)?.appendingPathComponent(file)
    }
}

/// Etiquetas añadidas en el teléfono (por la IA). Solo rellenan lo que el catálogo no trae.
struct TagOverride: Codable, Hashable {
    var genre: String?
    var mood: String?
}

extension Track {
    /// Copia de la canción rellenando género/ánimo solo si el catálogo no los tenía.
    func filling(_ tag: TagOverride) -> Track {
        let g = (genre ?? "").isEmpty ? tag.genre : genre
        let m = (mood ?? "").isEmpty ? tag.mood : mood
        return Track(id: id, title: title, artist: artist, album: album, file: file,
                     duration: duration, cover: cover, genre: g, mood: m)
    }
}
