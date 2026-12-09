<div align="center">

# kindle-notebook-plus

**Native enhancement suite for the official Kindle Scribe 3 notebook app (`5.20.1.0.2`)**

Continuous 1/4-page vertical scrolling · Native toolbar audio recorder · Regular Pen tip pressure sensitivity

[English](README.md) | [简体中文](README_ZH.md)

![Kindle Scribe 3](https://img.shields.io/badge/Device-Kindle%20Scribe%203-black)
![Firmware 5.20.1.0.2](https://img.shields.io/badge/Firmware-5.20.1.0.2-blue)
![Session Only](https://img.shields.io/badge/RootFS-Untouched%20%2F%20Reversible-green)
![License MIT](https://img.shields.io/badge/License-MIT-lightgrey)

<br>

<img src="assets/continuous-scroll.png" alt="kindle-notebook-plus running on Kindle Scribe 3" width="440" />

*All three features running together inside the stock Kindle Scribe 3 notebook app: pressure-sensitive handwriting (`test. / 测试`), native toolbar microphone button, and 1/4-page continuous scrolling with a crisp black page divider.*

</div>

---

## Why kindle-notebook-plus?

Rather than replacing the built-in notebook with a third-party app, **kindle-notebook-plus** enhances the official `KPPMainAppV2` notebook directly in memory — keeping **100% native notebooks, native low-latency ink, native `.nbk` storage, and native Amazon cloud sync** intact.

A single `./install.sh` command builds, deploys, and activates all three enhancements together, and `./install.sh remove` (or a reboot) restores stock behavior completely.

---

## Features

### 1. Continuous Notes (`continuous-notes/`)

<img src="assets/continuous-seam.png" alt="Continuous 1/4-page scrolling with 4px black divider" width="600" />

- **1/4-page vertical finger scrolling**: Swipe vertically with one finger to glide through `3/4 + 1/4`, `2/4 + 2/4`, `1/4 + 3/4`, and full next/previous pages — both downward and upward, with zero full-page flicker or blank-region resets.
- **Crisp 4 px black seam divider**: Renders a solid black horizontal line (`divider.svg`) directly across the boundary between the upper and lower pages so page transitions stay unmistakable.
- **Auto-add page at the bottom**: Swiping up past the bottom of the last page automatically appends a new native page via `EditorManager::addPage`.
- **Cross-seam handwriting & erasing**: Strokes and eraser gestures crossing the black divider are transparently split in stroke space (`Kindle::Stroke`) and routed to both the upper and lower native pages, with `DryInkManager::clearFrontBufferStateAll` eliminating wet-ink ghosting on scroll.
- **Pure vtable hooks**: Uses 10 vtable slots in `KPPMainAppV2` with zero `.text` instruction patching. Closing a notebook clears its scroll state, so swipes in books and documents stay untouched.

---

### 2. Native Toolbar Audio Recorder (`recorder/`)

<table>
<tr>
<td valign="top" width="140" align="center">
<img src="assets/recorder-toolbar.png" alt="Native toolbar microphone icon" width="96" />
</td>
<td valign="top">

- **Native toolbar button**: Injects a microphone icon directly into the official notebook toolbar right above the divider.
- **One-tap start / stop**: Tap the microphone to start recording (the icon switches to a stop square); tap again to finish and save.
- **Workspace recording indicator** shows the recording notebook below the search bar. Only one notebook can record at a time. Tapping the microphone in another notebook shows a warning and keeps the original recording running. Return to the original notebook to stop and save. If that notebook leaves the device, the microphone in any notebook stops and saves the recording.
- **Deletion protection** checks the native permanent-delete target against the recording owner, including at confirmation. Deleting a folder checks every notebook below it. Stop the recording before deleting its notebook or a folder that contains it. The guard requires the local recorder bridge to authorize deletion.
- **Page-linked WAV recordings**: Captures **16 kHz, 16-bit mono PCM WAV** audio via ALSA `arecord` (`hw:0,14`) and saves it to:
  ```text
  documents/Recordings/<NotebookId>/<PageId>/<YYYY-MM-DD_HH-MM-SS>-<id>.wav
  ```
  Files are directly accessible over USB. Turning or scrolling pages while recording keeps the WAV linked to the page where recording started. The bridge journals the page events of the open notebook, so the page stays known after the system log rotates.
- **Privilege-separated daemon**: A tiny `luajit` Unix-socket bridge (`bridge.lua`) accepts only `status`, `toggle`, and delete-check requests from UID `9000` (`framework`), while audio capture runs unprivileged as `voicetranscriptiond`.

</td>
</tr>
</table>

---

### 3. Pen Pressure Sensitivity (`pen-pressure/`)

<img src="assets/pen-pressure.png" alt="Pressure-sensitive strokes written with the regular Pen" width="420" />

- **Natural line variation on the regular Pen**: Configures `WetInkHandler`'s LIPC `thicknessPressureControlPoints` curve (`[[0,-0.5],[0.20,-0.10],[0.55,0.55],[1,1.0]]`) for ordinary Pen mode (`mode 0`), keeping its round nib feel.
- **50% to 200% dynamic width**: The thickness selected in the toolbar sets the base width; light strokes taper down to ~0.5× while firmer tip pressure widens smoothly up to ~2.0×.
- **Persisted natively**: Recorded stroke widths are stored inside the native notebook data and remain intact after closing, reopening, or syncing.

---

## Requirements & Compatibility

| Component | Requirement |
| --- | --- |
| **Device & Firmware** | **Kindle Scribe 3** running firmware **`5.20.1.0.2`** with root SSH access |
| **Kindle binaries verified** | Exact SHA-256 check on `KPPMainAppV2` (supports both stock and translation-patched builds) and `WetInkHandler` before touching process memory |
| **On Kindle** | `gdb`, ALSA `arecord`, `flock`, and `luajit` (auto-discovered from KOReader at `/mnt/userstore/koreader/luajit` or `/mnt/us/koreader/luajit` for the recorder bridge) |
| **On Host (macOS / Linux)** | `zig` (`brew install zig` or `pip install ziglang`) for ARM32 hard-float cross-compilation |

---

## Quick Start

### 1. Install & Enable All Three Features

Replace `kindle` with your SSH host alias or `root@<kindle-ip>`:

```bash
git clone https://github.com/wyxu95/kindle-notebook-plus.git
cd kindle-notebook-plus

./install.sh install kindle
```

Then reopen your notebook (or switch pages) to rebuild the toolbar and activate continuous layout.

### 2. Check Live Status

```bash
./install.sh status kindle
```

Example output:
```text
KPPMainApp pid: 19502
continuous-notes: installed (setup=0xb8ad8460 pan=0xb8ad9a50 stroke=0xb8ada71c layer=0xb8adb39c)
recorder: installed (layout=0xb8a90598 tap=0xb8a90bd8)
recorder-bridge: running (socket ready)
pen-pressure: on (WetInkHandler pid=10061)
```

### 3. Revert to Stock

```bash
./install.sh remove kindle
```

Stop any active recording first, run `remove`, and reopen the notebook to restore the stock toolbar and behavior.

### Selective Installation & Compiler Options

```bash
# Enable only a subset of features
./install.sh install kindle --no-recorder     # Continuous Notes + Pen Pressure
./install.sh install kindle --no-pressure     # Continuous Notes + Recorder
./install.sh install kindle --no-continuous   # Recorder + Pen Pressure

# Skip local rebuild (deploy existing build/*.so)
./install.sh install kindle --no-build

# Use Python ziglang instead of global zig binary
ZIG="python3 -m ziglang" ./install.sh install kindle
```

---

## Architecture & Safety

All three features operate on disjoint subsystems and coexist cleanly inside a single `KPPMainApp` session:

| Feature | Mechanism | Runtime Directory | Persistent Changes |
| --- | --- | --- | --- |
| **Continuous Notes** | 10 pure vtable hooks in `KPPMainAppV2` | `/var/run/kindle-continuous-notes` | None (session-only) |
| **Notebook Recorder** | 2 toolbar hooks and 2 delete-action vtable hooks in `KPPMainAppV2` + `luajit` Unix socket | `/var/run/kindle-notebook-recorder` | Saved WAVs in `documents/Recordings/` |
| **Pen Pressure** | LIPC `com.lab126.wetinkhandler setAllInOneCustomConfig` | `/var/run/kindle-pen-pressure` | Recorded stroke widths in native notebooks |

- **Zero root filesystem writes**: All binaries and scripts live in `/var/run` (tmpfs). Rebooting the Kindle cleanly removes all hooks; re-run `./install.sh install kindle` after a reboot to re-enable.
- **Crash-safe hot reload**: Shared objects are deployed via atomic `mv` and loaded by SHA-256 content-hashed filenames so live mapped `.so` files are never overwritten in place.
- **Strict binary guards**: Every hook verifies exact firmware SHA-256 checksums before attaching.

---

## Project Layout

```text
kindle-notebook-plus/
├── install.sh                 # Unified build, deploy, status, and remove CLI
├── Makefile                   # Cross-compiles both ARM32 .so modules via Zig
├── assets/                    # Real Kindle Scribe 3 screenshots for documentation
├── continuous-notes/
│   ├── continuous_notes.c     # 1/4-page scroll, stroke splitting, seam divider, auto-add page
│   ├── divider.svg            # 4 px solid black page seam divider
│   └── hook.sh                # 10-slot vtable installer / remover
├── recorder/
│   ├── native-toolbar.c       # Native toolbar button hook (5 KB freestanding ARM32 .so)
│   ├── bridge.lua             # UID-9000-checked Unix socket bridge
│   ├── notice.lua             # Workspace indicator and recording conflict message
│   ├── recording.sh           # arecord worker & flock-safe state management
│   ├── active-page.sh         # Active notebook page ID resolver
│   ├── hook.sh                # Toolbar hook installer / remover
│   ├── microphone.svg         # Idle toolbar icon
│   └── stop.svg               # Active recording toolbar icon
└── pen-pressure/
    └── pen-pressure.sh        # WetInkHandler LIPC pressure curve toggle & status
```

## License

MIT — see [LICENSE](LICENSE).
