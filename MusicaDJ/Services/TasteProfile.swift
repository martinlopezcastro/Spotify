import Foundation

/// Convierte el historial en texto compacto para el DJ. Gemini nunca recibe los eventos crudos.
enum TasteProfile {
    struct Stats {
        var plays = 0
        var completes = 0
        var skips = 0
        var score = 0.0
        var last: Date? = nil
    }

    static func perTrack(_ events: [PlayEvent]) -> [String: Stats] {
        var result: [String: Stats] = [:]
        for e in events {
            var s = result[e.trackId] ?? Stats()
            s.plays += 1
            switch e.outcome {
            case .completed: s.completes += 1; s.score += 1.0
            case .partial: s.score += 0.4
            case .skipped: s.skips += 1; s.score -= 1.0
            }
            if let l = s.last { s.last = max(l, e.date) } else { s.last = e.date }
            result[e.trackId] = s
        }
        return result
    }

    /// Puntaje por canción: completar suma, saltar resta, favorita suma bastante.
    private static func scores(_ stats: [String: Stats], favorites: Set<String>) -> [String: Double] {
        var result = stats.mapValues { $0.score }
        for id in favorites { result[id, default: 0] += 3 }
        return result
    }

    private static func clean(_ text: String, max limit: Int = 60) -> String {
        let flat = text
            .replacingOccurrences(of: "|", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmed
        return flat.count > limit ? String(flat.prefix(limit)) : flat
    }

    private static func top(_ dict: [String: Double], _ n: Int) -> [String] {
        dict.filter { $0.value > 0 }
            .sorted { $0.value > $1.value }
            .prefix(n)
            .map { $0.key }
    }

    static func summary(tracks: [Track], events: [PlayEvent], favorites: Set<String>) -> String {
        if events.isEmpty && favorites.isEmpty {
            return "Aún no hay historial. Guíate solo por el pedido y el catálogo."
        }
        let byId = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let stats = perTrack(events)
        let sc = scores(stats, favorites: favorites)

        var artistScore: [String: Double] = [:]
        var genreScore: [String: Double] = [:]
        var moodScore: [String: Double] = [:]
        for (id, value) in sc {
            guard let t = byId[id] else { continue }
            artistScore[t.artist, default: 0] += value
            if let g = t.genre, !g.isEmpty { genreScore[g, default: 0] += value }
            if let m = t.mood, !m.isEmpty { moodScore[m, default: 0] += value }
        }

        let completes = stats.values.reduce(0) { $0 + $1.completes }
        let skips = stats.values.reduce(0) { $0 + $1.skips }
        var lines: [String] = []
        lines.append("Reproducciones registradas: \(events.count) (completas: \(completes), saltadas: \(skips)).")

        let artists = top(artistScore, 6).map { clean($0) }
        if !artists.isEmpty { lines.append("Artistas que más disfruta: " + artists.joined(separator: ", ") + ".") }
        let genres = top(genreScore, 4).map { clean($0) }
        if !genres.isEmpty { lines.append("Géneros preferidos: " + genres.joined(separator: ", ") + ".") }
        let moods = top(moodScore, 4).map { clean($0) }
        if !moods.isEmpty { lines.append("Ánimos preferidos: " + moods.joined(separator: ", ") + ".") }

        let skipped = artistScore.filter { $0.value <= -2 }
            .sorted { $0.value < $1.value }
            .prefix(4)
            .map { clean($0.key) }
        if !skipped.isEmpty { lines.append("Artistas que suele saltar: " + skipped.joined(separator: ", ") + ".") }

        var recent: [String] = []
        var seen = Set<String>()
        for e in events.reversed() {
            guard seen.insert(e.trackId).inserted, let t = byId[e.trackId] else { continue }
            recent.append("\"\(clean(t.title))\" de \(clean(t.artist))")
            if recent.count == 8 { break }
        }
        if !recent.isEmpty { lines.append("Últimas escuchadas: " + recent.joined(separator: "; ") + ".") }

        let favTitles = favorites.compactMap { byId[$0] }.prefix(12)
            .map { "\"\(clean($0.title))\" de \(clean($0.artist))" }
        if !favTitles.isEmpty { lines.append("Favoritas: " + favTitles.joined(separator: "; ") + ".") }

        return lines.joined(separator: "\n")
    }

    /// Catálogo compacto: "id | título | artista | género | ánimo | marcas".
    /// Marcas: F favorita, + le gusta, S suele saltarla, N aún no la ha escuchado.
    /// Si hay muchas canciones, se envía una muestra que prioriza lo que menciona el pedido.
    static func catalogText(tracks: [Track], events: [PlayEvent], favorites: Set<String>,
                            prompt: String, limit: Int = 1200) -> (text: String, ids: Set<String>) {
        let stats = perTrack(events)
        let sc = scores(stats, favorites: favorites)
        let hasHistory = !events.isEmpty

        var chosen: [Track] = []
        if tracks.count <= limit {
            chosen = tracks
        } else {
            var picked = Set<String>()
            func add(_ t: Track) {
                if chosen.count < limit, picked.insert(t.id).inserted { chosen.append(t) }
            }
            // 1) lo que el pedido menciona (palabras de 3+ letras)
            let words = SearchEngine.normalize(prompt).split(separator: " ").map(String.init).filter { $0.count >= 3 }
            for w in words { SearchEngine.search(w, in: tracks).prefix(200).forEach(add) }
            // 2) favoritas y las que más le gustan
            tracks.filter { favorites.contains($0.id) }.forEach(add)
            tracks.filter { (sc[$0.id] ?? 0) >= 2 }.forEach(add)
            // 3) relleno aleatorio para descubrir
            tracks.shuffled().forEach(add)
        }

        var ids = Set<String>()
        var lines: [String] = []
        for t in chosen {
            ids.insert(t.id)
            var flags = ""
            let s = sc[t.id] ?? 0
            if favorites.contains(t.id) { flags += "F" }
            if s >= 2 { flags += "+" }
            if s <= -2 { flags += "S" }
            if hasHistory && stats[t.id] == nil { flags += "N" }
            lines.append([t.id, clean(t.title), clean(t.artist), clean(t.genre ?? "-"), clean(t.mood ?? "-"), flags]
                .joined(separator: " | "))
        }
        return (lines.joined(separator: "\n"), ids)
    }
}
