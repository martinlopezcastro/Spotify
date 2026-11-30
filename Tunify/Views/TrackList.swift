import SwiftUI

/// Lista de canciones con gestos nativos de iPhone:
/// deslizar a la derecha = reproducir luego, deslizar a la izquierda = favorita / añadir a lista,
/// pulsación larga = menú, tirar de la lista cierra el teclado.
struct TrackList<Header: View>: View {
    let tracks: [Track]
    var context: [Track]? = nil
    var onPlay: ((Track) -> Void)? = nil
    let header: Header

    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @State private var addTarget: Track? = nil

    init(tracks: [Track], context: [Track]? = nil, onPlay: ((Track) -> Void)? = nil,
         @ViewBuilder header: () -> Header) {
        self.tracks = tracks
        self.context = context
        self.onPlay = onPlay
        self.header = header()
    }

    private let rowInsets = EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)

    var body: some View {
        List {
            header
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(rowInsets)

            ForEach(tracks) { track in
                TrackRow(track: track, isCurrent: player.current?.id == track.id)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onPlay?(track)
                        player.play(track, in: context ?? tracks)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets)
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            Haptics.success()
                            player.playNext(track)
                        } label: {
                            Label("Reproducir luego", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        .tint(Theme.accent)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button {
                            Haptics.success()
                            favorites.toggle(track)
                        } label: {
                            Label(favorites.contains(track) ? "Quitar" : "Favorita",
                                  systemImage: favorites.contains(track) ? "heart.slash.fill" : "heart.fill")
                        }
                        .tint(.pink)
                        Button {
                            addTarget = track
                        } label: {
                            Label("Lista", systemImage: "text.badge.plus")
                        }
                        .tint(.blue)
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $addTarget) { t in
            AddToPlaylistSheet(track: t)
                .environmentObject(playlists)
        }
    }
}

extension TrackList where Header == EmptyView {
    init(tracks: [Track], context: [Track]? = nil, onPlay: ((Track) -> Void)? = nil) {
        self.init(tracks: tracks, context: context, onPlay: onPlay) { EmptyView() }
    }
}
