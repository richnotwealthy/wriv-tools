#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
. ./fixtures.sh
DJPREP="../djprep"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkfix "$T/bucket/good.wav"   48000 pcm_s24le
mkfix "$T/bucket/bad.wav"    44100 pcm_f32le
mkfix "$T/bucket/fine.mp3"   44100 mp3
mkfix "$T/bucket/wriv samples/hbd.mp3" 22050 mp3 1

out=$(bash "$DJPREP" "$T/bucket" 2>&1); rc=$?

echo "audit:"
assert_contains "bad.wav"  "$out" "reports the float32 file"
assert_contains "depth"    "$out" "names the violation"
assert_eq "1" "$rc" "exit 1 when non-compliant files exist"

case "$out" in
  *good.wav*) assert_eq "quiet" "listed" "compliant files not listed without -v" ;;
  *)          assert_eq "quiet" "quiet"  "compliant files not listed without -v" ;;
esac

case "$out" in
  *hbd.mp3*) assert_eq "ignored" "listed" "IGNORE_DIRS pruned" ;;
  *)         assert_eq "ignored" "ignored" "IGNORE_DIRS pruned" ;;
esac

assert_contains "pcm_s24le" "$out" "prints the format distribution"

echo "audit is read-only:"
before=$(find "$T/bucket" -type f | sort | md5)
bash "$DJPREP" "$T/bucket" >/dev/null 2>&1
after=$(find "$T/bucket" -type f | sort | md5)
assert_eq "$before" "$after" "audit changes nothing on disk"

echo "clean folder:"
rm "$T/bucket/bad.wav"
out2=$(bash "$DJPREP" "$T/bucket" 2>&1); rc2=$?
assert_eq "0" "$rc2" "exit 0 when everything is compliant"

finish
