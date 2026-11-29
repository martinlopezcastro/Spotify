# MúsicaDJ

Reproductor de música tipo Spotify para iPhone, hecho en SwiftUI y compilado desde Windows con GitHub Actions.

## Estructura
```
project.yml                  Definición del proyecto (XcodeGen; genera el .xcodeproj en la nube)
.github/workflows/build-ios.yml   Compila y publica MusicaDJ.ipa
MusicaDJ/
  MusicaDJApp.swift          Punto de entrada
  Models/Track.swift         Track y Catalog
  Services/                  CatalogStore, SearchEngine, PlayerManager
  Theme/Theme.swift          Colores
  Views/                     Pantallas
  Resources/catalog.json     Catálogo de EJEMPLO (Fase 4: pasa a la nube)
```

## Pasos para compilar e instalar
1. Crea un repositorio en GitHub (público = Actions gratis e ilimitado).
2. Sube TODO el contenido de esta carpeta, incluida `.github`. Con GitHub Desktop es lo más fácil.
3. En GitHub: pestaña **Actions** -> **Build iOS (IPA sin firmar)** -> **Run workflow**.
4. Espera unos minutos. Si queda verde, ve a **Releases** y descarga `MusicaDJ.ipa` (tag `latest-build`).
5. Instala SideStore en el iPhone siguiendo docs.sidestore.io y, desde SideStore, instala el `.ipa`.
6. Activa el **Modo desarrollador** en Ajustes del iPhone si iOS lo pide.

## Si el build falla
Abre la ejecución en Actions, entra al paso que falló y copia las líneas con `error:`. Pégalas en el chat para corregirlas.

## Formato de catalog.json
```json
{
  "version": 1,
  "baseURL": "https://TU-DOMINIO.r2.dev/musica",
  "tracks": [
    {"id": "t001", "title": "…", "artist": "…", "album": "…",
     "file": "archivo.mp3", "duration": 201, "cover": null,
     "genre": "Pop", "mood": "Relax"}
  ]
}
```
URL de cada canción = `baseURL` + `/` + `file`.

## DJ con Gemini (Fase 6)
1. Crea una API key gratis en aistudio.google.com.
2. En la app: Ajustes (engranaje) -> DJ con Gemini -> pega la clave -> **Guardar clave**.
3. **Ver modelos disponibles** y elige uno; **Probar conexión** confirma que funciona.
4. Pestaña **DJ**: pide música con tus palabras o usa **Mezcla para ahora**.

Privacidad: al pedir música se envían a Google los títulos/artistas del catálogo y un resumen de tus gustos, no el audio ni la clave de la nube.

## Otras funciones
- **Listas**: pulsación larga sobre una canción -> Añadir a una lista; Biblioteca -> Listas.
- **Descargas**: pulsación larga -> Descargar; Biblioteca -> Descargas; Ajustes -> Descargar mis favoritas. Suenan sin internet.
- **Favoritos**: corazón en el reproductor.
- **Copia de seguridad**: Ajustes -> Tus gustos (historial, favoritos, listas y etiquetas).
