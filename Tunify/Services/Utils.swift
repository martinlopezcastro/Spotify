import Foundation
import SwiftUI

extension Notification.Name {
    /// Algún dato del usuario cambió (lo escucha CloudSync para subirlo a Drive).
    static let userDataChanged = Notification.Name("tunify.userDataChanged")
}

func mmss(_ seconds: Double) -> String {
    let s = Int(max(0, seconds))
    return String(format: "%d:%02d", s / 60, s % 60)
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { start in
            Array(self[start..<Swift.min(start + size, count)])
        }
    }
}

/// Almacenamiento local. Todo lo que pertenece al usuario vive en Documents/users/<id de Google>/,
/// así cada cuenta tiene su propia biblioteca, historial y descargas en el mismo teléfono.
enum Storage {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// id de Google del usuario activo (nil = sesión cerrada).
    private(set) static var currentUserID: String? = nil

    /// Cola serie para escribir en disco: evita que una escritura vieja pise a una nueva.
    static let ioQueue = DispatchQueue(label: "tunify.io", qos: .utility)

    static func activate(userID: String) {
        currentUserID = userID
        _ = userFolder
    }

    static func deactivate() {
        currentUserID = nil
    }

    static var userFolder: URL {
        let raw = currentUserID ?? "_signed_out"
        let safe = String(raw.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
        let dir = documents
            .appendingPathComponent("users", isDirectory: true)
            .appendingPathComponent(safe, isDirectory: true)
        if currentUserID != nil {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func userFile(_ name: String) -> URL {
        userFolder.appendingPathComponent(name)
    }

    static func write(_ data: Data, to url: URL) {
        ioQueue.async { try? data.write(to: url, options: .atomic) }
    }

    /// Avisa a la sincronización de que hay cambios que subir.
    static func announceChange() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: .userDataChanged, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .userDataChanged, object: nil)
            }
        }
    }
}

/// Codificador/decodificador común (fechas ISO 8601) para disco y Drive.
enum JSONCoding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard Storage.currentUserID != nil || !url.path.contains("/users/"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? encoder().encode(value) else { return }
        Storage.write(data, to: url)
    }
}

/// Semáforo asíncrono: limita cuántas descargas de imágenes/consultas corren a la vez.
actor AsyncGate {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            waiters.append(cont)
        }
    }

    func release() {
        if waiters.isEmpty {
            running = max(0, running - 1)
        } else {
            waiters.removeFirst().resume()
        }
    }
}

/// Nombres de artistas: «Tainy, Bad Bunny & Julieta Venegas» -> artista principal «Tainy».
enum ArtistNames {
    private static let protected = [
        "tyler, the creator", "earth, wind & fire", "simon & garfunkel", "hall & oates",
        "crosby, stills, nash & young", "emerson, lake & palmer", "brooks & dunn", "years & years"
    ]
    private static let separators = [",", " & ", " feat.", " feat ", " ft.", " ft ", " featuring ", " x ", " × ", " with ", " con "]

    static func primary(_ full: String) -> String {
        let text = full.trimmed
        let lower = text.lowercased()
        if protected.contains(where: { lower.hasPrefix($0) }) { return text }
        var cut = text.endIndex
        for sep in separators {
            if let r = text.range(of: sep, options: .caseInsensitive), r.lowerBound < cut, r.lowerBound > text.startIndex {
                cut = r.lowerBound
            }
        }
        let result = String(text[text.startIndex..<cut]).trimmed
        return result.isEmpty ? text : result
    }

    /// Clave para comparar nombres (sin tildes, mayúsculas ni signos).
    static func key(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }
}

/// Hoja para compartir/guardar un archivo.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
