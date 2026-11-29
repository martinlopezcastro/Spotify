import SwiftUI

@main
struct MusicaDJApp: App {
    @StateObject private var store = CatalogStore()
    @StateObject private var player = PlayerManager()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var history = HistoryStore()
    @StateObject private var dj = DJService()
    @StateObject private var playlists = PlaylistStore()
    @StateObject private var offline = OfflineStore()
    @StateObject private var router = AppRouter()

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1)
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
                .preferredColorScheme(.dark)
        }
    }
}
