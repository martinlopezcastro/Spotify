import Foundation

/// Descargas para escuchar sin internet. Los archivos viven en Documents/offline
/// (excluidos de las copias de iCloud). El reproductor usa el archivo local si existe.
final class OfflineStore: ObservableObject {
    @Published private(set) var downloadedNames: Set<String> = []
    @Published private(set) var inProgress: Set<String> = []
    @Published var status: String? = nil
    @Published var isBatching = false

    static var folder: URL {
        Storage.documents.appendingPathComponent("offline", isDirectory: true)
    }

    static func fileName(for track: Track) -> String {
        let safeId = String(track.id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
        let ext = (track.file as NSString).pathExtension
        return safeId + "." + (ext.isEmpty ? "mp3" : ext.lowercased())
    }

    /// Archivo local de la canción, si ya está descargada.
    static func localURL(for track: Track) -> URL? {
        let url = folder.appendingPathComponent(fileName(for: track))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    init() {
        try? FileManager.default.createDirectory(at: OfflineStore.folder, withIntermediateDirectories: true)
        scan()
    }

    func isDownloaded(_ track: Track) -> Bool {
        downloadedNames.contains(OfflineStore.fileName(for: track))
    }

    func isDownloading(_ track: Track) -> Bool {
        inProgress.contains(track.id)
    }

    private func scan() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: OfflineStore.folder.path)) ?? []
        downloadedNames = Set(names.filter { !$0.hasPrefix(".") })
    }

    /// Espacio usado por las descargas, en texto legible.
    var sizeText: String {
        let urls = (try? FileManager.default.contentsOfDirectory(at: OfflineStore.folder,
                                                                 includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let total = urls.reduce(Int64(0)) { sum, url in
            sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    // MARK: - Descargar

    @MainActor
    @discardableResult
    func download(_ track: Track, base: String) async -> Bool {
        if isDownloaded(track) { return true }
        guard !inProgress.contains(track.id) else { return false }
        guard base.hasPrefix("http"), !base.contains("TU-DOMINIO"),
              let remote = track.streamURL(base: base) else {
            status = "Configura primero tu catálogo en la nube (Ajustes)."
            return false
        }

        inProgress.insert(track.id)
        defer { inProgress.remove(track.id) }

        do {
            let (temp, response) = try await URLSession.shared.download(from: remote)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                status = "No se pudo descargar «\(track.title)» (código \(http.statusCode))."
                return false
            }
            let name = OfflineStore.fileName(for: track)
            var dest = OfflineStore.folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: temp, to: dest)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dest.setResourceValues(values)
            downloadedNames.insert(name)
            return true
        } catch {
            status = "No se pudo descargar «\(track.title)»: \(error.localizedDescription)"
            return false
        }
    }

    /// Descarga varias canciones una tras otra. Se detiene si una falla (probablemente sin internet).
    @MainActor
    func download(_ tracks: [Track], base: String) async {
        guard !isBatching else { return }
        let pending = tracks.filter { !isDownloaded($0) }
        guard !pending.isEmpty else { status = "Todo eso ya está descargado."; return }

        isBatching = true
        defer { isBatching = false }
        status = nil

        for (index, track) in pending.enumerated() {
            let progress = "Descargando \(index + 1)/\(pending.count)…"
            status = progress
            if await download(track, base: base) == false {
                let reason = (status == progress) ? "" : " \(status ?? "")"
                status = "Se detuvo en \(index)/\(pending.count).\(reason)"
                return
            }
        }
        status = "Listo: \(pending.count) canciones descargadas."
    }

    // MARK: - Borrar

    func remove(_ track: Track) {
        let name = OfflineStore.fileName(for: track)
        try? FileManager.default.removeItem(at: OfflineStore.folder.appendingPathComponent(name))
        downloadedNames.remove(name)
    }

    func removeAll() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: OfflineStore.folder,
                                                                 includingPropertiesForKeys: nil)) ?? []
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
        downloadedNames = []
        status = nil
    }
}
