#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
. ./fixtures.sh

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

echo "harness:"
assert_eq "a" "a" "assert_eq matches"
assert_contains "ell" "hello" "assert_contains finds substring"

mkfix "$T/s16.wav" 44100 pcm_s16le
assert_file_exists "$T/s16.wav" "mkfix creates a file"
assert_eq "pcm_s16le,44100,N/A" "$(fmt_of "$T/s16.wav")" "mkfix honours codec and rate"

mkfix "$T/f32.wav" 48000 pcm_f32le
assert_eq "pcm_f32le,48000,N/A" "$(fmt_of "$T/f32.wav")" "mkfix makes float32"

mkfix "$T/m.mp3" 22050 mp3 1
assert_contains "mp3,22050" "$(fmt_of "$T/m.mp3")" "mkfix makes mono 22k mp3"

assert_file_absent "$T/nope.wav" "assert_file_absent works"
finish
