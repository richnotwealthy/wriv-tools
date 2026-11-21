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
