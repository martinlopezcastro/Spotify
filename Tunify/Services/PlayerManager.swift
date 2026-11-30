import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

enum RepeatMode {
    case off
    case all
    case one
}

/// Reproductor con AVPlayer (audio real, segundo plano, pantalla de bloqueo).
/// El audio se pide a tu servidor (YouTube) justo al dar play, se guarda en una carpeta temporal
/// y se borra al pasar a otra canción. Sin servidor configurado funciona en "modo demo" (sin audio).
final class PlayerManager: ObservableObject {
    @Published var queue: [Track] = []
    @Published var currentIndex: Int? = nil
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published var errorMessage: String? = nil
    /// true mientras el servidor descarga la canción (aún no suena).
    @Published private(set) var isLoading = false
    @Published private(set) var isSimulating = false
    @Published private var realDuration: Double? = nil

    /// Registro de lo que escuchas y saltas (lo conecta RootView). Alimenta al DJ.
    var history: HistoryStore? = nil
    /// Comportamiento (artistas, canciones, repeticiones) y recientes del usuario.
    var behavior: BehaviorStore? = nil
    var library: UserLibrary? = nil

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusCancellable: AnyCancellable?
    private var simTimer: Timer?
    private var artwork: MPMediaItemArtwork?
    private var loadTask: Task<Void, Never>?
    /// Canción anterior (su copia temporal se borra en cuanto empieza otra).
    private var lastLoaded: Track?

    init() {
        StreamCache.purge()          // arranque limpio: nada de canciones temporales viejas
        setupRemoteCommands()
        setupSystemObservers()
    }

    // MARK: - Estado público

    var current: Track? {
        guard let i = currentIndex, queue.indices.contains(i) else { return nil }
        return queue[i]
    }

    var duration: Double {
        realDuration ?? Double(current?.duration ?? 0)
    }

    // MARK: - Controles

    /// `source` es el contexto que aparece en "Escuchado recientemente" (un álbum o un artista);
    /// si no se indica, se anota la canción.
    func play(_ track: Track, in list: [Track], source: RecentItem? = nil) {
        TrackMemory.remember(track)       // canciones de la búsqueda en vivo también quedan en tu biblioteca
        library?.recordRecent(source ?? RecentItem.track(track))
        logCurrentOutcome()
        queue = list
        currentIndex = list.firstIndex(of: track)
        loadCurrent()
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
    }

    /// Detiene todo y vacía la cola (al cerrar sesión).
    func stopAndClear() {
        loadTask?.cancel()
        loadTask = nil
        teardownPlayer()
        StreamCache.purge()
        queue = []
        currentIndex = nil
        isPlaying = false
        isLoading = false
        isSimulating = false
        elapsed = 0
        realDuration = nil
        errorMessage = nil
        lastLoaded = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next() { advance(auto: false) }

    func previous() {
        guard let i = currentIndex else { return }
        if elapsed > 3 { seek(to: 0); return }
        logCurrentOutcome()
        if i > 0 {
            currentIndex = i - 1
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
        }
        loadCurrent()
    }

    func seek(to seconds: Double) {
        let target = min(max(0, seconds), duration)
        elapsed = target
        if player != nil {
            player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        }
        updateNowPlaying()
    }

    /// Reproducir justo después de la canción actual (deslizar a la derecha en una lista).
    func playNext(_ track: Track) {
        guard let i = currentIndex, !queue.isEmpty else {
            play(track, in: [track])
            return
        }
        queue.insert(track, at: i + 1)
    }

    func toggleShuffle() { shuffle.toggle() }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: - Carga y reproducción

    private func loadCurrent() {
        loadTask?.cancel()
        loadTask = nil
        teardownPlayer()
        elapsed = 0
        realDuration = nil
        errorMessage = nil
        isLoading = false
        isSimulating = false
        guard let track = current else { return }
        let previous = lastLoaded
        lastLoaded = track
        artwork = nil
        loadArtwork(for: track)
        activateSession()

        // 1) Descargada a propósito (Biblioteca -> Descargas): suena desde el teléfono, sin servidor.
        if let local = OfflineStore.localURL(for: track) {
            StreamCache.purge()
            releaseServerCopy(of: previous, whilePlaying: track, keeping: [])
            isPlaying = true
            startPlayer(with: local)
            return
        }

        // 2) Sin servidor configurado: modo demo.
        guard StreamServer.isConfigured else {
            isSimulating = true
            isPlaying = true
            startSimTimer()
            updateNowPlaying()
            return
        }

        // 3) Se pide al servidor, se guarda en temporal y suena. Lo anterior se borra AL INSTANTE
        //    (en el teléfono y en el servidor); solo se conserva la actual y la que se precarga.
        let upcoming = nextToPrefetch()
        StreamCache.purge(keeping: [track] + upcoming)
        releaseServerCopy(of: previous, whilePlaying: track, keeping: upcoming)
        isLoading = true
        isPlaying = true
        updateNowPlaying()
        let id = track.id
        loadTask = Task { @MainActor [weak self] in
            // Si la app está en segundo plano, pide tiempo extra para terminar la descarga.
            var bg = UIBackgroundTaskIdentifier.invalid
            bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
            defer { UIApplication.shared.endBackgroundTask(bg) }
            do {
                let url = try await StreamCache.shared.fetch(track)
                guard let self = self, !Task.isCancelled, self.current?.id == id else { return }
                self.isLoading = false
                self.startPlayer(with: url)
            } catch {
                guard let self = self, !Task.isCancelled, self.current?.id == id else { return }
                self.isLoading = false
                self.isPlaying = false
                self.errorMessage = error.localizedDescription
                self.updateNowPlaying()
            }
        }
    }

    /// Crea el AVPlayer para un archivo ya disponible (local o temporal) y empieza a sonar
    /// si el usuario no lo pausó mientras cargaba.
    private func startPlayer(with url: URL) {
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p

        timeObserver = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            guard let self = self else { return }
            let t = time.seconds
            self.elapsed = t.isFinite ? t : 0
            if let d = self.player?.currentItem?.duration.seconds, d.isFinite, d > 0, self.realDuration != d {
                self.realDuration = d
                self.updateNowPlaying()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.advance(auto: true)
        }

        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                if status == .failed {
                    self?.errorMessage = item.error?.localizedDescription ?? "No se pudo reproducir la canción."
                    self?.isPlaying = false
                    self?.updateNowPlaying()
                }
            }

        if isPlaying { p.play() }
        updateNowPlaying()
        prefetchNext()
    }

    private func releaseServerCopy(of previous: Track?, whilePlaying current: Track, keeping: [Track]) {
        guard StreamServer.isConfigured, let old = previous,
              old.id != current.id, !keeping.contains(old) else { return }
        StreamServer.forget(old)
    }

    /// Siguiente canción en orden normal (con aleatorio no se puede saber cuál será).
    private func nextToPrefetch() -> [Track] {
        guard StreamServer.isConfigured, !shuffle, repeatMode != .one,
              let i = currentIndex, queue.count > 1 else { return [] }
        let n = i + 1 < queue.count ? i + 1 : (repeatMode == .all ? 0 : -1)
        guard n >= 0, queue.indices.contains(n), n != i else { return [] }
        let next = queue[n]
        return OfflineStore.localURL(for: next) == nil ? [next] : []
    }

    /// Mientras suena una canción, el servidor ya va bajando la siguiente (y su portada).
    private func prefetchNext() {
        guard let next = nextToPrefetch().first else { return }
        Task.detached(priority: .utility) {
            _ = await CoverArt.shared.image(for: next, pixels: 600)
            _ = try? await StreamCache.shared.fetch(next)
        }
    }

    private func resume() {
        guard current != nil else { return }
        activateSession()
        if isLoading {
            isPlaying = true          // sonará en cuanto termine de descargar
            updateNowPlaying()
            return
        }
        if isSimulating {
            startSimTimer()
        } else if let p = player {
            p.play()
        } else {
            loadCurrent()
            return
        }
        isPlaying = true
        updateNowPlaying()
    }

    private func pause() {
        if isSimulating {
            stopSimTimer()
        } else {
            player?.pause()
        }
        isPlaying = false
        updateNowPlaying()
    }

    private func advance(auto: Bool) {
        guard let i = currentIndex, !queue.isEmpty else { return }
        logCurrentOutcome()
        if auto && repeatMode == .one {
            if let t = current { behavior?.recordRepeat(t) }
            loadCurrent()
            return
        }

        var nextIndex: Int? = nil
        if shuffle && queue.count > 1 {
            var n = Int.random(in: 0..<queue.count)
            while n == i { n = Int.random(in: 0..<queue.count) }
            nextIndex = n
        } else if i + 1 < queue.count {
            nextIndex = i + 1
        } else if repeatMode == .all {
            nextIndex = 0
        }

        if let n = nextIndex {
            currentIndex = n
            loadCurrent()
        } else {
            pause()
            seek(to: 0)
        }
    }

    /// Anota cómo terminó la canción actual (completa, parcial o saltada) para el DJ.
    private func logCurrentOutcome() {
        guard let t = current, elapsed >= 2 else { return }
        history?.record(trackId: t.id, listened: elapsed, duration: duration)
        behavior?.recordListen(t, listened: elapsed, duration: duration)
        elapsed = 0   // evita registrar dos veces la misma escucha
    }

    private func teardownPlayer() {
        if let o = timeObserver { player?.removeTimeObserver(o) }
        timeObserver = nil
        if let e = endObserver { NotificationCenter.default.removeObserver(e) }
        endObserver = nil
        statusCancellable = nil
        player?.pause()
        player = nil
        stopSimTimer()
    }

    // MARK: - Modo demo (sin audio)

    private func startSimTimer() {
        simTimer?.invalidate()
        simTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.elapsed += 0.5
            if self.elapsed >= self.duration { self.advance(auto: true) }
        }
    }

    private func stopSimTimer() {
        simTimer?.invalidate()
        simTimer = nil
    }

    // MARK: - Sistema (sesión de audio, pantalla de bloqueo, llamadas)

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
    }

    private func updateNowPlaying() {
        guard let t = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let art = artwork { info[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Portada para la pantalla de bloqueo y el Centro de control.
    private func loadArtwork(for track: Track) {
        Task { @MainActor [weak self] in
            guard let img = await CoverArt.shared.image(for: track, pixels: 600) else { return }
            guard let self = self, self.current?.id == track.id else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            self.updateNowPlaying()
        }
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.toggle()
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            self?.next()
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(to: e.positionTime)
                return .success
            }
            return .commandFailed
        }
    }

    private func setupSystemObservers() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                self.pause()
            } else if let opt = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                      AVAudioSession.InterruptionOptions(rawValue: opt).contains(.shouldResume) {
                self.resume()
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self?.pause()
        }
    }
}
