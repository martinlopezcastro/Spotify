import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: CatalogStore
    @EnvironmentObject var dj: DJService
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var favorites: FavoritesStore
    @EnvironmentObject var playlists: PlaylistStore
    @EnvironmentObject var offline: OfflineStore

    @AppStorage("catalogURL") private var catalogURL = ""
    @AppStorage("geminiModel") private var geminiModel = GeminiDefaults.model
    @Environment(\.dismiss) private var dismiss

    @State private var keyInput = ""
    @State private var geminiStatus: String? = nil
    @State private var models: [String] = []
    @State private var busy = false

    @State private var shareURL: URL? = nil
    @State private var showImporter = false
    @State private var showResetConfirm = false
    @State private var backupStatus: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                catalogSection
                geminiSection
                taggingSection
                downloadsSection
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
            .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
                if let url = shareURL { ActivityView(items: [url]) }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .confirmationDialog("¿Borrar todo el historial de escucha?",
                                isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("Borrar historial", role: .destructive) { history.reset() }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Secciones

    private var catalogSection: some View {
        Section(
            header: Text("Catálogo en la nube"),
            footer: Text("URL completa de tu catalog.json, por ejemplo https://tu-dominio.r2.dev/musica/catalog.json")
        ) {
            TextField("https://…/catalog.json", text: $catalogURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)

            Button {
                Task { await store.refresh() }
            } label: {
                HStack {
                    Text("Actualizar catálogo")
                    Spacer()
                    if store.isRefreshing { ProgressView() }
                }
            }

            if let message = store.statusMessage {
                Text(message)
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

    private var taggingSection: some View {
        Section(
            header: Text("Etiquetas con IA"),
            footer: Text("Gemini no escucha el audio: deduce el ánimo por título, artista y álbum, y puede equivocarse con música poco conocida. Las etiquetas se guardan solo en este teléfono y no cambian tu catalog.json.")
        ) {
            row("Canciones sin ánimo", "\(store.untaggedCount)")

            Button {
                Task { await dj.tagMissing(store: store) }
            } label: {
                HStack {
                    Text("Etiquetar con IA")
                    Spacer()
                    if dj.isTagging { ProgressView() }
                }
            }
            .disabled(dj.isTagging || !dj.hasKey || store.untaggedCount == 0)

            if let status = dj.tagStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }

            if store.hasOverrides {
                Button("Borrar etiquetas de IA", role: .destructive) {
                    store.clearTags()
                    dj.tagStatus = nil
                }
            }
        }
        .listRowBackground(Theme.surface)
    }

    private var downloadsSection: some View {
        Section(
            header: Text("Descargas (sin internet)"),
            footer: Text("Las canciones descargadas suenan desde el teléfono sin gastar datos. Ocupan espacio del iPhone; las portadas no se descargan.")
        ) {
            row("Canciones descargadas", "\(offline.downloadedNames.count)")
            row("Espacio usado", offline.sizeText)

            Button {
                let favs = store.tracks.filter { favorites.ids.contains($0.id) }
                Task { await offline.download(favs, base: store.catalog.baseURL) }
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

    private var tasteSection: some View {
        Section(
            header: Text("Tus gustos"),
            footer: Text("El historial, los favoritos, las listas y las etiquetas viven en este teléfono. Si reinstalas la app se pueden perder: exporta una copia de vez en cuando y guárdala en Archivos.")
        ) {
            row("Reproducciones registradas", "\(history.events.count)")
            row("Favoritas", "\(favorites.ids.count)")

            Button("Exportar copia de seguridad") {
                do {
                    shareURL = try Backup.export(history: history, favorites: favorites, store: store, playlists: playlists)
                } catch {
                    backupStatus = "No se pudo exportar: \(error.localizedDescription)"
                }
            }
            Button("Restaurar desde copia") { showImporter = true }

            if let status = backupStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
            }

            Button("Borrar historial", role: .destructive) { showResetConfirm = true }
                .disabled(history.events.isEmpty)
        }
        .listRowBackground(Theme.surface)
    }

    private var stateSection: some View {
        Section(header: Text("Estado")) {
            row("Canciones", "\(store.tracks.count)")
            row("Versión del catálogo", "\(store.catalog.version)")
            row("Origen del audio", store.catalog.baseURL)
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

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                backupStatus = try Backup.restore(from: url, history: history, favorites: favorites, store: store, playlists: playlists)
            } catch {
                backupStatus = "No se pudo restaurar: \(error.localizedDescription)"
            }
        case .failure(let error):
            backupStatus = "No se pudo abrir el archivo: \(error.localizedDescription)"
        }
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
