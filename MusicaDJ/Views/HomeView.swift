import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var dj: DJService
    @EnvironmentObject var router: AppRouter
    @State private var showSettings = false

    private struct Tile: Identifiable {
        let title: String
        let tracks: [Track]
        var id: String { title }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour < 5 { return "Buenas noches" }
        if hour < 12 { return "Buenos días" }
        if hour < 20 { return "Buenas tardes" }
        return "Buenas noches"
    }

    private var tiles: [Tile] {
        var result = [Tile(title: "Todas mis canciones", tracks: store.tracks)]
        let favs = store.tracks.filter { favorites.ids.contains($0.id) }
        if !favs.isEmpty { result.append(Tile(title: "Tus favoritas", tracks: favs)) }
        for genre in store.genres.prefix(5) {
            result.append(Tile(title: genre, tracks: store.tracks.filter { $0.genre == genre }))
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text(greeting)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                    }
                }

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(tiles) { tile in
                        Button {
                            if let first = tile.tracks.first {
                                player.play(first, in: tile.tracks)
                            }
                        } label: {
                            HStack(spacing: 0) {
                                CoverView(track: tile.tracks.first, size: 52, corner: 0)
                                Text(tile.title)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .padding(.horizontal, 10)
                                Spacer(minLength: 0)
                            }
                            .frame(height: 52)
                            .background(Theme.surfaceHi)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }

                djCard

                shelf(title: "Tu música", tracks: store.tracks)

                ForEach(Array(store.moods.prefix(3)), id: \.self) { mood in
                    shelf(title: mood, tracks: store.tracks.filter { $0.mood == mood })
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Theme.bg.ignoresSafeArea())
        .refreshable { await store.refresh() }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(dj)
                .environmentObject(history)
                .environmentObject(favorites)
                .environmentObject(playlists)
                .environmentObject(offline)
        }
    }

    private var djCard: some View {
        Button {
            router.tab = .dj
        } label: {
            djCardContent
        }
        .buttonStyle(.plain)
    }

    private var djCardContent: some View {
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

    @ViewBuilder
    private func shelf(title: String, tracks: [Track]) -> some View {
        if !tracks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(tracks) { track in
                            Button {
                                player.play(track, in: tracks)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverView(track: track, size: 140)
                                    Text(track.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .frame(width: 140, alignment: .leading)
                                    Text(track.artist)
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
}
