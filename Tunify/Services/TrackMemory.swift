import Foundation

extension Notification.Name {
    static let tracksRemembered = Notification.Name("tunify.tracksRemembered")
}

/// Canciones que el usuario usó (reproducidas, favoritas, en listas, descargadas...).
/// No hay catálogo precargado: todo sale de la búsqueda en vivo y se recuerda por usuario.
enum TrackMemory {
    private static let lock = NSLock()
    private static var items: [String: Track] = [:]

    private static var fileURL: URL { Storage.userFile("remembered-tracks.json") }

    /// Carga las canciones del usuario activo (vacío si no hay sesión).
    static func load() {
        let list = JSONCoding.load([Track].self, from: fileURL) ?? []
        lock.lock()
        items = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        lock.unlock()
        announce()
    }

    static func replaceAll(_ list: [Track]) {
        lock.lock()
        items = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        lock.unlock()
        saveLocal()
        announce()
    }

    /// Une las canciones de la nube con las locales (las nuevas completan, no pisan).
    static func merge(_ list: [Track]) {
        lock.lock()
        for t in list where items[t.id] == nil { items[t.id] = t }
        lock.unlock()
        saveLocal()
        announce()
    }

    static var all: [Track] {
        lock.lock()
        defer { lock.unlock() }
        return Array(items.values)
    }

    static func track(id: String) -> Track? {
        lock.lock()
        defer { lock.unlock() }
        return items[id]
    }

    static func remember(_ track: Track) {
        guard Storage.currentUserID != nil else { return }
        lock.lock()
        let isNew = items[track.id] == nil
        if isNew { items[track.id] = track }
        lock.unlock()
        guard isNew else { return }
        saveLocal()
        announce()
        Storage.announceChange()
    }

    private static func announce() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .tracksRemembered, object: nil)
        }
    }

    private static func saveLocal() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(all, to: fileURL)
    }
}
