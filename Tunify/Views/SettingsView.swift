import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var dj: DJService
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore
    @EnvironmentObject var account: AccountManager
    @EnvironmentObject var sync: CloudSync
    @EnvironmentObject var recs: RecommendationService
    @EnvironmentObject var behavior: BehaviorStore
    @EnvironmentObject var library: UserLibrary
    @EnvironmentObject var player: PlayerManager

    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("serverToken") private var serverToken = ""
    @AppStorage("autoCovers") private var autoCovers = true
    @AppStorage("geminiModel") private var geminiModel = GeminiDefaults.model
    @Environment(\.dismiss) private var dismiss

    @State private var serverStatus: String? = nil
    @State private var keyInput = ""
    @State private var geminiStatus: String? = nil
    @State private var models: [String] = []
    @State private var busy = false

    @State private var showResetConfirm = false
    @State private var showSignOut = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                syncSection
                serverSection
                geminiSection
                recommendationsSection
                downloadsSection
                coversSection
                tasteSection
                stateSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Listo") { dismiss() }
                }
            }
            .confirmationDialog("¿Borrar todo el historial de escucha?",
                                isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Borrar historial", role: .destructive) { history.reset() }
            }
            .confirmationDialog("¿Cerrar sesión?", isPresented: $showSignOut, titleVisibility: .visible) {
                Button("Cerrar sesión", role: .destructive) {
                    Task {
                        await sync.flushNow()          // sube lo pendiente antes de salir
                        player.stopAndClear()
                        dj.reset()
                        account.signOut()
                        dismiss()
                    }
                }
            } message: {
                Text("Tus datos quedan guardados en tu Google Drive y volverán al iniciar sesión.")
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Secciones

    private var serverSection: some View {
        Section(
            header: Text("Servidor de música (YouTube)"),
            footer: Text("Dirección del script tools/servidor_youtube.py, por ejemplo http://192.168.1.20:8000 o la URL https de tu túnel. Cada canción se descarga al darle play y se borra al pasar a la siguiente. Si pusiste una clave en el servidor (TUNIFY_TOKEN), escríbela también aquí.")
        ) {
            TextField("http://…:8000", text: $serverURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)

            SecureField("Clave del servidor (opcional)", text: $serverToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

            Button("Probar conexión") {
                serverStatus = "Probando…"
                Task { serverStatus = await StreamServer.ping() }
            }
            .disabled(serverURL.trimmed.isEmpty)

            if let status = serverStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private var geminiSection: some View {
        Section(
            header: Text("DJ con Gemini"),
            footer: Text("Consigue la clave gratis en aistudio.google.com. Se guarda en el llavero del iPhone. Al pedir música se envían a Google los títulos y artistas de tu catálogo y un resumen de tus gustos (no el audio). En el plan gratuito Google puede usar esos datos para mejorar sus productos.")
        ) {
            SecureField("Pega tu API key de Gemini", text: $keyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

            Button("Guardar clave") {
                dj.saveKey(keyInput)
                keyInput = ""
                geminiStatus = dj.hasKey ? "Clave guardada." : nil
            }
            .disabled(keyInput.trimmed.isEmpty)

            if dj.hasKey {
                Label("Clave guardada en el llavero", systemImage: "checkmark.seal.fill")
                    .foregroundColor(Theme.accent)
                Button("Borrar clave", role: .destructive) {
                    dj.deleteKey()
                    geminiStatus = nil
                }
            }

            TextField("Modelo (ej. \(GeminiDefaults.model))", text: $geminiModel)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

            Button {
                Task { await loadModels() }
            } label: {
                HStack {
                    Text("Ver modelos disponibles")
                    Spacer()
                    if busy { ProgressView() }
                }
            }
            .disabled(busy || !dj.hasKey)

            if !models.isEmpty {
                Menu("Elegir de la lista (\(models.count))") {
                    ForEach(models, id: \.self) { name in
                        Button(name) { geminiModel = name }
                    }
                }
            }

            Button {
                Task { await runTest() }
            } label: {
                Text("Probar conexión")
            }
            .disabled(busy || !dj.hasKey)

            if let status = geminiStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private var accountSection: some View {
        Section(header: Text("Cuenta")) {
            HStack(spacing: 14) {
                UserAvatar(size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.profile?.name ?? "Sin sesión")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                    Text(account.profile?.email ?? "")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                }
            }
            .padding(.vertical, 4)
            Button("Cerrar sesión", role: .destructive) { showSignOut = true }
        }
        .listRowBackground(Theme.surface)
    }

    private var syncSection: some View {
        Section(
            header: Text("Sincronización con Google Drive"),
            footer: Text("Favoritos, listas, historial, artistas seguidos, álbumes guardados, búsquedas, recomendaciones y la lista de tus descargas se guardan en una carpeta privada de la app en tu Drive. El audio descargado se queda en este teléfono.")
        ) {
            if !account.driveGranted {
                Label("Falta el permiso de Drive", systemImage: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Button("Conceder acceso a Drive") { account.grantDriveAccess() }
            }
            row("Última sincronización", sync.lastSync.map { Self.timeFormatter.string(from: $0) } ?? "Aún no")
            Button {
                Task { await sync.syncNow() }
            } label: {
                HStack {
                    Text("Sincronizar ahora")
                    Spacer()
                    if sync.isSyncing { ProgressView() }
                }
            }
            .disabled(sync.isSyncing)
            if let error = sync.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es")
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private var recommendationsSection: some View {
        Section(
            header: Text("Recomendaciones"),
            footer: Text("Gemini recibe un resumen compacto (artistas y canciones más escuchados, repeticiones, búsquedas y favoritas), nunca el audio. Se actualiza solo cada pocas horas o al tirar de Inicio hacia abajo.")
        ) {
            Button {
                Task {
                    await recs.refresh(force: true, dj: dj, behavior: behavior, favorites: favorites,
                                       library: library, store: store)
                }
            } label: {
                HStack {
                    Text("Regenerar recomendaciones")
                    Spacer()
                    if recs.isLoading { ProgressView() }
                }
            }
            .disabled(recs.isLoading || !dj.hasKey)
            if let date = recs.generatedAt {
                row("Generadas", Self.timeFormatter.string(from: date))
            }
            if let error = recs.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private var downloadsSection: some View {
        Section(
            header: Text("Descargas (sin internet)"),
            footer: Text("Las canciones descargadas suenan desde el teléfono sin gastar datos. Ocupan espacio del iPhone; las portadas se guardan en caché al verlas.")
        ) {
            row("Canciones descargadas", "\(offline.downloadedNames.count)")
            row("Espacio usado", offline.sizeText)

            Button {
                let favs = store.known.filter { favorites.ids.contains($0.id) }
                Task { await offline.download(favs) }
            } label: {
                HStack {
                    Text("Descargar mis favoritas")
                    Spacer()
                    if offline.isBatching { ProgressView() }
                }
            }
            .disabled(offline.isBatching || favorites.ids.isEmpty)

            if let status = offline.status {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }

            Button("Quitar todas las descargas", role: .destructive) { offline.removeAll() }
                .disabled(offline.downloadedNames.isEmpty || offline.isBatching)
        }
        .listRowBackground(Theme.surface)
    }

    private var coversSection: some View {
        Section(
            header: Text("Portadas"),
            footer: Text("Las portadas se cargan directo y se guardan en el teléfono. Si una imagen falla, Tunify le pide a iTunes (Apple) la portada vigente de esa canción por su id; solo se envía ese número o el nombre de la canción, nunca tu audio.")
        ) {
            Toggle("Buscar portadas automáticamente", isOn: $autoCovers)
                .tint(Theme.accent)
        }
        .listRowBackground(Theme.surface)
    }

    private var tasteSection: some View {
        Section(
            header: Text("Tus gustos"),
            footer: Text("Tu historial, favoritos y listas se sincronizan con tu cuenta de Google. Borrar el historial también lo borra de Drive en la próxima sincronización.")
        ) {
            row("Reproducciones registradas", "\(history.events.count)")
            row("Favoritas", "\(favorites.ids.count)")
            row("Artistas que sigues", "\(library.followedArtists.count)")
            row("Álbumes guardados", "\(library.savedAlbums.count)")
            Button("Borrar historial", role: .destructive) { showResetConfirm = true }
                .disabled(history.events.isEmpty)
        }
        .listRowBackground(Theme.surface)
    }

    private var stateSection: some View {
        Section(header: Text("Estado")) {
            row("Canciones conocidas", "\(store.known.count)")
            row("Origen del audio", StreamServer.baseURL?.host ?? "Sin servidor (modo demo)")
        }
        .listRowBackground(Theme.surface)
    }

    // MARK: - Acciones

    @MainActor
    private func loadModels() async {
        busy = true
        defer { busy = false }
        do {
            models = try await dj.availableModels()
            geminiStatus = models.isEmpty
                ? "Tu clave no devolvió modelos de texto."
                : "Encontré \(models.count) modelos. Elige uno de la lista."
        } catch {
            geminiStatus = error.localizedDescription
        }
    }

    @MainActor
    private func runTest() async {
        busy = true
        geminiStatus = "Probando…"
        defer { busy = false }
        geminiStatus = await dj.testConnection()
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
            Spacer()
            Text(value)
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}
