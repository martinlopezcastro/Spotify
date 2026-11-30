import Foundation

struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var trackIds: [String]
    var created = Date()
}

/// Listas de reproducción propias (por usuario). Se guardan en users/<id>/playlists.json.
final class PlaylistStore: ObservableObject {
    @Published private(set) var playlists: [Playlist] = []

    private static var fileURL: URL { Storage.userFile("playlists.json") }

    init() {}

    func reload() {
        playlists = JSONCoding.load([Playlist].self, from: PlaylistStore.fileURL) ?? []
    }

    func replace(with list: [Playlist]) {
        playlists = list
        saveLocal()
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

    private func saveLocal() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(playlists, to: PlaylistStore.fileURL)
    }

    private func save() {
        saveLocal()
        Storage.announceChange()
    }
}
