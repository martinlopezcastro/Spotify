import Foundation

/// Conexión con el servidor de audio (tools/servidor_youtube.py).
enum StreamServer {
    static let urlKey = "serverURL"
    static let tokenKey = "serverToken"

    static var baseURL: URL? {
        let raw = (UserDefaults.standard.string(forKey: urlKey) ?? "").trimmed
        guard raw.hasPrefix("http"), let url = URL(string: raw) else { return nil }
        return url
    }

    static var isConfigured: Bool { baseURL != nil }

    private static var token: String {
        (UserDefaults.standard.string(forKey: tokenKey) ?? "").trimmed
    }

    static func request(for track: Track) -> URLRequest? {
        guard let base = baseURL else { return nil }
        let safeId = track.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? track.id
        guard var comps = URLComponents(url: base.appendingPathComponent("audio/\(safeId)"),
                                        resolvingAgainstBaseURL: false) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "title", value: track.title),
            URLQueryItem(name: "artist", value: track.artist),
            URLQueryItem(name: "duration", value: String(track.duration))
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 150          // el servidor busca y descarga de YouTube antes de responder
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "X-Token") }
        return req
    }

    /// Pide la canción al servidor y devuelve el archivo temporal descargado (m4a).
    static func downloadTemp(_ track: Track) async throws -> URL {
        guard let req = request(for: track) else { throw StreamError.noServer }
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = (try? Data(contentsOf: tmp)) ?? Data()
            try? FileManager.default.removeItem(at: tmp)
            throw StreamError.server(http.statusCode, detail(from: body))
        }
        return tmp
    }

    /// Pide al servidor que borre YA su copia de una canción que dejó de sonar (no espera respuesta).
    static func forget(_ track: Track) {
        guard let base = baseURL else { return }
        let safeId = track.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? track.id
        var req = URLRequest(url: base.appendingPathComponent("audio/\(safeId)"))
        req.httpMethod = "DELETE"
        req.timeoutInterval = 10
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "X-Token") }
        Task.detached(priority: .utility) {
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    private static func detail(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let d = obj["detail"] as? String { return d }
        return ""
    }

    /// Texto para el botón "Probar conexión" de Ajustes.
    static func ping() async -> String {
        guard let base = baseURL else { return "Pega primero la URL del servidor." }
        var req = URLRequest(url: base.appendingPathComponent("health"))
        req.timeoutInterval = 10
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "X-Token") }
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return "Respuesta no válida." }
            switch http.statusCode {
            case 200: return "Conectado."
            case 401: return "El servidor respondió, pero la clave no coincide."
            default: return "El servidor respondió con el código \(http.statusCode)."
            }
        } catch {
            return "No se pudo conectar: \(error.localizedDescription)"
        }
    }
}

enum StreamError: LocalizedError {
    case noServer
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .noServer:
            return "Configura el servidor de música en Ajustes."
        case .server(let code, let detail):
            return detail.isEmpty ? "El servidor respondió con el código \(code)." : detail
        }
    }
}

/// Canciones que el reproductor baja del servidor justo antes de sonar.
/// Viven en la carpeta temporal y se borran en cuanto dejan de hacer falta.
actor StreamCache {
    static let shared = StreamCache()
    private var inflight: [String: Task<URL, Error>] = [:]

    /// Nombres de archivo que todavía hacen falta (la que suena y la siguiente). Todo lo demás se borra
    /// al instante, incluso si su descarga termina después de haber cambiado de canción.
    private static let lock = NSLock()
    private static var wanted = Set<String>()

    private static func isWanted(_ name: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return wanted.contains(name)
    }

    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("stream", isDirectory: true)
    }

    static func fileURL(for track: Track) -> URL {
        let safeId = String(track.id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
        return folder.appendingPathComponent(safeId + ".m4a")
    }

    /// Borra todo lo descargado salvo las canciones indicadas (la actual y la siguiente).
    static func purge(keeping keep: [Track] = []) {
        let keepNames = Set(keep.map { fileURL(for: $0).lastPathComponent })
        lock.lock()
        wanted = keepNames
        lock.unlock()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where !keepNames.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    func fetch(_ track: Track) async throws -> URL {
        let dest = StreamCache.fileURL(for: track)
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        if let running = inflight[track.id] { return try await running.value }

        let task = Task<URL, Error> {
            try? FileManager.default.createDirectory(at: StreamCache.folder, withIntermediateDirectories: true)
            let tmp = try await StreamServer.downloadTemp(track)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            // Si mientras bajaba ya cambiaste de canción, este archivo sobra: se borra en el acto.
            if !StreamCache.isWanted(dest.lastPathComponent) {
                try? FileManager.default.removeItem(at: dest)
                throw CancellationError()
            }
            return dest
        }
        inflight[track.id] = task
        defer { inflight[track.id] = nil }
        return try await task.value
    }
}
