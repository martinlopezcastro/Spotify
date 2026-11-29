import Foundation

struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var trackIds: [String]
    var created = Date()
}

/// Listas de reproducción propias. Se guardan en Documents/playlists.json.
final class PlaylistStore: ObservableObject {
    @Published private(set) var playlists: [Playlist] = []

    private static var fileURL: URL { Storage.documents.appendingPathComponent("playlists.json") }

    init() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: PlaylistStore.fileURL),
           let list = try? decoder.decode([Playlist].self, from: data) {
            playlists = list
        }
    }

    @discardableResult
    func create(name: String, trackIds: [String] = []) -> Playlist {
        let clean = name.trimmed.isEmpty ? "Mi lista" : name.trimmed
        var seen = Set<String>()
        let ids = trackIds.filter { seen.insert($0).inserted }
        let list = Playlist(name: clean, trackIds: ids)
        playlists.insert(list, at: 0)
        save()
        return list
    }

    func playlist(_ id: UUID) -> Playlist? {
        playlists.first { $0.id == id }
    }

    func add(_ trackId: String, to id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }),
              !playlists[i].trackIds.contains(trackId) else { return }
        playlists[i].trackIds.append(trackId)
        save()
    }

    func remove(at offsets: IndexSet, from id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].trackIds.remove(atOffsets: offsets)
        save()
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    /// Une listas de una copia de seguridad (omite las que ya existen por id).
    func merge(_ other: [Playlist]) {
        let known = Set(playlists.map { $0.id })
        playlists.append(contentsOf: other.filter { !known.contains($0.id) })
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(playlists) else { return }
        let url = PlaylistStore.fileURL
        DispatchQueue.global(qos: .utility).async {
            try? data.write(to: url, options: .atomic)
        }
    }
}
