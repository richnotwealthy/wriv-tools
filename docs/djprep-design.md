# djprep — design

**Date:** 2026-11-21
**Status:** approved, not yet implemented
**Supersedes:** `to16bit` (deleted 2026-11-21)

## Problem

Pioneer DJ players reject some audio files outright. In November 2026, 16 tracks in
`BAG/` were 32-bit float WAV — unplayable on every machine in the fleet. They were
found by sorting the rekordbox library by bitrate and noticing rows at 2822 and
3072 kbps.

That detection method is manual and relies on noticing. `djprep` makes it a command:
scan a folder, report what the gear cannot play, and convert it.

The predecessor tool `to16bit` converted everything to 16-bit unconditionally. That is
the wrong default — the fleet accepts 24-bit, so forcing 16-bit discards depth
needlessly and leaves compliant files worse than it found them.

## Target hardware

Verified against vendor documentation, not recall:

| Machine | WAV / AIFF | Max rate | FLAC / ALAC |
|---|---|---|---|
| **XDJ-RR** | 16 / 24-bit | **48 kHz** | unconfirmed |
| CDJ-2000NXS2 | 16 / 24-bit | 96 kHz | yes |
| CDJ-3000 | 16 / 24-bit | 96 kHz | yes |
| XDJ-AZ | 16 / 24-bit | 96 kHz | yes |

Two findings drive the whole design:

1. **No player accepts a 32-bit file.** The CDJ-3000's advertised "96 kHz/32-bit float"
   is its internal processing path, not file support; its format table says 16/24-bit.
2. **The XDJ-RR is the binding constraint** — 48 kHz where the others reach 96.

The fleet envelope is therefore **≤24-bit, 44.1 or 48 kHz**.

### Corroboration

A scan of 639 playable files in `BAG/` (excluding working folders) found them occupying
exactly `{mp3, aac, pcm_s16, pcm_s24} × {44100, 48000} × stereo` — the same envelope,
arrived at independently. Only 3 files fell outside it, all 22050 Hz mono one-shots in
`usb/wriv samples/`, which are excluded by policy.

Note the limit of this evidence: a file's presence in the library proves it was
*acquired*, not that it *played*. It corroborates the vendor specs; it does not
replace them.

## Policy

Hardcoded and editable at the top of the script:

```bash
MAX_BITS=24
ALLOWED_RATES=(44100 48000)
ALLOWED_CODECS=(pcm_s16le pcm_s24le pcm_s16be pcm_s24be mp3 aac)
ALLOW_FLAC=0                      # untested on XDJ-RR
IGNORE_DIRS=("wriv samples")
```

Policy is **not** learned from the library. A whitelist derived from the corpus being
audited can only ratify the status quo: run against `BAG/` a day earlier, it would have
concluded 32-bit float was compliant and never flagged the problem that motivated
the tool.

`ALLOW_FLAC=0` is a deliberate placeholder. There is no FLAC in `BAG/`, so the question
is currently academic; the XDJ-RR's FLAC support could not be confirmed from vendor
documentation and should be settled by testing one file on the unit.

## Classification

One `ffprobe` call per file yields `codec_name`, `sample_fmt`, `bits_per_raw_sample`,
`sample_rate`, `channels`.

Effective bit depth must be **derived, not read**. `bits_per_raw_sample` returns `N/A`
for both `pcm_s16le` and `pcm_f32le` — the field that looks authoritative is unusable
exactly where it matters. Depth comes from the codec name for PCM (`s16`→16, `s24`→24,
`f32`→32-float) and is not applicable to lossy codecs.

## Rules

Three checks, evaluated independently so one file can fail several:

| Check | Fails when | Repair |
|---|---|---|
| Depth | float sample format, or depth > `MAX_BITS` | clamp to `MAX_BITS`; rate unchanged |
| Rate | not in `ALLOWED_RATES` | resample to nearest allowed; depth unchanged |
| Codec | not in `ALLOWED_CODECS` | decode to PCM WAV |

**Minimal change.** Only the violating dimension is altered. A 32-bit/44.1k file becomes
24-bit/44.1k, not 16-bit/44.1k.

**Nearest-rate rule.** Choose the allowed rate with the simplest integer ratio to the
source, tie-breaking to 44100. So 88.2k→44.1k and 96k→48k, both 2:1, rather than sending
everything to 44.1k — 96k→44.1k would be a 160:147 resample for no reason.

**Container follows the source:** wav→wav, aiff→aiff, anything else→wav.

**Lossy is never re-encoded.** A non-compliant MP3 decodes to WAV rather than becoming a
second-generation MP3.

**Channels are not a compliance dimension.** Mono files pass. Forcing mono→stereo would
double file size for no playback benefit, and the only mono files in `BAG/` are excluded
by `IGNORE_DIRS` anyway. This is an explicit deviation from a strict reading of
"anything outside the observed set is non-compliant".

**Dither.** TPDF with highpass noise shaping (`aresample=dither_method=triangular_hp`)
on any depth reduction.

## Execution

Audit is the default and is strictly read-only. `--fix` is the only path that writes.

```
djprep "usb dump 20261116"             # audit
djprep --fix "usb dump 20261116"       # convert
djprep --fix --max-bits 16 folder      # old to16bit behaviour
```

Flags: `--fix`, `--max-bits N`, `--allow-flac`, `-v`, `-h`.

Processing is sequential. An earlier draft specified `-j N` parallelism; it was removed
because the flag was never wired to anything, and sequential is the right default for
code that moves files — a full 487-file audit completes in seconds.

There is no `-n`. Audit *is* the dry run; a second way to say it would be a second thing
to keep correct.

Audit output lists each non-compliant file with its violation and planned repair,
followed by the format distribution of the whole folder.

Any lossy file carrying ID3 tags that would be converted is called out explicitly as a
tag-loss warning, so the cost is visible before `--fix` is run.

### Layout

Converted files take the original's exact path. Originals move to `_original_bad_format/`.

```
usb dump 20261116/
├── already_fine.mp3             untouched
├── already_fine_24bit.wav       untouched
├── floaty.wav                ←  converted, at the original's path
└── _original_bad_format/
    ├── .djprep-archive
    └── floaty.wav            ←  32-bit original
```

Cue and beatgrid retention is **not a design goal**. Tracks are re-analysed in rekordbox
after conversion as a matter of course, so djprep makes no attempt to preserve or verify
rekordbox state, and ships no warning about it.

### Ordering

Per file:

```
1. convert  source  → bucket/.djprep-tmp/xxx
2. verify   temp      (codec, depth, rate, duration against source)
3. move     source  → _original_bad_format/<name>
4. move     temp    → bucket/<name>
```

Nothing is displaced until a verified replacement exists. A failure at step 1 or 2 leaves
the bucket byte-identical to how it started.

### Re-run safety

`_original_bad_format/` carries a `.djprep-archive` marker and is pruned **by marker, not
by name**. `IGNORE_DIRS` is pruned the same way.

This is a direct lesson from `to16bit`: the folder `BAG/32bit` was renamed to
`BAG/32bit 20261120` mid-session and a name-based exclusion silently stopped matching,
causing already-handled files to be re-reported as problems. Marker files survive renames.

After `--fix`, a re-audit must report zero non-compliant files. This is a test, not an
aspiration.

### Collisions

If `track.flac` converts to `track.wav` and a different `track.wav` already exists in the
bucket, djprep skips the file and reports it rather than guessing.

## Error handling

| Condition | Behaviour |
|---|---|
| ffprobe fails / no audio stream | report, skip, continue |
| conversion fails | report, delete temp, bucket untouched |
| verification fails | report, delete temp, bucket untouched |
| destination collision | report, skip |
| archive dir not writable | abort before any work |
| any failure | non-zero exit |

## Known limitations

- **Lossy→WAV drops ID3 tags**, which rekordbox reads for artist and title. Resolved:
  audit warns loudly for any tagged lossy file it would convert, and `--fix` proceeds
  anyway. djprep does not attempt to carry tags into WAV — reader support is
  inconsistent and rekordbox pickup is unconfirmed.
- **FLAC support on XDJ-RR is unverified.** Resolved by caution: `ALLOW_FLAC=0`, so FLAC
  is treated as non-compliant and converted to WAV. Revisit by testing a file on the
  unit, not by reasoning.
- Policy is hardcoded; retargeting to different gear means editing the script.

## Testing

Synthetic fixtures via `ffmpeg lavfi`, one per violation class:

| Input | Expected |
|---|---|
| f32 / 44.1k | 24-bit / 44.1k |
| f32 / 48k | 24-bit / 48k |
| s24 / 96k | s24 / 48k |
| s16 / 88.2k | s16 / 44.1k |
| s16 / 22.05k | s16 / 44.1k |
| aiff s24 / 96k | aiff s24 / 48k (container preserved) |
| flac 16 / 44.1k | wav (ALLOW_FLAC=0) |
| s24 / 48k | untouched |
| mp3 320 / 44.1k | untouched |

Plus the cases that actually break scripts:

- filenames with unicode, spaces, brackets, ampersands
- destination collision
- `IGNORE_DIRS` respected
- re-run after `--fix` reports zero non-compliant
- corrupt input leaves the bucket byte-identical
- `--max-bits 16` reproduces old `to16bit` output

### Regression oracle

`to16bit` is deleted, but its output survives and is a usable golden reference:

- `BAG/32bit 20261120/*.wav` — 16 float32 sources
- `BAG/32bit 20261120/16bit/*.wav` — the 16 known-good 16-bit outputs it produced

`djprep --fix --max-bits 16` over those sources must produce files byte-identical to
the stored outputs (verified by md5). ffmpeg conversion is deterministic for fixed
settings — the two independent runs during development already hashed identically across
all 16 files — so any difference indicates a real behavioural change, not noise.

Preserve both directories until djprep passes this test.

Target environment is **bash 3.2** (macOS default). No `${var,,}`, no `mapfile`, no
associative arrays — all three were hit while writing `to16bit`.
