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

# ---------------------------------------------------------------------------
# Fault injection: the ordering (convert -> verify -> archive -> swap) is the
# safety property. These regression-test it directly by making each failure
# point fail on purpose and checking nothing moved.
# ---------------------------------------------------------------------------

echo "fault injection: a conversion failure leaves the bucket untouched:"
T2=$(mktemp -d)
B2="$T2/bucket"
mkfix "$B2/float.wav" 44100 pcm_f32le
f2_hash=$(md5 -q "$B2/float.wav")
FAKEBIN2="$T2/fakebin"
mkdir -p "$FAKEBIN2"
cat > "$FAKEBIN2/ffmpeg" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$FAKEBIN2/ffmpeg"
ln -s "$(command -v ffprobe)" "$FAKEBIN2/ffprobe"
PATH="$FAKEBIN2:$PATH" bash "$DJPREP" --fix "$B2" >/dev/null 2>&1
assert_eq "$f2_hash" "$(md5 -q "$B2/float.wav")" "conversion failure: original byte-identical"
assert_file_absent "$B2/$ARCH/float.wav" "conversion failure: no archive entry created"
rm -rf "$T2"

echo "fault injection: a verify (content) failure leaves the bucket untouched:"
T3=$(mktemp -d)
B3="$T3/bucket"
mkfix "$B3/float.wav" 44100 pcm_f32le
f3_hash=$(md5 -q "$B3/float.wav")
REALFFMPEG=$(command -v ffmpeg)
REALFFPROBE=$(command -v ffprobe)
FAKEBIN3="$T3/fakebin"
mkdir -p "$FAKEBIN3"
# Stub that "succeeds" but swaps in digital silence at the right codec/rate/
# duration instead of actually converting the source -- exactly the gap the
# content (mean-volume) check in step 2 exists to catch. Any ffmpeg call that
# isn't the real conversion (e.g. mean_vol's volumedetect probe) passes
# straight through to the real ffmpeg.
cat > "$FAKEBIN3/ffmpeg" <<STUB
#!/usr/bin/env bash
REAL="$REALFFMPEG"
args=("\$@")
is_conversion=0
for a in "\${args[@]}"; do
  case "\$a" in aresample=*) is_conversion=1 ;; esac
done
if [ "\$is_conversion" -ne 1 ]; then
  exec "\$REAL" "\$@"
fi
src="\${args[5]}"
af="\${args[9]}"
codec="\${args[11]}"
dst="\${args[14]}"
rate=\$(printf '%s' "\$af" | sed -n 's/.*osr=\([0-9]*\).*/\1/p')
dur=\$("$REALFFPROBE" -v error -show_entries format=duration -of csv=p=0 "\$src")
exec "\$REAL" -nostdin -v error -y -f lavfi -i "anullsrc=r=\${rate}:cl=stereo" -t "\$dur" -c:a "\$codec" "\$dst"
STUB
chmod +x "$FAKEBIN3/ffmpeg"
ln -s "$REALFFPROBE" "$FAKEBIN3/ffprobe"
out3=$(PATH="$FAKEBIN3:$PATH" bash "$DJPREP" --fix "$B3" 2>&1)
assert_eq "$f3_hash" "$(md5 -q "$B3/float.wav")" "verify failure: original byte-identical"
assert_file_absent "$B3/$ARCH/float.wav" "verify failure: no archive entry created"
assert_contains "FAIL" "$out3" "verify failure: reported as FAIL"
rm -rf "$T3"

echo "same basename in different subfolders: both fixed, archived distinctly:"
T4=$(mktemp -d)
B4="$T4/bucket"
mkfix "$B4/crateA/float.wav" 44100 pcm_f32le
mkfix "$B4/crateB/float.wav" 44100 pcm_f32le
bash "$DJPREP" --fix "$B4" >/dev/null 2>&1
assert_contains "pcm_s24le,44100" "$(fmt_of "$B4/crateA/float.wav")" "crateA float32 fixed"
assert_contains "pcm_s24le,44100" "$(fmt_of "$B4/crateB/float.wav")" "crateB float32 fixed"
assert_file_exists "$B4/$ARCH/crateA/float.wav" "crateA original archived at its own mirrored path"
assert_file_exists "$B4/$ARCH/crateB/float.wav" "crateB original archived at its own mirrored path"
rm -rf "$T4"

echo "a skipped collision is counted as skipped, not converted:"
T5=$(mktemp -d)
B5="$T5/bucket"
mkfix "$B5/track.mp3" 22050 mp3
mkfix "$B5/track.wav" 48000 pcm_s24le
mp3_hash5=$(md5 -q "$B5/track.mp3")
out5=$(bash "$DJPREP" --fix "$B5" 2>&1)
assert_eq "$mp3_hash5" "$(md5 -q "$B5/track.mp3")" "clobber-refusal: source left untouched"
assert_contains "0 converted, 1 skipped, 0 failed" "$out5" "summary counts the skip as skipped, not converted"
rm -rf "$T5"

finish
