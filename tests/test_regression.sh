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
