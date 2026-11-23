#!/usr/bin/env bash
# Runs every test_*.sh. Exit 0 only if all suites pass.
# A suite may exit 3 to mean SKIPPED (e.g. the regression gate with no oracle
# fixture present). Skips are surfaced in the rollup rather than folded into
# "ALL SUITES PASSED" — a gate that silently never runs reads as a pass otherwise.
cd "$(dirname "$0")" || exit 1
rc=0
skipped=""
for t in test_*.sh; do
  printf '\n=== %s ===\n' "$t"
  bash "$t"
  case $? in
    0) ;;
    3) skipped="$skipped $t" ;;
    *) rc=1 ;;
  esac
done
printf '\n========================\n'
if [ "$rc" -ne 0 ]; then
  echo "SOME SUITES FAILED"
elif [ -n "$skipped" ]; then
  echo "SUITES PASSED, BUT SKIPPED:$skipped"
  echo "(a skipped suite verified nothing — do not read this as a full pass)"
else
  echo "ALL SUITES PASSED"
fi
exit "$rc"
