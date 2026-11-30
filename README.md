# Tunify

Reproductor de música tipo Spotify para iPhone, hecho en SwiftUI y compilado desde Windows con GitHub Actions.

## Estructura
```
project.yml                  Definición del proyecto (XcodeGen; genera el .xcodeproj en la nube)
.github/workflows/build-ios.yml   Compila y publica Tunify.ipa
Tunify/
  TunifyApp.swift          Punto de entrada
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
4. Espera unos minutos. Si queda verde, ve a **Releases** y descarga `Tunify.ipa` (tag `latest-build`).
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

## Portadas
- Si una canción trae `cover` en `catalog.json`, se usa esa imagen (baseURL + ruta).
- Si no, Tunify busca la portada del álbum en iTunes (artista + álbum, sin clave) y la guarda en el teléfono. Se puede apagar en Ajustes -> Portadas.
- La portada también aparece en la pantalla de bloqueo y el Centro de control, y tiñe el fondo del reproductor.

## Gestos
- Mini-reproductor: deslizar a los lados = siguiente/anterior; deslizar hacia arriba o tocar = abrir el reproductor.
- Reproductor: deslizar hacia abajo = cerrar; deslizar la portada a los lados = cambiar de canción; arrastrar la barra = buscar en la canción.
- Listas de canciones: deslizar a la derecha = reproducir luego; a la izquierda = favorita / añadir a lista; pulsación larga = menú.

## Audio desde YouTube (Fase 9)
El audio ya no sale de R2/B2: `tools/servidor_youtube.py` (guía en `tools/LEEME_SERVIDOR.md`) lo baja de YouTube al dar play.
La app lo guarda en una carpeta temporal y lo borra al cambiar de canción. El catálogo es `Tunify/Resources/catalog.json` (incluido en la app).
Las portadas vienen de la URL completa del campo `cover` (iTunes) y se guardan en disco; la búsqueda por nombre solo es respaldo.

## Búsqueda en tiempo real (Fase 10)
En **Buscar** escribe cualquier artista o canción: Tunify consulta iTunes al instante (sin clave ni cuenta) y muestra artistas y canciones aunque no estén en `catalog.json`. Toca un artista para ver sus populares y su discografía. El audio se baja de tu servidor de YouTube buscando «artista + título».
Lo que reproduces, marcas favorito, añades a una lista o descargas desde la búsqueda en vivo se guarda en el teléfono para que siga en tu biblioteca.
