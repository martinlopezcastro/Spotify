import Foundation

enum DriveError: LocalizedError {
    case unauthorized
    case api(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Google no aceptó la sesión. Cierra sesión y vuelve a entrar."
        case .api(let status, let message):
            if status == 403 {
                return "Drive rechazó la petición (403). Revisa que la API de Google Drive esté activada y que concediste el permiso. \(message)"
            }
            return "Error \(status) de Drive: \(message)"
        case .badResponse:
            return "Drive respondió algo que no se entiende."
        }
    }
}

struct DriveFile {
    var id: String
    var modifiedTime: String
}

/// Cliente mínimo de la API REST de Google Drive v3 sobre la carpeta oculta appDataFolder.
/// Cada usuario tiene allí su propio archivo JSON (tunify-userdata.json); nadie más lo ve,
/// ni siquiera el propio usuario desde la interfaz de Drive.
struct DriveClient {
    static let fileName = "tunify-userdata.json"
    let token: String

    private func request(_ url: URL, method: String = "GET", contentType: String? = nil, body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let contentType = contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        req.httpBody = body
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw DriveError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw DriveError.unauthorized }
            var message = ""
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? [String: Any], let m = err["message"] as? String { message = m }
            throw DriveError.api(http.statusCode, message)
        }
        return data
    }

    private func parseFile(_ data: Data) throws -> DriveFile {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = obj["id"] as? String else { throw DriveError.badResponse }
        return DriveFile(id: id, modifiedTime: obj["modifiedTime"] as? String ?? "")
    }

    /// Busca el archivo del usuario dentro de appDataFolder (nil si es una cuenta nueva).
    func find() async throws -> DriveFile? {
        var comps = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        comps.queryItems = [
            URLQueryItem(name: "spaces", value: "appDataFolder"),
            URLQueryItem(name: "q", value: "name = '\(DriveClient.fileName)' and trashed = false"),
            URLQueryItem(name: "fields", value: "files(id,modifiedTime)"),
            URLQueryItem(name: "orderBy", value: "modifiedTime desc"),
            URLQueryItem(name: "pageSize", value: "5")
        ]
        let data = try await send(request(comps.url!))
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = obj["files"] as? [[String: Any]],
              let first = files.first, let id = first["id"] as? String else { return nil }
        return DriveFile(id: id, modifiedTime: first["modifiedTime"] as? String ?? "")
    }

    func download(id: String) async throws -> Data {
        var comps = URLComponents(string: "https://www.googleapis.com/drive/v3/files/\(id)")!
        comps.queryItems = [URLQueryItem(name: "alt", value: "media")]
        return try await send(request(comps.url!))
    }

    /// Crea el archivo (si no existe) o lo sobrescribe.
    func upload(_ json: Data, existingID: String?) async throws -> DriveFile {
        if let id = existingID {
            var comps = URLComponents(string: "https://www.googleapis.com/upload/drive/v3/files/\(id)")!
            comps.queryItems = [URLQueryItem(name: "uploadType", value: "media"),
                                URLQueryItem(name: "fields", value: "id,modifiedTime")]
            return try parseFile(try await send(request(comps.url!, method: "PATCH",
                                                        contentType: "application/json", body: json)))
        }
        let boundary = "tunify-" + UUID().uuidString
        let meta = #"{"name":"\#(DriveClient.fileName)","parents":["appDataFolder"]}"#
        var body = Data()
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(meta)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\nContent-Type: application/json\r\n\r\n".data(using: .utf8)!)
        body.append(json)
        body.append("\r\n--\(boundary)--".data(using: .utf8)!)
        var comps = URLComponents(string: "https://www.googleapis.com/upload/drive/v3/files")!
        comps.queryItems = [URLQueryItem(name: "uploadType", value: "multipart"),
                            URLQueryItem(name: "fields", value: "id,modifiedTime")]
        return try parseFile(try await send(request(comps.url!, method: "POST",
                                                    contentType: "multipart/related; boundary=\(boundary)", body: body)))
    }
}
