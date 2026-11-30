import Foundation

/// Fotos de artistas. iTunes no ofrece fotos de artistas, así que se consultan en Deezer
/// (API pública, sin clave). El resultado se guarda para siempre en el teléfono.
/// Si Deezer no tiene foto, ArtistAvatar usa la portada de su álbum y, solo si tampoco existe,
/// un ícono limpio.
actor ArtistImages {
    static let shared = ArtistImages()

    private var map: [String: String]                // clave de nombre -> url ("" = no tiene foto)
    private var running: [String: Task<String?, Never>] = [:]
    private let gate = AsyncGate(limit: 3)
    private let session: URLSession

    private static var fileURL: URL { Storage.documents.appendingPathComponent("artist-images-v1.json") }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        session = URLSession(configuration: cfg)
        if let data = try? Data(contentsOf: ArtistImages.fileURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            map = decoded
        } else {
            map = [:]
        }
    }

    private struct Response: Decodable {
        struct Item: Decodable {
            let name: String?
            let picture_xl: String?
            let picture_big: String?
            let nb_fan: Int?
        }
        let data: [Item]?
    }

    /// URL de la foto del artista (nil si no existe o no hubo conexión).
    func imageURL(forArtist rawName: String) async -> URL? {
        let name = ArtistNames.primary(rawName)
        let key = ArtistNames.key(name)
        guard !key.isEmpty else { return nil }
        if let stored = map[key] { return stored.isEmpty ? nil : URL(string: stored) }
        if let task = running[key] {
            return await task.value.flatMap { URL(string: $0) }
        }
        let task = Task<String?, Never> { await self.fetch(name: name, key: key) }
        running[key] = task
        let result = await task.value
        running[key] = nil
        return result.flatMap { URL(string: $0) }
    }

    /// Cambia el tamaño pedido (…/500x500-000000-80-0-0.jpg).
    nonisolated static func sized(_ url: URL, _ pixels: Int) -> URL {
        let text = url.absoluteString.replacingOccurrences(
            of: #"\d+x\d+-"#, with: "\(pixels)x\(pixels)-", options: .regularExpression)
        return URL(string: text) ?? url
    }

    private func fetch(name: String, key: String) async -> String? {
        await gate.acquire()
        defer { Task { await gate.release() } }

        var comps = URLComponents(string: "https://api.deezer.com/search/artist")!
        comps.queryItems = [URLQueryItem(name: "q", value: name), URLQueryItem(name: "limit", value: "8")]
        guard let url = comps.url else { return nil }

        var response: Response? = nil
        for attempt in 1...2 {
            if let (data, resp) = try? await session.data(from: url),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let decoded = try? JSONDecoder().decode(Response.self, from: data) {
                response = decoded
                break
            }
            if attempt == 1 { try? await Task.sleep(nanoseconds: 700_000_000) }
        }
        guard let items = response?.data else { return nil }     // error de red: se reintentará más tarde

        // Deezer devuelve una imagen "vacía" (…/artist//…) cuando el artista no tiene foto.
        func photo(_ item: Response.Item) -> String? {
            guard let p = item.picture_xl ?? item.picture_big, !p.isEmpty, !p.contains("/artist//") else { return nil }
            return p
        }
        let withPhoto = items.filter { photo($0) != nil }
        let exact = withPhoto.first { ArtistNames.key($0.name ?? "") == key }
        let close = withPhoto
            .filter {
                let k = ArtistNames.key($0.name ?? "")
                return key.count >= 4 && (k.contains(key) || key.contains(k)) && !k.isEmpty
            }
            .max { ($0.nb_fan ?? 0) < ($1.nb_fan ?? 0) }
        let value = (exact ?? close).flatMap { photo($0) } ?? ""
        map[key] = value
        if let data = try? JSONEncoder().encode(map) { try? data.write(to: ArtistImages.fileURL, options: .atomic) }
        return value.isEmpty ? nil : value
    }
}
