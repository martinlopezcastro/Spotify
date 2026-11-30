import Foundation

/// Artista que se abre en su propia página (hoja deslizable).
struct ArtistRoute: Identifiable, Hashable {
    var artistId: String = ""
    var name: String
    var sample: Track? = nil
    var id: String { artistId.isEmpty ? "n:" + name : artistId }
}

/// Permite cambiar de pestaña desde cualquier pantalla (por ejemplo, de Buscar al DJ).
final class AppRouter: ObservableObject {
    enum Tab: Hashable { case home, search, library, dj }

    @Published var tab: Tab = .home
    /// Pedido que otra pantalla quiere enviar al DJ.
    @Published var pendingPrompt: String? = nil
    /// Reproductor completo (hoja que se cierra deslizando hacia abajo).
    @Published var showPlayer = false
    /// Página de artista abierta.
    @Published var artistSheet: ArtistRoute? = nil
    /// Álbum abierto desde Inicio, Biblioteca, Buscar o el reproductor.
    @Published var albumSheet: LiveAlbum? = nil
    /// Mezcla personalizada ("Hecho para ti") abierta.
    @Published var mixSheet: RecMix? = nil
    /// Sección de la biblioteca que otra pantalla quiere abrir ("Favoritas", "Descargas"...).
    @Published var libraryRequest: String? = nil

    func askDJ(_ prompt: String) {
        pendingPrompt = prompt
        tab = .dj
    }

    /// Solo puede haber una hoja a la vez: si ya hay otra abierta, se cierra y luego se abre la nueva.
    private func present(_ action: @escaping () -> Void) {
        if artistSheet != nil || albumSheet != nil || mixSheet != nil || showPlayer {
            artistSheet = nil
            albumSheet = nil
            mixSheet = nil
            showPlayer = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { action() }
        } else {
            action()
        }
    }

    func openArtist(name: String, id: String = "", sample: Track? = nil) {
        present { [weak self] in self?.artistSheet = ArtistRoute(artistId: id, name: name, sample: sample) }
    }

    func openAlbum(_ album: LiveAlbum) {
        present { [weak self] in self?.albumSheet = album }
    }

    func openMix(_ mix: RecMix) {
        present { [weak self] in self?.mixSheet = mix }
    }

    func openLibrary(_ section: String) {
        libraryRequest = section
        tab = .library
    }
}
