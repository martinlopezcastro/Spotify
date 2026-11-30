import SwiftUI
import UIKit

/// Portadas. Orden de intentos:
///  1) la URL que trae la canción (campo "cover" o artworkUrl de iTunes), con el tamaño justo;
///  2) si esa imagen ya no existe o falla, se pide a iTunes la portada vigente POR ID de canción
///     (muchas canciones juntas en una sola consulta, sin límite práctico);
///  3) si el id no es de iTunes, búsqueda por «artista + título»;
///  4) degradado de respaldo.
/// Todo se guarda en memoria y en disco: la segunda vez es instantáneo y funciona sin internet.
actor CoverArt {
    static let shared = CoverArt()

    nonisolated let memory = NSCache<NSString, UIImage>()
    private var fresh: [String: String]            // id de iTunes -> artworkUrl100 vigente ("" = no existe)
    private var lookups: [String: String]          // respaldo por nombre -> url base ("" = no se encontró)
    private var pending: [String: Task<String?, Never>] = [:]
    private var imageTasks: [String: Task<LoadResult, Never>] = [:]
    private var colors: [String: UIColor] = [:]
    private var missing = Set<String>()            // URLs que respondieron 404/403 (no se reintentan)
    private var nextSlot = Date()
    private let session: URLSession
    /// Máximo de descargas de imágenes a la vez. Antes, una fila con cientos de portadas lanzaba
    /// todas juntas, las últimas caducaban en la cola de URLSession y quedaban sin imagen para siempre.
    private let gate = AsyncGate(limit: 6)

    // Consultas por lote
    private var batchQueue: [String] = []
    private var batchTask: Task<Void, Never>?
    private var waiters: [String: [CheckedContinuation<String?, Never>]] = [:]

    private enum LoadResult {
        case image(UIImage)
        case missing
        case offline
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 20_000_000, diskCapacity: 300_000_000, directory: nil)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 20
        cfg.httpMaximumConnectionsPerHost = 10
        session = URLSession(configuration: cfg)
        fresh = CoverArt.loadMap(CoverArt.freshFile)
        lookups = CoverArt.loadMap(CoverArt.lookupsFile)
        memory.countLimit = 500
    }

    // MARK: - API

    nonisolated static func memoryKey(_ track: Track, _ pixels: Int) -> NSString {
        "\(track.id)#\(pixels)" as NSString
    }

    func image(for track: Track, pixels: Int) async -> UIImage? {
        let key = CoverArt.memoryKey(track, pixels)
        if let hit = memory.object(forKey: key) { return hit }

        // 1) la portada que trae la canción
        if let url = track.coverURL(pixels: pixels), !missing.contains(url.absoluteString) {
            switch await fetchImage(url) {
            case .image(let img):
                memory.setObject(img, forKey: key)
                return img
            case .missing:
                missing.insert(url.absoluteString)
            case .offline:
                return nil
            }
        }

        // 2) y 3) portada vigente por id o por nombre
        guard let base = await freshBase(for: track),
              let url = CoverArt.sized(base, pixels) else { return nil }
        if case .image(let img) = await fetchImage(url) {
            memory.setObject(img, forKey: key)
            return img
        }
        return nil
    }

    /// Imagen suelta por URL (fotos de artistas, etc.) con la misma caché y los mismos reintentos.
    func image(url: URL, pixels: Int) async -> UIImage? {
        let key = CoverArt.urlKey(url, pixels)
        if let hit = memory.object(forKey: key) { return hit }
        guard !missing.contains(url.absoluteString) else { return nil }
        switch await fetchImage(url) {
        case .image(let img):
            memory.setObject(img, forKey: key)
            return img
        case .missing:
            missing.insert(url.absoluteString)
            return nil
        case .offline:
            return nil
        }
    }

    nonisolated func cachedImage(url: URL, pixels: Int) -> UIImage? {
        memory.object(forKey: CoverArt.urlKey(url, pixels))
    }

    nonisolated static func urlKey(_ url: URL, _ pixels: Int) -> NSString {
        "u:\(url.absoluteString)#\(pixels)" as NSString
    }

    /// Para CoverView: devuelve al instante la portada si ya está en memoria (sin parpadeo).
    nonisolated func cached(for track: Track, pixels: Int) -> UIImage? {
        memory.object(forKey: CoverArt.memoryKey(track, pixels))
    }

    /// Color dominante (oscurecido) de la portada, para el fondo del reproductor.
    func dominantColor(for track: Track) async -> UIColor? {
        if let c = colors[track.id] { return c }
        guard let img = await image(for: track, pixels: 200),
              let c = img.averageColor?.darkened() else { return nil }
        colors[track.id] = c
        return c
    }

    // MARK: - Descarga de imágenes

    private func fetchImage(_ url: URL) async -> LoadResult {
        let key = url.absoluteString
        if let running = imageTasks[key] { return await running.value }   // varias filas, un solo pedido
        let task = Task<LoadResult, Never> { await self.load(url) }
        imageTasks[key] = task
        let result = await task.value
        imageTasks[key] = nil
        return result
    }

    /// Disco primero (instantáneo, funciona sin internet); si no está, red con límite de
    /// concurrencia y hasta 3 intentos si la conexión falla un momento.
    private func load(_ url: URL) async -> LoadResult {
        if let data = CoverArt.readDisk(url), let img = await CoverArt.decode(data) { return .image(img) }
        await gate.acquire()
        defer { Task { await gate.release() } }

        var attempt = 0
        while true {
            attempt += 1
            do {
                let (data, resp) = try await session.data(from: url)
                if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    if http.statusCode == 429 || http.statusCode >= 500, attempt < 3 {
                        try? await Task.sleep(nanoseconds: UInt64(attempt) * 800_000_000)
                        continue
                    }
                    return .missing
                }
                guard let img = await CoverArt.decode(data) else { return .missing }
                CoverArt.writeDisk(data, for: url)
                return .image(img)
            } catch {
                let code = (error as? URLError)?.code
                if code == .notConnectedToInternet || code == .cancelled || attempt >= 3 { return .offline }
                try? await Task.sleep(nanoseconds: UInt64(attempt) * 800_000_000)
            }
        }
    }

    /// Decodifica fuera del hilo principal para que el scroll no se trabe.
    private static func decode(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let img = UIImage(data: data) else { return nil }
            return img.preparingForDisplay() ?? img
        }.value
    }

    /// Cambia el tamaño pedido en una URL de iTunes (…/600x600bb.jpg).
    static func sized(_ base: String, _ pixels: Int) -> URL? {
        let sized = base.replacingOccurrences(of: #"\d+x\d+bb"#, with: "\(pixels)x\(pixels)bb",
                                              options: .regularExpression)
        return URL(string: sized)
    }

    // MARK: - Portada vigente (por id o por nombre)

    private func freshBase(for track: Track) async -> String? {
        if track.id.hasPrefix("album-") {
            return await lookupByID(String(track.id.dropFirst(6)))
        }
        if !track.id.isEmpty, track.id.allSatisfy({ $0.isNumber }) {
            if let base = await lookupByID(track.id) { return base }
        }
        // La canción no trae portada propia: se usa la del álbum.
        if let albumId = track.albumId, !albumId.isEmpty, let base = await lookupByID(albumId) { return base }
        let enabled = UserDefaults.standard.object(forKey: "autoCovers") as? Bool ?? true
        guard enabled else { return nil }
        return await lookupByName(track)
    }

    private func lookupByID(_ id: String) async -> String? {
        if let stored = fresh[id] { return stored.isEmpty ? nil : stored }
        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            waiters[id, default: []].append(cont)
            if !batchQueue.contains(id) { batchQueue.append(id) }
            if batchTask == nil {
                batchTask = Task { await self.runBatch() }
            }
        }
    }

    /// Junta los pedidos de la pantalla y los manda de a 150 en una sola consulta.
    private func runBatch() async {
        try? await Task.sleep(nanoseconds: 300_000_000)
        while !batchQueue.isEmpty {
            let count = min(150, batchQueue.count)
            let ids = Array(batchQueue.prefix(count))
            batchQueue.removeFirst(count)
            let found = await fetchBatch(ids)
            for id in ids {
                var result: String? = nil
                if let map = found {
                    let value = map[id] ?? ""
                    fresh[id] = value
                    result = value.isEmpty ? nil : value
                }
                for cont in waiters.removeValue(forKey: id) ?? [] { cont.resume(returning: result) }
            }
            if found != nil { saveMap(fresh, to: CoverArt.freshFile) }
        }
        batchTask = nil
    }

    private struct LookupResponse: Decodable {
        struct Item: Decodable {
            let trackId: Int?
            let collectionId: Int?
            let artworkUrl100: String?
        }
        let results: [Item]
    }

    /// nil = error de red (se reintentará); si no, id -> url de la portada.
    private func fetchBatch(_ ids: [String]) async -> [String: String]? {
        var comps = URLComponents(string: "https://itunes.apple.com/lookup")!
        comps.queryItems = [URLQueryItem(name: "id", value: ids.joined(separator: ","))]
        guard let url = comps.url,
              let (data, resp) = try? await session.data(from: url) else { return nil }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        guard let decoded = try? JSONDecoder().decode(LookupResponse.self, from: data) else { return nil }
        var map: [String: String] = [:]
        for item in decoded.results {
            if let id = item.trackId ?? item.collectionId, let art = item.artworkUrl100 { map[String(id)] = art }
        }
        return map
    }

    // MARK: - Respaldo por nombre (ids que no son de iTunes)

    private static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .filter { $0.isLetter || $0.isNumber }
    }

    private func lookupByName(_ track: Track) async -> String? {
        let key = CoverArt.norm(track.artist + track.title)
        if let stored = lookups[key] { return stored.isEmpty ? nil : stored }
        if let existing = pending[key] { return await existing.value }
        let task = Task<String?, Never> { await self.fetchByName(track, key: key) }
        pending[key] = task
        let result = await task.value
        pending[key] = nil
        return result
    }

    private struct SearchResponse: Decodable {
        struct Item: Decodable {
            let trackName: String?
            let artworkUrl100: String?
        }
        let results: [Item]
    }

    private func fetchByName(_ track: Track, key: String) async -> String? {
        // iTunes permite pocas consultas por minuto: se espacian y se guardan para siempre.
        let now = Date()
        let slot = max(now, nextSlot)
        if slot.timeIntervalSince(now) > 45 { return nil }
        nextSlot = slot.addingTimeInterval(3.2)
        let wait = slot.timeIntervalSince(now)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }

        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: "\(track.artist) \(track.title)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let url = comps.url,
              let (data, resp) = try? await session.data(from: url) else { return nil }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 403 || http.statusCode == 429 {
                nextSlot = Date().addingTimeInterval(60)
            }
            return nil
        }
        guard let decoded = try? JSONDecoder().decode(SearchResponse.self, from: data) else { return nil }

        let wanted = CoverArt.norm(track.title)
        let withArt = decoded.results.filter { $0.artworkUrl100 != nil }
        let exact = withArt.first { CoverArt.norm($0.trackName ?? "") == wanted }
        let partial = withArt.first {
            let found = CoverArt.norm($0.trackName ?? "")
            return !found.isEmpty && !wanted.isEmpty && (found.hasPrefix(wanted) || wanted.hasPrefix(found))
        }
        let value = (exact ?? partial)?.artworkUrl100 ?? ""
        lookups[key] = value
        saveMap(lookups, to: CoverArt.lookupsFile)
        return value
    }

    // MARK: - Caché en disco

    private static var diskFolder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func diskFile(_ url: URL) -> URL {
        var h: UInt64 = 5381                        // hash estable entre ejecuciones (hashValue no lo es)
        for b in url.absoluteString.utf8 { h = (h &* 33) &+ UInt64(b) }
        return diskFolder.appendingPathComponent(String(h, radix: 16) + ".img")
    }

    private static func readDisk(_ url: URL) -> Data? {
        try? Data(contentsOf: diskFile(url))
    }

    private static func writeDisk(_ data: Data, for url: URL) {
        try? data.write(to: diskFile(url), options: .atomic)
    }

    // MARK: - Persistencia de los mapas

    private static var freshFile: URL { Storage.documents.appendingPathComponent("cover-fresh-v1.json") }
    private static var lookupsFile: URL { Storage.documents.appendingPathComponent("cover-lookups-v3.json") }

    private static func loadMap(_ url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return decoded
    }

    private func saveMap(_ map: [String: String], to url: URL) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

extension UIImage {
    /// Color promedio de la imagen (se reduce a 1×1 píxel).
    var averageColor: UIColor? {
        guard let cg = cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let ok: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard ok else { return nil }
        return UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255,
                       blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}

extension UIColor {
    /// Versión más oscura (para que el texto blanco se lea bien encima).
    func darkened(maxBrightness: CGFloat = 0.5) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s, brightness: min(b, maxBrightness), alpha: 1)
    }
}
