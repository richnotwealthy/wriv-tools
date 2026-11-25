#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
DJPREP_LIB=1 . ../djprep

echo "plan_repair:"
assert_eq "pcm_s24le|44100|wav" "$(plan_repair pcm_f32le float 44100 depth wav)" \
  "float/44.1 -> 24-bit, rate kept"
assert_eq "pcm_s24le|48000|wav" "$(plan_repair pcm_f32le float 48000 depth wav)" \
  "float/48 -> 24-bit, rate kept"
assert_eq "pcm_s24le|48000|wav" "$(plan_repair pcm_s24le 24 96000 rate wav)" \
  "24/96 -> 48k, depth kept"
assert_eq "pcm_s16le|44100|wav" "$(plan_repair pcm_s16le 16 88200 rate wav)" \
  "16/88.2 -> 44.1k, depth kept"
assert_eq "pcm_s24be|48000|aiff" "$(plan_repair pcm_s24be 24 96000 rate aiff)" \
  "aiff stays aiff and uses the big-endian codec"
assert_eq "pcm_s16le|44100|wav" "$(plan_repair mp3 na 22050 rate mp3)" \
  "non-compliant lossy decodes to 16-bit wav"
assert_eq "pcm_s16le|44100|wav" "$(plan_repair flac 16 44100 codec flac)" \
  "flac decodes to wav at its own depth and rate"
assert_eq "pcm_s24le|48000|wav" "$(plan_repair pcm_f32le float 96000 depth,rate wav)" \
  "both violations are repaired together"

echo "max-bits override:"
MAX_BITS=16
assert_eq "pcm_s16le|44100|wav" "$(plan_repair pcm_f32le float 44100 depth wav)" \
  "--max-bits 16 clamps to 16"
MAX_BITS=24

echo "guard against empty rate:"
assert_eq "44100" "$(nearest_rate '' 2>/dev/null)" \
  "empty rate falls back to 44100"

finish
