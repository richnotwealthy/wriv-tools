#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
. ./fixtures.sh
DJPREP_LIB=1 . ../djprep

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

echo "depth_of:"
assert_eq "16"    "$(depth_of pcm_s16le '')"   "pcm_s16le is 16-bit"
assert_eq "24"    "$(depth_of pcm_s24le '24')" "pcm_s24le is 24-bit"
assert_eq "24"    "$(depth_of pcm_s24be '24')" "pcm_s24be is 24-bit"
assert_eq "float" "$(depth_of pcm_f32le '')"   "pcm_f32le is float"
assert_eq "na"    "$(depth_of mp3 '')"         "mp3 has no meaningful depth"
assert_eq "16"    "$(depth_of flac '16')"      "flac depth comes from bits field"

echo "nearest_rate:"
assert_eq "48000" "$(nearest_rate 96000)" "96k -> 48k (2:1)"
assert_eq "44100" "$(nearest_rate 88200)" "88.2k -> 44.1k (2:1)"
assert_eq "44100" "$(nearest_rate 22050)" "22.05k -> 44.1k (1:2)"
assert_eq "48000" "$(nearest_rate 32000)" "32k -> 48k (simpler than 44.1k)"

echo "classify:"
mkfix "$T/ok24.wav"  48000 pcm_s24le
mkfix "$T/f32.wav"   44100 pcm_f32le
mkfix "$T/hi.wav"    96000 pcm_s24le
mkfix "$T/okmp3.mp3" 44100 mp3
mkfix "$T/lowmp3.mp3" 22050 mp3 1
mkfix "$T/fl.flac"   44100 flac

assert_eq "none"  "$(classify "$T/ok24.wav"   | cut -d'|' -f5)" "24/48 is compliant"
assert_eq "depth,codec" "$(classify "$T/f32.wav"    | cut -d'|' -f5)" "float32 violates depth and codec"
assert_eq "rate"  "$(classify "$T/hi.wav"     | cut -d'|' -f5)" "96k is a rate violation"
assert_eq "none"  "$(classify "$T/okmp3.mp3"  | cut -d'|' -f5)" "320k 44.1 mp3 is compliant"
assert_eq "rate"  "$(classify "$T/lowmp3.mp3" | cut -d'|' -f5)" "22k mp3 is a rate violation"
assert_eq "codec" "$(classify "$T/fl.flac"    | cut -d'|' -f5)" "flac is a codec violation when ALLOW_FLAC=0"

finish
