import Foundation

struct SearchStat: Codable, Hashable {
    var text: String
    var count: Int
    var last: Date
}

struct ArtistStat: Codable, Hashable {
    var name: String
    var plays: Int
    var skips: Int
    var last: Date
}

struct TrackStat: Codable, Hashable {
    var title: String
    var artist: String
    var plays: Int
    var repeats: Int
    var skips: Int
    var last: Date
}

/// Registro JSON del comportamiento del usuario. Es lo único que se resume y se envía a Gemini.
struct BehaviorLog: Codable, Hashable {
    var searches: [String: SearchStat] = [:]
    var artists: [String: ArtistStat] = [:]
    var tracks: [String: TrackStat] = [:]
    var totalPlays: Int = 0
    var updatedAt = Date()

    var isEmpty: Bool { searches.isEmpty && artists.isEmpty && tracks.isEmpty }
}

/// Rastrea búsquedas, artistas más escuchados, canciones más reproducidas y repeticiones.
/// Se guarda en users/<id>/behavior.json y viaja a Drive con el resto de los datos.
final class BehaviorStore: ObservableObject {
    @Published private(set) var log = BehaviorLog()

    private static var fileURL: URL { Storage.userFile("behavior.json") }

    init() {}

    func reload() {
        log = JSONCoding.load(BehaviorLog.self, from: BehaviorStore.fileURL) ?? BehaviorLog()
    }

    func replace(with newLog: BehaviorLog) {
        log = newLog
        saveLocal()
    }

    var totalPlays: Int { log.totalPlays }
    var hasSignal: Bool { !log.isEmpty }

    // MARK: - Registro

    func recordSearch(_ text: String) {
        let clean = text.trimmed
        guard clean.count >= 2 else { return }
        let key = SearchEngine.normalize(clean)
        var stat = log.searches[key] ?? SearchStat(text: clean, count: 0, last: Date())
        stat.count += 1
        stat.last = Date()
        stat.text = clean
        log.searches[key] = stat
        commit()
    }

    /// Se llama al terminar o cambiar una canción. Cuenta como reproducción si se oyó lo suficiente.
    func recordListen(_ track: Track, listened: Double, duration: Double) {
        let fraction = duration > 0 ? listened / duration : 0
        let isPlay = listened >= 20 || fraction >= 0.5
        let isSkip = listened < 30 && fraction < 0.5
        let artistName = track.primaryArtist
        let artistKey = ArtistNames.key(artistName)

        var t = log.tracks[track.id] ?? TrackStat(title: track.title, artist: artistName,
                                                  plays: 0, repeats: 0, skips: 0, last: Date())
        var a = log.artists[artistKey] ?? ArtistStat(name: artistName, plays: 0, skips: 0, last: Date())
        if isPlay {
            t.plays += 1
            a.plays += 1
            log.totalPlays += 1
        } else if isSkip {
            t.skips += 1
            a.skips += 1
        }
        t.last = Date()
        a.last = Date()
        log.tracks[track.id] = t
        log.artists[artistKey] = a
        commit()
    }

    /// La canción volvió a empezar sola en modo repetición (repeat one).
    func recordRepeat(_ track: Track) {
        var t = log.tracks[track.id] ?? TrackStat(title: track.title, artist: track.primaryArtist,
                                                  plays: 0, repeats: 0, skips: 0, last: Date())
        t.repeats += 1
        t.last = Date()
        log.tracks[track.id] = t
        commit()
    }

    // MARK: - Resumen compacto para Gemini

    private func clip(_ text: String, _ n: Int = 40) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmed
        return flat.count > n ? String(flat.prefix(n)) : flat
    }

    private func dayPart() -> String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 6 { return "madrugada" }
        if h < 12 { return "mañana" }
        if h < 20 { return "tarde" }
        return "noche"
    }

    /// JSON mínimo (arrays en vez de objetos, sin espacios, con topes) para gastar pocos tokens.
    func promptSummary(favorites: [Track], followed: [FollowedArtist], albums: [SavedAlbum]) -> String {
        var obj: [String: Any] = ["hora": dayPart()]

        let topArtists = log.artists.values.filter { $0.plays > 0 }
            .sorted { $0.plays > $1.plays }.prefix(10)
            .map { [clip($0.name), $0.plays] as [Any] }
        if !topArtists.isEmpty { obj["artistas_top"] = topArtists }

        let topSongs = log.tracks.values.filter { $0.plays > 0 }
            .sorted { $0.plays > $1.plays }.prefix(12)
            .map { [clip($0.title), clip($0.artist), $0.plays] as [Any] }
        if !topSongs.isEmpty { obj["canciones_top"] = topSongs }

        let repeated = log.tracks.values.filter { $0.repeats > 0 }
            .sorted { $0.repeats > $1.repeats }.prefix(8)
            .map { [clip($0.title), clip($0.artist), $0.repeats] as [Any] }
        if !repeated.isEmpty { obj["en_repeat"] = repeated }

        let searches = log.searches.values.sorted { $0.last > $1.last }.prefix(10).map { clip($0.text, 30) }
        if !searches.isEmpty { obj["busquedas"] = searches }

        let favs = favorites.prefix(10).map { [clip($0.title), clip($0.primaryArtist)] }
        if !favs.isEmpty { obj["favoritas"] = favs }

        let follows = followed.prefix(10).map { clip($0.name) }
        if !follows.isEmpty { obj["sigue"] = follows }

        let saved = albums.prefix(8).map { [clip($0.name), clip($0.artist)] }
        if !saved.isEmpty { obj["albumes"] = saved }

        let avoid = log.artists.values.filter { $0.skips >= 3 && $0.skips > $0.plays }
            .sorted { $0.skips > $1.skips }.prefix(5).map { clip($0.name) }
        if !avoid.isEmpty { obj["evita"] = avoid }

        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    // MARK: - Disco

    private func commit() {
        log.updatedAt = Date()
        prune()
        saveLocal()
        Storage.announceChange()
    }

    private func prune() {
        if log.searches.count > 60 {
            let keep = log.searches.sorted { $0.value.last > $1.value.last }.prefix(60)
            log.searches = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        if log.artists.count > 200 {
            let keep = log.artists.sorted { $0.value.plays > $1.value.plays }.prefix(200)
            log.artists = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        if log.tracks.count > 400 {
            let keep = log.tracks.sorted { ($0.value.plays + $0.value.repeats) > ($1.value.plays + $1.value.repeats) }.prefix(400)
            log.tracks = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    private func saveLocal() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(log, to: BehaviorStore.fileURL)
    }
}
