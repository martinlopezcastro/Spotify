import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var router: AppRouter
    /// Qué hacer al tocarlo. Por defecto abre el reproductor completo.
    var onOpen: (() -> Void)? = nil

    @State private var tint: Color = Theme.surfaceHi
    @State private var dragX: CGFloat = 0

    var body: some View {
        if let track = player.current {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    CoverView(track: track, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        Haptics.tap()
                        favorites.toggle(track)
                    } label: {
                        Image(systemName: favorites.contains(track) ? "heart.fill" : "heart")
                            .font(.system(size: 20))
                            .foregroundColor(favorites.contains(track) ? Theme.accent : .white)
                            .frame(width: 40, height: 44)
                    }
                    Button {
                        Haptics.tap()
                        player.toggle()
                    } label: {
                        if player.isLoading {
                            ProgressView().tint(.white).frame(width: 40, height: 44)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 22))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 44)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.2))
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: geo.size.width * CGFloat(progress))
                    }
                }
                .frame(height: 2)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            .background(tint)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 2)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
            .offset(x: dragX)
            .opacity(1 - Double(min(abs(dragX), 150)) / 350)
            .contentShape(Rectangle())
            .onTapGesture { open() }
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { v in
                        if abs(v.translation.width) > abs(v.translation.height) {
                            dragX = v.translation.width
                        }
                    }
                    .onEnded { v in
                        let dx = v.translation.width
                        let dy = v.translation.height
                        if dy < -40 && abs(dy) > abs(dx) {
                            Haptics.tap()
                            open()
                        } else if dx < -70 {
                            Haptics.tap()
                            player.next()
                        } else if dx > 70 {
                            Haptics.tap()
                            player.previous()
                        }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragX = 0 }
                    }
            )
            .task(id: track.id) { await updateTint(track) }
        }
    }

    private func open() {
        if let onOpen = onOpen { onOpen() } else { router.showPlayer = true }
    }

    private func updateTint(_ track: Track) async {
        if let c = await CoverArt.shared.dominantColor(for: track) {
            withAnimation(.easeInOut(duration: 0.4)) { tint = Color(c) }
        } else {
            withAnimation(.easeInOut(duration: 0.4)) { tint = Theme.surfaceHi }
        }
    }

    private var progress: Double {
        player.duration > 0 ? min(1, player.elapsed / player.duration) : 0
    }
}
