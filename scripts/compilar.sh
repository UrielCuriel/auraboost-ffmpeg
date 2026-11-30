#!/usr/bin/env bash
# Compila ffmpeg y ffprobe para AuraBoost Clips desde las fuentes fijadas en versiones.env, con solo
# los componentes de componentes.env, y deja el paquete y su suma en dist/.
#
#   scripts/compilar.sh linux-x64 | darwin-arm64 | darwin-x64 | win32-x64
#
# Linux y macOS: necesita un compilador de C, make, cmake, curl, git, tar, xz y pkg-config. Windows: se
# corre dentro de MSYS2 (entorno MINGW64) con los paquetes que instala el flujo de compilación.
# Todo queda dentro de build/ (descargas, fuentes, prefijo) y dist/ (el paquete).
set -euo pipefail

PLATAFORMA="${1:?Falta la plataforma: linux-x64, darwin-arm64, darwin-x64 o win32-x64}"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$RAIZ/versiones.env"
# shellcheck source=/dev/null
source "$RAIZ/componentes.env"
export SOURCE_DATE_EPOCH

BUILD="$RAIZ/build/$PLATAFORMA"
DESCARGAS="$RAIZ/build/descargas"
FUENTES="$BUILD/fuentes"
PREFIJO="$BUILD/prefijo"
HERRAMIENTAS="$RAIZ/build/herramientas"
mkdir -p "$DESCARGAS" "$FUENTES" "$PREFIJO" "$HERRAMIENTAS"
NUCLEOS="$( (nproc || sysctl -n hw.ncpu || echo 4) 2>/dev/null | head -n1)"
export PATH="$HERRAMIENTAS/bin:$PATH"
export PKG_CONFIG_PATH="$PREFIJO/lib/pkgconfig"
# Sin rutas de esta máquina en lo compilado: el compilador pasa por un envoltorio que agrega
# -ffile-prefix-map (así tampoco queda la ruta en la configuración que ffmpeg guarda en el binario).
REPRO=""
ENVOLTORIOS="$BUILD/envoltorios"
mkdir -p "$ENVOLTORIOS"
for compilador in cc gcc clang x86_64-w64-mingw32-gcc; do
  real="$(command -v "$compilador" || true)"
  [ -n "$real" ] && [ "$real" != "$ENVOLTORIOS/$compilador" ] || continue
  printf '#!/bin/sh\nexec "%s" -ffile-prefix-map="%s"=. "$@"\n' "$real" "$RAIZ" > "$ENVOLTORIOS/$compilador"
  chmod +x "$ENVOLTORIOS/$compilador"
done
export PATH="$ENVOLTORIOS:$PATH"

suma() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# Baja (si falta) y comprueba la suma antes de usar nada.
bajar() {
  local url="$1" esperada="$2" archivo="$DESCARGAS/$(basename "$1")"
  if [ ! -f "$archivo" ]; then
    curl -fsSL --retry 3 -o "$archivo.parcial" "$url"
    mv "$archivo.parcial" "$archivo"
  fi
  local real; real="$(suma "$archivo")"
  if [ "$real" != "$esperada" ]; then echo "La suma de $(basename "$archivo") no es la fijada ($real, se esperaba $esperada)." >&2; exit 1; fi
  echo "$archivo"
}
extraer() { rm -rf "$FUENTES/$2"; mkdir -p "$FUENTES/$2"; tar -xf "$1" -C "$FUENTES/$2" --strip-components=1; }

echo "== Fuentes"
extraer "$(bajar "$FFMPEG_URL" "$FFMPEG_SHA256")" ffmpeg
extraer "$(bajar "$ZLIB_URL" "$ZLIB_SHA256")" zlib
if [ ! -d "$DESCARGAS/x264/.git" ]; then git clone --quiet "$X264_REPO" "$DESCARGAS/x264"; fi
git -C "$DESCARGAS/x264" fetch --quiet origin "$X264_COMMIT" 2>/dev/null || true
git -C "$DESCARGAS/x264" -c advice.detachedHead=false checkout --quiet "$X264_COMMIT"
[ "$(git -C "$DESCARGAS/x264" rev-parse HEAD)" = "$X264_COMMIT" ] || { echo "x264 no está en el commit fijado." >&2; exit 1; }
rm -rf "$FUENTES/x264"; git -C "$DESCARGAS/x264" archive --format=tar --prefix=x264/ "$X264_COMMIT" | tar -x -C "$FUENTES"

case "$PLATAFORMA" in
  linux-x64) TLS="--enable-mbedtls --enable-version3"; EXTRA_LD="-static" ;;
  darwin-*) TLS="--enable-securetransport"; EXTRA_LD="" ;;
  win32-x64) TLS="--enable-schannel"; EXTRA_LD="-static" ;;
  *) echo "No conozco la plataforma $PLATAFORMA." >&2; exit 1 ;;
esac
CRUZADO=""
if [ "$PLATAFORMA" = "darwin-x64" ] && [ "$(uname -m)" = "arm64" ]; then
  export CFLAGS="-arch x86_64" LDFLAGS="-arch x86_64"
  CRUZADO="--arch=x86_64 --enable-cross-compile"
fi

echo "== nasm $NASM_VERSION (ensamblador de x264 y FFmpeg)"
if [ "$PLATAFORMA" != "win32-x64" ] && [ ! -x "$HERRAMIENTAS/bin/nasm" ]; then
  extraer "$(bajar "$NASM_URL" "$NASM_SHA256")" nasm
  (cd "$FUENTES/nasm" && CFLAGS="" LDFLAGS="" ./configure --prefix="$HERRAMIENTAS" >/dev/null && make -j"$NUCLEOS" nasm ndisasm >/dev/null && mkdir -p "$HERRAMIENTAS/bin" && cp nasm ndisasm "$HERRAMIENTAS/bin/")
fi
nasm -v

echo "== zlib $ZLIB_VERSION"
(cd "$FUENTES/zlib" && CFLAGS="${CFLAGS:-} -O2 -fPIC $REPRO" ./configure --static --prefix="$PREFIJO" >/dev/null && make -j"$NUCLEOS" install >/dev/null)

if [ "$PLATAFORMA" = "linux-x64" ]; then
  echo "== mbedTLS $MBEDTLS_VERSION"
  extraer "$(bajar "$MBEDTLS_URL" "$MBEDTLS_SHA256")" mbedtls
  cmake -S "$FUENTES/mbedtls" -B "$BUILD/mbedtls" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIJO" -DCMAKE_C_FLAGS="-fPIC $REPRO" \
    -DENABLE_PROGRAMS=OFF -DENABLE_TESTING=OFF -DUSE_SHARED_MBEDTLS_LIBRARY=OFF -DUSE_STATIC_MBEDTLS_LIBRARY=ON -DGEN_FILES=OFF >/dev/null
  cmake --build "$BUILD/mbedtls" -j "$NUCLEOS" >/dev/null && cmake --install "$BUILD/mbedtls" >/dev/null
fi

echo "== x264 ($X264_COMMIT)"
(cd "$FUENTES/x264" && ./configure --prefix="$PREFIJO" --enable-static --disable-cli --enable-pic --disable-opencl --disable-lavf --disable-swscale --disable-ffms --disable-gpac --disable-lsmash \
  ${CRUZADO:+--host=x86_64-apple-darwin} >/dev/null && make -j"$NUCLEOS" >/dev/null && make install-lib-static >/dev/null)

echo "== FFmpeg $FFMPEG_VERSION"
lista() { local tipo="$1"; shift; for c in $*; do printf -- "--enable-%s=%s " "$tipo" "$c"; done; }
OPCIONES=(
  --prefix=/auraboost-ffmpeg
  --pkg-config-flags=--static
  --disable-everything --disable-autodetect --disable-doc --disable-debug --disable-ffplay
  --enable-gpl --enable-libx264 --enable-zlib $TLS
  --enable-ffmpeg --enable-ffprobe --enable-avdevice --enable-avfilter --enable-swscale --enable-swresample
  --enable-static --disable-shared
  $(lista encoder "$ENCODERS") $(lista decoder "$DECODERS") $(lista demuxer "$DEMUXERS") $(lista muxer "$MUXERS")
  $(lista parser "$PARSERS") $(lista bsf "$BSFS") $(lista filter "$FILTERS") $(lista protocol "$PROTOCOLS") $(lista indev "$INDEVS")
  ${EXTRA_LD:+--extra-ldexeflags=$EXTRA_LD}
  $CRUZADO
)
mkdir -p "$BUILD/ffmpeg"
(cd "$BUILD/ffmpeg" && "$FUENTES/ffmpeg/configure" "${OPCIONES[@]}" >configure.log 2>&1 || { tail -40 configure.log; tail -60 ffbuild/config.log; exit 1; })
(cd "$BUILD/ffmpeg" && make -j"$NUCLEOS" >make.log 2>&1 || { tail -60 make.log; exit 1; })

echo "== Paquete"
EXE=""; [ "$PLATAFORMA" = "win32-x64" ] && EXE=".exe"
NOMBRE="auraboost-ffmpeg-$VERSION_PAQUETE-$PLATAFORMA"
PAQ="$RAIZ/dist/$NOMBRE"
rm -rf "$PAQ"; mkdir -p "$PAQ/bin" "$PAQ/licencias"
for p in ffmpeg ffprobe; do cp "$BUILD/ffmpeg/$p$EXE" "$PAQ/bin/"; strip "$PAQ/bin/$p$EXE" 2>/dev/null || true; done
cp "$FUENTES/ffmpeg/COPYING.GPLv2" "$FUENTES/ffmpeg/COPYING.GPLv3" "$FUENTES/ffmpeg/COPYING.LGPLv2.1" "$FUENTES/ffmpeg/COPYING.LGPLv3" "$FUENTES/ffmpeg/LICENSE.md" "$PAQ/licencias/" 2>/dev/null || true
cp "$FUENTES/x264/COPYING" "$PAQ/licencias/x264-COPYING"
cp "$FUENTES/zlib/LICENSE" "$PAQ/licencias/zlib-LICENSE" 2>/dev/null || sed -n '/Copyright/,$p' "$FUENTES/zlib/README" > "$PAQ/licencias/zlib-LICENSE"
[ -d "$FUENTES/mbedtls" ] && cp "$FUENTES/mbedtls/LICENSE" "$PAQ/licencias/mbedtls-LICENSE"
cp "$RAIZ/README.md" "$PAQ/LEEME.md"
{
  echo "AuraBoost FFmpeg $VERSION_PAQUETE ($PLATAFORMA)"
  echo "Código fuente correspondiente: el repositorio auraboost-ffmpeg en la etiqueta v$VERSION_PAQUETE (scripts y versiones fijadas) y las fuentes que nombra versiones.env."
  echo
  sed -e '/^#/d' -e '/^$/d' "$RAIZ/versiones.env"
  echo
  echo "Configuración de FFmpeg:"
  "$PAQ/bin/ffmpeg$EXE" -hide_banner -buildconf 2>/dev/null | sed -n '2,$p' || true
} > "$PAQ/COMPILACION.txt"
# Un paquete que no depende de la fecha ni de quién lo arma.
find "$PAQ" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} + 2>/dev/null || find "$PAQ" -exec touch -h -t "$(date -u -r "$SOURCE_DATE_EPOCH" +%Y%m%d%H%M.%S)" {} +
cd "$RAIZ/dist"
if [ "$PLATAFORMA" = "win32-x64" ]; then
  rm -f "$NOMBRE.zip"; (cd "$RAIZ/dist" && find "$NOMBRE" -type f | LC_ALL=C sort | zip -X -q "$NOMBRE.zip" -@)
  ARCHIVO="$NOMBRE.zip"
else
  TAR=tar; command -v gtar >/dev/null && TAR=gtar
  "$TAR" --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner -cf - "$NOMBRE" | gzip -n -9 > "$NOMBRE.tar.gz"
  ARCHIVO="$NOMBRE.tar.gz"
fi
echo "$(suma "$ARCHIVO")  $ARCHIVO" > "$ARCHIVO.sha256"
cat "$ARCHIVO.sha256"

# Las fuentes exactas de esta compilación, para publicarlas junto a los binarios (el código fuente
# correspondiente, en el mismo lugar): las descargas tal cual y x264 en su commit.
mkdir -p "$RAIZ/dist/fuentes"
for u in "$FFMPEG_URL" "$ZLIB_URL" "$NASM_URL" "$MBEDTLS_URL"; do cp -n "$DESCARGAS/$(basename "$u")" "$RAIZ/dist/fuentes/" 2>/dev/null || true; done
git -C "$DESCARGAS/x264" archive --format=tar --prefix="x264-$X264_COMMIT/" "$X264_COMMIT" | gzip -n -9 > "$RAIZ/dist/fuentes/x264-$X264_COMMIT.tar.gz"
