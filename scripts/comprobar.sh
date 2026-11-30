#!/usr/bin/env bash
# Comprueba que el ffmpeg compilado tiene todo lo que AuraBoost Clips le pide (componentes.env) y que
# codifica con x264: arma un video de prueba sin red.
#
#   scripts/comprobar.sh <carpeta con ffmpeg y ffprobe>
set -euo pipefail
BIN="${1:?Falta la carpeta de los binarios}"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$RAIZ/componentes.env"
EXE=""; [ -f "$BIN/ffmpeg.exe" ] && EXE=".exe"
FF="$BIN/ffmpeg$EXE"
falta=0
revisar() {
  local opcion="$1" columna="$2"; shift 2
  local hay; hay="$("$FF" -hide_banner "$opcion" 2>/dev/null | awk -v c="$columna" 'NF>=c{print $c}' | tr ',' '\n')"
  for c in "$@"; do grep -qx "$c" <<<"$hay" || { echo "Falta $opcion $c"; falta=1; }; done
}
revisar -encoders 2 $ENCODERS
revisar -decoders 2 $DECODERS
revisar -filters 2 $FILTERS
revisar -muxers 2 $MUXERS
# ffmpeg lista los demuxers de imágenes por tubería sin el prefijo «image_» con que se configuran.
revisar -demuxers 2 $(for d in $DEMUXERS; do echo "${d#image_}"; done)
revisar -bsfs 1 $BSFS
for p in $PROTOCOLS; do "$FF" -hide_banner -protocols 2>/dev/null | grep -qx " *$p" || { echo "Falta el protocolo $p"; falta=1; }; done
"$FF" -hide_banner -buildconf | grep -q -- "--enable-libx264" || { echo "No está x264"; falta=1; }
"$FF" -hide_banner -buildconf | grep -q -- "--enable-nonfree" && { echo "Lleva --enable-nonfree: no se puede redistribuir"; falta=1; }
T="$(mktemp -d)"
"$FF" -v error -y -f lavfi -i "color=c=black:s=320x240:r=30:d=1" -f lavfi -i "anullsrc=r=48000:cl=stereo" -t 1 -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac "$T/prueba.mp4"
"$BIN/ffprobe$EXE" -v error -show_entries stream=codec_name -of csv=p=0 "$T/prueba.mp4" | tr '\n' ' '
echo
rm -rf "$T"
[ "$falta" = 0 ] && echo "Todo lo que pide AuraBoost Clips está." || exit 1
