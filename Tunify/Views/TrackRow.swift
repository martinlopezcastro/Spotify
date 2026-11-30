import SwiftUI

/// Fila de canción al estilo Spotify: portada, título, artista y menú de tres puntos.
struct TrackRow: View {
    let track: Track
    var isCurrent: Bool = false
    /// Número a la izquierda (para "Populares" y álbumes).
    var index: Int? = nil
    var showCover: Bool = true

    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @EnvironmentObject var router: AppRouter
    @State private var showAdd = false

    var body: some View {
        HStack(spacing: 12) {
            if let index = index {
                Text("\(index)")
                    .font(.system(size: 15))
                    .foregroundColor(isCurrent ? Theme.accent : Theme.textSecondary)
                    .frame(width: 24)
            }
            if showCover {
                CoverView(track: track, size: 52)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(isCurrent ? Theme.accent : Color.white)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if offline.isDownloaded(track) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.accent)
                    }
                    Text(track.artist)
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if offline.isDownloading(track) {
                ProgressView().scaleEffect(0.7)
            }
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .contentShape(Rectangle())
        .contextMenu { actions }
        .sheet(isPresented: $showAdd) {
            AddToPlaylistSheet(track: track)
                .environmentObject(playlists)
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button {
            favorites.toggle(track)
        } label: {
            Label(favorites.contains(track) ? "Quitar de favoritas" : "Añadir a favoritas",
                  systemImage: favorites.contains(track) ? "heart.slash" : "heart")
        }
        Button {
            showAdd = true
        } label: {
            Label("Añadir a una lista", systemImage: "text.badge.plus")
        }
        Button {
            router.openArtist(name: track.primaryArtist, id: track.artistId ?? "", sample: track)
        } label: {
            Label("Ir al artista", systemImage: "person.crop.circle")
        }
        if let album = track.asAlbum {
            Button {
                router.openAlbum(album)
            } label: {
                Label("Ir al álbum", systemImage: "square.stack")
            }
        }
        if offline.isDownloaded(track) {
            Button(role: .destructive) {
                offline.remove(track)
            } label: {
                Label("Quitar descarga", systemImage: "trash")
            }
        } else {
            Button {
                Task { _ = await offline.download(track) }
            } label: {
                Label("Descargar", systemImage: "arrow.down.circle")
            }
        }
    }
}
