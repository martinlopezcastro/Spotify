import Foundation

enum PlayOutcome: String, Codable {
    case completed   // la escuchaste (casi) entera
    case partial     // la escuchaste una parte
    case skipped     // la saltaste enseguida
}

struct PlayEvent: Codable, Hashable {
    let trackId: String
    let date: Date
    let listened: Double
    let duration: Double
    let outcome: PlayOutcome
}

/// Registro de lo que escuchas, saltas y completas (por usuario). Máx. 5000 eventos.
final class HistoryStore: ObservableObject {
    @Published private(set) var events: [PlayEvent] = []

    private let maxEvents = 5000
    private static var fileURL: URL { Storage.userFile("history.json") }

    init() {}

    func reload() {
        events = JSONCoding.load([PlayEvent].self, from: HistoryStore.fileURL) ?? []
    }

    /// Últimos eventos para la nube (el archivo de Drive se mantiene pequeño).
    func snapshot(limit: Int = 1500) -> [PlayEvent] {
        Array(events.suffix(limit))
    }

    func replace(with list: [PlayEvent]) {
        events = list
        saveLocal()
    }

    /// Registra cómo terminó una canción. Ignora toques accidentales (< 2 s).
    func record(trackId: String, listened: Double, duration: Double) {
        guard listened >= 2 else { return }
        let fraction = duration > 0 ? listened / duration : 0
        let outcome: PlayOutcome
        if fraction >= 0.85 {
            outcome = .completed
        } else if listened < 30 && fraction < 0.5 {
            outcome = .skipped
        } else {
            outcome = .partial
        }
        events.append(PlayEvent(trackId: trackId, date: Date(), listened: listened, duration: duration, outcome: outcome))
        if events.count > maxEvents { events.removeFirst(events.count - maxEvents) }
        saveLocal()
        Storage.announceChange()
    }

    func reset() {
        events = []
        saveLocal()
        Storage.announceChange()
    }

    private func saveLocal() {
        guard Storage.currentUserID != nil else { return }
        JSONCoding.save(events, to: HistoryStore.fileURL)
    }
}
