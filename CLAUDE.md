# BAG — DJ library

A DJ library: the music that goes on USB sticks and gets played on Pioneer gear.
The audio files here are irreplaceable masters and purchases — treat every file as
precious. The folder *is* under git, but only the tooling is tracked: `.gitignore` is a
whitelist covering `djprep`, `tests/`, `docs/` and this file. **No audio is tracked, and
none should ever be.** Verify with `git ls-files | grep -ciE '\.(wav|mp3|aiff?|m4a)$'`
— it must print 0.

## Structure

```
BAG/
├── usb/                      crates by energy: light / medium / heavy / fast / big /
│                             future / chill / memes  (the long-standing organisation)
├── usb dump 20261116/        date bucket
├── 32bit 20261120/           date bucket — holds the 16 float32 originals converted
│                             in Nov 2026, plus their 16-bit outputs in 16bit/
├── new/                      empty leftover; safe to delete
├── djprep                    the tool
├── tests/                    its test suite (run tests/run_all.sh)
└── docs/                     djprep-design.md (spec), djprep-plan.md (build plan)
```

New material arrives in **date buckets** named `<label> YYYYMMDD`. Playlists live in
rekordbox; folders are just storage. The working pattern is: drop a new bucket, audit it,
convert what the gear cannot play, add to rekordbox.

## Target hardware

Four machines. The fleet envelope is **≤24-bit, 44.1 or 48 kHz**.

| Machine | WAV / AIFF | Max rate |
|---|---|---|
| **XDJ-RR** | 16 / 24-bit | **48 kHz** ← binding constraint |
| CDJ-2000NXS2 | 16 / 24-bit | 96 kHz |
| CDJ-3000 | 16 / 24-bit | 96 kHz |
| XDJ-AZ | 16 / 24-bit | 96 kHz |

**No Pioneer player accepts a 32-bit file.** The CDJ-3000's "96 kHz/32-bit float" spec is
its internal processing path, not file support. 32-bit float WAVs load in rekordbox and
then fail on the player — this is the failure mode that motivated `djprep`.

24-bit is fine everywhere. Do not convert 24-bit to 16-bit without being asked.

## djprep

```
./djprep "usb dump 20261116"            # audit (read-only, the default)
./djprep --fix "usb dump 20261116"      # convert in place, archive originals
./djprep --fix --max-bits 16 folder     # force 16-bit
./djprep --allow-flac folder            # treat FLAC as compliant (untested on XDJ-RR)
./djprep -h                             # all flags
tests/run_all.sh                        # run the full djprep test suite
```

Audit is read-only and safe to run anywhere. `--fix` is the only path that writes:
it converts to a temp file, verifies it, then moves the original into
`_original_bad_format/` and the replacement into its place. Nothing is displaced until a
verified replacement exists.

A suite may exit 3 for SKIPPED. `run_all.sh` surfaces that separately rather than folding
it into "ALL SUITES PASSED" — the regression gate skips when `~/djprep-fixtures/` is
absent, and a gate that silently never runs would otherwise read as a pass.

**Scope:** djprep is not a general-purpose format converter. It only changes what its
policy says the gear cannot play (bit depth, sample rate, codec), and leaves everything
else alone — pointing it at a folder to "convert to MP3" or "resample everything" will
do nothing. For one-off conversions outside that envelope, use `ffmpeg` directly.

Full design and rationale: `docs/djprep-design.md`.

## Rules for working in here

- **The existing library is PRODUCTION. Never test against it — not even a read-only
  audit.** Create isolated test folders instead: `mktemp -d` plus `tests/fixtures.sh`'s
  `mkfix` generates any format you need in seconds. A small isolated fixture beats a
  copy of real data.
- A read-only oracle copy for regression lives at `~/djprep-fixtures/oracle/`
  (`chmod a-w`). Use that, never the originals.
- **Never delete audio without asking**, even an apparent duplicate. Verify with md5 and
  report; let the owner decide.
- **`32bit 20261120/`**: it held the 16 float32 sources and the 16 known-good 16-bit
  outputs that served as djprep's regression oracle (a small copy of the pair now lives
  isolated at `~/djprep-fixtures/oracle/`). djprep's regression test
  (`tests/test_regression.sh`) now passes — `--max-bits 16` reproduces the stored
  `to16bit` output byte for byte — so this folder may be retired at the owner's discretion.
- `usb/wriv samples/` is excluded from compliance checks by policy. The 22 kHz mono
  one-shots in there are intentional and are not problems to fix.
- Prefer `ffmpeg`/`ffprobe` (Homebrew, 9.0.2). `afconvert` exists but truncates instead
  of dithering on bit-depth reduction.

## Gotchas learned the hard way

- **macOS ships bash 3.2.** No `${var,,}`, no `mapfile`, no associative arrays. These are
  syntax errors, not warnings — a script using them dies on first run.
- **`bits_per_raw_sample` is `N/A` for both `pcm_s16le` and `pcm_f32le`.** Derive bit
  depth from the codec name instead; the obvious field is useless where it matters.
- **Prune by marker file, never by folder name.** `32bit` was renamed to
  `32bit 20261120` mid-session and a name-based exclusion silently stopped matching,
  causing handled files to be re-reported as problems.
- Filenames here contain spaces, unicode (`BJÖRK`, `Añjali`), brackets, parens and ampersands.
  Use `-print0` / `read -r -d ''` everywhere.
- Bitrate is a quick bit-depth tell in the rekordbox browser: 1411 = 16/44.1,
  2117 = 24/44.1, 2822 = 32/44.1, 3072 = 32/48.
