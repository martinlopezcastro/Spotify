import Foundation
import AVFoundation
import MediaPlayer
import Combine

enum RepeatMode {
    case off
    case all
    case one
}

/// Reproductor con AVPlayer (audio real, segundo plano, pantalla de bloqueo).
/// Si el catálogo aún usa la URL de ejemplo, funciona en "modo demo" (sin audio).
final class PlayerManager: ObservableObject {
    @Published var queue: [Track] = []
    @Published var currentIndex: Int? = nil
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off
    @Published var errorMessage: String? = nil
    @Published private var realDuration: Double? = nil

    /// Lo actualiza RootView desde el catálogo.
    var baseURL: String = ""
    /// Registro de lo que escuchas y saltas (lo conecta RootView). Alimenta al DJ.
    var history: HistoryStore? = nil

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusCancellable: AnyCancellable?
    private var simTimer: Timer?

    init() {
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

    var isSimulating: Bool {
        let b = baseURL.trimmingCharacters(in: .whitespaces)
        return b.isEmpty || b.contains("TU-DOMINIO") || URL(string: b) == nil
    }

    // MARK: - Controles

    func play(_ track: Track, in list: [Track]) {
        logCurrentOutcome()
        queue = list
        currentIndex = list.firstIndex(of: track)
        loadCurrent()
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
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
        if !isSimulating {
            player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        }
        updateNowPlaying()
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
        teardownPlayer()
        elapsed = 0
        realDuration = nil
        errorMessage = nil
        guard let track = current else { return }
        activateSession()

        if isSimulating {
            isPlaying = true
            startSimTimer()
            updateNowPlaying()
            return
        }

        // Si la canción está descargada, suena desde el teléfono (funciona sin internet).
        let url: URL
        if let local = OfflineStore.localURL(for: track) {
            url = local
        } else if let remote = track.streamURL(base: baseURL) {
            url = remote
        } else {
            errorMessage = "La URL de la canción no es válida."
            isPlaying = false
            return
        }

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

        p.play()
        isPlaying = true
        updateNowPlaying()
    }

    private func resume() {
        guard current != nil else { return }
        activateSession()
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
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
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
