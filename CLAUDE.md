# wriv-tools

Command-line tools for keeping a DJ library playable on Pioneer gear. See `README.md`
for what each tool does and how to use it; this file is for working *on* them.

**This repo contains tooling only. Never commit audio.** Verify before any push:
`git ls-files | grep -ciE '\.(wav|mp3|aiff?|m4a)$'` must print 0.

## Layout

```
wriv-tools/
├── djprep        compatibility audit + repair tool
├── tests/        the suite — run tests/run_all.sh
└── docs/         djprep-design.md (spec), djprep-plan.md (build plan)
```

## Conventions every tool follows

- **Read-only by default.** Inspecting is the default action; changing anything needs an
  explicit flag.
- **Originals are moved, never deleted.** Anything replaced is archived alongside.
- **Verify before replacing.** A new file proves itself correct before it displaces an
  old one; a failure leaves the folder byte-identical.
- **Exit 0 = nothing to do, 1 = needs attention.**
- **Tests use synthesised fixtures only.** No audio in the repo, and no test ever reads
  a real music library.

## Target hardware

The policy defaults in `djprep` describe this fleet. The envelope is
**≤24-bit, 44.1 or 48 kHz**.

| Machine | WAV / AIFF | Max rate |
|---|---|---|
| **XDJ-RR** | 16 / 24-bit | **48 kHz** ← binding constraint |
| CDJ-2000NXS2 | 16 / 24-bit | 96 kHz |
| CDJ-3000 | 16 / 24-bit | 96 kHz |
| XDJ-AZ | 16 / 24-bit | 96 kHz |

**No Pioneer player accepts a 32-bit file.** The CDJ-3000's "96 kHz/32-bit float" is its
internal processing path, not file support. 32-bit float WAVs load fine in rekordbox and
then fail on the player — the failure that motivated `djprep`.

24-bit is fine everywhere. Do not convert 24-bit to 16-bit unless asked.

## Testing

```bash
tests/run_all.sh          # 79 assertions, 7 suites
```

`tests/fixtures.sh` provides `mkfix path rate codec [channels]`, which synthesises a
1-second tone in any format — a 32-bit float 96 kHz file costs milliseconds. Use it
instead of real audio, always.

A suite may exit **3** for SKIPPED; `run_all.sh` surfaces that separately rather than
folding it into a pass. The regression gate skips when `~/djprep-fixtures/` is absent,
and a gate that silently never runs would otherwise read as green.

**Assertions alone are not evidence.** For anything safety-critical, mutation-test it:
break the behaviour deliberately and confirm the suite goes red. Reverting `repair_one`'s
step ordering, regressing archive pruning from marker-based to name-based, or changing
the dither method should each fail the suite. If a mutation leaves it green, the test is
decorative — fix the test.

**Mutation-test on a copy, never in place:**
```bash
W=$(mktemp -d); cp -R djprep tests "$W"/; cd "$W"   # tests invoke ../djprep relatively
```
An agent once crashed mid-mutation and left `djprep` on disk with its collision guard
disabled. Check `git status` afterwards regardless.

## Gotchas learned the hard way

- **macOS ships bash 3.2.** No `${var,,}`, no `mapfile`, no associative arrays. These are
  syntax errors, not warnings — a script using them dies on first run.
- **`bits_per_raw_sample` is `N/A` for both `pcm_s16le` and `pcm_f32le`.** Derive bit
  depth from the codec name; the obvious field is useless exactly where it matters.
- **Prune by marker file, never by folder name.** A folder renamed mid-session silently
  broke a name-based exclusion, causing already-handled files to be re-reported.
- **Verifying metadata is not verifying audio.** An early `djprep` accepted a conversion
  with correct codec/rate/duration that was actually silence. Compare content too.
- **Filenames carry spaces, unicode, brackets, parens and ampersands.** Use `-print0`
  and `read -r -d ''` everywhere; quote every expansion.
- Prefer `ffmpeg`/`ffprobe`. macOS `afconvert` truncates rather than dithers on
  bit-depth reduction.

## Working against a real library

Don't. Point tests at `mktemp -d` fixtures. If you must sanity-check against real music,
copy a folder out first and work on the copy — the originals are irreplaceable masters
and purchases.
