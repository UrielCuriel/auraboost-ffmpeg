# AuraBoost FFmpeg

Compilación de [FFmpeg](https://ffmpeg.org) con [x264](https://www.videolan.org/developers/x264.html) que usa **AuraBoost Clips** como codificador de video. Este repositorio tiene todo lo necesario para reconstruirla: las versiones fijadas de cada fuente con su suma (`versiones.env`), la lista exacta de componentes que se habilitan (`componentes.env`), los scripts de compilación (`scripts/`) y el flujo que la compila y la publica (`.github/workflows/compilar.yml`).

**Plataforma: Windows (x64).** AuraBoost Clips es una aplicación para Windows y es la única plataforma que se compila y se publica aquí. El script de compilación conserva ramas para Linux y macOS que no se mantienen ni se prueban.

## Qué es y cómo la usa la app

- Son dos programas, `ffmpeg` y `ffprobe`, compilados de las fuentes oficiales **sin modificar**: FFmpeg, x264 y zlib (para `https` se usa el TLS de Windows).
- AuraBoost Clips los **ejecuta como programas aparte**, por línea de órdenes; nunca los enlaza ni los carga como biblioteca. La app tiene su propia licencia; estos programas conservan la suya y los términos de la app no los restringen: quien los recibe puede usarlos, estudiarlos, cambiarlos y redistribuirlos según su licencia, y reemplazarlos por otra compilación.
- La app comprueba al arrancar que el programa que trae sea el publicado aquí (su suma sha256).

## Licencia

La compilación incluye x264 (`--enable-gpl --enable-libx264`) y, por eso, el binario resultante se distribuye bajo la **GNU GPL**: versión 2 o posterior. Nunca se compila con `--enable-nonfree`: no lleva nada que no se pueda redistribuir. Los textos de las licencias (las de FFmpeg, x264, zlib y mbedTLS) viajan en cada paquete, en `licencias/`. Los scripts de este repositorio se publican bajo la GPL versión 3 o posterior (`LICENSE`). Cada versión publicada lleva también las fuentes exactas de terceros con que se compiló (FFmpeg, x264 en su commit, zlib, nasm, mbedTLS).

## Código fuente correspondiente

Cada paquete publicado nombra en su `COMPILACION.txt` la versión de este repositorio con que se armó (la etiqueta `v<versión>`), las fuentes exactas (dirección y sha256, o el commit de git de x264) y la línea de `configure`. Esa etiqueta, más esas fuentes, son el código fuente correspondiente completo del binario. El código fuente se ofrece en el mismo lugar que el binario: cada versión publicada lleva la etiqueta de este repositorio, y las fuentes de terceros se conservan junto a ella.

**Mientras el repositorio sea privado no se distribuye ningún binario.** La obligación de publicar el código nace al distribuir: el propietario lo hace público antes de que la app traiga un binario de aquí.

## Componentes

Solo lo que usa AuraBoost Clips (sacado de su código: el traductor del plan de armado, el capturador de lo gráfico, las composiciones, la obtención del material y la percepción del agente); todo lo demás queda fuera con `--disable-everything` y `--disable-autodetect`. La lista exacta está en `componentes.env`:

- **Codificadores**: `libx264`, `aac`, `qtrle`, `pcm_s16le`, `mjpeg`.
- **Decodificadores**: H.264, HEVC, VP8, VP9, MPEG-4, AAC, MP3, Opus, Vorbis, FLAC, PCM, PNG, JPEG, WebP, QuickTime RLE.
- **Contenedores**: lee MP4/MOV, MKV/WebM, FLV, MPEG-TS, HLS, WAV, MP3, Ogg, listas `concat` e imágenes; escribe MP4/MOV, WAV, imágenes y `null`.
- **Filtros**: los del grafo del armado y la percepción (`overlay`, `scale`, `crop`, `pad`, `rotate`, `fade`, `boxblur`, `eq`, `colorchannelmixer`, `xstack`, `drawbox`, `loudnorm`, `amix`, `alimiter`, `atempo`, `adelay`, `silenceremove`…) y los que ffmpeg inserta solo.
- **Protocolos**: `file`, `pipe`, `http`, `https`, `tls`, `tcp`, `crypto`, `hls`, `data`; dispositivo de entrada `lavfi`.
- No lleva `libass`, `freetype`, `fribidi` ni `harfbuzz`: AuraBoost Clips ya no dibuja texto con ffmpeg (lo dibuja su navegador de render).

## Reconstruir

```sh
scripts/compilar.sh win32-x64        # dentro de MSYS2 (MINGW64)
scripts/comprobar.sh dist/auraboost-ffmpeg-*-win32-x64/bin
```

El script baja cada fuente a `build/descargas/`, comprueba su suma antes de usarla (x264, su commit), compila `nasm` (el ensamblador) desde su fuente, después zlib, mbedTLS (Linux), x264 y FFmpeg, todo dentro de `build/`, y deja en `dist/` el paquete (`.tar.gz`, o `.zip` en Windows) y su `.sha256`. Necesita un compilador de C, `make`, `cmake`, `pkg-config`, `curl`, `git`, `tar` y `xz`; no instala nada en el sistema. En Linux el binario es estático (no depende de las bibliotecas del sistema).

La compilación busca ser reproducible: fuentes fijadas por suma, sin rutas de la máquina en lo compilado (`-ffile-prefix-map`), fecha fija (`SOURCE_DATE_EPOCH`) y un empaquetado ordenado y sin fechas ni dueños. El mismo script con la misma imagen del sistema y el mismo compilador da los mismos bytes; con otro compilador, un binario equivalente pero no idéntico.

## Publicar

El flujo `Compilar` arma el paquete de Windows en GitHub Actions y lo deja como artefacto; lo publica en una versión con su suma (`SHA256SUMS`) **solo** al lanzarlo a mano (`workflow_dispatch`, con «publicar») o al subir una etiqueta `v*`. No corre con cada envío ni con cada pull request.

Después de publicar, el manifiesto de binarios de AuraBoost Clips (`apps/clips/binarios.json`, paquete `codificador`) recibe la dirección y la sha256 del paquete.
