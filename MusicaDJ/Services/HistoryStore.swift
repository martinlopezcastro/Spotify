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

/// Registro local de lo que escuchas, saltas y completas. Alimenta al DJ.
/// Se guarda en Documents/history.json (máx. 5000 eventos).
final class HistoryStore: ObservableObject {
    @Published private(set) var events: [PlayEvent] = []

    private let maxEvents = 5000
    private static var fileURL: URL { Storage.documents.appendingPathComponent("history.json") }

    private static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    init() {
        if let data = try? Data(contentsOf: HistoryStore.fileURL),
           let list = try? HistoryStore.makeDecoder().decode([PlayEvent].self, from: data) {
            events = list
        }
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
        trimAndSave()
    }

    func reset() {
        events = []
        save()
    }

    /// Une eventos de una copia de seguridad sin duplicar.
    func merge(_ other: [PlayEvent]) {
        func key(_ e: PlayEvent) -> String { "\(e.trackId)#\(Int(e.date.timeIntervalSince1970))" }
        var seen = Set(events.map(key))
        for e in other where seen.insert(key(e)).inserted {
            events.append(e)
        }
        events.sort { $0.date < $1.date }
        trimAndSave()
    }

    private func trimAndSave() {
        if events.count > maxEvents { events.removeFirst(events.count - maxEvents) }
        save()
    }

    private func save() {
        guard let data = try? HistoryStore.makeEncoder().encode(events) else { return }
        let url = HistoryStore.fileURL
        DispatchQueue.global(qos: .utility).async {
            try? data.write(to: url, options: .atomic)
        }
    }
}
