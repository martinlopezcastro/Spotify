import Foundation

/// Permite cambiar de pestaña desde cualquier pantalla (por ejemplo, de Buscar al DJ).
final class AppRouter: ObservableObject {
    enum Tab: Hashable { case home, search, library, dj }

    @Published var tab: Tab = .home
    /// Pedido que otra pantalla quiere enviar al DJ.
    @Published var pendingPrompt: String? = nil

    func askDJ(_ prompt: String) {
        pendingPrompt = prompt
        tab = .dj
    }
}
