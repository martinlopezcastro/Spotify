import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @State private var showAdd = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            LinearGradient(colors: [Color(hex: 0x3A3A3A), Theme.bg], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()

            GeometryReader { geo in
                VStack(spacing: 0) {
                    header
                    Spacer(minLength: 12)
                    CoverView(track: player.current, size: max(100, geo.size.width - 48), corner: 8)
                    Spacer(minLength: 24)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(player.current?.title ?? "")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(player.current?.artist ?? "")
                            .font(.system(size: 16))
                            .foregroundColor(Theme.textSecondary)
                            .lineLimit(1)
                        if let error = player.errorMessage {
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundColor(.red)
                        } else if player.isSimulating {
                            Text("Modo demo (sin audio): configura tu catálogo en Ajustes.")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    progressBar
                    controls
                    Spacer(minLength: 16)
                }
                .padding(.horizontal, 24)
            }
        }
        .sheet(isPresented: $showAdd) {
            if let track = player.current {
                AddToPlaylistSheet(track: track)
                    .environmentObject(playlists)
            }
        }
    }

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            Spacer()
            Text("Reproduciendo")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
            Spacer()
            Button {
                showAdd = true
            } label: {
                Image(systemName: "text.badge.plus")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            .disabled(player.current == nil)
            Button {
                if let track = player.current { favorites.toggle(track) }
            } label: {
                Image(systemName: favorites.contains(player.current) ? "heart.fill" : "heart")
                    .font(.system(size: 20))
                    .foregroundColor(favorites.contains(player.current) ? Theme.accent : Color.white)
                    .frame(width: 44, height: 44)
            }
        }
    }

    private var progressBar: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { player.elapsed },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(player.duration, 1)
            )
            .tint(.white)
            HStack {
                Text(mmss(player.elapsed))
                Spacer()
                Text(mmss(player.duration))
            }
            .font(.system(size: 12))
            .foregroundColor(Theme.textSecondary)
        }
        .padding(.top, 16)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 20))
                    .foregroundColor(player.shuffle ? Theme.accent : Color.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                player.cycleRepeat()
            } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 20))
                    .foregroundColor(player.repeatMode == .off ? Color.white : Theme.accent)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 12)
    }
}
