import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var router: AppRouter

    var body: some View {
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
        .onAppear {
            player.baseURL = store.catalog.baseURL
            player.history = history
        }
        .onReceive(store.$catalog) { player.baseURL = $0.baseURL }
        .task { await store.refresh(silent: true) }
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
