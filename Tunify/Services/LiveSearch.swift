import Foundation

/// Artista encontrado en la búsqueda en tiempo real.
struct LiveArtist: Identifiable, Hashable {
    let id: String            // artistId de iTunes ("" si viene solo del catálogo)
    let name: String
    let genre: String?
    /// Una canción suya: su portada hace de foto del artista.
    var sample: Track?
}

/// Álbum de un artista.
struct LiveAlbum: Identifiable, Hashable, Codable {
    let id: String            // collectionId de iTunes
    let name: String
    let artist: String
    let cover: String?
    let year: String?
    var artistId: String? = nil

    /// Canción "de mentira" solo para poder dibujar la portada con CoverView.
    var coverTrack: Track {
        Track(id: "album-\(id)", title: name, artist: artist, album: name, file: "",
              duration: 0, cover: cover, genre: nil, mood: nil)
    }
}

struct LiveResults {
    var artists: [LiveArtist] = []
    var songs: [Track] = []
    var albums: [LiveAlbum] = []
}

struct ArtistPage {
    var artistId: String
    var name: String
    var songs: [Track]
    var albums: [LiveAlbum]
}

enum LiveSearchError: LocalizedError {
    case rateLimited
    case network

    var errorDescription: String? {
        switch self {
        case .rateLimited: return "Demasiadas búsquedas seguidas. Espera un momento."
        case .network: return "Sin conexión: se muestran solo resultados de tu catálogo."
        }
    }
}

/// Busca artistas, canciones y álbumes en tiempo real en iTunes (Apple), sin clave ni cuenta.
/// No depende de catalog.json: cualquier artista que exista en iTunes aparece con sus canciones.
/// El audio sigue saliendo de tu servidor de YouTube (se busca por «artista + título»).
actor LiveSearch {
    static let shared = LiveSearch()

    private let session: URLSession
    private var searchCache: [String: LiveResults] = [:]
    private var pageCache: [String: ArtistPage] = [:]
    private var albumCache: [String: [Track]] = [:]
    private var blockedUntil = Date.distantPast

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 10_000_000, diskCapacity: 50_000_000, directory: nil)
        session = URLSession(configuration: cfg)
    }

    // MARK: - Respuesta de iTunes

    private struct Response: Decodable {
        let results: [Item]
    }

    private struct Item: Decodable {
        let wrapperType: String?
        let kind: String?
        let trackId: Int?
        let trackName: String?
        let artistId: Int?
        let artistName: String?
        let collectionId: Int?
        let collectionName: String?
        let artworkUrl100: String?
        let previewUrl: String?
        let trackTimeMillis: Int?
        let primaryGenreName: String?
        let releaseDate: String?
        let trackNumber: Int?

        var asTrack: Track? {
            guard wrapperType == "track" || kind == "song",
                  let id = trackId, let title = trackName, !title.isEmpty else { return nil }
            return Track(id: String(id), title: title, artist: artistName ?? "",
                         album: collectionName ?? "", file: previewUrl ?? "",
                         duration: max(0, (trackTimeMillis ?? 0) / 1000),
                         cover: artworkUrl100, genre: primaryGenreName, mood: nil,
                         artistId: artistId.map { String($0) }, albumId: collectionId.map { String($0) })
        }
    }

    private func fetch(_ path: String, _ items: [URLQueryItem]) async throws -> [Item] {
        if Date() < blockedUntil { throw LiveSearchError.rateLimited }
        var comps = URLComponents(string: "https://itunes.apple.com/\(path)")!
        comps.queryItems = items + [URLQueryItem(name: "country", value: "US")]
        guard let url = comps.url else { throw LiveSearchError.network }
        guard let (data, resp) = try? await session.data(from: url) else {
            if Task.isCancelled { throw CancellationError() }
            throw LiveSearchError.network
        }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 403 || http.statusCode == 429 {
                blockedUntil = Date().addingTimeInterval(30)
                throw LiveSearchError.rateLimited
            }
            throw LiveSearchError.network
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw LiveSearchError.network
        }
        return decoded.results
    }

    /// Un solo reintento si la red falla un instante (no si iTunes limita las consultas).
    private func fetchRetrying(_ path: String, _ items: [URLQueryItem]) async throws -> [Item] {
        do {
            return try await fetch(path, items)
        } catch LiveSearchError.network {
            try await Task.sleep(nanoseconds: 600_000_000)
            return try await fetch(path, items)
        }
    }

    private static func dedupe(_ tracks: [Track]) -> [Track] {
        var seen = Set<String>()
        return tracks.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Búsqueda (canciones + artistas)

    func search(_ raw: String) async throws -> LiveResults {
        let q = raw.trimmed
        let key = SearchEngine.normalize(q)
        if let hit = searchCache[key] { return hit }

        async let songItems = self.fetchRetrying("search", [
            URLQueryItem(name: "term", value: q),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "50")
        ])
        async let albumItems = try? self.fetch("search", [
            URLQueryItem(name: "term", value: q),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "8")
        ])
        async let artistItems = try? self.fetch("search", [
            URLQueryItem(name: "term", value: q),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "musicArtist"),
            URLQueryItem(name: "limit", value: "6")
        ])

        var songs = LiveSearch.dedupe(try await songItems.compactMap { $0.asTrack })
        var artists: [LiveArtist] = []
        for item in (await artistItems) ?? [] where item.wrapperType == "artist" {
            guard let id = item.artistId, let name = item.artistName else { continue }
            let normName = SearchEngine.normalize(name)
            let sample = songs.first { SearchEngine.normalize($0.artist).contains(normName) }
            artists.append(LiveArtist(id: String(id), name: name, genre: item.primaryGenreName, sample: sample))
        }

        // Si el primer artista coincide con lo escrito, sus canciones van primero.
        if let top = artists.first {
            let wanted = SearchEngine.normalize(top.name)
            let typed = SearchEngine.normalize(q)
            if wanted == typed || wanted.hasPrefix(typed) {
                let mine = songs.filter { SearchEngine.normalize($0.artist).contains(wanted) }
                let rest = songs.filter { !SearchEngine.normalize($0.artist).contains(wanted) }
                songs = mine + rest
            }
        }

        let albums = Array(LiveSearch.makeAlbums((await albumItems) ?? []).prefix(6))
        let result = LiveResults(artists: artists, songs: songs, albums: albums)
        if searchCache.count > 60 { searchCache.removeAll() }
        searchCache[key] = result
        return result
    }

    // MARK: - Página de artista

    /// Todas las canciones y álbumes de un artista. Si no se conoce su id, se busca por nombre.
    func artistPage(id: String, name: String) async throws -> ArtistPage {
        let cacheKey = id.isEmpty ? "n:" + SearchEngine.normalize(name) : id
        if let hit = pageCache[cacheKey] { return hit }

        var artistId = id
        var artistName = name
        if artistId.isEmpty {
            let found = try await fetch("search", [
                URLQueryItem(name: "term", value: name),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "musicArtist"),
                URLQueryItem(name: "limit", value: "3")
            ])
            let artists = found.filter { $0.wrapperType == "artist" && $0.artistId != nil }
            let wanted = SearchEngine.normalize(name)
            let best = artists.first { SearchEngine.normalize($0.artistName ?? "") == wanted } ?? artists.first
            if let best = best, let bid = best.artistId {
                artistId = String(bid)
                artistName = best.artistName ?? name
            }
        }

        var songs: [Track] = []
        var albums: [LiveAlbum] = []
        if !artistId.isEmpty {
            async let songItems = try? self.fetch("lookup", [
                URLQueryItem(name: "id", value: artistId),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "100")
            ])
            async let albumItems = try? self.fetch("lookup", [
                URLQueryItem(name: "id", value: artistId),
                URLQueryItem(name: "entity", value: "album"),
                URLQueryItem(name: "limit", value: "50")
            ])
            songs = LiveSearch.dedupe(((await songItems) ?? []).compactMap { $0.asTrack })
            albums = LiveSearch.makeAlbums((await albumItems) ?? [])
        }

        // Respaldo: búsqueda de canciones por nombre de artista.
        if songs.isEmpty {
            let items = try await fetch("search", [
                URLQueryItem(name: "term", value: artistName),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "attribute", value: "artistTerm"),
                URLQueryItem(name: "limit", value: "100")
            ])
            songs = LiveSearch.dedupe(items.compactMap { $0.asTrack })
        }

        let page = ArtistPage(artistId: artistId, name: artistName, songs: songs, albums: albums)
        if pageCache.count > 30 { pageCache.removeAll() }
        pageCache[cacheKey] = page
        return page
    }

    private static func makeAlbums(_ items: [Item]) -> [LiveAlbum] {
        var seen = Set<String>()
        var result: [(date: String, album: LiveAlbum)] = []
        for item in items where item.wrapperType == "collection" {
            guard let cid = item.collectionId, let name = item.collectionName else { continue }
            let key = SearchEngine.normalize(name)
            guard seen.insert(key).inserted else { continue }
            let date = item.releaseDate ?? ""
            let year = date.count >= 4 ? String(date.prefix(4)) : nil
            result.append((date, LiveAlbum(id: String(cid), name: name, artist: item.artistName ?? "",
                                           cover: item.artworkUrl100, year: year,
                                           artistId: item.artistId.map { String($0) })))
        }
        return result.sorted { $0.date > $1.date }.map { $0.album }
    }

    // MARK: - Álbum

    func albumSongs(id: String) async throws -> [Track] {
        if let hit = albumCache[id] { return hit }
        let items = try await fetch("lookup", [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "200")
        ])
        let ordered = items
            .filter { $0.asTrack != nil }
            .sorted { ($0.trackNumber ?? 0) < ($1.trackNumber ?? 0) }
        let tracks = LiveSearch.dedupe(ordered.compactMap { $0.asTrack })
        albumCache[id] = tracks
        return tracks
    }

    // MARK: - Resolver sugerencias (Gemini) a canciones/álbumes reales

    private var nextResolveSlot = Date.distantPast
    private var artistCoverCache: [String: String] = [:]

    /// Espacia las consultas en segundo plano para no agotar el límite de iTunes.
    private func throttleResolve() async {
        let now = Date()
        let slot = max(now, nextResolveSlot)
        nextResolveSlot = slot.addingTimeInterval(0.8)
        let wait = slot.timeIntervalSince(now)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
    }

    private static func key(_ text: String) -> String { ArtistNames.key(text) }

    /// Busca «artista título» y devuelve la canción real solo si coincide de verdad.
    func resolveSong(title: String, artist: String) async -> Track? {
        await throttleResolve()
        guard let items = try? await fetch("search", [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "8")
        ]) else { return nil }
        let tracks = items.compactMap { $0.asTrack }
        let wantedTitle = LiveSearch.key(title)
        let wantedArtist = LiveSearch.key(artist)
        func score(_ t: Track) -> Int {
            let tt = LiveSearch.key(t.title)
            let aa = LiveSearch.key(t.artist)
            var s = 0
            if tt == wantedTitle { s += 4 }
            else if !tt.isEmpty, tt.contains(wantedTitle) || wantedTitle.contains(tt) { s += 2 }
            if !aa.isEmpty, aa.contains(wantedArtist) || wantedArtist.contains(aa) { s += 3 }
            if t.cover != nil { s += 1 }
            return s
        }
        guard let best = tracks.max(by: { score($0) < score($1) }), score(best) >= 5 else { return nil }
        return best
    }

    func resolveAlbum(title: String, artist: String) async -> LiveAlbum? {
        await throttleResolve()
        guard let items = try? await fetch("search", [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "6")
        ]) else { return nil }
        let albums = LiveSearch.makeAlbums(items)
        let wantedTitle = LiveSearch.key(title)
        let wantedArtist = LiveSearch.key(artist)
        func score(_ a: LiveAlbum) -> Int {
            let n = LiveSearch.key(a.name)
            let r = LiveSearch.key(a.artist)
            var s = 0
            if n == wantedTitle { s += 4 }
            else if !n.isEmpty, n.contains(wantedTitle) || wantedTitle.contains(n) { s += 2 }
            if !r.isEmpty, r.contains(wantedArtist) || wantedArtist.contains(r) { s += 3 }
            if a.cover != nil { s += 1 }
            return s
        }
        guard let best = albums.max(by: { score($0) < score($1) }), score(best) >= 5 else { return nil }
        return best
    }

    /// Portada del álbum más reciente de un artista (respaldo cuando no hay foto del artista).
    func artistCover(id: String, name: String) async -> String? {
        let cacheKey = id.isEmpty ? "n:" + LiveSearch.key(name) : id
        if let hit = artistCoverCache[cacheKey] { return hit.isEmpty ? nil : hit }
        var items: [Item] = []
        if !id.isEmpty {
            items = (try? await fetch("lookup", [
                URLQueryItem(name: "id", value: id),
                URLQueryItem(name: "entity", value: "album"),
                URLQueryItem(name: "limit", value: "5")
            ])) ?? []
        } else if !name.isEmpty {
            items = (try? await fetch("search", [
                URLQueryItem(name: "term", value: name),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "album"),
                URLQueryItem(name: "attribute", value: "artistTerm"),
                URLQueryItem(name: "limit", value: "5")
            ])) ?? []
        }
        let cover = items.first { $0.wrapperType == "collection" && $0.artworkUrl100 != nil }?.artworkUrl100
        if cover != nil || !items.isEmpty { artistCoverCache[cacheKey] = cover ?? "" }
        return cover
    }
}
