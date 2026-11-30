import Foundation

/// Buscador local: ignora mayúsculas y tildes; todas las palabras deben coincidir.
enum SearchEngine {
    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    static func search(_ query: String, in tracks: [Track]) -> [Track] {
        let tokens = normalize(query)
            .split(separator: " ")
            .map { String($0) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }

        var scored: [(track: Track, score: Int)] = []
        for track in tracks {
            let title = normalize(track.title)
            let artist = normalize(track.artist)
            let album = normalize(track.album)
            let extra = normalize([track.genre ?? "", track.mood ?? ""].joined(separator: " "))

            var total = 0
            var matchedAll = true
            for token in tokens {
                var best = 0
                if title.hasPrefix(token) { best = max(best, 6) }
                else if title.contains(token) { best = max(best, 4) }
                if artist.hasPrefix(token) { best = max(best, 5) }
                else if artist.contains(token) { best = max(best, 3) }
                if album.contains(token) { best = max(best, 2) }
                if extra.contains(token) { best = max(best, 1) }
                if best == 0 { matchedAll = false; break }
                total += best
            }
            if matchedAll { scored.append((track: track, score: total)) }
        }
        return scored.sorted { $0.score > $1.score }.map { $0.track }
    }
}
