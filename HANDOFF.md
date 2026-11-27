# HANDOFF

Last updated: 2026-11-26

## State

`djprep` is built, tested and shipped. Repo is standalone at `~/projects/wriv-tools`,
pushed to github.com/richnotwealthy/wriv-tools (public), `main` in sync. The directory is
on `$PATH` via `~/.zshrc.local`, so `djprep` runs from anywhere.

Test suite: **79 assertions, 7 suites, all passing.** `tests/run_all.sh`.

## What djprep does

Audits a folder against a Pioneer DJ hardware policy (≤24-bit, 44.1/48 kHz, and a codec
allowlist) and repairs what won't play. Audit is the read-only default; `--fix` is the
only path that writes. Repair is minimal-change — only the violating dimension moves, so
a 32-bit/44.1k file becomes 24-bit/44.1k rather than 16-bit.

```bash
djprep "bucket"           # audit
djprep --fix "bucket"     # convert; originals → _original_bad_format/
djprep "bucket"           # confirm 0
```

## Not yet done

- **`--fix` has never run against real audio.** Every test used synthesised fixtures by
  deliberate policy. The first real run should be on a *copy* of a bucket, re-audited
  afterwards to confirm it reports 0.
- No second tool yet. README and CLAUDE.md are already structured for one — add a row to
  the tools table and a section below it.

## Decisions worth not relitigating

- **Policy lives hardcoded at the top of `djprep`**, not in a config file and not learned
  from the library. A whitelist derived from the corpus you are auditing can only ratify
  the status quo — run against this library a day earlier it would have concluded 32-bit
  float was fine and never flagged the problem the tool exists for.
- **24-bit is kept, not reduced.** All four target machines play it. `--max-bits 16`
  exists if smaller files are ever wanted.
- **FLAC is treated as non-compliant** (`ALLOW_FLAC=0`) because XDJ-RR FLAC support could
  not be confirmed from vendor docs. Resolved by caution, not evidence. Settle it by
  testing one file on the unit.
- **Unknown bit depth targets 16-bit.** Owner's call, made knowingly. Only reachable for
  a FLAC with unreadable headers.
- **No `-j`/parallelism.** It was parsed but wired to nothing; the loop is sequential and
  a 487-file audit runs in seconds. Sequential is the right default for code that moves
  files.
- **The library is production.** No test may run against `~/Music/BAG`, not even a
  read-only audit. Fixtures are synthesised with `mkfix`.

## Bugs found during the build, for context on why the tests look paranoid

- **Verification checked metadata, not audio.** A stub ffmpeg emitting silence at the
  correct codec/rate/duration was accepted — djprep archived the real audio and swapped
  silence into its place. Now compares mean volume (1.0 dB tolerance).
- **The archive flattened subfolders.** Two same-named files in different crates
  collided; the second was permanently skipped with a false "already archived" message.
  Now mirrors relative paths.
- **The summary counted skipped files as converted**, which is what hid the above.
- **`ALLOWED_CODECS` was briefly widened to include float PCM** to make a test pass —
  i.e. declaring 32-bit float playable, the exact opposite of the tool's purpose.

## Testing discipline

Assertions alone proved insufficient three separate times — tests passed whether or not
the behaviour worked. Anything safety-critical is **mutation-tested**: break it
deliberately, confirm the suite goes red. Reverting the step ordering, regressing archive
pruning to name-based, or changing the dither method each fail the suite today.

**Mutation-test on a copy, never in place** (`cp -R djprep tests "$W"/`). An agent once
crashed mid-mutation and left `djprep` on disk with its collision guard disabled.

## Related locations

- `~/Music/BAG` — the music library. Has its own CLAUDE.md for using the tool on it.
- `~/djprep-fixtures/oracle/` — read-only regression oracle (one float32 source + its
  known-good 16-bit output from the retired `to16bit` script). `chmod a-w`. The
  regression suite skips if absent, and `run_all.sh` surfaces that as SKIPPED rather than
  folding it into a pass.
- `~/Music/BAG/32bit 20261120/` — the 16 original float32 files and their conversions.
  Keep unless told otherwise.
- `docs/djprep-design.md` — spec and the hardware research behind the policy defaults.
- `docs/djprep-plan.md` — the build plan, with original paths preserved.
