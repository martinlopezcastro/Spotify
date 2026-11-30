import Foundation

/// Canciones marcadas con corazón (por usuario). Se guardan en users/<id>/favorites.json.
final class FavoritesStore: ObservableObject {
    @Published private(set) var ids: Set<String> = []

    private static var fileURL: URL { Storage.userFile("favorites.json") }

    init() {}

    /// Vuelve a leer del disco los datos del usuario activo (vacío si no hay sesión).
    func reload() {
        let list = JSONCoding.load([String].self, from: FavoritesStore.fileURL) ?? []
        ids = Set(list)
    }

    var snapshot: [String] { Array(ids).sorted() }

    func replace(with list: [String]) {
        ids = Set(list)
        saveLocal()
    }

    func contains(_ track: Track?) -> Bool {
        guard let track = track else { return false }
        return ids.contains(track.id)
    }

    func toggle(_ track: Track) {
        if ids.contains(track.id) {
            ids.remove(track.id)
        } else {
            ids.insert(track.id)
            TrackMemory.remember(track)
        }
        save()
    }

    private func saveLocal() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(snapshot, to: FavoritesStore.fileURL)
    }

    private func save() {
        saveLocal()
        Storage.announceChange()
    }
}
