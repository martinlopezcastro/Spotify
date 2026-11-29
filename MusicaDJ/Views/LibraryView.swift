import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore

    enum Mode: String, CaseIterable, Identifiable {
        case songs = "Canciones"
        case favorites = "Favoritas"
        case playlists = "Listas"
        case downloads = "Descargas"
        case artists = "Artistas"
        case albums = "Álbumes"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .songs
    @State private var openPlaylist: Playlist? = nil
    @State private var showNew = false

    private func byName(_ a: String, _ b: String) -> Bool {
        a.localizedCaseInsensitiveCompare(b) == .orderedAscending
    }

    private var songs: [Track] {
        store.tracks.sorted { byName($0.title, $1.title) }
    }

    private var favoriteTracks: [Track] {
        store.tracks.filter { favorites.ids.contains($0.id) }.sorted { byName($0.title, $1.title) }
    }

    private var downloadedTracks: [Track] {
        store.tracks.filter { offline.isDownloaded($0) }.sorted { byName($0.title, $1.title) }
    }

    private var artists: [(name: String, tracks: [Track])] {
        Dictionary(grouping: store.tracks, by: { $0.artist })
            .map { (name: $0.key, tracks: $0.value) }
            .sorted { byName($0.name, $1.name) }
    }

    private var albums: [(name: String, artist: String, tracks: [Track])] {
        Dictionary(grouping: store.tracks, by: { $0.album })
            .map { (name: $0.key, artist: $0.value.first?.artist ?? "", tracks: $0.value) }
            .sorted { byName($0.name, $1.name) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tu biblioteca")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Mode.allCases) { m in
                        Button {
                            mode = m
                        } label: {
                            Text(m.rawValue)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(mode == m ? Color.black : Color.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(mode == m ? Theme.accent : Theme.surfaceHi)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    switch mode {
                    case .songs:
                        ForEach(songs) { track in
                            Button {
                                player.play(track, in: songs)
                            } label: {
                                TrackRow(track: track, isCurrent: player.current?.id == track.id)
                            }
                            .buttonStyle(.plain)
                        }
                    case .favorites:
                        if favoriteTracks.isEmpty {
                            Text("Aún no tienes favoritas. Toca el corazón en el reproductor.")
                                .font(.system(size: 14))
                                .foregroundColor(Theme.textSecondary)
                                .padding(.top, 24)
                        }
                        ForEach(favoriteTracks) { track in
                            Button {
                                player.play(track, in: favoriteTracks)
                            } label: {
                                TrackRow(track: track, isCurrent: player.current?.id == track.id)
                            }
                            .buttonStyle(.plain)
                        }
                    case .downloads:
                        if downloadedTracks.isEmpty {
                            Text("Aún no hay descargas. Pulsa largo sobre una canción y elige Descargar.")
                                .font(.system(size: 14))
                                .foregroundColor(Theme.textSecondary)
                                .padding(.top, 24)
                        } else {
                            Text("\(downloadedTracks.count) canciones · \(offline.sizeText)")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.textSecondary)
                        }
                        ForEach(downloadedTracks) { track in
                            Button {
                                player.play(track, in: downloadedTracks)
                            } label: {
                                TrackRow(track: track, isCurrent: player.current?.id == track.id)
                            }
                            .buttonStyle(.plain)
                        }
                    case .playlists:
                        Button {
                            showNew = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 56, height: 56)
                                    .background(Theme.surfaceHi)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                Text("Crear lista")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(.white)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        ForEach(playlists.playlists) { list in
                            Button {
                                openPlaylist = list
                            } label: {
                                HStack(spacing: 12) {
                                    CoverView(track: firstTrack(of: list), size: 56, corner: 4)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(list.name)
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text("\(list.trackIds.count) canciones")
                                            .font(.system(size: 13))
                                            .foregroundColor(Theme.textSecondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    case .artists:
                        ForEach(artists, id: \.name) { item in
                            groupRow(title: item.name, subtitle: "\(item.tracks.count) canciones", tracks: item.tracks, round: true)
                        }
                    case .albums:
                        ForEach(albums, id: \.name) { item in
                            groupRow(title: item.name, subtitle: item.artist, tracks: item.tracks, round: false)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Theme.bg.ignoresSafeArea())
        .sheet(item: $openPlaylist) { list in
            PlaylistDetailView(playlistID: list.id)
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(playlists)
                .environmentObject(favorites)
                .environmentObject(offline)
        }
        .sheet(isPresented: $showNew) {
            NewPlaylistSheet()
                .environmentObject(playlists)
        }
    }

    private func firstTrack(of list: Playlist) -> Track? {
        guard let id = list.trackIds.first else { return nil }
        return store.tracks.first { $0.id == id }
    }

    private func groupRow(title: String, subtitle: String, tracks: [Track], round: Bool) -> some View {
        Button {
            if let first = tracks.first { player.play(first, in: tracks) }
        } label: {
            HStack(spacing: 12) {
                CoverView(track: tracks.first, size: 56, corner: round ? 28 : 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
