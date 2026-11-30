import SwiftUI

/// Inicio al estilo Spotify: saludo + avatar, cuadrícula rápida, recientes y recomendaciones de Gemini.
struct HomeView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var library: UserLibrary
    @EnvironmentObject var behavior: BehaviorStore
    @EnvironmentObject var recs: RecommendationService
    @EnvironmentObject var account: AccountManager
    @EnvironmentObject var dj: DJService
    @EnvironmentObject var router: AppRouter
    @State private var showSettings = false

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour < 5 { return "Buenas noches" }
        if hour < 12 { return "Buenos días" }
        if hour < 20 { return "Buenas tardes" }
        return "Buenas noches"
    }

    private var firstName: String { account.profile?.shortName ?? "ti" }

    private var favoriteTracks: [Track] {
        store.known.filter { favorites.ids.contains($0.id) }
    }

    private var isBrandNew: Bool {
        library.recents.isEmpty && favorites.ids.isEmpty && recs.isEmpty
    }

    /// Canciones recientes en orden, para usarlas como cola al tocar una.
    private var recentTracks: [Track] {
        library.recents.filter { $0.kind == .track }.compactMap { store.byID[$0.refId] }
    }

    private enum Quick: Identifiable {
        case favorites(Int)
        case recent(RecentItem)
        var id: String {
            switch self {
            case .favorites: return "fav"
            case .recent(let r): return r.id
            }
        }
    }

    /// Hasta 6 accesos: "Canciones que te gustan" (si hay) + lo último que escuchaste.
    private var quickTiles: [Quick] {
        var result: [Quick] = []
        if !favorites.ids.isEmpty { result.append(.favorites(favorites.ids.count)) }
        for item in library.recents where result.count < 6 { result.append(.recent(item)) }
        if result.count > 1 && result.count % 2 == 1 { result.removeLast() }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                topBar
                chips

                if isBrandNew {
                    emptyHome
                } else {
                    quickGrid
                    recentShelf
                    madeForYou
                    albumsShelf
                    artistsShelf
                }
                djCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(
            ZStack(alignment: .top) {
                Theme.bg
                LinearGradient(colors: [Color(hex: 0x1E5C3A).opacity(0.65), Color.clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 320)
            }
            .ignoresSafeArea()
        )
        .refreshable { await loadRecs(force: true) }
        .task { await loadRecs(force: false) }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private func loadRecs(force: Bool) async {
        await recs.refresh(force: force, dj: dj, behavior: behavior, favorites: favorites,
                           library: library, store: store)
    }

    // MARK: - Barra superior

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                showSettings = true
            } label: {
                UserAvatar(size: 36)
            }
            Text(greeting)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.white)
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
            }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Favoritas") { router.openLibrary("Favoritas") }
                chip("Listas") { router.openLibrary("Listas") }
                chip("Descargas") { router.openLibrary("Descargas") }
                chip("Artistas") { router.openLibrary("Artistas") }
                chip("Álbumes") { router.openLibrary("Álbumes") }
                chip("DJ") { router.tab = .dj }
            }
        }
    }

    private func chip(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Estado vacío (cuenta nueva)

    private var emptyHome: some View {
        VStack(spacing: 8) {
            EmptyStateView(
                symbol: "music.note.house",
                title: "Aquí empieza tu música",
                message: "Busca una canción o un artista y empieza a escuchar. Lo último que reproduzcas y las recomendaciones que Gemini arme para ti aparecerán en esta pantalla.",
                actionTitle: "Buscar música",
                action: { router.tab = .search }
            )
            if !dj.hasKey {
                Button {
                    showSettings = true
                } label: {
                    Label("Añade tu API key de Gemini para recibir recomendaciones", systemImage: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.accent)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Cuadrícula rápida

    @ViewBuilder
    private var quickGrid: some View {
        let tiles = quickTiles
        if !tiles.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(tiles) { tile in
                    Button {
                        open(tile)
                    } label: {
                        tileLabel(tile)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func open(_ tile: Quick) {
        switch tile {
        case .favorites:
            router.openLibrary("Favoritas")
        case .recent(let item):
            open(item)
        }
    }

    private func open(_ item: RecentItem) {
        switch item.kind {
        case .track:
            guard let t = store.byID[item.refId] else { return }
            let queue = recentTracks.isEmpty ? [t] : recentTracks
            player.play(t, in: queue)
        case .album:
            router.openAlbum(item.asAlbum)
        case .artist:
            router.openArtist(name: item.title, id: item.artistId ?? "", sample: nil)
        }
    }

    private func tileLabel(_ tile: Quick) -> some View {
        HStack(spacing: 0) {
            switch tile {
            case .favorites:
                ZStack {
                    LinearGradient(colors: [Color(hex: 0x4A22E5), Color(hex: 0x9FB8E0)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                }
                .frame(width: 56, height: 56)
                Text("Canciones que te gustan")
                    .tileTitle()
            case .recent(let item):
                recentImage(item, size: 56, corner: 0)
                Text(item.title)
                    .tileTitle()
            }
            Spacer(minLength: 0)
        }
        .frame(height: 56)
        .background(Color.white.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    @ViewBuilder
    private func recentImage(_ item: RecentItem, size: CGFloat, corner: CGFloat) -> some View {
        if item.kind == .artist {
            ArtistAvatar(name: item.title, artistId: item.artistId ?? "", size: size, corner: corner == 0 ? 0 : nil)
        } else {
            CoverView(track: store.byID[item.refId] ?? item.coverTrack, size: size, corner: corner)
        }
    }

    // MARK: - Escuchado recientemente

    @ViewBuilder
    private var recentShelf: some View {
        if !library.recents.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Escuchado recientemente")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(library.recents) { item in
                            Button {
                                open(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    recentImage(item, size: 140, corner: item.kind == .artist ? 70 : 4)
                                    Text(item.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .frame(width: 140, alignment: .leading)
                                    Text(subtitle(for: item))
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.textSecondary)
                                        .lineLimit(1)
                                        .frame(width: 140, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func subtitle(for item: RecentItem) -> String {
        switch item.kind {
        case .track: return "Canción · " + item.subtitle
        case .album: return "Álbum · " + item.subtitle
        case .artist: return "Artista"
        }
    }

    // MARK: - Hecho para [nombre]

    @ViewBuilder
    private var madeForYou: some View {
        if !recs.mixes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    SectionTitle(text: "Hecho para \(firstName)")
                    if recs.isLoading { ProgressView().scaleEffect(0.8).tint(.white) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(recs.mixes) { mix in
                            Button {
                                router.openMix(mix)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack(alignment: .bottomLeading) {
                                        CoverView(track: mix.tracks.first, size: 150, corner: 4)
                                        LinearGradient(colors: [Color.clear, Color.black.opacity(0.75)],
                                                       startPoint: .center, endPoint: .bottom)
                                        Text(mix.title)
                                            .font(.system(size: 15, weight: .heavy))
                                            .foregroundColor(.white)
                                            .lineLimit(2)
                                            .padding(8)
                                            .frame(width: 150, alignment: .leading)
                                    }
                                    .frame(width: 150, height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    Text(mix.subtitle)
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.textSecondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .frame(width: 150, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        } else {
            recsPlaceholder
        }
    }

    /// Mientras no hay mezclas: cargando, error, o aviso de qué hace falta.
    @ViewBuilder
    private var recsPlaceholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Hecho para \(firstName)")
            if recs.isLoading {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Gemini está armando tus mezclas…")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textSecondary)
                }
            } else if !dj.hasKey {
                Button {
                    showSettings = true
                } label: {
                    Text("Añade tu API key de Gemini en Ajustes para recibir mezclas, álbumes y artistas pensados para ti.")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
            } else if let error = recs.errorMessage {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundColor(.red)
                Button("Reintentar") { Task { await loadRecs(force: true) } }
                    .font(.system(size: 13, weight: .bold))
            } else {
                Text("Escucha unas cuantas canciones y tus mezclas aparecerán aquí. También puedes tirar de la pantalla hacia abajo para actualizar.")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }

    // MARK: - Álbumes y artistas recomendados

    @ViewBuilder
    private var albumsShelf: some View {
        if !recs.albums.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Álbumes recomendados para ti")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(recs.albums) { album in
                            Button {
                                router.openAlbum(album)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverView(track: album.coverTrack, size: 150, corner: 4)
                                    Text(album.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .frame(width: 150, alignment: .leading)
                                    Text(album.artist)
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.textSecondary)
                                        .lineLimit(1)
                                        .frame(width: 150, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var artistsShelf: some View {
        if !recs.artists.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "Artistas que te pueden gustar")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(recs.artists, id: \.self) { name in
                            Button {
                                router.openArtist(name: name)
                            } label: {
                                VStack(spacing: 8) {
                                    ArtistAvatar(name: name, size: 130)
                                    Text(name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .frame(width: 130)
                                    Text("Artista")
                                        .font(.system(size: 12))
                                        .foregroundColor(Theme.textSecondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var djCard: some View {
        Button {
            router.tab = .dj
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                VStack(alignment: .leading, spacing: 4) {
                    Text("DJ con Gemini")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Text("Pídele música con tus palabras o toca para una mezcla según tus gustos.")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(
                LinearGradient(
                    colors: [Color(hex: 0x1DB954), Color(hex: 0x0B6E32)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

private extension Text {
    func tileTitle() -> some View {
        self.font(.system(size: 13, weight: .bold))
            .foregroundColor(.white)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10)
    }
}
