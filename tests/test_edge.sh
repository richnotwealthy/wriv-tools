#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
. ./fixtures.sh
DJPREP="../djprep"
ARCH="_original_bad_format"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
B="$T/bucket"

echo "awkward filenames:"
mkfix "$B/Tokischa, ROSALÍA - Linda (Kuren Remix).wav" 44100 pcm_f32le
mkfix "$B/jigitz - car crash [Conrad. Remix] & co.wav" 48000 pcm_f32le
mkfix "$B/LMFAO - PARTY ROCK! (flip) (1).wav"          44100 pcm_f32le
bash "$DJPREP" --fix "$B" >/dev/null 2>&1
assert_contains "pcm_s24le" "$(fmt_of "$B/Tokischa, ROSALÍA - Linda (Kuren Remix).wav")" "unicode filename converted"
assert_contains "pcm_s24le" "$(fmt_of "$B/jigitz - car crash [Conrad. Remix] & co.wav")" "brackets and ampersand converted"
assert_contains "pcm_s24le" "$(fmt_of "$B/LMFAO - PARTY ROCK! (flip) (1).wav")" "parens and bang converted"

echo "idempotency:"
h=$(md5 -q "$B/Tokischa, ROSALÍA - Linda (Kuren Remix).wav")
bash "$DJPREP" --fix "$B" >/dev/null 2>&1
assert_eq "$h" "$(md5 -q "$B/Tokischa, ROSALÍA - Linda (Kuren Remix).wav")" "second --fix is a no-op"
assert_eq "3" "$(ls -1 "$B/$ARCH"/*.wav | wc -l | tr -d ' ')" "archive did not grow on re-run"

echo "archive pruned by marker, not name:"
mv "$B/$ARCH" "$B/renamed archive 20261121"
out=$(bash "$DJPREP" "$B" 2>&1)
case "$out" in
  *"renamed archive"*) assert_eq "pruned" "scanned" "renamed archive still pruned by marker" ;;
  *)                   assert_eq "pruned" "pruned"  "renamed archive still pruned by marker" ;;
esac

echo "collision refusal:"
C="$T/collide"; mkdir -p "$C"
mkfix "$C/song.flac" 44100 flac
mkfix "$C/song.wav"  44100 pcm_s16le
wav_hash=$(md5 -q "$C/song.wav")
bash "$DJPREP" --fix "$C" >/dev/null 2>&1
assert_eq "$wav_hash" "$(md5 -q "$C/song.wav")" "existing song.wav not clobbered by song.flac"
assert_file_exists "$C/song.flac" "flac left in place when target is taken"

echo "corrupt input leaves the bucket intact:"
D="$T/corrupt"; mkdir -p "$D"
mkfix "$D/real.wav" 44100 pcm_f32le
head -c 2048 /dev/urandom > "$D/broken.wav"
before=$(md5 -q "$D/broken.wav")
bash "$DJPREP" --fix "$D" >/dev/null 2>&1
assert_eq "$before" "$(md5 -q "$D/broken.wav")" "unreadable file untouched"
assert_contains "pcm_s24le" "$(fmt_of "$D/real.wav")" "valid neighbour still converted"

finish
