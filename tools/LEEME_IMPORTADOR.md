# Importador de MúsicaDJ (Windows)

Sube los mp3 de una carpeta a la nube y genera el `catalog.json` que lee la app.

## 1. Preparar la nube (Cloudflare R2)
Las etiquetas de los menús pueden cambiar un poco; la idea es esta:

1. Crea una cuenta en dash.cloudflare.com y entra a **R2 Object Storage**. Es posible que pida un método de pago aunque el plan gratuito no cobre.
2. **Create bucket** -> nombre `musica` (o el que quieras).
3. Dentro del bucket: **Settings -> Public access -> R2.dev subdomain -> Allow**. Copia la URL pública (algo como `https://pub-xxxx.r2.dev`).
4. En la página principal de R2: **Manage API tokens -> Create API token**, permiso **Object Read & Write**, limitado a tu bucket. Guarda:
   - Access Key ID
   - Secret Access Key
   - el endpoint `https://TU_ACCOUNT_ID.r2.cloudflarestorage.com` (tu Account ID aparece en la misma página)

Alternativa: Backblaze B2 (también compatible con S3; cambia endpoint, claves y la URL pública).

## 2. Preparar el script
1. Instala Python desde python.org (marca "Add python.exe to PATH").
2. En una terminal, dentro de la carpeta `tools`:
   ```
   py -m pip install -r requirements.txt
   copy config.example.json config.json
   ```
3. Edita `config.json` con tus datos y la ruta de tu carpeta de música.

**IMPORTANTE:** `config.json` tiene tus claves. NUNCA lo subas a GitHub (ya está en `.gitignore`).

## 3. Usar
```
py importar.py --dry-run     # prueba: muestra qué haría, sin subir nada
py importar.py               # sube lo nuevo y publica el catálogo
```
Al final imprime la URL del catálogo. Pégala en la app: **Inicio -> engranaje -> Catálogo en la nube -> Actualizar catálogo**.

## Qué hace
- Lee título, artista, álbum, género y duración de las etiquetas del archivo. Si faltan, usa el nombre del archivo con el formato `Artista - Título`.
- Extrae la portada incrustada (una por álbum) y la sube.
- No vuelve a subir lo que ya está en la nube con el mismo tamaño.
- Conserva el género y el ánimo que ya tuvieran las canciones del catálogo.
- `--prune` quita del catálogo las canciones que ya no están en la carpeta (no borra los archivos de la nube).
- `--carpeta RUTA` usa otra carpeta solo por esta vez.

## Notas
- El enlace público `r2.dev` es adecuado para uso personal; Cloudflare lo limita y no está pensado para producción.
- Las URLs son públicas: quien tenga el enlace puede escuchar ese archivo. No compartas tu URL base.
- Formatos: mp3, m4a, aac, flac, wav.
