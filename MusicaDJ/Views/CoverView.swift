import SwiftUI

/// Portada: imagen real si existe (AsyncImage); si no, degradado + nota.
struct CoverView: View {
    let track: Track?
    var size: CGFloat = 48
    var corner: CGFloat = 4

    var body: some View {
        ZStack {
            placeholder
            if let url = track?.coverURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: gradientColors(), startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note")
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
