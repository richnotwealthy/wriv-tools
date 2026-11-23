#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
. ./fixtures.sh
DJPREP="../djprep"
ARCH="_original_bad_format"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
B="$T/bucket"
mkfix "$B/float.wav" 44100 pcm_f32le
mkfix "$B/hires.wav" 96000 pcm_s24le
mkfix "$B/keep.wav"  48000 pcm_s24le
mkfix "$B/keep.mp3"  44100 mp3
keep_hash=$(md5 -q "$B/keep.wav")

bash "$DJPREP" --fix "$B" >/dev/null 2>&1

echo "conversions:"
assert_contains "pcm_s24le,44100" "$(fmt_of "$B/float.wav")" "float32 became 24-bit, rate kept"
assert_contains "pcm_s24le,48000" "$(fmt_of "$B/hires.wav")" "96k became 48k, depth kept"

echo "compliant files untouched:"
assert_eq "$keep_hash" "$(md5 -q "$B/keep.wav")" "compliant wav is byte-identical"
assert_file_exists "$B/keep.mp3" "compliant mp3 still present"

echo "originals archived:"
assert_file_exists "$B/$ARCH/float.wav" "original float32 archived"
assert_file_exists "$B/$ARCH/hires.wav" "original 96k archived"
assert_contains "pcm_f32le" "$(fmt_of "$B/$ARCH/float.wav")" "archived copy is the untouched original"
assert_file_exists "$B/$ARCH/.djprep-archive" "archive marker written"

echo "no litter:"
assert_file_absent "$B/.djprep-tmp" "temp dir removed"

echo "duration preserved:"
d1=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$B/$ARCH/float.wav")
d2=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$B/float.wav")
assert_eq "$d1" "$d2" "converted file has the original duration"

echo "re-audit is clean:"
bash "$DJPREP" "$B" >/dev/null 2>&1
assert_eq "0" "$?" "re-audit after fix reports nothing to do"

finish
