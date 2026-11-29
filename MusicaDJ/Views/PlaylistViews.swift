import SwiftUI

/// Hoja para elegir una lista (o crear una nueva) y añadir una canción.
struct AddToPlaylistSheet: View {
    let track: Track
    @EnvironmentObject var playlists: PlaylistStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Nueva lista")) {
                    TextField("Nombre de la lista", text: $newName)
                    Button("Crear y añadir") {
                        playlists.create(name: newName, trackIds: [track.id])
                        dismiss()
                    }
                    .disabled(newName.trimmed.isEmpty)
                }
                .listRowBackground(Theme.surface)

                if !playlists.playlists.isEmpty {
                    Section(header: Text("Tus listas")) {
                        ForEach(playlists.playlists) { list in
                            Button {
                                playlists.add(track.id, to: list.id)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(list.name).foregroundColor(.white)
                                    Spacer()
                                    if list.trackIds.contains(track.id) {
                                        Image(systemName: "checkmark").foregroundColor(Theme.accent)
                                    } else {
                                        Text("\(list.trackIds.count)").foregroundColor(Theme.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Añadir a lista")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Hoja para crear una lista vacía desde la biblioteca.
struct NewPlaylistSheet: View {
    @EnvironmentObject var playlists: PlaylistStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre de la lista", text: $name)
                    .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Nueva lista")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crear") {
                        playlists.create(name: name)
                        dismiss()
                    }
                    .disabled(name.trimmed.isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Detalle de una lista: reproducir, quitar canciones (deslizando) o borrar la lista.
struct PlaylistDetailView: View {
    let playlistID: UUID
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var playlist: Playlist? { playlists.playlist(playlistID) }

    private var tracks: [Track] {
        guard let p = playlist else { return [] }
        let byId = Dictionary(store.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return p.trackIds.compactMap { byId[$0] }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Text("\(tracks.count) canciones")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                    Spacer()
                    Button {
                        Task { await offline.download(tracks, base: CatalogStore.currentBaseURL) }
                    } label: {
                        Image(systemName: offline.isBatching ? "arrow.down.circle.dotted" : "arrow.down.circle")
                            .font(.system(size: 24))
                            .foregroundColor(.white)
                    }
                    .disabled(tracks.isEmpty || offline.isBatching)
                    Button {
                        if let first = tracks.first { player.play(first, in: tracks) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                            Text("Reproducir")
                        }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Theme.accent)
                        .clipShape(Capsule())
                    }
                    .disabled(tracks.isEmpty)
                }
                .padding(16)

                if tracks.isEmpty {
                    Text("Esta lista está vacía. Añade canciones con el botón de lista del reproductor o con una pulsación larga sobre una canción.")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(24)
                    Spacer()
                } else {
                    List {
                        ForEach(tracks) { track in
                            Button {
                                player.play(track, in: tracks)
                            } label: {
                                TrackRow(track: track, isCurrent: player.current?.id == track.id)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Theme.bg)
                        }
                        .onDelete { offsets in
                            // Los ids de la lista pueden incluir canciones que ya no están en el catálogo:
                            // se traduce cada posición visible al id real.
                            guard let p = playlist else { return }
                            let visible = tracks.map { $0.id }
                            let toRemove = Set(offsets.map { visible[$0] })
                            let real = IndexSet(p.trackIds.enumerated().filter { toRemove.contains($0.element) }.map { $0.offset })
                            playlists.remove(at: real, from: playlistID)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(playlist?.name ?? "Lista")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Borrar lista", role: .destructive) { confirmDelete = true }
                }
            }
            .confirmationDialog("¿Borrar esta lista?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Borrar lista", role: .destructive) {
                    playlists.delete(playlistID)
                    dismiss()
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
