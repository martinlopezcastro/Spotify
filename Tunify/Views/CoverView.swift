import SwiftUI

/// Portada: imagen real (catálogo o iTunes) si existe; si no, degradado + nota.
struct CoverView: View {
    let track: Track?
    var size: CGFloat = 48
    var corner: CGFloat = 4
    var symbol: String = "music.note"

    @State private var image: UIImage?

    init(track: Track?, size: CGFloat = 48, corner: CGFloat = 4, symbol: String = "music.note") {
        self.track = track
        self.size = size
        self.corner = corner
        self.symbol = symbol
        // Si la portada ya está en memoria, aparece en el primer fotograma (sin placeholder).
        let first = track.flatMap { CoverArt.shared.cached(for: $0, pixels: CoverView.bucket(for: size)) }
        _image = State(initialValue: first)
    }

    /// Tamaños pedidos al servidor de imágenes: lo justo para cada uso (más pequeño = más rápido).
    private static func bucket(for size: CGFloat) -> Int {
        let px = Int(size * UIScreen.main.scale)
        if px <= 200 { return 200 }
        if px <= 400 { return 400 }
        if px <= 600 { return 600 }
        return 1000          // reproductor a pantalla completa: sin pixelado
    }

    var body: some View {
        ZStack {
            placeholder
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .task(id: track?.id ?? "") { await load() }
    }

    private func load() async {
        guard let t = track else { image = nil; return }
        let bucket = CoverView.bucket(for: size)
        if let hit = CoverArt.shared.cached(for: t, pixels: bucket) { image = hit; return }
        let img = await CoverArt.shared.image(for: t, pixels: bucket)
        if Task.isCancelled { return }
        withAnimation(.easeIn(duration: 0.2)) { image = img }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: gradientColors(), startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol)
                .font(.system(size: size * 0.4))
                .foregroundColor(.white.opacity(0.85))
        }
    }

    private func gradientColors() -> [Color] {
        let palette: [[UInt32]] = [
            [0x1DB954, 0x0B6E32],
            [0xE91E63, 0x7B1140],
            [0x3F51B5, 0x1A237E],
            [0xFF9800, 0xA65A00],
            [0x00BCD4, 0x006978],
            [0x9C27B0, 0x4A148C]
        ]
        let key = track?.album ?? ""
        let hash: Int = key.unicodeScalars.reduce(0) { (acc: Int, s: Unicode.Scalar) -> Int in
            (acc &* 31 &+ Int(s.value)) & 0x7fffffff
        }
        return palette[hash % palette.count].map { Color(hex: $0) }
    }
}
