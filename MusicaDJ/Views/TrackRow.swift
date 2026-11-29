import SwiftUI

struct TrackRow: View {
    let track: Track
    var isCurrent: Bool = false

    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @State private var showAdd = false

    var body: some View {
        HStack(spacing: 12) {
            CoverView(track: track, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(isCurrent ? Theme.accent : Color.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            if offline.isDownloading(track) {
                ProgressView().scaleEffect(0.7)
            } else if offline.isDownloaded(track) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.accent)
            }
            Text(mmss(Double(track.duration)))
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
        }
        .contentShape(Rectangle())
        .contextMenu {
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
            if offline.isDownloaded(track) {
                Button(role: .destructive) {
                    offline.remove(track)
                } label: {
                    Label("Quitar descarga", systemImage: "trash")
                }
            } else {
                Button {
                    Task { _ = await offline.download(track, base: CatalogStore.currentBaseURL) }
                } label: {
                    Label("Descargar", systemImage: "arrow.down.circle")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddToPlaylistSheet(track: track)
                .environmentObject(playlists)
        }
    }
}
