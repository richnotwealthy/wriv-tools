# wriv-tools

Command-line tools for keeping a DJ library in a state the gear will actually play.

Small, dependency-light scripts. Each one does a single job, is safe to run against a
real library, and is tested. They target stock macOS — bash 3.2, with `ffmpeg` for
anything touching audio.

## Tools

| Tool | What it does |
|---|---|
| [`djprep`](#djprep) | Audits a folder for Pioneer DJ hardware compatibility and repairs what won't play |

More to come.

## Conventions

Every tool here follows the same rules, so you can predict how a new one behaves:

- **Read-only by default.** Inspecting is the default action; changing anything requires
  an explicit flag.
- **Originals are moved, never deleted.** Anything a tool replaces is archived alongside.
- **Verify before replacing.** A new file has to prove itself correct before it displaces
  an old one, and a failure leaves the folder byte-identical.
- **Exit 0 means nothing to do, 1 means something needs attention.** Scriptable.
- **Tested with synthesised fixtures.** No audio in the repo, and no test ever reads a
  real library.

---

# djprep

Audits a folder of audio for Pioneer DJ hardware compatibility and repairs what won't
play — in place, archiving the originals.

Built because 32-bit float WAVs load happily in rekordbox and then fail on the player.
They're easy to accumulate and hard to spot: the only tell in the browser is an unusual
bitrate. `djprep` makes finding them a command instead of a hunch.

## Usage

```bash
./djprep "my bucket"              # audit — read-only, the default
./djprep --fix "my bucket"        # convert; originals → _original_bad_format/
./djprep "my bucket"              # confirm: should report 0
```

Flags: `--fix`, `--max-bits N` (16 or 24), `--allow-flac`, `-v`, `-h`.
Exit code is 0 when everything is compliant, 1 when something needs converting.

## What it does

Three independent checks — **bit depth**, **sample rate**, **codec** — against a policy
block at the top of the script:

```bash
MAX_BITS=24
ALLOWED_RATES=(44100 48000)
ALLOWED_CODECS=(pcm_s16le pcm_s24le pcm_s16be pcm_s24be mp3 aac)
```

Repair is **minimal change**: only the violating dimension moves. A 32-bit/44.1k file
becomes 24-bit/44.1k, not 16-bit. A 24-bit/96k file becomes 24-bit/48k. Compliant files
are not touched at all, and lossy files are never re-encoded — a non-compliant MP3 is
decoded to WAV rather than given a second generation of loss.

Resampling picks the target with the simplest integer ratio, so 88.2k → 44.1k and
96k → 48k, both clean 2:1 halvings.

Edit the policy block to target different hardware. The defaults describe a fleet whose
strictest member is an XDJ-RR (≤24-bit, ≤48 kHz).

## Safety

`--fix` moves and deletes files, so the ordering is the design:

1. convert source → temp
2. verify temp — codec, sample rate, duration, **and audio content**
3. move original → `_original_bad_format/` (mirroring its subfolder path)
4. move temp → the original's path

Nothing is displaced until a verified replacement exists. A failure at step 1 or 2 leaves
the folder byte-identical. Originals are moved, never deleted.

The content check in step 2 exists because an earlier version verified only metadata — a
conversion emitting silence at the correct codec, rate and duration was accepted, which
would have archived the real audio and swapped silence into its place.

**After `--fix`, the archive sits inside the folder.** If you point rekordbox at the
folder it will recursively import the originals too. Import the top level only, or move
the archive out first.

## Scope

Not a general-purpose converter. It changes only what its policy says the hardware can't
play and leaves everything else alone. For one-off conversions, use `ffmpeg` directly.

---

## Requirements

`ffmpeg` and `ffprobe` on PATH. Targets bash 3.2, so it runs on stock macOS.

```bash
brew install ffmpeg
```

## Tests

```bash
tests/run_all.sh
```

79 assertions across 7 suites, using synthesised fixtures — no audio in the repo. A suite
may exit 3 for SKIPPED, surfaced separately rather than folded into a pass.

The safety-critical assertions are mutation-tested: reverting the step ordering, breaking
marker-based archive pruning, or changing the dither method each turn the suite red.

## Design notes

`docs/` holds the design spec and build plan for `djprep`, including the hardware
research the policy defaults are derived from.
