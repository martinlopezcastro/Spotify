import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @State private var showFull = false

    var body: some View {
        if let track = player.current {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    CoverView(track: track, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        player.toggle()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.2))
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: geo.size.width * CGFloat(progress))
                    }
                }
                .frame(height: 2)
            }
            .background(Theme.surfaceHi)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
            .onTapGesture { showFull = true }
            .fullScreenCover(isPresented: $showFull) {
                NowPlayingView()
                    .environmentObject(player)
                    .environmentObject(favorites)
                    .environmentObject(playlists)
            }
        }
    }

    private var progress: Double {
        player.duration > 0 ? min(1, player.elapsed / player.duration) : 0
    }
}
