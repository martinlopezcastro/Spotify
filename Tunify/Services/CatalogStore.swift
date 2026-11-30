import Foundation

/// Directorio de canciones conocidas del usuario. Ya no hay catálogo incluido en la app:
/// arranca vacío y se llena con lo que el usuario busca, reproduce, guarda o descarga.
final class CatalogStore: ObservableObject {
    @Published private(set) var known: [Track] = []
    @Published private(set) var byID: [String: Track] = [:]
    private var observer: NSObjectProtocol?

    init() {
        rebuild()
        observer = NotificationCenter.default.addObserver(
            forName: .tracksRemembered, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuild() }
    }

    private func rebuild() {
        let all = TrackMemory.all
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        known = all
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }
}
