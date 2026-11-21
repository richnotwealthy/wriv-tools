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
