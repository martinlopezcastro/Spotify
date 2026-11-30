import SwiftUI

/// Hoja que contiene la página de un artista y permite entrar a sus álbumes.
struct ArtistSheet: View {
    let route: ArtistRoute
    @EnvironmentObject var router: AppRouter

    var body: some View {
        NavigationStack {
            ArtistView(route: route)
                .navigationDestination(for: LiveAlbum.self) { album in
                    AlbumView(album: album)
                }
        }
        .tint(.white)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerView(onOpen: {
                // Se cierra la página del artista y luego se abre el reproductor (dos hojas a la vez no se puede).
                router.artistSheet = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { router.showPlayer = true }
            })
        }
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

/// Página de artista: sus canciones más populares y su discografía, buscadas en tiempo real.
struct ArtistView: View {
    let route: ArtistRoute

    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var library: UserLibrary
    @State private var songs: [Track] = []
    @State private var albums: [LiveAlbum] = []
    @State private var resolvedId: String = ""
    @State private var title: String = ""
    @State private var loading = true
    @State private var error: String? = nil
    @State private var showAll = false
    @State private var tint: Color = Color(hex: 0x3A3A3A)

    private var heroTrack: Track? { songs.first ?? route.sample }
    private var displayName: String { title.isEmpty ? route.name : title }
    private var artistId: String { resolvedId.isEmpty ? route.artistId : resolvedId }
    private var recentSource: RecentItem {
        RecentItem.artist(name: displayName, id: artistId, cover: heroTrack?.cover)
    }
    private var shown: [Track] { showAll ? songs : Array(songs.prefix(10)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.bg.ignoresSafeArea()
            LinearGradient(colors: [tint, Theme.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: 380)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero
                    if loading && songs.isEmpty {
                        HStack { Spacer(); ProgressView().tint(.white); Spacer() }
                            .padding(.top, 30)
                    }
                    if let error = error, songs.isEmpty {
                        Text(error)
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary)
                            .padding(.horizontal, 16)
                    }
                    if !songs.isEmpty { popular }
                    if !albums.isEmpty { discography }
                }
                .padding(.bottom, 24)
            }

            closeButton
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    private var closeButton: some View {
        CloseSheetButton()
            .padding(.leading, 8)
            .padding(.top, 4)
    }

    private var hero: some View {
        VStack(spacing: 12) {
            ArtistAvatar(name: displayName, artistId: artistId, sample: heroTrack, size: 190)
                .shadow(color: .black.opacity(0.45), radius: 20, x: 0, y: 10)
                .padding(.top, 48)
            Text(title.isEmpty ? route.name : title)
                .font(.system(size: 30, weight: .heavy))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Text(songs.isEmpty ? "Artista" : "\(songs.count) canciones")
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)

            HStack(spacing: 14) {
                followButton
                Button {
                    Haptics.tap()
                    if let any = songs.randomElement() {
                        player.shuffle = true
                        player.play(any, in: songs, source: recentSource)
                    }
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                        .frame(width: 48, height: 48)
                }
                .disabled(songs.isEmpty)
                Spacer()
                PlayCircleButton(size: 58) {
                    Haptics.tap()
                    if let first = songs.first {
                        player.shuffle = false
                        player.play(first, in: songs, source: recentSource)
                    }
                }
                .opacity(songs.isEmpty ? 0.4 : 1)
                .disabled(songs.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    /// Botón "Seguir / Siguiendo": solo los artistas seguidos aparecen en Tu biblioteca > Artistas.
    private var followButton: some View {
        let following = library.isFollowing(name: displayName, id: artistId)
        return Button {
            Haptics.success()
            library.toggleFollow(name: displayName, id: artistId, cover: heroTrack?.cover)
        } label: {
            Text(following ? "Siguiendo" : "Seguir")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(following ? Theme.accent : .white)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .overlay(
                    Capsule().stroke(following ? Theme.accent : Color.white.opacity(0.6), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var popular: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Populares")
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, track in
                TrackRow(track: track, isCurrent: player.current?.id == track.id, index: index + 1)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 3)
                    .onTapGesture { player.play(track, in: songs, source: recentSource) }
            }
            if songs.count > 10 {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showAll.toggle() }
                } label: {
                    Text(showAll ? "Mostrar menos" : "Ver las \(songs.count) canciones")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
            }
        }
    }

    private var discography: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Discografía")
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink(value: album) {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverView(track: album.coverTrack, size: 150, corner: 4)
                                Text(album.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 150, alignment: .leading)
                                Text(["Álbum", album.year].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 12))
                                    .foregroundColor(Theme.textSecondary)
                                    .frame(width: 150, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Carga

    private func load() async {
        guard songs.isEmpty else { return }          // al volver de un álbum no se recarga
        loading = true
        error = nil
        do {
            let page = try await LiveSearch.shared.artistPage(id: route.artistId, name: route.name)
            songs = page.songs
            albums = page.albums
            resolvedId = page.artistId
            title = page.name
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "No se pudo cargar el artista."
        }
        // Sin internet (o artista no encontrado): se muestra lo que haya en tu catálogo.
        if songs.isEmpty {
            let wanted = ArtistNames.key(route.name)
            songs = store.known.filter { ArtistNames.key($0.primaryArtist) == wanted }
        }
        loading = false
        if let t = heroTrack, let c = await CoverArt.shared.dominantColor(for: t) {
            withAnimation(.easeInOut(duration: 0.4)) { tint = Color(c) }
        }
    }
}

/// Botón para cerrar la hoja (flecha hacia abajo).
struct CloseSheetButton: View {
    @EnvironmentObject var router: AppRouter

    var body: some View {
        Button {
            Haptics.tap()
            router.artistSheet = nil
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 38, height: 38)
                .background(Color.black.opacity(0.35))
                .clipShape(Circle())
        }
    }
}

/// Un álbum: portada, botón de reproducir y la lista de canciones numerada.
struct AlbumView: View {
    let album: LiveAlbum

    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var library: UserLibrary

    @State private var songs: [Track] = []
    @State private var loading = true
    @State private var error: String? = nil
    @State private var tint: Color = Color(hex: 0x3A3A3A)

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            LinearGradient(colors: [tint, Theme.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: 380)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 10) {
                        CoverView(track: album.coverTrack, size: 210, corner: 4)
                            .shadow(color: .black.opacity(0.45), radius: 20, x: 0, y: 10)
                            .padding(.top, 8)
                        Text(album.name)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                        Text(["Álbum", album.artist, album.year].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 13))
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)

                    HStack {
                        saveButton
                        Spacer()
                        PlayCircleButton(size: 58) {
                            Haptics.tap()
                            if let first = songs.first {
                                player.shuffle = false
                                player.play(first, in: songs, source: RecentItem.album(album))
                            }
                        }
                        .opacity(songs.isEmpty ? 0.4 : 1)
                        .disabled(songs.isEmpty)
                    }
                    .padding(.horizontal, 16)

                    if loading {
                        HStack { Spacer(); ProgressView().tint(.white); Spacer() }
                    }
                    if let error = error, songs.isEmpty {
                        Text(error)
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary)
                            .padding(.horizontal, 16)
                    }

                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, isCurrent: player.current?.id == track.id,
                                 index: index + 1, showCover: false)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 3)
                            .onTapGesture { player.play(track, in: songs, source: RecentItem.album(album)) }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await load() }
    }

    /// Guardar / quitar el álbum de Tu biblioteca > Álbumes.
    private var saveButton: some View {
        let saved = library.isSaved(album)
        return Button {
            Haptics.success()
            library.toggleAlbum(album)
        } label: {
            Image(systemName: saved ? "checkmark.circle.fill" : "plus.circle")
                .font(.system(size: 28))
                .foregroundColor(saved ? Theme.accent : .white)
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? "Quitar álbum de la biblioteca" : "Guardar álbum en la biblioteca")
    }

    private func load() async {
        guard songs.isEmpty else { return }
        loading = true
        error = nil
        do {
            songs = try await LiveSearch.shared.albumSongs(id: album.id)
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "No se pudo cargar el álbum."
        }
        loading = false
        if let c = await CoverArt.shared.dominantColor(for: album.coverTrack) {
            withAnimation(.easeInOut(duration: 0.4)) { tint = Color(c) }
        }
    }
}


/// Hoja con un álbum (desde Inicio, Biblioteca, Buscar o el reproductor).
struct AlbumSheet: View {
    let album: LiveAlbum
    @EnvironmentObject var router: AppRouter

    var body: some View {
        NavigationStack {
            AlbumView(album: album)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            Haptics.tap()
                            router.albumSheet = nil
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
        }
        .tint(.white)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerView(onOpen: {
                router.albumSheet = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { router.showPlayer = true }
            })
        }
        .background(Theme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

/// Una mezcla de "Hecho para ti": lista de canciones, reproducir y guardar como lista.
struct MixSheet: View {
    let mix: RecMix
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var playlists: PlaylistStore
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 8) {
                        CoverView(track: mix.tracks.first, size: 190, corner: 6)
                            .shadow(color: .black.opacity(0.45), radius: 20, x: 0, y: 10)
                        Text(mix.title)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                        Text(mix.subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)

                    HStack {
                        Button {
                            playlists.create(name: mix.title, trackIds: mix.tracks.map { $0.id })
                            mix.tracks.forEach { TrackMemory.remember($0) }
                            saved = true
                        } label: {
                            Label(saved ? "Guardada en Listas" : "Guardar como lista",
                                  systemImage: saved ? "checkmark" : "text.badge.plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(saved ? Theme.accent : .white)
                        }
                        .disabled(saved)
                        Spacer()
                        PlayCircleButton(size: 58) {
                            Haptics.tap()
                            if let first = mix.tracks.first {
                                player.shuffle = false
                                player.play(first, in: mix.tracks)
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    ForEach(Array(mix.tracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, isCurrent: player.current?.id == track.id)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 3)
                            .onTapGesture { player.play(track, in: mix.tracks) }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        router.mixSheet = nil
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
        }
        .tint(.white)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerView(onOpen: {
                router.mixSheet = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { router.showPlayer = true }
            })
        }
        .preferredColorScheme(.dark)
    }
}
