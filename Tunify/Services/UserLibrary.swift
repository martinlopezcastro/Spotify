import Foundation

struct FollowedArtist: Codable, Identifiable, Hashable {
    var id: String            // clave: id de iTunes o "n:nombre"
    var artistId: String      // "" si no se conoce
    var name: String
    var cover: String?
    var followedAt = Date()
}

struct SavedAlbum: Codable, Identifiable, Hashable {
    var id: String            // collectionId de iTunes
    var name: String
    var artist: String
    var cover: String?
    var year: String?
    var artistId: String?
    var savedAt = Date()

    var asAlbum: LiveAlbum {
        LiveAlbum(id: id, name: name, artist: artist, cover: cover, year: year, artistId: artistId)
    }
}

enum RecentKind: String, Codable {
    case track, album, artist
}

/// Algo que el usuario reprodujo: una canción, un álbum o un artista.
struct RecentItem: Codable, Identifiable, Hashable {
    var id: String
    var kind: RecentKind
    var refId: String
    var title: String
    var subtitle: String
    var cover: String?
    var artistId: String?
    var year: String?
    var date = Date()

    static func track(_ t: Track) -> RecentItem {
        RecentItem(id: "track:\(t.id)", kind: .track, refId: t.id, title: t.title,
                   subtitle: t.primaryArtist, cover: t.cover, artistId: t.artistId, year: nil)
    }

    static func album(_ a: LiveAlbum) -> RecentItem {
        RecentItem(id: "album:\(a.id)", kind: .album, refId: a.id, title: a.name,
                   subtitle: a.artist, cover: a.cover, artistId: a.artistId, year: a.year)
    }

    static func artist(name: String, id: String, cover: String?) -> RecentItem {
        let key = id.isEmpty ? "n:" + ArtistNames.key(name) : id
        return RecentItem(id: "artist:\(key)", kind: .artist, refId: key, title: name,
                          subtitle: "Artista", cover: cover, artistId: id.isEmpty ? nil : id, year: nil)
    }

    var asAlbum: LiveAlbum {
        LiveAlbum(id: refId, name: title, artist: subtitle, cover: cover, year: year, artistId: artistId)
    }

    /// Canción "de apoyo" solo para dibujar la portada con CoverView.
    var coverTrack: Track {
        Track(id: kind == .album ? "album-\(refId)" : refId, title: title, artist: subtitle,
              album: title, file: "", duration: 0, cover: cover, genre: nil, mood: nil)
    }
}

/// Biblioteca del usuario: artistas seguidos, álbumes guardados, recientes y búsquedas.
final class UserLibrary: ObservableObject {
    @Published private(set) var followedArtists: [FollowedArtist] = []
    @Published private(set) var savedAlbums: [SavedAlbum] = []
    @Published private(set) var recents: [RecentItem] = []
    @Published private(set) var searches: [String] = []
    /// ids de canciones que el usuario descargó (según la nube, quizá en otro dispositivo).
    @Published private(set) var cloudDownloads: [String] = []

    struct Disk: Codable {
        var followedArtists: [FollowedArtist] = []
        var savedAlbums: [SavedAlbum] = []
        var recents: [RecentItem] = []
        var searches: [String] = []
        var cloudDownloads: [String] = []
    }

    private static var fileURL: URL { Storage.userFile("library.json") }
    private let maxRecents = 30

    init() {}

    func reload() {
        apply(JSONCoding.load(Disk.self, from: UserLibrary.fileURL) ?? Disk())
    }

    var snapshot: Disk {
        Disk(followedArtists: followedArtists, savedAlbums: savedAlbums, recents: recents,
             searches: searches, cloudDownloads: cloudDownloads)
    }

    func replace(with disk: Disk) {
        apply(disk)
        saveLocal()
    }

    private func apply(_ d: Disk) {
        followedArtists = d.followedArtists
        savedAlbums = d.savedAlbums
        recents = d.recents
        searches = d.searches
        cloudDownloads = d.cloudDownloads
    }

    // MARK: - Artistas seguidos

    func isFollowing(name: String, id: String) -> Bool {
        followedArtists.contains { matches($0, name: name, id: id) }
    }

    private func matches(_ f: FollowedArtist, name: String, id: String) -> Bool {
        (!id.isEmpty && f.artistId == id) || ArtistNames.key(f.name) == ArtistNames.key(name)
    }

    func toggleFollow(name: String, id: String, cover: String?) {
        if let i = followedArtists.firstIndex(where: { matches($0, name: name, id: id) }) {
            followedArtists.remove(at: i)
        } else {
            let key = id.isEmpty ? "n:" + ArtistNames.key(name) : id
            followedArtists.insert(FollowedArtist(id: key, artistId: id, name: name, cover: cover), at: 0)
        }
        save()
    }

    // MARK: - Álbumes guardados

    func isSaved(_ album: LiveAlbum) -> Bool {
        savedAlbums.contains { $0.id == album.id }
    }

    func toggleAlbum(_ album: LiveAlbum) {
        if let i = savedAlbums.firstIndex(where: { $0.id == album.id }) {
            savedAlbums.remove(at: i)
        } else {
            savedAlbums.insert(SavedAlbum(id: album.id, name: album.name, artist: album.artist,
                                          cover: album.cover, year: album.year, artistId: album.artistId), at: 0)
        }
        save()
    }

    // MARK: - Recientes

    func recordRecent(_ item: RecentItem) {
        var entry = item
        entry.date = Date()
        recents.removeAll { $0.id == entry.id }
        recents.insert(entry, at: 0)
        if recents.count > maxRecents { recents.removeLast(recents.count - maxRecents) }
        save()
    }

    // MARK: - Búsquedas

    func addSearch(_ text: String) {
        let clean = text.trimmed
        guard !clean.isEmpty else { return }
        searches.removeAll { $0.lowercased() == clean.lowercased() }
        searches.insert(clean, at: 0)
        if searches.count > 12 { searches.removeLast(searches.count - 12) }
        save()
    }

    func clearSearches() {
        searches = []
        save()
    }

    func setCloudDownloads(_ ids: [String]) {
        cloudDownloads = ids
        saveLocal()
    }

    // MARK: - Disco

    private func saveLocal() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(snapshot, to: UserLibrary.fileURL)
    }

    private func save() {
        saveLocal()
        Storage.announceChange()
    }
}
