#!/usr/bin/env python3
"""
Servidor de audio para Tunify (YouTube -> iPhone).

La app pide  GET /audio/<id>?title=...&artist=...&duration=...  y este servidor:
  1. busca la canción en YouTube (la versión cuya duración más se parece a la del catálogo),
  2. descarga SOLO el audio (m4a, sin convertir) a una carpeta temporal,
  3. se lo devuelve a la app,
  4. borra el archivo en cuanto la app pasa a otra canción (DELETE /audio/<id>) y, por si acaso,
     limpia los que queden solos a los 20 minutos.

Uso:   python servidor_youtube.py            (puerto 8000)
Env:   TUNIFY_TOKEN=clave   -> la app debe enviarla (Ajustes -> Servidor de música)
       TUNIFY_PORT=8000     TUNIFY_TTL_MIN=20     YT_COOKIES=ruta\\cookies.txt (opcional)
"""
import json
import os
import re
import shutil
import socket
import threading
import time
from pathlib import Path
from typing import Optional

import uvicorn
import yt_dlp
from fastapi import FastAPI, Header, HTTPException, Query
from fastapi.responses import FileResponse

BASE = Path(__file__).resolve().parent
CACHE = BASE / "cache_audio"
RESOLVED = BASE / "resolved.json"      # id de canción -> id de video de YouTube (ahorra la búsqueda)
TOKEN = os.environ.get("TUNIFY_TOKEN", "").strip()
PORT = int(os.environ.get("TUNIFY_PORT", "8000"))
TTL = int(os.environ.get("TUNIFY_TTL_MIN", "20")) * 60
COOKIES = os.environ.get("YT_COOKIES", "").strip()

CACHE.mkdir(exist_ok=True)
app = FastAPI(title="Tunify YouTube")

_locks: dict[str, threading.Lock] = {}
_locks_guard = threading.Lock()
_resolved_lock = threading.Lock()

# Palabras que delatan una versión distinta de la que se busca.
BAD_WORDS = ["live", "en vivo", "cover", "karaoke", "remix", "sped up", "slowed", "nightcore",
             "instrumental", "reverb", "8d", "tutorial", "reaction", "lyrics video"]


def safe_id(raw: str) -> str:
    return re.sub(r"[^A-Za-z0-9_-]", "_", raw)[:80] or "x"


def lock_for(key: str) -> threading.Lock:
    with _locks_guard:
        return _locks.setdefault(key, threading.Lock())


def load_resolved() -> dict:
    try:
        return json.loads(RESOLVED.read_text(encoding="utf-8"))
    except Exception:
        return {}


def save_resolved(track_id: str, video_id: str) -> None:
    with _resolved_lock:
        data = load_resolved()
        data[track_id] = video_id
        RESOLVED.write_text(json.dumps(data), encoding="utf-8")


def base_opts() -> dict:
    opts = {"quiet": True, "no_warnings": True, "noplaylist": True}
    if COOKIES:
        opts["cookiefile"] = COOKIES
    return opts


def score(entry: dict, title: str, artist: str, duration: Optional[int]) -> float:
    """Menor = mejor. Compara duración y penaliza versiones 'live', 'remix', etc."""
    s = 0.0
    d = entry.get("duration")
    if duration and d:
        s += abs(d - duration)
    elif duration:
        s += 30
    name = (entry.get("title") or "").lower()
    wanted = f"{title} {artist}".lower()
    for w in BAD_WORDS:
        if w in name and w not in wanted:
            s += 40
    channel = (entry.get("channel") or entry.get("uploader") or "").lower()
    if "topic" in channel or "vevo" in channel or artist.split(",")[0].split("&")[0].strip().lower() in channel:
        s -= 6
    return s


def find_video(title: str, artist: str, duration: Optional[int]) -> str:
    query = f"ytsearch6:{artist} {title}"
    with yt_dlp.YoutubeDL({**base_opts(), "extract_flat": True}) as ydl:
        info = ydl.extract_info(query, download=False)
    entries = [e for e in (info or {}).get("entries", []) if e and e.get("id")]
    if not entries:
        raise HTTPException(404, f"No encontré «{title}» en YouTube.")
    best = min(entries, key=lambda e: score(e, title, artist, duration))
    return best["id"]


def download_audio(video_id: str, dest: Path) -> None:
    out = CACHE / f"{dest.stem}.part.%(ext)s"
    opts = {
        **base_opts(),
        # m4a (AAC) es lo que AVPlayer reproduce sin problemas y no necesita ffmpeg.
        "format": "bestaudio[ext=m4a]/bestaudio[acodec^=mp4a]/bestaudio",
        "outtmpl": str(out),
    }
    with yt_dlp.YoutubeDL(opts) as ydl:
        ydl.download([f"https://www.youtube.com/watch?v={video_id}"])
    parts = sorted(CACHE.glob(f"{dest.stem}.part.*"))
    if not parts:
        raise HTTPException(502, "YouTube no devolvió audio.")
    got = parts[0]
    if got.suffix.lower() != ".m4a":
        if not shutil.which("ffmpeg"):
            got.unlink(missing_ok=True)
            raise HTTPException(502, "El audio no vino en m4a y no hay ffmpeg para convertirlo.")
        os.system(f'ffmpeg -y -loglevel error -i "{got}" -vn -c:a aac -b:a 160k "{dest}"')
        got.unlink(missing_ok=True)
    else:
        got.replace(dest)


def check_token(token: Optional[str]) -> None:
    if TOKEN and token != TOKEN:
        raise HTTPException(401, "Clave del servidor incorrecta.")


@app.get("/health")
def health(x_token: Optional[str] = Header(default=None)):
    check_token(x_token)
    return {"ok": True, "cache_files": len(list(CACHE.glob("*.m4a")))}


@app.get("/audio/{track_id}")
def audio(
    track_id: str,
    title: str = Query(...),
    artist: str = Query(""),
    duration: Optional[int] = Query(None),
    x_token: Optional[str] = Header(default=None),
):
    check_token(x_token)
    key = safe_id(track_id)
    dest = CACHE / f"{key}.m4a"

    with lock_for(key):                       # la app puede pedir la misma canción dos veces (precarga + play)
        if not dest.exists():
            resolved = load_resolved()
            video_id = resolved.get(track_id)
            try:
                if not video_id:
                    video_id = find_video(title, artist, duration)
                    save_resolved(track_id, video_id)
                download_audio(video_id, dest)
            except HTTPException:
                raise
            except Exception as e:            # yt-dlp lanza errores propios
                raise HTTPException(502, f"YouTube falló: {str(e)[:200]}")
        dest.touch()
    return FileResponse(dest, media_type="audio/mp4", filename=dest.name)


@app.delete("/audio/{track_id}")
def forget_audio(track_id: str, x_token: Optional[str] = Header(default=None)):
    """La app lo llama al pasar a otra canción: borra el audio al instante (sin esperar al TTL)."""
    check_token(x_token)
    key = safe_id(track_id)
    with lock_for(key):
        (CACHE / f"{key}.m4a").unlink(missing_ok=True)
        for part in CACHE.glob(f"{key}.part.*"):
            part.unlink(missing_ok=True)
    return {"ok": True}


def cleaner() -> None:
    """Borra del disco las canciones que ya nadie pidió en los últimos TTL segundos."""
    while True:
        time.sleep(60)
        now = time.time()
        for f in CACHE.iterdir():
            try:
                if now - f.stat().st_mtime > TTL:
                    f.unlink()
            except OSError:
                pass


def lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]
    except OSError:
        return "TU_IP"


if __name__ == "__main__":
    for f in CACHE.iterdir():                 # arranque limpio
        f.unlink(missing_ok=True)
    threading.Thread(target=cleaner, daemon=True).start()
    print(f"\n  Tunify listo. En la app (Ajustes -> Servidor de música) pega:")
    print(f"    misma wifi:   http://{lan_ip()}:{PORT}")
    print(f"    desde fuera:  la URL https de cloudflared (ver LEEME_SERVIDOR.md)\n")
    uvicorn.run(app, host="0.0.0.0", port=PORT, log_level="warning")
