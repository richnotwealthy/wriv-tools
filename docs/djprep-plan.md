# djprep Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `djprep`, a bash tool that audits a folder of audio for Pioneer DJ hardware compatibility and converts non-compliant files in place, archiving the originals.

**Architecture:** Single bash 3.2 script at `~/projects/wriv-tools/djprep`. A hardcoded policy block defines the compliance envelope. Each file gets one `ffprobe` call, is classified into zero or more violations (depth / rate / codec), and a repair planner maps violations to a minimal ffmpeg invocation. Audit mode is the read-only default; `--fix` converts to a temp file, verifies it, then swaps it into place and archives the original. Processing is sequential; status lines are tab-delimited into a temp log that the summary reads. (An early draft claimed `xargs -P` fan-out; that was never implemented and the `-j` flag it implied was removed during Task 5's review.)

**Tech Stack:** bash 3.2 (macOS default), ffmpeg/ffprobe 9.0.2 (Homebrew, no libsoxr), hand-rolled bash test harness (no bats dependency).

**Spec:** `~/projects/wriv-tools/docs/djprep-design.md`

> **Historical note.** This plan was written and executed while the tool lived inside the
> music library at `~/Music/BAG`. It has since moved to `~/projects/wriv-tools`. The
> `cd ~/Music/BAG` lines below are left as written so the record stays accurate; read
> them as "the repo root". The `-j` flag it specifies was removed during Task 5's review.


## Global Constraints

Every task's requirements implicitly include this section.

- **Target shell is bash 3.2.** No `${var,,}`, no `${var^^}`, no `mapfile`/`readarray`, no `declare -A`. These are syntax errors on macOS, not warnings. Verify with `bash -n` after every edit.
- **The existing library is PRODUCTION. Never test anything against it — not even a
  read-only audit.** `~/projects/wriv-tools/usb`, `~/projects/wriv-tools/usb dump 20261116`, and
  `~/projects/wriv-tools/32bit 20261120` are irreplaceable and off-limits to every test, every
  command, and every subagent. All testing uses isolated fixtures created under `/tmp`
  or `~/djprep-fixtures`. If you need realistic input, generate it with `mkfix` or use
  the read-only oracle copy at `~/djprep-fixtures/oracle/` — never the originals.
- **Never delete audio.** Not even apparent duplicates.
- **Do not delete `~/projects/wriv-tools/32bit 20261120/`** — it is the regression oracle for Task 7.
- **Filenames contain spaces, unicode, brackets, parens, ampersands.** Use `find -print0` and `while IFS= read -r -d ''` everywhere. Quote every expansion.
- **Canonical conversion invocation** (verified working for 16-bit, 24-bit, and resampling):
  ```
  ffmpeg -nostdin -v error -y -i "$SRC" -map 0:a:0 \
    -af "aresample=osr=${TGT_RATE}:dither_method=triangular_hp" \
    -c:a "$TGT_CODEC" -map_metadata 0 "$DST"
  ```
  The `-c:a` flag drives bit depth; `aresample` drives rate and dither. Do not pass
  `out_sample_fmt` — it is redundant (outputs hash identically with and without it).
- **Policy values, verbatim:**
  ```bash
  MAX_BITS=24
  ALLOWED_RATES=(44100 48000)
  ALLOWED_CODECS=(pcm_s16le pcm_s24le pcm_s16be pcm_s24be mp3 aac)
  ALLOW_FLAC=0
  IGNORE_DIRS=("wriv samples")
  ARCHIVE_DIR="_original_bad_format"
  ARCHIVE_MARKER=".djprep-archive"
  TMP_SUBDIR=".djprep-tmp"
  DITHER="triangular_hp"
  ```

## File Structure

| File | Responsibility |
|---|---|
| `~/projects/wriv-tools/djprep` | The whole tool. Policy, classification, repair planning, audit, fix. |
| `~/projects/wriv-tools/tests/lib.sh` | Assertion helpers and the pass/fail counter. |
| `~/projects/wriv-tools/tests/fixtures.sh` | `mkfix` — generates synthetic audio of any codec/rate/channels. |
| `~/projects/wriv-tools/tests/test_classify.sh` | Task 2 — probe, depth derivation, nearest-rate, verdicts. |
| `~/projects/wriv-tools/tests/test_audit.sh` | Task 3 — scanning, pruning, report output. |
| `~/projects/wriv-tools/tests/test_repair.sh` | Task 4 — violation → ffmpeg target mapping. |
| `~/projects/wriv-tools/tests/test_fix.sh` | Task 5 — conversion, verification, swap, archive. |
| `~/projects/wriv-tools/tests/test_edge.sh` | Task 6 — collisions, unicode, corrupt input, idempotency. |
| `~/projects/wriv-tools/tests/test_regression.sh` | Task 7 — md5 match against stored to16bit output. |
| `~/projects/wriv-tools/tests/run_all.sh` | Runs every `test_*.sh`, aggregates, exits non-zero on failure. |
| `~/projects/wriv-tools/.gitignore` | Whitelist: ignore everything, unignore tool files only. |

`djprep` is one file by design. It is a single-purpose CLI with no reusable parts, and a
reader should be able to hold all of it at once. If it passes ~400 lines, revisit.

---

### Task 1: Version control and test harness

**Files:**
- Create: `~/projects/wriv-tools/.gitignore`
- Create: `~/projects/wriv-tools/tests/lib.sh`
- Create: `~/projects/wriv-tools/tests/fixtures.sh`
- Create: `~/projects/wriv-tools/tests/run_all.sh`
- Test: `~/projects/wriv-tools/tests/test_harness.sh`

**Interfaces:**
- Consumes: nothing.
- Produces: `assert_eq expected actual label`, `assert_contains needle haystack label`,
  `assert_file_exists path label`, `finish` (prints totals, returns non-zero on failure).
  `mkfix path rate codec [channels]` creates a 1-second sine fixture.

> **Safety:** `git init` in a 16GB audio folder is only safe because `.gitignore` is a
> whitelist. Write `.gitignore` BEFORE `git init`, and verify `git status` lists no audio
> before the first commit. Only 3 non-audio files exist today.

- [ ] **Step 1: Write `.gitignore` as a whitelist**

```gitignore
# Ignore everything by default — this folder is a 16GB music library.
*
# Un-ignore directories so git can descend into them.
!*/
# Un-ignore only the tool files.
!djprep
!CLAUDE.md
!.gitignore
!docs/**
!tests/**
# Re-ignore audio anywhere, in case one lands in tests/.
*.wav
*.aif
*.aiff
*.flac
*.mp3
*.m4a
*.asd
.DS_Store
```

- [ ] **Step 2: Initialise the repo and verify no audio is tracked**

```bash
cd ~/Music/BAG && git init
git add -A && git status --short | head -20
git status --short | grep -ciE '\.(wav|mp3|aiff?|m4a)$'
```
Expected: the grep count is `0`. If it is not, STOP and fix `.gitignore` before committing.

- [ ] **Step 3: Write `tests/lib.sh`**

```bash
#!/usr/bin/env bash
# Assertion helpers. Source this, call asserts, end with `finish`.
PASS=0
FAIL=0

assert_eq() { # expected actual label
  if [ "$1" = "$2" ]; then
    PASS=$((PASS + 1)); printf '  ok   %s\n' "$3"
  else
    FAIL=$((FAIL + 1))
    printf '  FAIL %s\n         expected: [%s]\n         actual:   [%s]\n' "$3" "$1" "$2"
  fi
}

assert_contains() { # needle haystack label
  case "$2" in
    *"$1"*) PASS=$((PASS + 1)); printf '  ok   %s\n' "$3" ;;
    *) FAIL=$((FAIL + 1))
       printf '  FAIL %s\n         missing: [%s]\n' "$3" "$1" ;;
  esac
}

assert_file_exists() { # path label
  if [ -f "$1" ]; then
    PASS=$((PASS + 1)); printf '  ok   %s\n' "$2"
  else
    FAIL=$((FAIL + 1)); printf '  FAIL %s\n         no such file: [%s]\n' "$2" "$1"
  fi
}

assert_file_absent() { # path label
  if [ -e "$1" ]; then
    FAIL=$((FAIL + 1)); printf '  FAIL %s\n         should not exist: [%s]\n' "$2" "$1"
  else
    PASS=$((PASS + 1)); printf '  ok   %s\n' "$2"
  fi
}

finish() {
  printf '\n  %d passed, %d failed\n' "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}
```

- [ ] **Step 4: Write `tests/fixtures.sh`**

```bash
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
```

- [ ] **Step 5: Write `tests/test_harness.sh` (the harness must prove itself)**

```bash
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
assert_eq "pcm_s16le,44100," "$(fmt_of "$T/s16.wav")" "mkfix honours codec and rate"

mkfix "$T/f32.wav" 48000 pcm_f32le
assert_eq "pcm_f32le,48000," "$(fmt_of "$T/f32.wav")" "mkfix makes float32"

mkfix "$T/m.mp3" 22050 mp3 1
assert_contains "mp3,22050" "$(fmt_of "$T/m.mp3")" "mkfix makes mono 22k mp3"

assert_file_absent "$T/nope.wav" "assert_file_absent works"
finish
```

- [ ] **Step 6: Run it**

Run: `bash ~/projects/wriv-tools/tests/test_harness.sh`
Expected: `6 passed, 0 failed`. If `bits_per_raw_sample` renders as `N/A` rather than
empty, adjust the two `assert_eq` expectations to match actual output — the point is that
mkfix produces the requested format, not the exact CSV spelling.

- [ ] **Step 7: Write `tests/run_all.sh`**

```bash
#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
rc=0
for t in test_*.sh; do
  printf '\n=== %s ===\n' "$t"
  bash "$t" || rc=1
done
printf '\n========================\n'
[ "$rc" -eq 0 ] && echo "ALL SUITES PASSED" || echo "SOME SUITES FAILED"
exit "$rc"
```

- [ ] **Step 8: Commit**

```bash
cd ~/Music/BAG
chmod +x tests/*.sh
git add .gitignore CLAUDE.md docs tests
git commit -m "test: add bash test harness and audio fixture generator"
```

---

### Task 2: Probe and classification

**Files:**
- Create: `~/projects/wriv-tools/djprep`
- Test: `~/projects/wriv-tools/tests/test_classify.sh`

**Interfaces:**
- Consumes: Task 1's `assert_eq`, `mkfix`.
- Produces:
  - `depth_of <codec> <bits_per_raw_sample>` → `16|24|32|float|na|unknown`
  - `gcd <a> <b>` → integer
  - `nearest_rate <rate>` → one of `ALLOWED_RATES`
  - `classify <path>` → `codec|depth|rate|channels|violations` where `violations` is a
    comma-separated subset of `depth,rate,codec`, or `none`. Prints `||||probe_failed`
    when there is no audio stream.
- `djprep` must support being sourced for testing: guard the main body with
  `[ "${DJPREP_LIB:-0}" = "1" ] && return 0` placed after the function definitions and
  before argument parsing.

- [ ] **Step 1: Write the failing test**

```bash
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
assert_eq "depth" "$(classify "$T/f32.wav"    | cut -d'|' -f5)" "float32 is a depth violation"
assert_eq "rate"  "$(classify "$T/hi.wav"     | cut -d'|' -f5)" "96k is a rate violation"
assert_eq "none"  "$(classify "$T/okmp3.mp3"  | cut -d'|' -f5)" "320k 44.1 mp3 is compliant"
assert_eq "rate"  "$(classify "$T/lowmp3.mp3" | cut -d'|' -f5)" "22k mp3 is a rate violation"
assert_eq "codec" "$(classify "$T/fl.flac"    | cut -d'|' -f5)" "flac is a codec violation when ALLOW_FLAC=0"

finish
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash ~/projects/wriv-tools/tests/test_classify.sh`
Expected: FAIL — `../djprep: No such file or directory`.

- [ ] **Step 3: Write `djprep` with the policy block and classification functions**

```bash
#!/usr/bin/env bash
# djprep — audit and repair audio files for Pioneer DJ hardware compatibility.
# Design: docs/djprep-design.md
set -uo pipefail

# ---------------------------------------------------------------- policy ----
MAX_BITS=24
ALLOWED_RATES=(44100 48000)
ALLOWED_CODECS=(pcm_s16le pcm_s24le pcm_s16be pcm_s24be mp3 aac)
ALLOW_FLAC=0
IGNORE_DIRS=("wriv samples")
ARCHIVE_DIR="_original_bad_format"
ARCHIVE_MARKER=".djprep-archive"
TMP_SUBDIR=".djprep-tmp"
DITHER="triangular_hp"
EXTS=(wav aiff aif aifc flac w64 caf mp3 m4a aac)
# ------------------------------------------------------------ end policy ----

depth_of() { # codec bits_per_raw_sample
  case "$1" in
    pcm_s16le|pcm_s16be) echo 16 ;;
    pcm_s24le|pcm_s24be) echo 24 ;;
    pcm_s32le|pcm_s32be) echo 32 ;;
    pcm_f32le|pcm_f32be|pcm_f64le|pcm_f64be) echo float ;;
    pcm_u8|pcm_s8) echo 8 ;;
    flac|alac) if [ -n "$2" ] && [ "$2" != "N/A" ]; then echo "$2"; else echo unknown; fi ;;
    mp3|aac|vorbis|opus|wmav1|wmav2) echo na ;;
    *) echo unknown ;;
  esac
}

gcd() { local a="$1" b="$2" t; while [ "$b" -ne 0 ]; do t="$b"; b=$((a % b)); a="$t"; done; echo "$a"; }

nearest_rate() { # rate -> simplest integer ratio among ALLOWED_RATES, tie goes to 44100
  local r="$1" a g score best="" bestscore=""
  for a in "${ALLOWED_RATES[@]}"; do
    g=$(gcd "$a" "$r")
    [ "$g" -eq 0 ] && continue
    score=$(( a / g + r / g ))
    if [ -z "$bestscore" ] || [ "$score" -lt "$bestscore" ] ||
       { [ "$score" -eq "$bestscore" ] && [ "$a" -eq 44100 ]; }; then
      best="$a"; bestscore="$score"
    fi
  done
  echo "$best"
}

in_list() { # needle, then list members
  local n="$1"; shift
  local x
  for x in "$@"; do [ "$x" = "$n" ] && return 0; done
  return 1
}

classify() { # path -> codec|depth|rate|channels|violations
  local f="$1" info codec fmt rate ch bits depth v=""
  info=$(ffprobe -v error -select_streams a:0 \
         -show_entries stream=codec_name,sample_fmt,sample_rate,channels,bits_per_raw_sample \
         -of default=nw=1 "$f" 2>/dev/null)
  codec=$(printf '%s\n' "$info" | sed -n 's/^codec_name=//p')
  fmt=$(printf '%s\n'   "$info" | sed -n 's/^sample_fmt=//p')
  rate=$(printf '%s\n'  "$info" | sed -n 's/^sample_rate=//p')
  ch=$(printf '%s\n'    "$info" | sed -n 's/^channels=//p')
  bits=$(printf '%s\n'  "$info" | sed -n 's/^bits_per_raw_sample=//p')
  [ "$bits" = "N/A" ] && bits=""

  if [ -z "$codec" ] || [ -z "$rate" ]; then
    echo "||||probe_failed"; return
  fi

  depth=$(depth_of "$codec" "$bits")

  # depth violation: float of any width, or an integer depth above the ceiling
  if [ "$depth" = "float" ]; then
    v="depth"
  elif [ "$depth" != "na" ] && [ "$depth" != "unknown" ] && [ "$depth" -gt "$MAX_BITS" ] 2>/dev/null; then
    v="depth"
  fi

  # rate violation
  if ! in_list "$rate" "${ALLOWED_RATES[@]}"; then
    v="${v:+$v,}rate"
  fi

  # codec violation (FLAC is conditionally allowed)
  if ! in_list "$codec" "${ALLOWED_CODECS[@]}"; then
    if [ "$codec" = "flac" ] && [ "$ALLOW_FLAC" = "1" ]; then
      :
    else
      v="${v:+$v,}codec"
    fi
  fi

  printf '%s|%s|%s|%s|%s\n' "$codec" "$depth" "$rate" "$ch" "${v:-none}"
}

# Allow the test suite to source the functions without running the CLI.
[ "${DJPREP_LIB:-0}" = "1" ] && return 0

echo "djprep: CLI not implemented yet (Task 3)" >&2
exit 1
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `bash -n ~/projects/wriv-tools/djprep && bash ~/projects/wriv-tools/tests/test_classify.sh`
Expected: `16 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
cd ~/Music/BAG && chmod +x djprep
git add djprep tests/test_classify.sh
git commit -m "feat: add djprep policy block and file classification"
```

---

### Task 3: Audit mode

**Files:**
- Modify: `~/projects/wriv-tools/djprep` (replace the Task 2 stub with argument parsing and audit)
- Test: `~/projects/wriv-tools/tests/test_audit.sh`

**Interfaces:**
- Consumes: `classify`, `in_list` from Task 2.
- Produces: `scan_files <root>` emits NUL-separated paths with archive/ignore dirs pruned;
  `main` handles `--fix`, `--max-bits N`, `--allow-flac`, `-v`, `-h`.
  (`-j N` appears in Task 3's code below but was REMOVED during Task 5's review: it was
  parsed and validated while wired to nothing. The loop is sequential.)
  Exit code 0 when every file is compliant, 1 when any is not.

- [ ] **Step 1: Write the failing test**

```bash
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
mkfix "$T/bucket/$ARCHIVE_SIM/old.wav" 44100 pcm_f32le 2>/dev/null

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
```

> Remove the `$ARCHIVE_SIM` fixture line before running — archive pruning is covered in
> Task 6 where the marker file exists. It is listed here only so the reader knows it is
> deliberately deferred.

- [ ] **Step 2: Run it to verify it fails**

Run: `bash ~/projects/wriv-tools/tests/test_audit.sh`
Expected: FAIL — the stub prints "CLI not implemented yet" and exits 1.

- [ ] **Step 3: Replace the stub with argument parsing, scanning and the audit report**

Delete the two stub lines after the `DJPREP_LIB` guard and append:

```bash
FIX=0; JOBS=4; VERBOSE=0

usage() {
  cat <<EOF
Usage: ${0##*/} [options] <folder>

Audits <folder> for files this DJ gear cannot play. Read-only by default.

  --fix            convert non-compliant files in place, archiving originals
  --max-bits N     bit-depth ceiling (default $MAX_BITS; use 16 to force 16-bit)
  --allow-flac     treat FLAC as compliant
  -j N             parallel jobs (default $JOBS)
  -v               also list compliant files
  -h               this help

Policy: <=${MAX_BITS}-bit, rates ${ALLOWED_RATES[*]}, codecs ${ALLOWED_CODECS[*]}
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --fix) FIX=1; shift ;;
    --max-bits) MAX_BITS="$2"; shift 2 ;;
    --allow-flac) ALLOW_FLAC=1; shift ;;
    -j) JOBS="$2"; shift 2 ;;
    -v) VERBOSE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "error: unknown option $1" >&2; usage >&2; exit 2 ;;
    *) break ;;
  esac
done

[ $# -eq 1 ] || { usage >&2; exit 2; }
[ -d "$1" ] || { echo "error: not a directory: $1" >&2; exit 1; }
command -v ffmpeg  >/dev/null || { echo "error: ffmpeg not found (brew install ffmpeg)" >&2; exit 1; }
command -v ffprobe >/dev/null || { echo "error: ffprobe not found" >&2; exit 1; }
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || { echo "error: -j must be a positive integer" >&2; exit 2; }
[[ "$MAX_BITS" =~ ^(16|24)$ ]] || { echo "error: --max-bits must be 16 or 24" >&2; exit 2; }

ROOT=$(cd "$1" && pwd -P)

scan_files() { # NUL-separated paths, archive and ignore dirs pruned
  local args=( "$ROOT" '(' )
  local first=1 d m
  # prune any directory carrying the archive marker
  while IFS= read -r -d '' m; do
    [ "$first" -eq 1 ] || args+=( -o )
    args+=( -path "${m%/*}" ); first=0
  done < <(find "$ROOT" -type f -name "$ARCHIVE_MARKER" -print0 2>/dev/null)
  # prune configured ignore dirs by name, at any depth
  for d in "${IGNORE_DIRS[@]}"; do
    [ "$first" -eq 1 ] || args+=( -o )
    args+=( -name "$d" -type d ); first=0
  done
  # prune our own temp dir
  [ "$first" -eq 1 ] || args+=( -o )
  args+=( -name "$TMP_SUBDIR" -type d )
  args+=( ')' -prune -o -type f ! -name '.*' '(' )
  local i
  for i in "${!EXTS[@]}"; do
    [ "$i" -eq 0 ] || args+=( -o )
    args+=( -iname "*.${EXTS[$i]}" )
  done
  args+=( ')' -print0 )
  find "${args[@]}"
}

bad=0; total=0
DIST=$(mktemp -t djprepdist); trap 'rm -f "$DIST"' EXIT

printf 'policy: <=%s-bit, %s Hz\nfolder: %s\n\n' \
  "$MAX_BITS" "$(IFS=/; echo "${ALLOWED_RATES[*]}")" "$ROOT"

while IFS= read -r -d '' f; do
  total=$((total + 1))
  rec=$(classify "$f")
  codec=$(echo "$rec" | cut -d'|' -f1)
  depth=$(echo "$rec" | cut -d'|' -f2)
  rate=$(echo  "$rec" | cut -d'|' -f3)
  viol=$(echo  "$rec" | cut -d'|' -f5)
  printf '%s %s %s\n' "$codec" "$rate" "$depth" >> "$DIST"
  rel="${f#$ROOT/}"
  if [ "$viol" = "none" ]; then
    [ "$VERBOSE" = "1" ] && printf '  ok    %s\n' "$rel"
  elif [ "$viol" = "probe_failed" ]; then
    printf '  ????  %s (no readable audio stream)\n' "$rel"
  else
    bad=$((bad + 1))
    printf '  FIX   %-58.58s  %s/%s/%s  [%s]\n' "$rel" "$codec" "$depth" "$rate" "$viol"
    case "$codec" in
      mp3|aac)
        if ffprobe -v error -show_entries format_tags=title,artist -of csv=p=0 "$f" 2>/dev/null | grep -q '[^,]'; then
          printf '        WARNING: has ID3 tags; converting to WAV will lose them\n'
        fi ;;
    esac
  fi
done < <(scan_files)

printf '\nformat distribution (%d files):\n' "$total"
sort "$DIST" | uniq -c | sort -rn | sed 's/^/  /'
printf '\n%d of %d need conversion\n' "$bad" "$total"
[ "$bad" -eq 0 ] || exit 1
exit 0
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `bash -n ~/projects/wriv-tools/djprep && bash ~/projects/wriv-tools/tests/test_audit.sh`
Expected: `7 passed, 0 failed`.

- [ ] **Step 5: Audit the real library read-only**

```bash
cd ~/Music/BAG && ./djprep "usb dump 20261116"; echo "exit=$?"
./djprep usb; echo "exit=$?"
```
Expected: exit 0 for both, `0 of N need conversion`. The 22 kHz one-shots must NOT appear
— they live in `usb/wriv samples/`, which `IGNORE_DIRS` prunes. If they do appear, the
ignore pruning is broken; fix it before continuing.

- [ ] **Step 6: Commit**

```bash
cd ~/Music/BAG
git add djprep tests/test_audit.sh
git commit -m "feat: add audit mode with pruning and format distribution"
```

---

### Task 4: Repair planner

**Files:**
- Modify: `~/projects/wriv-tools/djprep` (add `plan_repair` next to `classify`)
- Test: `~/projects/wriv-tools/tests/test_repair.sh`

**Interfaces:**
- Consumes: `depth_of`, `nearest_rate`, `classify` from Task 2.
- Produces: `plan_repair <codec> <depth> <rate> <violations> <src_ext>` →
  `target_codec|target_rate|target_ext`. Pure function, no I/O, no side effects.

- [ ] **Step 1: Write the failing test**

```bash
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

finish
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash ~/projects/wriv-tools/tests/test_repair.sh`
Expected: FAIL — `plan_repair: command not found`.

- [ ] **Step 3: Add `plan_repair` to `djprep`, immediately after `classify`**

```bash
plan_repair() { # codec depth rate violations src_ext -> tgt_codec|tgt_rate|tgt_ext
  local codec="$1" depth="$2" rate="$3" viol="$4" ext="$5"
  local tgt_depth tgt_rate tgt_ext big=0

  # Target depth: clamp when depth is violated, otherwise keep what we have.
  case ",$viol," in
    *,depth,*) tgt_depth="$MAX_BITS" ;;
    *) case "$depth" in
         16|24) tgt_depth="$depth" ;;
         *)     tgt_depth=16 ;;   # lossy or unknown decodes to 16-bit
       esac ;;
  esac
  # A lossy source has no depth of its own; decoding lands on 16-bit.
  [ "$depth" = "na" ] && tgt_depth=16

  # Target rate: resample only when the rate is violated.
  case ",$viol," in
    *,rate,*) tgt_rate=$(nearest_rate "$rate") ;;
    *) tgt_rate="$rate" ;;
  esac

  # Container follows the source for wav/aiff; everything else becomes wav.
  case "$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')" in
    aiff|aif|aifc) tgt_ext="aiff"; big=1 ;;
    *)             tgt_ext="wav" ;;
  esac

  if [ "$big" = "1" ]; then
    [ "$tgt_depth" = "16" ] && echo "pcm_s16be|$tgt_rate|$tgt_ext" || echo "pcm_s24be|$tgt_rate|$tgt_ext"
  else
    [ "$tgt_depth" = "16" ] && echo "pcm_s16le|$tgt_rate|$tgt_ext" || echo "pcm_s24le|$tgt_rate|$tgt_ext"
  fi
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `bash -n ~/projects/wriv-tools/djprep && bash ~/projects/wriv-tools/tests/test_repair.sh`
Expected: `9 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
cd ~/Music/BAG
git add djprep tests/test_repair.sh
git commit -m "feat: add minimal-change repair planner"
```

---

### Task 5: The --fix executor

**Files:**
- Modify: `~/projects/wriv-tools/djprep` (add `repair_one`, call it from the scan loop when `FIX=1`)
- Test: `~/projects/wriv-tools/tests/test_fix.sh`

**Interfaces:**
- Consumes: `classify`, `plan_repair`.
- Produces: `repair_one <path>` → converts, verifies, archives the original, swaps the
  replacement into place. Prints one line. Returns 0 on success or skip, 1 on failure.

> **Ordering is the safety property.** Convert to temp → verify temp → move original to
> archive → move temp into place. A failure before step 3 must leave the bucket
> byte-identical. Test this explicitly.

- [ ] **Step 1: Write the failing test**

```bash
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
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash ~/projects/wriv-tools/tests/test_fix.sh`
Expected: FAIL — `--fix` is parsed but does nothing, so `float.wav` is still `pcm_f32le`.

- [ ] **Step 3: Add `repair_one` after `plan_repair`**

```bash
repair_one() { # path -> convert, verify, archive, swap
  local f="$1" rec codec depth rate viol ext plan tgt_codec tgt_rate tgt_ext
  rec=$(classify "$f")
  codec=$(echo "$rec" | cut -d'|' -f1)
  depth=$(echo "$rec" | cut -d'|' -f2)
  rate=$(echo  "$rec" | cut -d'|' -f3)
  viol=$(echo  "$rec" | cut -d'|' -f5)
  [ "$viol" = "none" ] && return 0
  [ "$viol" = "probe_failed" ] && { printf '  skip  %s (unreadable)\n' "${f#$ROOT/}"; return 0; }

  ext="${f##*.}"
  plan=$(plan_repair "$codec" "$depth" "$rate" "$viol" "$ext")
  tgt_codec=$(echo "$plan" | cut -d'|' -f1)
  tgt_rate=$(echo  "$plan" | cut -d'|' -f2)
  tgt_ext=$(echo   "$plan" | cut -d'|' -f3)

  local dir base stem dst tmp
  dir="${f%/*}"; base="${f##*/}"; stem="${base%.*}"
  dst="$dir/$stem.$tgt_ext"
  tmp="$ROOT/$TMP_SUBDIR/$$.$RANDOM.$tgt_ext"
  mkdir -p "$ROOT/$TMP_SUBDIR" || return 1

  # Refuse to clobber a different existing file when the extension changes.
  if [ "$dst" != "$f" ] && [ -e "$dst" ]; then
    printf '  SKIP  %s (target %s already exists)\n' "${f#$ROOT/}" "$stem.$tgt_ext"
    rm -f "$tmp"; return 0
  fi

  # 1. convert
  if ! ffmpeg -nostdin -v error -y -i "$f" -map 0:a:0 \
       -af "aresample=osr=${tgt_rate}:dither_method=${DITHER}" \
       -c:a "$tgt_codec" -map_metadata 0 "$tmp" 2>/dev/null; then
    printf '  FAIL  %s (conversion failed)\n' "${f#$ROOT/}"
    rm -f "$tmp"; return 1
  fi

  # 2. verify before anything moves
  local ocodec orate sdur odur
  ocodec=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of csv=p=0 "$tmp" 2>/dev/null)
  orate=$(ffprobe  -v error -select_streams a:0 -show_entries stream=sample_rate -of csv=p=0 "$tmp" 2>/dev/null)
  sdur=$(ffprobe   -v error -show_entries format=duration -of csv=p=0 "$f"   2>/dev/null)
  odur=$(ffprobe   -v error -show_entries format=duration -of csv=p=0 "$tmp" 2>/dev/null)
  if [ "$ocodec" != "$tgt_codec" ] || [ "$orate" != "$tgt_rate" ] ||
     ! awk -v a="${sdur:-0}" -v b="${odur:-0}" 'BEGIN{d=a-b;if(d<0)d=-d;exit !(d<0.05)}'; then
    printf '  FAIL  %s (verify failed: got %s/%s, wanted %s/%s)\n' \
      "${f#$ROOT/}" "$ocodec" "$orate" "$tgt_codec" "$tgt_rate"
    rm -f "$tmp"; return 1
  fi

  # 3. archive the original (only now that a verified replacement exists)
  local arch="$ROOT/$ARCHIVE_DIR"
  mkdir -p "$arch" || { rm -f "$tmp"; return 1; }
  [ -e "$arch/$ARCHIVE_MARKER" ] || \
    printf 'Originals replaced by djprep. Excluded from scans by this marker.\n' > "$arch/$ARCHIVE_MARKER"
  if [ -e "$arch/$base" ]; then
    printf '  SKIP  %s (already archived)\n' "${f#$ROOT/}"
    rm -f "$tmp"; return 0
  fi
  mv "$f" "$arch/$base" || { rm -f "$tmp"; return 1; }

  # 4. swap the replacement in
  if ! mv "$tmp" "$dst"; then
    mv "$arch/$base" "$f"       # roll back
    printf '  FAIL  %s (swap failed, original restored)\n' "${f#$ROOT/}"
    return 1
  fi
  printf '  fixed %s  ->  %s/%s\n' "${f#$ROOT/}" "$tgt_codec" "$tgt_rate"
  return 0
}
```

- [ ] **Step 4: Wire it into the scan loop**

In the audit loop, replace the `bad=$((bad + 1))` branch body so that when `FIX=1` it
calls `repair_one "$f"` after printing the FIX line, tracking failures in `failed`.
After the loop, add before the exit:

```bash
if [ "$FIX" = "1" ]; then
  rmdir "$ROOT/$TMP_SUBDIR" 2>/dev/null
  printf '%d converted, %d failed\n' "$((bad - failed))" "$failed"
  [ "$failed" -eq 0 ] || exit 1
  exit 0
fi
```

Initialise `failed=0` next to `bad=0`.

- [ ] **Step 5: Run the test to verify it passes**

Run: `bash -n ~/projects/wriv-tools/djprep && bash ~/projects/wriv-tools/tests/test_fix.sh`
Expected: `11 passed, 0 failed`.

- [ ] **Step 6: Commit**

```bash
cd ~/Music/BAG
git add djprep tests/test_fix.sh
git commit -m "feat: add --fix with verify-then-swap ordering"
```

---

### Task 6: Edge cases and idempotency

**Files:**
- Modify: `~/projects/wriv-tools/djprep` (only if a test exposes a defect)
- Test: `~/projects/wriv-tools/tests/test_edge.sh`

**Interfaces:**
- Consumes: everything from Tasks 2–5. Adds no new functions.

- [ ] **Step 1: Write the failing test**

```bash
#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
. ./fixtures.sh
DJPREP="../djprep"
ARCH="_original_bad_format"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
B="$T/bucket"

echo "awkward filenames:"
mkfix "$B/Añjali, BJÖRK - Lluvia (Dúb Remix).wav" 44100 pcm_f32le
mkfix "$B/lowcase - night drive [Anon. Edit] & co.wav" 48000 pcm_f32le
mkfix "$B/SHOUTY - BIG TUNE! (flip) (1).wav"          44100 pcm_f32le
bash "$DJPREP" --fix "$B" >/dev/null 2>&1
assert_contains "pcm_s24le" "$(fmt_of "$B/Añjali, BJÖRK - Lluvia (Dúb Remix).wav")" "unicode filename converted"
assert_contains "pcm_s24le" "$(fmt_of "$B/lowcase - night drive [Anon. Edit] & co.wav")" "brackets and ampersand converted"
assert_contains "pcm_s24le" "$(fmt_of "$B/SHOUTY - BIG TUNE! (flip) (1).wav")" "parens and bang converted"

echo "idempotency:"
h=$(md5 -q "$B/Añjali, BJÖRK - Lluvia (Dúb Remix).wav")
bash "$DJPREP" --fix "$B" >/dev/null 2>&1
assert_eq "$h" "$(md5 -q "$B/Añjali, BJÖRK - Lluvia (Dúb Remix).wav")" "second --fix is a no-op"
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
```

- [ ] **Step 2: Run it and record every failure**

Run: `bash ~/projects/wriv-tools/tests/test_edge.sh`
Expected: some failures. Likely candidates: the collision check compares against `$dst`
but the archive check uses `$base`; `rmdir` on the temp dir fails if a failed conversion
left a file behind. Do not guess — read each failure.

- [ ] **Step 3: Fix each failure in `djprep`, one at a time**

For each failing assertion: make the smallest change that fixes it, re-run the suite,
confirm that assertion passes and no previously-passing one broke. If the temp dir is not
cleaned after a failure, change the cleanup to `rm -rf "$ROOT/$TMP_SUBDIR"` guarded by a
check that the path ends in `.djprep-tmp`.

- [ ] **Step 4: Run the whole suite**

Run: `bash ~/projects/wriv-tools/tests/run_all.sh`
Expected: `ALL SUITES PASSED`.

- [ ] **Step 5: Commit**

```bash
cd ~/Music/BAG
git add djprep tests/test_edge.sh
git commit -m "fix: handle collisions, corrupt input, and marker-based archive pruning"
```

---

### Task 7: Regression gate and real-library verification

**Files:**
- Test: `~/projects/wriv-tools/tests/test_regression.sh`
- Modify: `~/projects/wriv-tools/CLAUDE.md` (record that djprep is built and the oracle is spent)

**Interfaces:**
- Consumes: the complete `djprep`.

> The oracle is an **isolated read-only copy** at `~/djprep-fixtures/oracle/`:
> `sources/` holds float32 input(s), `golden/` the matching known-good 16-bit output(s)
> `to16bit` produced. Deliberately small — one real pair is enough to prove byte-parity,
> and the format matrix is covered by synthetic `mkfix` fixtures. Every copy was verified
> byte-identical to its original at creation time, and the tree is `chmod a-w`. The library originals are production and
> are never read by any test. ffmpeg is deterministic for fixed settings — two
> independent runs already hashed identically across all 16 — so `--max-bits 16` must
> reproduce the golden files byte for byte.

- [ ] **Step 1: Write the regression test**

```bash
#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
. ./lib.sh
DJPREP="../djprep"
ORACLE="$HOME/djprep-fixtures/oracle"
SRCS="$ORACLE/sources"
GOLD="$ORACLE/golden"

if [ ! -d "$GOLD" ] || [ ! -d "$SRCS" ]; then
  echo "  SKIP regression: isolated oracle missing at $ORACLE"
  exit 0
fi

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# Work on a copy of the ISOLATED fixture. The music library is never touched.
cp "$SRCS"/*.wav "$T/" || exit 1
chmod u+w "$T"/*.wav

bash "$DJPREP" --fix --max-bits 16 "$T" >/dev/null 2>&1

echo "regression vs stored to16bit output:"
expected=$(ls -1 "$GOLD"/*.wav 2>/dev/null | wc -l | tr -d ' ')
match=0; differ=0
for g in "$GOLD"/*.wav; do
  b="${g##*/}"
  if [ ! -f "$T/$b" ]; then
    differ=$((differ + 1)); printf '  FAIL missing output: %s\n' "$b"; continue
  fi
  if [ "$(md5 -q "$g")" = "$(md5 -q "$T/$b")" ]; then
    match=$((match + 1))
  else
    differ=$((differ + 1)); printf '  FAIL differs: %s\n' "$b"
  fi
done
assert_eq "$expected" "$match"  "every oracle output byte-identical to to16bit"
assert_eq "0"         "$differ" "no differing outputs"
finish
```

- [ ] **Step 2: Run it**

Run: `bash ~/projects/wriv-tools/tests/test_regression.sh`
Expected: `2 passed, 0 failed`.

If files differ, diff the invocations before changing anything. `to16bit` used
`aresample=out_sample_fmt=s16:dither_method=triangular_hp` with no `osr`; djprep uses
`osr=<rate>` with the same dither. For a file already at its target rate these should be
equivalent — if they are not, that is a real finding worth understanding, not a test to
loosen.

- [ ] **Step 3: Scale audit against an isolated realistic tree**

Build a throwaway tree that mirrors the real library's shape — crate subfolders, a
`wriv samples/` ignore dir, mixed formats — and audit that. **Do not audit the real
library.**

```bash
T=$(mktemp -d); cd ~/Music/BAG
. tests/fixtures.sh
for i in 1 2 3 4 5; do
  mkfix "$T/crate a (house)/track $i.wav"  44100 pcm_s24le
  mkfix "$T/crate b (bass)/track $i.mp3"   44100 mp3
done
mkfix "$T/crate a (house)/Añjali, BJÖRK - Lluvia (Remix).wav" 48000 pcm_s16le
mkfix "$T/wriv samples/hbd.mp3" 22050 mp3 1
./djprep "$T"; echo "exit=$?"
rm -rf "$T"
```
Expected: `0 of 11 need conversion`, exit 0, and `hbd.mp3` absent from the output
because `IGNORE_DIRS` prunes `wriv samples`.

- [ ] **Step 4: Prove the production library was never touched**

```bash
cd ~/Music/BAG
find usb "usb dump 20261116" "32bit 20261120" -type f ! -name '.DS_Store' \
  -exec stat -f '%z %m %N' {} + | sort | md5 -q
```
Expected: `0ff32c1d63841d5023245af2074157a1` — the baseline fingerprint taken before
implementation began. Any other value means a test wrote to production; stop and
investigate immediately.

- [ ] **Step 5: Run the whole suite one final time**

Run: `bash ~/projects/wriv-tools/tests/run_all.sh`
Expected: `ALL SUITES PASSED`.

- [ ] **Step 6: Update CLAUDE.md and commit**

In `CLAUDE.md`, under "Rules for working in here", change the `32bit 20261120` entry to
note that djprep now passes its regression test, so the folder may be retired at the owner's
discretion. Add a line under djprep usage: `tests/run_all.sh` runs the suite.

```bash
cd ~/Music/BAG
git add djprep tests CLAUDE.md docs
git commit -m "test: add regression gate against stored to16bit output"
```

---

## Self-Review

**Spec coverage.** Policy block → Task 2. Classification and the derived-depth rule →
Task 2. Three violation checks → Task 2. Nearest-rate rule → Task 2 (`nearest_rate`) and
Task 4 (applied). Minimal change → Task 4. Container follows source → Task 4. Lossy never
re-encoded → Task 4 (lossy always targets `pcm_s16*`). Channels not a compliance
dimension → implicit: `classify` reports channels but never raises a violation on them.
Audit default and read-only → Task 3. Tag-loss warning → Task 3. No `-n` flag → Task 3
argument parser. Layout and archive → Task 5. Four-step ordering → Task 5. Marker pruning
→ Task 3 (`scan_files`), proven in Task 6. Collisions → Task 5, proven in Task 6. Error
handling table → Tasks 5 and 6. Test matrix → Tasks 2, 5, 6. Regression oracle → Task 7.
bash 3.2 → Global Constraints, checked with `bash -n` in every task.

**Placeholder scan.** No TBD/TODO. Every code step carries runnable code. Task 6 Step 3
is deliberately open-ended — it responds to real test output rather than predicted
failures — but Step 2 names the two most likely defects so the implementer is not
starting cold.

**Type consistency.** `classify` emits five pipe-delimited fields
(`codec|depth|rate|channels|violations`) and every consumer uses `cut -d'|'` with fields
1, 2, 3, 5 consistently. `plan_repair` emits three (`codec|rate|ext`) and `repair_one`
reads exactly those. `depth_of` returns `16|24|32|float|na|unknown`, and both the
violation check and `plan_repair` handle every one of those values. `MAX_BITS` is both a
policy constant and a `--max-bits` override; `plan_repair` reads it as a global, which is
what makes the Task 4 override test work.

**One known gap.** Task 3's test fixture references `$ARCHIVE_SIM`, which is deliberately
unset — the note below the test says to delete that line, because archive pruning needs a
marker file and is properly covered in Task 6. The implementer must remove it rather than
define it.
