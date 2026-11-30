import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var account: AccountManager
    @EnvironmentObject var sync: CloudSync
    @EnvironmentObject var library: UserLibrary
    @EnvironmentObject var behavior: BehaviorStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @EnvironmentObject var recs: RecommendationService
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch account.state {
            case .checking:
                splash
            case .signedOut, .signingIn:
                LoginView()
            case .signedIn:
                if sync.isLoadingInitial {
                    loading
                } else {
                    tabs
                }
            }
        }
        .onAppear {
            player.history = history
            player.behavior = behavior
            player.library = library
            sync.attach(account: account, favorites: favorites, history: history, playlists: playlists,
                        library: library, behavior: behavior, recs: recs, offline: offline)
        }
        // Cada vez que cambia la cuenta: se cargan sus datos (o se vacía todo al cerrar sesión).
        .task(id: account.profile?.id) {
            if account.profile == nil { player.stopAndClear() }
            sync.attach(account: account, favorites: favorites, history: history, playlists: playlists,
                        library: library, behavior: behavior, recs: recs, offline: offline)
            await sync.switchUser(account.profile)
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active: Task { await sync.syncNow() }
            case .background: Task { await sync.flushNow() }
            default: break
            }
        }
    }

    private var splash: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ProgressView().tint(.white)
        }
    }

    private var loading: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().tint(.white)
                Text("Cargando tu biblioteca…")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .miniPlayerInset()
                .tabItem { Label("Inicio", systemImage: "house.fill") }
                .tag(AppRouter.Tab.home)

            SearchView()
                .miniPlayerInset()
                .tabItem { Label("Buscar", systemImage: "magnifyingglass") }
                .tag(AppRouter.Tab.search)

            LibraryView()
                .miniPlayerInset()
                .tabItem { Label("Tu biblioteca", systemImage: "books.vertical.fill") }
                .tag(AppRouter.Tab.library)

            DJView()
                .miniPlayerInset()
                .tabItem { Label("DJ", systemImage: "sparkles") }
                .tag(AppRouter.Tab.dj)
        }
        .tint(.white)
        .sheet(isPresented: $router.showPlayer) {
            NowPlayingView()
                .presentationDragIndicator(.hidden)
        }
        .sheet(item: $router.artistSheet) { route in
            ArtistSheet(route: route)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $router.albumSheet) { album in
            AlbumSheet(album: album)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $router.mixSheet) { mix in
            MixSheet(mix: mix)
                .presentationDragIndicator(.visible)
        }
    }
}

extension View {
    /// Coloca el mini reproductor justo encima de la barra de pestañas.
    func miniPlayerInset() -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerView()
        }
    }
}
