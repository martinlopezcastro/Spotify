import Foundation
import UIKit

/// Todo lo del usuario en un solo documento JSON (se guarda en su Google Drive).
struct UserCloudData: Codable {
    var version: Int = 2
    var updatedAt: Date
    var favorites: [String] = []
    var playlists: [Playlist] = []
    var history: [PlayEvent] = []
    var tracks: [Track] = []
    var library: UserLibrary.Disk = UserLibrary.Disk()
    var downloads: [String] = []
    var behavior: BehaviorLog = BehaviorLog()
    var recommendations: RecommendationCache? = nil

    init(updatedAt: Date) { self.updatedAt = updatedAt }

    // Decodificación tolerante: si faltan campos (versiones futuras/antiguas) se usan valores vacíos.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 2
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 0)
        favorites = (try? c.decode([String].self, forKey: .favorites)) ?? []
        playlists = (try? c.decode([Playlist].self, forKey: .playlists)) ?? []
        history = (try? c.decode([PlayEvent].self, forKey: .history)) ?? []
        tracks = (try? c.decode([Track].self, forKey: .tracks)) ?? []
        library = (try? c.decode(UserLibrary.Disk.self, forKey: .library)) ?? UserLibrary.Disk()
        downloads = (try? c.decode([String].self, forKey: .downloads)) ?? []
        behavior = (try? c.decode(BehaviorLog.self, forKey: .behavior)) ?? BehaviorLog()
        recommendations = try? c.decode(RecommendationCache.self, forKey: .recommendations)
    }
}

enum CloudError: LocalizedError {
    case driveNotGranted
    var errorDescription: String? {
        "Falta el permiso de Google Drive. Concédelo desde Ajustes > Cuenta."
    }
}

private struct SyncState: Codable {
    var fileID: String? = nil
    var remoteModified: String? = nil
    var dirty = false
    var localChangedAt = Date(timeIntervalSince1970: 0)
}

/// Sincroniza el estado del usuario con Google Drive (appDataFolder).
/// - Al iniciar sesión baja lo que haya en Drive (cuenta nueva = nada: arranca desde cero).
/// - Cada cambio se sube a los pocos segundos y al pasar a segundo plano.
/// - Regla de conflicto: gana lo último que se escribió (documento completo).
final class CloudSync: ObservableObject {
    @Published private(set) var isLoadingInitial = true
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSync: Date? = nil
    @Published private(set) var errorMessage: String? = nil

    private weak var account: AccountManager?
    private var favorites: FavoritesStore?
    private var history: HistoryStore?
    private var playlists: PlaylistStore?
    private var library: UserLibrary?
    private var behavior: BehaviorStore?
    private var recs: RecommendationService?
    private var offline: OfflineStore?

    private var state = SyncState()
    private var suppress = false
    private var observer: NSObjectProtocol?
    private var debounce: Task<Void, Never>?
    private var activeUser: String? = nil

    private static var stateURL: URL { Storage.userFile("sync-state.json") }

    init() {}

    func attach(account: AccountManager, favorites: FavoritesStore, history: HistoryStore,
                playlists: PlaylistStore, library: UserLibrary, behavior: BehaviorStore,
                recs: RecommendationService, offline: OfflineStore) {
        self.account = account
        self.favorites = favorites
        self.history = history
        self.playlists = playlists
        self.library = library
        self.behavior = behavior
        self.recs = recs
        self.offline = offline
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: .userDataChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.markDirty() }
    }

    // MARK: - Cambio de usuario

    /// Se llama cuando cambia la cuenta (nil = sesión cerrada).
    @MainActor
    func switchUser(_ profile: UserProfile?) async {
        debounce?.cancel()
        guard let profile = profile else {
            suppress = true
            Storage.deactivate()
            activeUser = nil
            loadLocal()          // sin usuario: todos los stores quedan vacíos
            suppress = false
            state = SyncState()
            isLoadingInitial = false
            return
        }
        if activeUser == profile.id { return }
        isLoadingInitial = true
        errorMessage = nil
        suppress = true
        Storage.activate(userID: profile.id)
        activeUser = profile.id
        state = JSONCoding.load(SyncState.self, from: CloudSync.stateURL) ?? SyncState()
        loadLocal()
        suppress = false
        await pull()
        isLoadingInitial = false
        if state.dirty { schedulePush(after: 1) }
    }

    private func loadLocal() {
        TrackMemory.load()
        favorites?.reload()
        history?.reload()
        playlists?.reload()
        library?.reload()
        behavior?.reload()
        recs?.reload()
        offline?.reload()
    }

    // MARK: - Cambios locales

    private func markDirty() {
        guard !suppress, activeUser != nil else { return }
        state.dirty = true
        state.localChangedAt = Date()
        saveState()
        schedulePush(after: 4)
    }

    private func schedulePush(after seconds: Double) {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if Task.isCancelled { return }
            await self?.push()
        }
    }

    private func saveState() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(state, to: CloudSync.stateURL)
    }

    // MARK: - Snapshot

    private func buildSnapshot() -> UserCloudData {
        var data = UserCloudData(updatedAt: state.localChangedAt > Date(timeIntervalSince1970: 1)
                                 ? state.localChangedAt : Date())
        data.favorites = favorites?.snapshot ?? []
        data.playlists = playlists?.playlists ?? []
        data.history = history?.snapshot() ?? []
        data.library = library?.snapshot ?? UserLibrary.Disk()
        data.behavior = behavior?.log ?? BehaviorLog()
        data.recommendations = recs?.cache

        let known = TrackMemory.all
        let downloaded = known.filter { offline?.isDownloaded($0) == true }.map { $0.id }
        // Se descargan los metadatos de descargas de este dispositivo, más los ya conocidos de otros.
        data.downloads = Array(Set(downloaded + (library?.cloudDownloads ?? []))).sorted()
        // Solo viajan las canciones que algo referencia (favoritas, listas, descargas, recientes, mezclas).
        var needed = Set(data.favorites)
        playlists?.playlists.forEach { needed.formUnion($0.trackIds) }
        needed.formUnion(data.downloads)
        library?.recents.filter { $0.kind == .track }.forEach { needed.insert($0.refId) }
        needed.formUnion(recs?.referencedTrackIDs ?? [])
        data.tracks = known.filter { needed.contains($0.id) }
        return data
    }

    private func apply(_ data: UserCloudData) {
        suppress = true
        TrackMemory.replaceAll(data.tracks)
        favorites?.replace(with: data.favorites)
        playlists?.replace(with: data.playlists)
        history?.replace(with: data.history)
        library?.replace(with: data.library)
        library?.setCloudDownloads(data.downloads)
        behavior?.replace(with: data.behavior)
        recs?.replace(with: data.recommendations)
        suppress = false
    }

    // MARK: - Drive

    private func client() async throws -> DriveClient {
        guard let account = account else { throw AuthError.notSignedIn }
        guard account.driveGranted else { throw CloudError.driveNotGranted }
        return DriveClient(token: try await account.accessToken())
    }

    /// Baja de Drive lo más reciente (si la nube tiene datos más nuevos que los locales).
    @MainActor
    func pull() async {
        guard activeUser != nil else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let drive = try await client()
            guard let file = try await drive.find() else {
                // Cuenta nueva (o Drive vacío): se arranca desde cero. Si hay cambios locales, se subirán.
                state.fileID = nil
                state.remoteModified = nil
                saveState()
                errorMessage = nil
                return
            }
            state.fileID = file.id
            if !state.dirty, state.remoteModified == file.modifiedTime {
                lastSync = Date()
                errorMessage = nil
                return
            }
            let raw = try await drive.download(id: file.id)
            let cloud = try JSONCoding.decoder().decode(UserCloudData.self, from: raw)
            if state.dirty && state.localChangedAt > cloud.updatedAt {
                // Hay cambios locales sin subir más nuevos que la nube: ganan los locales.
                saveState()
            } else {
                apply(cloud)
                state.dirty = false
                state.remoteModified = file.modifiedTime
                saveState()
            }
            lastSync = Date()
            errorMessage = nil
        } catch {
            errorMessage = "No se pudo leer de Drive: \(error.localizedDescription)"
        }
    }

    /// Sube el estado actual a Drive.
    @MainActor
    func push() async {
        guard activeUser != nil, state.dirty else { return }
        if isSyncing {                       // hay otra operación en curso: se vuelve a intentar enseguida
            schedulePush(after: 3)
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        let changeMark = state.localChangedAt
        do {
            let drive = try await client()
            let snapshot = buildSnapshot()
            let data = try JSONCoding.encoder().encode(snapshot)
            let file = try await drive.upload(data, existingID: state.fileID)
            state.fileID = file.id
            state.remoteModified = file.modifiedTime
            if state.localChangedAt == changeMark { state.dirty = false }
            saveState()
            lastSync = Date()
            errorMessage = nil
            if state.dirty { schedulePush(after: 3) }
        } catch {
            errorMessage = "No se pudo guardar en Drive: \(error.localizedDescription)"
            schedulePush(after: 60)          // reintento tranquilo (por ejemplo, sin internet)
        }
    }

    /// Botón "Sincronizar ahora" y regreso a primer plano.
    @MainActor
    func syncNow() async {
        guard activeUser != nil else { return }
        await pull()
        if state.dirty { await push() }
    }

    /// Antes de cerrar sesión o pasar a segundo plano: sube lo pendiente sin esperar.
    @MainActor
    func flushNow() async {
        guard activeUser != nil, state.dirty else { return }
        debounce?.cancel()
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
        await push()
        UIApplication.shared.endBackgroundTask(bg)
    }

    var hasPendingChanges: Bool { state.dirty }
}
