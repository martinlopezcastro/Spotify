import Foundation

final class CatalogStore: ObservableObject {
    @Published private(set) var catalog: Catalog {
        didSet {
            CatalogStore.currentBaseURL = catalog.baseURL
            rebuildTracks()
        }
    }
    /// Etiquetas de IA guardadas en el teléfono (id de canción -> género/ánimo).
    @Published private(set) var overrides: [String: TagOverride] {
        didSet { rebuildTracks() }
    }
    /// Canciones del catálogo con las etiquetas de IA ya aplicadas.
    @Published private(set) var tracks: [Track] = []
    @Published var isRefreshing = false
    @Published var statusMessage: String? = nil

    static let urlKey = "catalogURL"
    /// Copia global de la baseURL actual (la usan las portadas).
    static var currentBaseURL: String = ""

    var untaggedCount: Int { tracks.filter { ($0.mood ?? "").isEmpty }.count }
    var hasOverrides: Bool { !overrides.isEmpty }
    var genres: [String] { unique(tracks.compactMap { $0.genre }.filter { !$0.isEmpty }) }
    var moods: [String] { unique(tracks.compactMap { $0.mood }.filter { !$0.isEmpty }) }

    init() {
        let initial = CatalogStore.loadCached() ?? CatalogStore.loadBundled()
        let tags = CatalogStore.loadOverrides()
        catalog = initial
        overrides = tags
        CatalogStore.currentBaseURL = initial.baseURL
        tracks = CatalogStore.apply(tags, to: initial.tracks)
    }

    private static func apply(_ tags: [String: TagOverride], to list: [Track]) -> [Track] {
        guard !tags.isEmpty else { return list }
        return list.map { track in
            if let tag = tags[track.id] { return track.filling(tag) }
            return track
        }
    }

    private func rebuildTracks() {
        tracks = CatalogStore.apply(overrides, to: catalog.tracks)
    }

    // MARK: - Etiquetas de IA

    private static var overridesURL: URL {
        Storage.documents.appendingPathComponent("tag-overrides.json")
    }

    private static func loadOverrides() -> [String: TagOverride] {
        guard let data = try? Data(contentsOf: overridesURL),
              let decoded = try? JSONDecoder().decode([String: TagOverride].self, from: data) else { return [:] }
        return decoded
    }

    private func saveOverrides() {
        guard let data = try? JSONEncoder().encode(overrides) else { return }
        let url = CatalogStore.overridesURL
        DispatchQueue.global(qos: .utility).async {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Añade etiquetas nuevas (las nuevas reemplazan a las anteriores de la misma canción).
    func addTags(_ new: [String: TagOverride]) {
        guard !new.isEmpty else { return }
        var merged = overrides
        for (id, tag) in new { merged[id] = tag }
        overrides = merged
        saveOverrides()
    }

    /// Une etiquetas de una copia de seguridad sin pisar las que ya existen.
    func mergeTags(_ other: [String: TagOverride]) {
        var merged = overrides
        for (id, tag) in other where merged[id] == nil { merged[id] = tag }
        overrides = merged
        saveOverrides()
    }

    func clearTags() {
        overrides = [:]
        saveOverrides()
    }

    private func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    // MARK: - Carga

    private static var cacheURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("catalog-cache.json")
    }

    private static func loadCached() -> Catalog? {
        guard let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode(Catalog.self, from: data),
              !decoded.tracks.isEmpty else { return nil }
        return decoded
    }

    /// Catálogo de ejemplo incluido en la app (se usa hasta que haya uno remoto).
    private static func loadBundled() -> Catalog {
        if let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(Catalog.self, from: data) {
            return decoded
        }
        return Catalog(version: 0, baseURL: "", tracks: [])
    }

    // MARK: - Actualización desde la nube

    @MainActor
    func refresh(silent: Bool = false) async {
        let raw = (UserDefaults.standard.string(forKey: CatalogStore.urlKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.hasPrefix("http"), let url = URL(string: raw) else {
            if !silent { statusMessage = "Pega primero la URL de tu catalog.json." }
            return
        }

        isRefreshing = true
        statusMessage = nil
        defer { isRefreshing = false }

        do {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                if !silent { statusMessage = "El servidor respondió con el código \(http.statusCode)." }
                return
            }
            let decoded = try JSONDecoder().decode(Catalog.self, from: data)
            catalog = decoded
            try? data.write(to: CatalogStore.cacheURL, options: .atomic)
            if !silent { statusMessage = "Catálogo actualizado: \(decoded.tracks.count) canciones." }
        } catch {
            if !silent { statusMessage = "No se pudo actualizar: \(error.localizedDescription)" }
        }
    }
}
