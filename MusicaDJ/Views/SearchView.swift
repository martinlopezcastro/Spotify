import SwiftUI

struct SearchView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var router: AppRouter

    @State private var query = ""
    @AppStorage("recentSearches") private var recentRaw = ""
    @FocusState private var focused: Bool

    private let palette: [UInt32] = [0xE13300, 0x1E3264, 0x8D67AB, 0x148A08, 0xB49BC8, 0xE8115B, 0x477D95, 0xBA5D07]

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recents: [String] { recentRaw.split(separator: "\n").map { String($0) } }
    private var results: [Track] { SearchEngine.search(trimmed, in: store.tracks) }
    private var categories: [String] { store.genres + store.moods }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Buscar")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)

            searchField

            ScrollView {
                if trimmed.isEmpty {
                    browse
                } else {
                    resultsList
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Theme.bg.ignoresSafeArea())
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(Color.black.opacity(0.7))
            TextField("", text: $query, prompt: Text("¿Qué quieres escuchar?").foregroundColor(.gray))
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
        .padding(.vertical, 11)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var browse: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !recents.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Búsquedas recientes")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("Borrar") { recentRaw = "" }
                            .font(.system(size: 13))
                            .foregroundColor(Theme.textSecondary)
                    }
                    ForEach(recents, id: \.self) { item in
                        Button {
                            query = item
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "clock")
                                    .foregroundColor(Theme.textSecondary)
                                Text(item).foregroundColor(.white)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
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
                        Text(name)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                            .background(Color(hex: palette[index % palette.count]))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 24)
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

    @ViewBuilder
    private var resultsList: some View {
        if results.isEmpty {
            VStack(spacing: 16) {
                askDJRow
                Text("No encontramos \"\(trimmed)\"")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                Text("Revisa la ortografía o prueba con otro título, artista o género.")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                askDJRow
                ForEach(results) { track in
                    Button {
                        saveRecent(trimmed)
                        focused = false
                        player.play(track, in: results)
                    } label: {
                        TrackRow(track: track, isCurrent: player.current?.id == track.id)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private func saveRecent(_ text: String) {
        guard !text.isEmpty else { return }
        var list = recents.filter { $0.lowercased() != text.lowercased() }
        list.insert(text, at: 0)
        recentRaw = list.prefix(8).joined(separator: "\n")
    }
}
