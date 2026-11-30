import SwiftUI

struct SearchView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var library: UserLibrary
    @EnvironmentObject var behavior: BehaviorStore

    @State private var query = ""
    @FocusState private var focused: Bool

    // Resultados en tiempo real (iTunes). Los de tu catálogo salen al instante.
    @State private var liveSongs: [Track] = []
    @State private var liveArtists: [LiveArtist] = []
    @State private var liveAlbums: [LiveAlbum] = []
    @State private var isSearching = false
    @State private var liveError: String? = nil

    private let palette: [UInt32] = [0xE13300, 0x1E3264, 0x8D67AB, 0x148A08, 0xB49BC8, 0xE8115B, 0x477D95, 0xBA5D07]

    /// Géneros para explorar (solo son términos de búsqueda, no hay música incluida en la app).
    private let categories = ["Pop", "Rock", "Reggaetón", "Hip-Hop", "Latino", "Electrónica", "R&B",
                              "Indie", "Jazz", "Clásica", "Metal", "Country", "K-Pop", "Salsa", "Cumbia", "Lo-fi"]

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recents: [String] { library.searches }

    private var songs: [Track] { liveSongs }
    private var artists: [LiveArtist] { Array(liveArtists.prefix(4)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Buscar")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 16)

            searchField
                .padding(.horizontal, 16)

            if trimmed.isEmpty {
                ScrollView {
                    browse
                        .padding(.horizontal, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            } else if songs.isEmpty && artists.isEmpty && liveAlbums.isEmpty && !isSearching {
                ScrollView {
                    emptyResults
                        .padding(.horizontal, 16)
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                TrackList(tracks: songs, onPlay: { _ in
                    saveRecent(trimmed)
                    focused = false
                }) {
                    resultsHeader
                }
            }
        }
        .padding(.top, 8)
        .background(Theme.bg.ignoresSafeArea())
        .task(id: trimmed) { await runLiveSearch() }
    }

    // MARK: - Búsqueda en tiempo real

    private func runLiveSearch() async {
        guard trimmed.count >= 2 else {
            liveSongs = []
            liveArtists = []
            liveAlbums = []
            liveError = nil
            isSearching = false
            return
        }
        isSearching = true
        try? await Task.sleep(nanoseconds: 450_000_000)      // espera a que termines de escribir
        if Task.isCancelled { return }
        do {
            let result = try await LiveSearch.shared.search(trimmed)
            if Task.isCancelled { return }
            liveSongs = result.songs
            liveArtists = result.artists
            liveAlbums = result.albums
            liveError = nil
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            liveError = (error as? LocalizedError)?.errorDescription ?? "No se pudo buscar en línea."
        }
        isSearching = false
    }

    // MARK: - Piezas

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(Color.black.opacity(0.75))
            TextField("", text: $query, prompt: Text("¿Qué quieres escuchar?").foregroundColor(Color.black.opacity(0.55)))
                .foregroundColor(.black)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .onSubmit { saveRecent(trimmed) }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(Color.black.opacity(0.5))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var resultsHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !artists.isEmpty {
                SectionTitle(text: "Artistas")
                ForEach(artists) { artist in
                    Button {
                        saveRecent(trimmed)
                        focused = false
                        router.openArtist(name: artist.name, id: artist.id, sample: artist.sample)
                    } label: {
                        artistRow(artist)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !liveAlbums.isEmpty {
                SectionTitle(text: "Álbumes")
                    .padding(.top, artists.isEmpty ? 0 : 6)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(liveAlbums) { album in
                            Button {
                                saveRecent(trimmed)
                                focused = false
                                router.openAlbum(album)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    CoverView(track: album.coverTrack, size: 120, corner: 4)
                                    Text(album.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .frame(width: 120, alignment: .leading)
                                    Text(album.artist)
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.textSecondary)
                                        .lineLimit(1)
                                        .frame(width: 120, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                SectionTitle(text: "Canciones")
                if isSearching {
                    ProgressView().scaleEffect(0.8).tint(.white)
                }
            }
            .padding(.top, (artists.isEmpty && liveAlbums.isEmpty) ? 0 : 6)

            if let error = liveError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
            askDJRow
        }
    }

    private func artistRow(_ artist: LiveArtist) -> some View {
        HStack(spacing: 12) {
            ArtistAvatar(name: artist.name, artistId: artist.id, sample: artist.sample, size: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(artist.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text("Artista")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var browse: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Búsquedas recientes")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("Borrar") { library.clearSearches() }
                            .font(.system(size: 13))
                            .foregroundColor(Theme.textSecondary)
                    }
                    ForEach(recents, id: \.self) { item in
                        Button {
                            query = item
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock")
                                    .foregroundColor(Theme.textSecondary)
                                Text(item).foregroundColor(.white)
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .font(.system(size: 13))
                                    .foregroundColor(Theme.textSecondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if recents.isEmpty {
                Text("Busca canciones, artistas y álbumes")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
            }

            Text("Explorar todo")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                ForEach(Array(categories.enumerated()), id: \.offset) { index, name in
                    Button {
                        query = name
                    } label: {
                        categoryCard(name: name, color: Color(hex: palette[index % palette.count]))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 24)
    }

    /// Tarjeta de color con el nombre del género, como en Spotify.
    private func categoryCard(name: String, color: Color) -> some View {
        ZStack(alignment: .topLeading) {
            color
            Image(systemName: "music.note")
                .font(.system(size: 54, weight: .bold))
                .foregroundColor(.black.opacity(0.18))
                .rotationEffect(.degrees(20))
                .offset(x: 88, y: 40)
            Text(name)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.white)
                .padding(12)
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 100, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var askDJRow: some View {
        Button {
            saveRecent(trimmed)
            focused = false
            router.askDJ(trimmed)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundColor(Theme.accent)
                Text("Preguntar al DJ: \u{201C}\(trimmed)\u{201D}")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
            .padding(12)
            .background(Theme.surfaceHi)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var emptyResults: some View {
        VStack(spacing: 16) {
            askDJRow
            Text("No encontramos \"\(trimmed)\"")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)
            Text(liveError ?? "Revisa la ortografía o prueba con otro título o artista.")
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private func saveRecent(_ text: String) {
        guard !text.isEmpty else { return }
        library.addSearch(text)
        behavior.recordSearch(text)
    }
}
