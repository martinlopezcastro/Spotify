import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Paleta y medidas copiadas del estilo de Spotify.
enum Theme {
    static let bg = Color(hex: 0x121212)
    static let surface = Color(hex: 0x1A1A1A)
    static let surfaceHi = Color(hex: 0x2A2A2A)
    static let accent = Color(hex: 0x1ED760)
    static let textSecondary = Color(hex: 0xA7A7A7)
    static let divider = Color.white.opacity(0.08)
}

/// Títulos de sección como en Spotify.
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .bold))
            .foregroundColor(.white)
    }
}

/// Círculo verde de reproducir (el botón grande de Spotify).
struct PlayCircleButton: View {
    var size: CGFloat = 56
    var isPlaying: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42))
                .foregroundColor(.black)
                .offset(x: isPlaying ? 0 : 1.5)
                .frame(width: size, height: size)
                .background(Theme.accent)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Vibraciones suaves, como en Spotify.
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
}
