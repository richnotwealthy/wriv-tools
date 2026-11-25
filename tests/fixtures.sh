#!/usr/bin/env bash
# mkfix <path> <rate> <codec> [channels] — 1s sine fixture in the requested format.
FIXDUR="${FIXDUR:-1}"

mkfix() {
  local path="$1" rate="$2" codec="$3" ch="${4:-2}"
  mkdir -p "$(dirname "$path")"
  case "$codec" in
    mp3) ffmpeg -nostdin -v error -y -f lavfi -i "sine=f=440:d=$FIXDUR" \
           -ac "$ch" -ar "$rate" -c:a libmp3lame -b:a 320k "$path" ;;
    aac) ffmpeg -nostdin -v error -y -f lavfi -i "sine=f=440:d=$FIXDUR" \
           -ac "$ch" -ar "$rate" -c:a aac -b:a 256k "$path" ;;
    *)   ffmpeg -nostdin -v error -y -f lavfi -i "sine=f=440:d=$FIXDUR" \
           -ac "$ch" -ar "$rate" -c:a "$codec" "$path" ;;
  esac
}

# fmt_of <path> — "codec,rate,bits" for assertions.
fmt_of() {
  ffprobe -v error -select_streams a:0 \
    -show_entries stream=codec_name,sample_rate,bits_per_raw_sample \
    -of csv=p=0 "$1" 2>/dev/null
}
