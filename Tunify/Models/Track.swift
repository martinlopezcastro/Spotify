import Foundation

struct Track: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let file: String
    let duration: Int
    let cover: String?
    let genre: String?
    let mood: String?
    /// ids de iTunes del artista y del álbum (para abrir sus páginas).
    var artistId: String? = nil
    var albumId: String? = nil
}

extension Track {
    /// URL de la portada (iTunes), con el tamaño justo para ahorrar datos.
    func coverURL(pixels: Int) -> URL? {
        guard let c = cover, c.hasPrefix("http") else { return nil }
        return CoverArt.sized(c, pixels)
    }

    var primaryArtist: String { ArtistNames.primary(artist) }

    /// Álbum de la canción (si se conoce su id) listo para abrirlo.
    var asAlbum: LiveAlbum? {
        guard let aid = albumId, !aid.isEmpty else { return nil }
        return LiveAlbum(id: aid, name: album, artist: primaryArtist, cover: cover, year: nil, artistId: artistId)
    }
}
