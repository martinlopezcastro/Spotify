# Servidor de música (YouTube) para Tunify

La app ya no necesita tu música en la nube. Cuando das play, le pide la canción a este script,
que la busca en YouTube, baja solo el audio, se lo manda al iPhone y lo borra solo a los 20 minutos.
En el iPhone el archivo es temporal: se borra al instante al pasar a otra canción, y la app le avisa al servidor (`DELETE /audio/<id>`) para que borre también su copia. Mientras suena una, el
servidor ya va bajando la siguiente (con orden aleatorio no se puede adivinar cuál es).

## En tu PC con Windows
1. Instala Python 3.10+ (marca "Add to PATH").
2. Doble clic en `tools/iniciar_servidor.bat` (instala lo necesario y arranca).
3. Verás una dirección como `http://192.168.1.20:8000`.

## En el iPhone
Ajustes (engranaje) -> **Servidor de música** -> pega esa dirección -> **Probar conexión**.
Con la misma wifi funciona directo. La primera vez iOS pregunta por la "red local": acepta.

## Fuera de casa (datos móviles)
Instala `cloudflared` (gratis, sin cuenta) y ejecuta en otra ventana:
`cloudflared tunnel --url http://localhost:8000`
Te da una URL `https://algo.trycloudflare.com`: pégala en Ajustes. Cambia cada vez que lo reinicias.
Si lo expones a internet, pon una clave: `set TUNIFY_TOKEN=mi-clave` antes de arrancar el servidor y
pégala también en Ajustes.

## Problemas típicos
- **Error 502 / "YouTube falló"**: actualiza yt-dlp (`pip install -U yt-dlp`); YouTube cambia seguido.
  Si pide iniciar sesión / "no soy un bot", exporta tus cookies a un cookies.txt y arranca con
  `set YT_COOKIES=C:\ruta\cookies.txt`. Los servidores en la nube (datacenters) suelen estar bloqueados: es mejor tu PC.
- **Canción equivocada**: elige el resultado cuya duración más se parece a la del catálogo y evita "live/remix/cover".
  Si una sale mal, borra su línea en `resolved.json` o ajusta `BAD_WORDS` en el script.
- El PC debe estar encendido y con el script abierto mientras escuchas.
