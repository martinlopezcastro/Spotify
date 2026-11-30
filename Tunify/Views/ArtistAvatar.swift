import SwiftUI

/// Foto circular (o cuadrada) de un artista.
/// Orden: foto real del artista (Deezer) -> portada de su álbum -> ícono de persona.
struct ArtistAvatar: View {
    let name: String
    var artistId: String = ""
    var sample: Track? = nil
    var size: CGFloat = 56
    var corner: CGFloat? = nil          // nil = círculo

    @State private var image: UIImage?

    init(name: String, artistId: String = "", sample: Track? = nil, size: CGFloat = 56, corner: CGFloat? = nil) {
        self.name = name
        self.artistId = artistId
        self.sample = sample
        self.size = size
        self.corner = corner
        _image = State(initialValue: nil)
    }

    private var pixels: Int {
        let px = Int(size * UIScreen.main.scale)
        if px <= 250 { return 250 }
        if px <= 500 { return 500 }
        return 1000
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x3A3A3A), Color(hex: 0x1F1F1F)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.4))
                .foregroundColor(.white.opacity(0.55))
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner ?? size / 2))
        .task(id: name + "|" + artistId) { await load() }
    }

    private func load() async {
        let px = pixels
        // 1) foto real del artista
        if let url = await ArtistImages.shared.imageURL(forArtist: name) {
            let sized = ArtistImages.sized(url, px)
            if let img = await CoverArt.shared.image(url: sized, pixels: px) {
                show(img)
                return
            }
        }
        if Task.isCancelled { return }
        // 2) portada de una canción suya
        if let t = sample, let img = await CoverArt.shared.image(for: t, pixels: px) {
            show(img)
            return
        }
        if Task.isCancelled { return }
        // 3) portada de su álbum más reciente (consulta a iTunes por id o nombre)
        if let base = await LiveSearch.shared.artistCover(id: artistId, name: ArtistNames.primary(name)),
           let url = CoverArt.sized(base, px),
           let img = await CoverArt.shared.image(url: url, pixels: px) {
            show(img)
        }
    }

    private func show(_ img: UIImage) {
        if Task.isCancelled { return }
        withAnimation(.easeIn(duration: 0.2)) { image = img }
    }
}
