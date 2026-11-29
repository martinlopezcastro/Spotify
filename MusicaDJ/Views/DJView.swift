import SwiftUI

struct DJView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var dj: DJService
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @State private var savedMessages = Set<UUID>()

    @State private var input = ""
    @State private var showSettings = false
    @FocusState private var focused: Bool

    private let suggestions = [
        "Algo tranquilo para estudiar",
        "Energía para el gimnasio",
        "Música para un viaje largo",
        "Sorpréndeme con algo que casi no escucho"
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if dj.messages.isEmpty { intro }
                        ForEach(dj.messages) { message in
                            messageView(message).id(message.id)
                        }
                        if dj.isThinking { thinkingRow.id("thinking") }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: dj.messages.count) { _ in scrollToEnd(proxy) }
                .onChange(of: dj.isThinking) { _ in scrollToEnd(proxy) }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { inputBar }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(dj)
                .environmentObject(history)
                .environmentObject(favorites)
                .environmentObject(playlists)
                .environmentObject(offline)
        }
        .onAppear { consumePending() }
        .onChange(of: router.pendingPrompt) { _ in consumePending() }
    }

    // MARK: - Partes

    private var header: some View {
        HStack {
            Text("DJ")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)
            Image(systemName: "sparkles")
                .foregroundColor(Theme.accent)
            Spacer()
            if !dj.messages.isEmpty {
                Button {
                    dj.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                }
            }
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Pídeme música con tus palabras.")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
            Text("Elijo canciones de tu catálogo según lo que pidas, lo que sueles escuchar y lo que saltas.")
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)

            if !dj.hasKey {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Falta tu API key de Gemini")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                    Text("Pégala una vez en Ajustes. Se guarda en el llavero del iPhone.")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                    Button("Abrir ajustes") { showSettings = true }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Theme.accent)
                        .clipShape(Capsule())
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Button {
                send(DJService.mixPrompt)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                    Text("Mezcla para ahora")
                        .font(.system(size: 16, weight: .bold))
                    Spacer()
                }
                .foregroundColor(.white)
                .padding(16)
                .background(
                    LinearGradient(colors: [Color(hex: 0x1DB954), Color(hex: 0x0B6E32)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)

            ForEach(suggestions, id: \.self) { text in
                Button {
                    send(text)
                } label: {
                    HStack {
                        Text(text)
                            .font(.system(size: 14))
                            .foregroundColor(.white)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceHi)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func messageView(_ message: DJMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 56)
                Text(message.text)
                    .font(.system(size: 15))
                    .foregroundColor(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundColor(message.isError ? Color.red : Theme.accent)
                        .padding(.top, 2)
                    Text(message.text)
                        .font(.system(size: 15))
                        .foregroundColor(message.isError ? Color.red : Color.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !message.tracks.isEmpty { trackBlock(message) }
            }
        }
    }

    private func trackBlock(_ message: DJMessage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(message.title ?? "Selección del DJ")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Text("\(message.tracks.count) canciones")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                }
                Spacer()
                Button {
                    if let first = message.tracks.first {
                        player.play(first, in: message.tracks)
                    }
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
            }
            Button {
                playlists.create(name: message.title ?? "Selección del DJ", trackIds: message.tracks.map { $0.id })
                savedMessages.insert(message.id)
            } label: {
                Label(savedMessages.contains(message.id) ? "Guardada en Listas" : "Guardar como lista",
                      systemImage: savedMessages.contains(message.id) ? "checkmark" : "text.badge.plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(savedMessages.contains(message.id) ? Theme.accent : Color.white)
            }
            .disabled(savedMessages.contains(message.id))

            ForEach(message.tracks) { track in
                Button {
                    player.play(track, in: message.tracks)
                } label: {
                    TrackRow(track: track, isCurrent: player.current?.id == track.id)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var thinkingRow: some View {
        HStack(spacing: 8) {
            ProgressView().tint(.white)
            Text("Armando tu selección…")
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            Button {
                send(DJService.mixPrompt)
            } label: {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.surfaceHi)
                    .clipShape(Circle())
            }
            .disabled(dj.isThinking)

            TextField("", text: $input,
                      prompt: Text("Pídele algo al DJ…").foregroundColor(.gray),
                      axis: .vertical)
                .lineLimit(1...3)
                .foregroundColor(.black)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(input) }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 20))

            Button {
                send(input)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent)
                    .clipShape(Circle())
            }
            .disabled(dj.isThinking || input.trimmed.isEmpty)
            .opacity(dj.isThinking || input.trimmed.isEmpty ? 0.5 : 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.bg)
    }

    // MARK: - Acciones

    private func send(_ text: String) {
        let clean = text.trimmed
        guard !clean.isEmpty, !dj.isThinking else { return }
        input = ""
        focused = false
        let tracks = store.tracks
        let events = history.events
        let favs = favorites.ids
        Task { await dj.ask(clean, tracks: tracks, events: events, favorites: favs) }
    }

    private func consumePending() {
        guard let prompt = router.pendingPrompt else { return }
        router.pendingPrompt = nil
        send(prompt)
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation {
            if dj.isThinking {
                proxy.scrollTo("thinking", anchor: .bottom)
            } else if let last = dj.messages.last {
                proxy.scrollTo(last.id, anchor: .top)
            }
        }
    }
}
