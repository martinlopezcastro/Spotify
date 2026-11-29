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

enum Theme {
    static let bg = Color(hex: 0x121212)
    static let surface = Color(hex: 0x1E1E1E)
    static let surfaceHi = Color(hex: 0x2A2A2A)
    static let accent = Color(hex: 0x1DB954)
    static let textSecondary = Color(hex: 0xB3B3B3)
}
