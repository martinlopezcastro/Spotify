#!/usr/bin/env python3
"""
Importador de MúsicaDJ.

Toma los archivos de audio de una carpeta de tu PC, lee sus etiquetas (título,
artista, álbum, género, duración, portada), los sube a un bucket compatible con
S3 (Cloudflare R2 / Backblaze B2) y publica un catalog.json que la app descarga.

Uso:
    python importar.py                # importa y sube
    python importar.py --dry-run      # solo muestra qué haría, sin subir nada
    python importar.py --prune        # además quita del catálogo lo que ya no esté en la carpeta
"""
import argparse
import hashlib
import json
import re
import sys
import unicodedata
from pathlib import Path

AUDIO_EXT = {".mp3", ".m4a", ".aac", ".flac", ".wav"}
CONTENT_TYPES = {
    ".mp3": "audio/mpeg",
    ".m4a": "audio/mp4",
    ".aac": "audio/aac",
    ".flac": "audio/flac",
    ".wav": "audio/wav",
}
REQUIRED_KEYS = [
    "music_folder", "endpoint_url", "access_key_id",
    "secret_access_key", "bucket", "prefix", "public_base_url",
]
HERE = Path(__file__).resolve().parent
LOCAL_CATALOG = HERE / "catalog.json"


# ---------------------------------------------------------------- utilidades

def slug(text: str) -> str:
    t = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
    t = re.sub(r"[^a-zA-Z0-9]+", "-", t).strip("-").lower()
    return t or "sin-nombre"


def short_hash(text: str, n: int = 8) -> str:
    return hashlib.sha1(text.encode("utf-8")).hexdigest()[:n]


def load_config(path: Path) -> dict:
    if not path.exists():
        sys.exit(f"No encuentro {path}. Copia config.example.json como config.json y complétalo.")
    cfg = json.loads(path.read_text(encoding="utf-8"))
    missing = [k for k in REQUIRED_KEYS if not str(cfg.get(k, "")).strip()]
    if missing:
        sys.exit("Faltan datos en config.json: " + ", ".join(missing))
    cfg["prefix"] = cfg["prefix"].strip("/")
    cfg["public_base_url"] = cfg["public_base_url"].rstrip("/")
    return cfg


# ---------------------------------------------------------------- etiquetas

def _first(tags, key: str) -> str:
    try:
        value = tags.get(key) if tags else None
        if value:
            return str(value[0]).strip()
    except Exception:
        pass
    return ""


def parse_filename(stem: str):
    """'Artista - Título' -> (artista, título). Si no hay guion, (vacío, nombre)."""
    if " - " in stem:
        artist, title = stem.split(" - ", 1)
        return artist.strip(), title.strip()
    return "", stem.strip()


def read_tags(path: Path) -> dict:
    try:
        from mutagen import File
    except ImportError:
        sys.exit("Falta mutagen. Ejecuta: py -m pip install -r requirements.txt")

    title = artist = album = genre = ""
    duration = 0
    try:
        audio = File(str(path), easy=True)
        if audio is not None:
            tags = audio.tags
            title = _first(tags, "title")
            artist = _first(tags, "artist")
            album = _first(tags, "album")
            genre = _first(tags, "genre")
            if audio.info is not None and getattr(audio.info, "length", 0):
                duration = int(round(audio.info.length))
    except Exception:
        pass

    f_artist, f_title = parse_filename(path.stem)
    return {
        "title": title or f_title or path.stem,
        "artist": artist or f_artist or "Artista desconocido",
        "album": album or "Sin álbum",
        "genre": genre or None,
        "duration": duration,
    }


def extract_cover(path: Path):
    """Devuelve (bytes, extensión) de la portada incrustada, o None."""
    try:
        from mutagen import File
        audio = File(str(path))
        if audio is None:
            return None
        data = None
        tags = audio.tags
        if tags is not None:
            for key in list(tags.keys()):
                if str(key).startswith("APIC"):
                    data = tags[key].data
                    break
            if data is None and "covr" in tags and tags["covr"]:
                data = bytes(tags["covr"][0])
        if data is None:
            pics = getattr(audio, "pictures", None)
            if pics:
                data = pics[0].data
        if not data:
            return None
        if data.startswith(b"\x89PNG"):
            return data, "png"
        if data.startswith(b"\xff\xd8"):
            return data, "jpg"
    except Exception:
        pass
    return None


# ---------------------------------------------------------------- nube

def make_client(cfg: dict):
    try:
        import boto3
    except ImportError:
        sys.exit("Falta boto3. Ejecuta: py -m pip install -r requirements.txt")
    return boto3.client(
        "s3",
        endpoint_url=cfg["endpoint_url"],
        aws_access_key_id=cfg["access_key_id"],
        aws_secret_access_key=cfg["secret_access_key"],
        region_name="auto",
    )


def remote_size(s3, bucket: str, key: str):
    from botocore.exceptions import ClientError
    try:
        return s3.head_object(Bucket=bucket, Key=key)["ContentLength"]
    except ClientError as e:
        if e.response["Error"]["Code"] in ("404", "NoSuchKey", "NotFound"):
            return None
        raise


def load_remote_catalog(s3, bucket: str, key: str):
    from botocore.exceptions import ClientError
    try:
        obj = s3.get_object(Bucket=bucket, Key=key)
        return json.loads(obj["Body"].read().decode("utf-8"))
    except ClientError as e:
        if e.response["Error"]["Code"] in ("404", "NoSuchKey", "NotFound"):
            return None
        raise


def upload_file(s3, bucket, key, path: Path, content_type: str):
    s3.upload_file(
        str(path), bucket, key,
        ExtraArgs={"ContentType": content_type, "CacheControl": "public, max-age=31536000"},
    )


# ---------------------------------------------------------------- principal

def main():
    ap = argparse.ArgumentParser(description="Sube tu música y publica el catálogo de MúsicaDJ")
    ap.add_argument("--config", default=str(HERE / "config.json"))
    ap.add_argument("--carpeta", help="Carpeta de música (sustituye a music_folder)")
    ap.add_argument("--dry-run", action="store_true", help="No sube nada, solo muestra el plan")
    ap.add_argument("--prune", action="store_true", help="Quita del catálogo lo que ya no está en la carpeta")
    args = ap.parse_args()

    cfg = load_config(Path(args.config))
    folder = Path(args.carpeta or cfg["music_folder"])
    if not folder.is_dir():
        sys.exit(f"La carpeta no existe: {folder}")

    bucket, prefix = cfg["bucket"], cfg["prefix"]
    catalog_key = f"{prefix}/catalog.json"
    s3 = None if args.dry_run else make_client(cfg)

    files = sorted(p for p in folder.rglob("*") if p.is_file() and p.suffix.lower() in AUDIO_EXT)
    if not files:
        sys.exit(f"No encontré archivos de audio ({', '.join(sorted(AUDIO_EXT))}) en {folder}")
    print(f"Encontré {len(files)} archivos de audio en {folder}")

    # Catálogo existente (nube o copia local)
    existing = None
    if s3 is not None:
        existing = load_remote_catalog(s3, bucket, catalog_key)
    if existing is None and LOCAL_CATALOG.exists():
        existing = json.loads(LOCAL_CATALOG.read_text(encoding="utf-8"))
    old_tracks = (existing or {}).get("tracks", [])
    by_src = {t["src"]: t for t in old_tracks if t.get("src")}

    new_tracks, used_names, cover_cache = [], set(), {}
    uploaded = skipped = 0

    for i, path in enumerate(files, 1):
        src = path.relative_to(folder).as_posix()
        tags = read_tags(path)
        old = by_src.get(src)

        if old:
            filename = old["file"]
        else:
            base = f"{slug(tags['artist'])}_{slug(tags['title'])}"
            filename = base + path.suffix.lower()
            if filename in used_names:
                filename = f"{base}-{short_hash(src, 6)}{path.suffix.lower()}"
        used_names.add(filename)

        key = f"{prefix}/{filename}"
        size = path.stat().st_size
        if args.dry_run:
            action = "subiría"
        elif remote_size(s3, bucket, key) == size:
            action = "ya estaba"
            skipped += 1
        else:
            upload_file(s3, bucket, key, path, CONTENT_TYPES[path.suffix.lower()])
            action = "subida"
            uploaded += 1
        print(f"[{i}/{len(files)}] {action}: {tags['artist']} - {tags['title']}")

        # Portada (una por álbum)
        cover_rel = old.get("cover") if old else None
        album_key = f"{tags['artist']}|{tags['album']}"
        if album_key not in cover_cache:
            cover_cache[album_key] = None
            found = extract_cover(path)
            if found:
                data, ext = found
                name = f"covers/{slug(tags['album'] + '-' + tags['artist'])}.{ext}"
                if not args.dry_run:
                    cover_tmp = HERE / f"_cover_tmp.{ext}"
                    cover_tmp.write_bytes(data)
                    if remote_size(s3, bucket, f"{prefix}/{name}") != len(data):
                        upload_file(s3, bucket, f"{prefix}/{name}", cover_tmp,
                                    "image/png" if ext == "png" else "image/jpeg")
                    cover_tmp.unlink(missing_ok=True)
                cover_cache[album_key] = name
        cover_rel = cover_cache[album_key] or cover_rel

        new_tracks.append({
            "id": old["id"] if old else "t" + short_hash(src),
            "title": tags["title"],
            "artist": tags["artist"],
            "album": tags["album"],
            "file": filename,
            "duration": tags["duration"],
            "cover": cover_rel,
            "genre": (old or {}).get("genre") or tags["genre"],
            "mood": (old or {}).get("mood"),
            "src": src,
        })

    # Conservar o quitar lo que ya no está en la carpeta
    present = {t["src"] for t in new_tracks}
    leftovers = [t for t in old_tracks if t.get("src") and t["src"] not in present]
    if leftovers and not args.prune:
        new_tracks.extend(leftovers)
        print(f"Se conservan {len(leftovers)} canciones que ya no están en la carpeta (usa --prune para quitarlas).")
    elif leftovers:
        print(f"Se quitan {len(leftovers)} canciones del catálogo (los archivos en la nube NO se borran).")

    new_tracks.sort(key=lambda t: (t["artist"].lower(), t["album"].lower(), t["title"].lower()))
    catalog = {
        "version": int((existing or {}).get("version", 0)) + 1,
        "baseURL": f"{cfg['public_base_url']}/{prefix}",
        "tracks": new_tracks,
    }

    text = json.dumps(catalog, ensure_ascii=False, indent=2)
    if args.dry_run:
        print(f"\nModo --dry-run: {len(new_tracks)} canciones en el catálogo. No se subió ni se guardó nada.")
        return

    LOCAL_CATALOG.write_text(text, encoding="utf-8")
    print(f"\nCatálogo local guardado en {LOCAL_CATALOG}")

    s3.put_object(
        Bucket=bucket, Key=catalog_key, Body=text.encode("utf-8"),
        ContentType="application/json; charset=utf-8", CacheControl="no-cache",
    )
    print(f"Listo: {uploaded} subidas, {skipped} ya estaban, {len(new_tracks)} canciones en el catálogo.")
    print("\nPega esta URL en la app (engranaje de Inicio > Ajustes):")
    print(f"  {cfg['public_base_url']}/{catalog_key}")


if __name__ == "__main__":
    main()
