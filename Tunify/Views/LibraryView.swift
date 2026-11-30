import SwiftUI

/// Tu biblioteca: Favoritas, Listas, Descargas, Artistas seguidos y Álbumes guardados.
/// Una cuenta nueva empieza con todo vacío.
struct LibraryView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var library: UserLibrary

    enum Mode: String, CaseIterable, Identifiable {
        case favorites = "Favoritas"
        case playlists = "Listas"
        case downloads = "Descargas"
        case artists = "Artistas"
        case albums = "Álbumes"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .favorites
    @State private var openPlaylist: Playlist? = nil
    @State private var showNew = false

    /// Otra pantalla (los atajos de Inicio) pide abrir una sección concreta.
    private func applyRequest() {
        guard let raw = router.libraryRequest else { return }
        if let requested = Mode(rawValue: raw) { mode = requested }
        router.libraryRequest = nil
    }

    private func byName(_ a: String, _ b: String) -> Bool {
        a.localizedCaseInsensitiveCompare(b) == .orderedAscending
    }

    private var favoriteTracks: [Track] {
        store.known.filter { favorites.ids.contains($0.id) }.sorted { byName($0.title, $1.title) }
    }

    private var downloadedTracks: [Track] {
        store.known.filter { offline.isDownloaded($0) }.sorted { byName($0.title, $1.title) }
    }

    /// Descargas que la nube recuerda pero que no están en este teléfono.
    private var missingDownloads: [Track] {
        library.cloudDownloads.compactMap { store.byID[$0] }.filter { !offline.isDownloaded($0) }
    }

    private var artists: [FollowedArtist] {
        library.followedArtists.sorted { byName($0.name, $1.name) }
    }

    private var albums: [SavedAlbum] {
        library.savedAlbums.sorted { byName($0.name, $1.name) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                UserAvatar(size: 34)
                Text("Tu biblioteca")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button {
                    showNew = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                }
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Mode.allCases) { m in
                        Button {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.15)) { mode = m }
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
                .padding(.horizontal, 16)
            }

            content
        }
        .padding(.top, 8)
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { applyRequest() }
        .onChange(of: router.libraryRequest) { _ in applyRequest() }
        .sheet(item: $openPlaylist) { list in
            PlaylistDetailView(playlistID: list.id)
        }
        .sheet(isPresented: $showNew) {
            NewPlaylistSheet()
        }
    }

    private func goSearch() { router.tab = .search }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .favorites:
            if favoriteTracks.isEmpty {
                ScrollView {
                    EmptyStateView(symbol: "heart", title: "Aún no tienes favoritas",
                                   message: "Toca el corazón en el reproductor o desliza una canción hacia la izquierda para guardarla aquí.",
                                   actionTitle: "Buscar música", action: goSearch)
                }
            } else {
                TrackList(tracks: favoriteTracks)
            }
        case .downloads:
            downloadsContent
        case .playlists:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    playlistRows
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        case .artists:
            artistsContent
        case .albums:
            albumsContent
        }
    }

    // MARK: - Descargas

    @ViewBuilder
    private var downloadsContent: some View {
        if downloadedTracks.isEmpty && missingDownloads.isEmpty {
            ScrollView {
                EmptyStateView(symbol: "arrow.down.circle", title: "Aún no hay descargas",
                               message: "Pulsa los tres puntos de una canción y elige Descargar para escucharla sin internet.",
                               actionTitle: "Buscar música", action: goSearch)
            }
        } else {
            TrackList(tracks: downloadedTracks) {
                VStack(alignment: .leading, spacing: 10) {
                    if !downloadedTracks.isEmpty {
                        Text("\(downloadedTracks.count) canciones · \(offline.sizeText)")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textSecondary)
                    }
                    if !missingDownloads.isEmpty {
                        Button {
                            Task { await offline.download(missingDownloads) }
                        } label: {
                            Label("Volver a descargar \(missingDownloads.count) canciones de tu cuenta",
                                  systemImage: "arrow.down.circle")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Theme.surfaceHi)
                                .clipShape(Capsule())
                        }
                        .disabled(offline.isBatching)
                        if let status = offline.status {
                            Text(status)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.textSecondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Artistas y álbumes

    @ViewBuilder
    private var artistsContent: some View {
        if artists.isEmpty {
            ScrollView {
                EmptyStateView(symbol: "person.2", title: "Todavía no sigues a ningún artista",
                               message: "Abre el perfil de un artista y toca «Seguir»: aparecerá aquí.",
                               actionTitle: "Buscar artistas", action: goSearch)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(artists) { artist in
                        Button {
                            router.openArtist(name: artist.name, id: artist.artistId)
                        } label: {
                            HStack(spacing: 12) {
                                ArtistAvatar(name: artist.name, artistId: artist.artistId, size: 56)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(artist.name)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text("Artista")
                                        .font(.system(size: 13))
                                        .foregroundColor(Theme.textSecondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                library.toggleFollow(name: artist.name, id: artist.artistId, cover: artist.cover)
                            } label: {
                                Label("Dejar de seguir", systemImage: "person.badge.minus")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private var albumsContent: some View {
        if albums.isEmpty {
            ScrollView {
                EmptyStateView(symbol: "square.stack", title: "No has guardado álbumes",
                               message: "Abre un álbum y toca el botón «+» para añadirlo a tu biblioteca.",
                               actionTitle: "Buscar música", action: goSearch)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(albums) { saved in
                        let album = saved.asAlbum
                        Button {
                            router.openAlbum(album)
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(track: album.coverTrack, size: 56, corner: 4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(saved.name)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(["Álbum", saved.artist].joined(separator: " · "))
                                        .font(.system(size: 13))
                                        .foregroundColor(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                library.toggleAlbum(album)
                            } label: {
                                Label("Quitar de la biblioteca", systemImage: "minus.circle")
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    // MARK: - Listas

    @ViewBuilder
    private var playlistRows: some View {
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

        if playlists.playlists.isEmpty {
            Text("Aún no tienes listas. Crea una y añade canciones con una pulsación larga o desde el reproductor.")
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
                .padding(.top, 8)
        }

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
    }

    private func firstTrack(of list: Playlist) -> Track? {
        guard let id = list.trackIds.first else { return nil }
        return store.byID[id]
    }
}
