# PROGRESO – MúsicaDJ (reproductor tipo Spotify para iPhone)

Para retomar en otra sesión: sube este archivo y el proyecto y di "continúa desde PROGRESO.md".

## Decisiones tomadas
- App nativa SwiftUI (iOS 16+), compilada con GitHub Actions + XcodeGen (sin Mac).
- Instalación por SideStore (Apple ID gratis, renovación cada 7 días con Atajos + StosVPN). Plan B: AltServer/Sideloadly.
- Música: archivos propios en una carpeta -> nube (Cloudflare R2 o Backblaze B2) -> catalog.json remoto.
- DJ y búsqueda inteligente con API de Gemini (plan gratuito). La API key se pega dentro de la app (Llavero), nunca en el código.
- Uso personal. iPhone 11.
- El historial de gustos se guardará también en la nube (una reinstalación puede borrar datos locales).

## Fases
- [x] Fase 1 – Proyecto base, workflow de Actions, UI tipo Spotify (Inicio, Buscar, Biblioteca, mini-reproductor, reproductor completo), buscador local, reproductor SIMULADO, catálogo de ejemplo
- [x] Fase 2 – Favoritos (corazón, pestaña "Favoritas", tarjeta en Inicio), tirar para actualizar en Inicio, chips de biblioteca con scroll. Más pulido visual se hará según lo que se vea al probar en el iPhone
- [x] Fase 3 – Audio real con AVPlayer (segundo plano, pantalla de bloqueo, llamadas, auriculares). Escrita, SIN compilar. Con la URL de ejemplo funciona en modo demo (sin audio)
- [~] Fase 4 – App: catalog.json remoto + caché + Ajustes + portadas reales (AsyncImage) escritos. Falta: que el usuario cree el bucket R2, suba música con el importador y pegue la URL en Ajustes
- [x] Fase 5 – tools/importar.py (carpeta de audio -> R2/S3 -> catalog.json, con portadas por álbum). Probado en --dry-run con archivos falsos; subida real SIN probar. Guía: tools/LEEME_IMPORTADOR.md
- [~] Fase 6 – DJ Gemini. Escrita, SIN compilar ni probada con una API key real:
    - Pestaña DJ (chat): pedidos libres, "Mezcla para ahora", sugerencias, lista de canciones con "Reproducir".
    - Buscar: fila "Preguntar al DJ" con el texto buscado (búsqueda en lenguaje natural).
    - Historial local (Documents/history.json): completa / parcial / saltada; Gemini solo recibe un resumen + catálogo compacto con marcas F + S N.
    - Cliente REST generateContent (clave en el llavero, encabezado x-goog-api-key). Modelo editable en Ajustes (por defecto gemini-3.5-flash) con "Ver modelos disponibles" y "Probar conexión".
    - Las respuestas se validan: solo se reproducen ids que existen en el catálogo.
    - Etiquetado de ánimo/género con IA (guardado solo en el teléfono, no toca catalog.json).
    - Copia de seguridad manual (historial + favoritos + etiquetas) exportar/restaurar desde Ajustes.
    - Pendiente de la fase: sincronizar el historial automáticamente en la nube (requiere firmar peticiones S3/R2 desde la app); por ahora es respaldo manual.
- [x] Fase 7 – Hecho (SIN compilar): listas propias (crear, añadir con el botón del reproductor o pulsación larga, quitar deslizando, borrar, "Guardar como lista" desde el DJ, incluidas en la copia de seguridad) e icono de la app (Assets.xcassets). Caché offline hecha: descargar canciones (pulsación larga, lista completa o favoritas desde Ajustes), pestaña "Descargas" en la biblioteca, el reproductor usa el archivo local si existe

## Estado actual
TODAS las fases (1 a 7) escritas, ninguna compilada, SIN compilar todavía (no hay Mac aquí). Si es posible, compilar primero y reportar errores. Si Actions falla, pegar el log del paso "Compilar sin firma" para corregir.

## Pendiente del usuario
0. (Fase 5) Crear bucket R2, token, config.json y correr tools/importar.py; pegar la URL del catálogo en Ajustes.
1. Crear repo en GitHub y subir el proyecto (incluida la carpeta .github).
2. Actions -> "Build iOS (IPA sin firmar)" -> Run workflow.
3. Descargar MusicaDJ.ipa desde Releases (tag latest-build).
4. Instalar SideStore (guía: docs.sidestore.io) e instalar el .ipa.
5. Probar: buscar "relax", "luna", "estudiar", "neon" (sin tilde).
6. (Fase 6) Crear API key gratis en aistudio.google.com, pegarla en Ajustes -> DJ con Gemini, tocar "Ver modelos disponibles" y "Probar conexión". Si el modelo por defecto da error 404, elegir otro de la lista.
7. (Fase 6) Probar: pestaña DJ -> "Mezcla para ahora"; Buscar algo y tocar "Preguntar al DJ"; Ajustes -> "Etiquetar con IA".
8. (Fase 7) Probar listas: pulsación larga sobre una canción -> "Añadir a una lista"; Biblioteca -> Listas. Verificar que el icono aparece tras instalar.
9. (Fase 7) Probar descargas: pulsación larga -> Descargar, activar modo avión y reproducir esa canción.

## Pendientes conocidos
- Sincronizar historial/favoritos en la nube automáticamente (hoy: copia manual en Ajustes).
- Las portadas no se guardan para uso offline.
- Nada de esto se ha compilado: el primer build probablemente necesite correcciones.
