import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    @State private var showAdd = false
    @State private var showQueue = false
    @State private var tint: Color = Color(hex: 0x3A3A3A)
    @State private var coverDrag: CGFloat = 0
    @State private var scrubbing: Double? = nil

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            LinearGradient(colors: [tint, Theme.bg],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.85))
                .ignoresSafeArea()

            GeometryReader { geo in
                VStack(spacing: 0) {
                    header
                    Spacer(minLength: 8)
                    cover(width: max(100, geo.size.width - 48))
                    Spacer(minLength: 20)
                    titleRow
                    seekBar
                    controls
                    Spacer(minLength: 12)
                    bottomRow
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 24)
            }
        }
        .task(id: player.current?.id) { await updateTint() }
        .sheet(isPresented: $showAdd) {
            if let track = player.current {
                AddToPlaylistSheet(track: track)
                    .environmentObject(playlists)
            }
        }
        .sheet(isPresented: $showQueue) {
            QueueView()
        }
    }

    /// Cierra el reproductor y abre la página del artista de la canción actual.
    private func openArtist() {
        guard let t = player.current else { return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            router.openArtist(name: t.primaryArtist, id: t.artistId ?? "", sample: t)
        }
    }

    // MARK: - Partes

    private var header: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            Spacer()
            VStack(spacing: 2) {
                Text("REPRODUCIENDO DESDE")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1)
                    .foregroundColor(.white.opacity(0.7))
                Text(player.current?.album ?? "")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                Button {
                    showAdd = true
                } label: {
                    Label("Añadir a una lista", systemImage: "text.badge.plus")
                }
                Button {
                    if let t = player.current { favorites.toggle(t) }
                } label: {
                    Label(favorites.contains(player.current) ? "Quitar de favoritas" : "Añadir a favoritas",
                          systemImage: favorites.contains(player.current) ? "heart.slash" : "heart")
                }
                Button {
                    openArtist()
                } label: {
                    Label("Ir al artista", systemImage: "person.crop.circle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            .disabled(player.current == nil)
        }
    }

    /// Portada grande. Deslizar a los lados cambia de canción.
    private func cover(width: CGFloat) -> some View {
        CoverView(track: player.current, size: width, corner: 8)
            .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 12)
            .offset(x: coverDrag)
            .opacity(1 - Double(min(abs(coverDrag), width)) / Double(width) * 0.6)
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { v in
                        if abs(v.translation.width) > abs(v.translation.height) {
                            coverDrag = v.translation.width
                        }
                    }
                    .onEnded { v in
                        let dx = v.translation.width
                        if dx < -80 {
                            swipe(forward: true, width: width)
                        } else if dx > 80 {
                            swipe(forward: false, width: width)
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { coverDrag = 0 }
                        }
                    }
            )
    }

    private func swipe(forward: Bool, width: CGFloat) {
        Haptics.tap()
        withAnimation(.easeIn(duration: 0.12)) { coverDrag = forward ? -width : width }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            if forward { player.next() } else { player.previous() }
            coverDrag = forward ? width : -width
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { coverDrag = 0 }
            }
        }
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.current?.title ?? "")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Button {
                    openArtist()
                } label: {
                    Text(player.current?.artist ?? "")
                        .font(.system(size: 16))
                        .foregroundColor(Theme.textSecondary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                if let error = player.errorMessage {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                } else if player.isLoading {
                    Text("Descargando…")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                } else if player.isSimulating {
                    Text("Modo demo (sin audio): configura el servidor de música en Ajustes.")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.tap()
                if let t = player.current { favorites.toggle(t) }
            } label: {
                Image(systemName: favorites.contains(player.current) ? "heart.fill" : "heart")
                    .font(.system(size: 24))
                    .foregroundColor(favorites.contains(player.current) ? Theme.accent : .white)
                    .frame(width: 44, height: 44)
            }
        }
    }

    /// Barra de progreso al estilo Spotify: se arrastra con el dedo y busca al soltar.
    private var seekBar: some View {
        let total = max(player.duration, 1)
        let shown = scrubbing ?? player.elapsed
        return VStack(spacing: 4) {
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let frac = CGFloat(min(max(shown / total, 0), 1))
                let thumb: CGFloat = scrubbing == nil ? 12 : 16
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.3)).frame(height: 4)
                    Capsule().fill(Color.white).frame(width: w * frac, height: 4)
                    Circle().fill(Color.white)
                        .frame(width: thumb, height: thumb)
                        .offset(x: w * frac - thumb / 2)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            let f = Double(min(max(v.location.x / w, 0), 1))
                            scrubbing = f * total
                        }
                        .onEnded { v in
                            let f = Double(min(max(v.location.x / w, 0), 1))
                            player.seek(to: f * total)
                            scrubbing = nil
                        }
                )
            }
            .frame(height: 28)

            HStack {
                Text(mmss(shown))
                Spacer()
                Text(mmss(player.duration))
            }
            .font(.system(size: 12))
            .foregroundColor(Theme.textSecondary)
        }
        .padding(.top, 8)
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.selection()
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 20))
                    .foregroundColor(player.shuffle ? Theme.accent : Color.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                Haptics.tap()
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                Haptics.tap()
                player.toggle()
            } label: {
                ZStack {
                    Circle().fill(Color.white).frame(width: 68, height: 68)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.black)
                        .offset(x: player.isPlaying ? 0 : 2)
                }
                .frame(maxWidth: .infinity)
            }
            Button {
                Haptics.tap()
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
            }
            Button {
                Haptics.selection()
                player.cycleRepeat()
            } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 20))
                    .foregroundColor(player.repeatMode == .off ? Color.white : Theme.accent)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 8)
    }

    private var bottomRow: some View {
        HStack {
            Button {
                showAdd = true
            } label: {
                Image(systemName: "text.badge.plus")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            .disabled(player.current == nil)
            Spacer()
            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 20))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            .disabled(player.current == nil)
        }
    }

    private func updateTint() async {
        guard let t = player.current else { return }
        if let c = await CoverArt.shared.dominantColor(for: t) {
            withAnimation(.easeInOut(duration: 0.5)) { tint = Color(c) }
        } else {
            withAnimation(.easeInOut(duration: 0.5)) { tint = Color(hex: 0x3A3A3A) }
        }
    }
}
