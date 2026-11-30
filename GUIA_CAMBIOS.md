# Tunify – Cambios multiusuario, Google Drive y recomendaciones con Gemini

> **Importante:** no pude compilar ni ejecutar la app (no hay Mac ni Xcode aquí). Todo está revisado a mano
> (llaves balanceadas, referencias cruzadas, sin símbolos huérfanos), pero el primer build en GitHub Actions
> puede pedir pequeñas correcciones. Si falla, pega las líneas con `error:` del paso "Compilar sin firma".

## 1. Arquitectura detectada
SwiftUI (iOS 16+), proyecto generado con XcodeGen y compilado en GitHub Actions (IPA sin firmar → SideStore).
Audio: `servidor_youtube.py` + AVPlayer. Metadatos: iTunes Search API. IA: Gemini REST (`GeminiClient`).
Antes: catálogo de 274 canciones incrustado (`catalog.json`), datos globales en `Documents/`, sin cuentas.

### Diagnóstico de las portadas
* **Inicio**: las estanterías usaban `HStack` no perezoso con hasta 274 portadas: se lanzaban ~300 descargas a la vez,
  las últimas caducaban en la cola de `URLSession` y `CoverArt` guardaba el fallo sin reintentar → quedaba el degradado.
  Arreglo: `LazyHStack`, límite de 6 descargas simultáneas (`AsyncGate`), 3 reintentos con espera y fallo temporal
  (no permanente); además, si la canción no trae portada se usa la del álbum.
* **Artistas**: iTunes **no ofrece fotos de artistas**; se usaba la portada de una canción (y nada si no había).
  Ahora `ArtistImages` (Deezer, sin clave) → portada de su álbum (iTunes) → ícono solo si ninguna existe.
* **Buscador**: los artistas sin canción en los resultados no tenían imagen; ahora siempre pasan por `ArtistAvatar`.
  Las canciones guardan `artistId` y `albumId` para abrir bien artista/álbum.

## 2. Configuración externa (una sola vez)
1. **Google Cloud Console** → crea un proyecto → *APIs y servicios* → *Biblioteca* → activa **Google Drive API**.
2. *Pantalla de consentimiento de OAuth*: tipo Externo; añade el scope `.../auth/drive.appdata`
   (no es sensible, no requiere verificación). En modo "Prueba" agrega tu correo como usuario de prueba;
   los tokens de prueba duran 7 días (publícala "En producción" para evitarlo).
3. *Credenciales* → *Crear ID de cliente OAuth* → tipo **iOS** → Bundle ID `com.usuario.tunify`
   (o el que uses en `project.yml`). Copia el **ID de cliente** (`123-abc.apps.googleusercontent.com`).
4. En `project.yml` reemplaza **los dos** `REEMPLAZA_CLIENT_ID`:
   * `GIDClientID: 123-abc.apps.googleusercontent.com`
   * `CFBundleURLSchemes: com.googleusercontent.apps.123-abc`  (el ID **sin** `.apps.googleusercontent.com`, con el prefijo invertido).
   Si quedan sin cambiar, la app muestra un aviso en vez de cerrarse.
5. Sube todo a GitHub y ejecuta *Build iOS*. XcodeGen descarga `GoogleSignIn` (Swift Package) solo.
6. Gemini: igual que antes (Ajustes → API key). Las recomendaciones solo se piden si hay comportamiento que resumir.

**Riesgo con SideStore:** SideStore suele reescribir el Bundle ID añadiendo tu Team ID. Si Google rechaza el inicio de sesión,
crea el cliente OAuth con el Bundle ID exacto que SideStore muestra para la app (y usa el mismo en `project.yml`).
El inicio de sesión de Google en apps con firma gratuita no lo pude probar.

## 3. Archivos
**Nuevos**
`Services/Cloud/AccountManager.swift` (Google Sign-In), `Services/Cloud/DriveClient.swift` (REST appDataFolder),
`Services/Cloud/CloudSync.swift` (sincronización), `Services/UserLibrary.swift` (seguidos, álbumes, recientes, búsquedas),
`Services/BehaviorStore.swift` (registro JSON de comportamiento), `Services/RecommendationService.swift` (Gemini → Inicio),
`Services/ArtistImages.swift`, `Views/ArtistAvatar.swift`, `Views/LoginView.swift` (también `UserAvatar`, `EmptyStateView`).

**Modificados**
`project.yml`, `.github/workflows/build-ios.yml`, `TunifyApp.swift`, `Models/Track.swift`, `Services/Utils.swift`,
`CatalogStore`, `TrackMemory`, `FavoritesStore`, `HistoryStore`, `PlaylistStore`, `OfflineStore` (todo por usuario),
`CoverArt`, `LiveSearch`, `DJService`, `PlayerManager`, `AppRouter`,
`Views/RootView`, `HomeView`, `LibraryView`, `SearchView`, `ArtistViews` (+ `AlbumSheet`, `MixSheet`),
`SettingsView`, `DJView`, `TrackRow`, `NowPlayingView`.

**Eliminados** (dependían del catálogo precargado): `Resources/catalog.json`, `TasteProfile.swift`, `Backup.swift`
(la copia manual la sustituye Drive), y en Ajustes "Catálogo en la nube" y "Etiquetas con IA".
Sin tocar: reproductor (AVPlayer), `StreamServer`/`StreamCache`, descargas offline, `GeminiClient`, llavero.

## 4. Cómo funciona
* **Datos por usuario**: `Documents/users/<id de Google>/…`. Otro usuario en el mismo teléfono no ve nada del anterior.
* **Drive**: un archivo `tunify-userdata.json` en `appDataFolder` con favoritos, listas, historial (últimos 1500),
  canciones referenciadas, seguidos, álbumes, recientes, búsquedas, ids de descargas, comportamiento y recomendaciones.
  Sube a los 4 s de cada cambio y al pasar a segundo plano; baja al iniciar sesión y al volver a primer plano.
  Conflictos: gana lo último escrito (documento completo). Cuenta nueva = todo vacío.
* **Descargas**: el audio queda en el teléfono; Drive guarda la lista, y Biblioteca → Descargas ofrece
  "Volver a descargar" en un dispositivo nuevo.
* **Biblioteca**: sin "Canciones". Artistas = solo seguidos (botón Seguir/Siguiendo); Álbumes = guardados con el botón «+».
* **Inicio**: avatar con inicial + saludo, cuadrícula de 6, "Escuchado recientemente", "Hecho para [nombre]" (mezclas),
  "Álbumes recomendados para ti", "Artistas que te pueden gustar", estados vacíos.
* **Gemini**: resumen compacto, p. ej. `{"artistas_top":[["Bad Bunny",34]],"canciones_top":[["Título","Artista",12]],
  "en_repeat":[…],"busquedas":[…],"favoritas":[…],"sigue":[…],"hora":"noche"}`. Gemini devuelve título+artista;
  cada sugerencia se valida buscándola en iTunes (si no existe, se descarta). Caché 6 h o 8 reproducciones nuevas.
  El DJ también usa ese resumen y ya no depende de un catálogo local.

## 5. Pruebas sugeridas
1. Abrir la app → pantalla de Google → entrar → Inicio vacío con tu inicial.
2. Buscar un artista → ver foto en la lista → Seguir → Tu biblioteca → Artistas.
3. Abrir un álbum → «+» → Tu biblioteca → Álbumes.
4. Reproducir ~10 canciones (una en repeat) → tirar de Inicio hacia abajo → mezclas de Gemini.
5. Cerrar sesión y entrar con otra cuenta: debe verse vacío. Volver a la primera: todo regresa (desde disco o Drive).

## Límites conocidos
* Los datos viejos de la versión anterior (`Documents/favorites.json`, `offline/`…) quedan sin usar; no se migran ni se borran.
* iTunes limita ~20 consultas/min: las recomendaciones se resuelven despacio (≈20 s) y por partes.
* Algunos artistas con nombre ambiguo pueden recibir la foto de otro con el mismo nombre en Deezer.
