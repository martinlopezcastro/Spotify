import Foundation

/// Copia de seguridad manual: historial, favoritos y etiquetas de IA en un solo archivo .json.
/// Sirve para no perder tus gustos si reinstalas la app.
enum Backup {
    struct File: Codable {
        var version: Int
        var exportedAt: Date
        var events: [PlayEvent]
        var favorites: [String]
        var tags: [String: TagOverride]
        var playlists: [Playlist]? = nil   // opcional: copias de la Fase 6 no la traen
    }

    static func export(history: HistoryStore, favorites: FavoritesStore, store: CatalogStore,
                       playlists: PlaylistStore) throws -> URL {
        let file = File(version: 1, exportedAt: Date(), events: history.events,
                        favorites: Array(favorites.ids).sorted(), tags: store.overrides,
                        playlists: playlists.playlists)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(file)

        let day = String(ISO8601DateFormatter().string(from: Date()).prefix(10))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("musicadj-respaldo-\(day).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func restore(from url: URL, history: HistoryStore, favorites: FavoritesStore,
                        store: CatalogStore, playlists: PlaylistStore) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(File.self, from: data)

        history.merge(file.events)
        favorites.merge(Set(file.favorites))
        store.mergeTags(file.tags)
        playlists.merge(file.playlists ?? [])
        return "Restaurado: \(file.events.count) reproducciones, \(file.favorites.count) favoritas, \(file.tags.count) etiquetas y \(file.playlists?.count ?? 0) listas."
    }
}
