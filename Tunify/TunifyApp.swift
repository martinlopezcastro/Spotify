import SwiftUI
import GoogleSignIn

@main
struct TunifyApp: App {
    @StateObject private var store = CatalogStore()
    @StateObject private var player = PlayerManager()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var history = HistoryStore()
    @StateObject private var dj = DJService()
    @StateObject private var playlists = PlaylistStore()
    @StateObject private var offline = OfflineStore()
    @StateObject private var router = AppRouter()
    @StateObject private var account = AccountManager()
    @StateObject private var sync = CloudSync()
    @StateObject private var library = UserLibrary()
    @StateObject private var behavior = BehaviorStore()
    @StateObject private var recs = RecommendationService()

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = UIColor.black.withAlphaComponent(0.92)
        appearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        let item = UITabBarItemAppearance()
        let dim = UIColor(white: 0.7, alpha: 1)
        item.normal.iconColor = dim
        item.normal.titleTextAttributes = [.foregroundColor: dim]
        item.selected.iconColor = .white
        item.selected.titleTextAttributes = [.foregroundColor: UIColor.white]
        appearance.stackedLayoutAppearance = item
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(favorites)
                .environmentObject(history)
                .environmentObject(dj)
                .environmentObject(playlists)
                .environmentObject(offline)
                .environmentObject(router)
                .environmentObject(account)
                .environmentObject(sync)
                .environmentObject(library)
                .environmentObject(behavior)
                .environmentObject(recs)
                .onOpenURL { url in
                    // Respaldo: el SDK de Google normalmente recibe la redirección por sí solo.
                    _ = GIDSignIn.sharedInstance.handle(url)
                }
                .preferredColorScheme(.dark)
        }
    }
}
