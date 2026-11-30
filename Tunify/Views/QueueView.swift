import SwiftUI

/// Cola de reproducción: lo que suena ahora y lo que viene después.
struct QueueView: View {
    @EnvironmentObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss

    private var upcoming: [Track] {
        guard let i = player.currentIndex, i + 1 < player.queue.count else { return [] }
        return Array(player.queue[(i + 1)...].prefix(100))
    }

    var body: some View {
        NavigationStack {
            List {
                if let now = player.current {
                    Section(header: Text("Reproduciendo").foregroundColor(.white)) {
                        TrackRow(track: now, isCurrent: true)
                            .listRowBackground(Color.clear)
                    }
                }
                Section(header: Text("A continuación").foregroundColor(.white)) {
                    if upcoming.isEmpty {
                        Text("No hay más canciones en la cola.")
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textSecondary)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Array(upcoming.enumerated()), id: \.offset) { _, track in
                        TrackRow(track: track)
                            .contentShape(Rectangle())
                            .onTapGesture { player.play(track, in: player.queue) }
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Cola")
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
