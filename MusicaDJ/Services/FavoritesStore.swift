import Foundation

/// Canciones marcadas con corazón. Se guardan en Documents/favorites.json.
final class FavoritesStore: ObservableObject {
    @Published private(set) var ids: Set<String> = []

    private static var fileURL: URL { Storage.documents.appendingPathComponent("favorites.json") }

    init() {
        if let data = try? Data(contentsOf: FavoritesStore.fileURL),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            ids = Set(list)
        }
    }

    func contains(_ track: Track?) -> Bool {
        guard let track = track else { return false }
        return ids.contains(track.id)
    }

    func toggle(_ track: Track) {
        if ids.contains(track.id) { ids.remove(track.id) } else { ids.insert(track.id) }
        save()
    }

    func merge(_ other: Set<String>) {
        ids.formUnion(other)
        save()
    }

    private func save() {
        let list = Array(ids).sorted()
        guard let data = try? JSONEncoder().encode(list) else { return }
        let url = FavoritesStore.fileURL
        DispatchQueue.global(qos: .utility).async {
            try? data.write(to: url, options: .atomic)
        }
    }
}
