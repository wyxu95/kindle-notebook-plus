# kindle-notebook-plus

A unified, reversible native enhancement suite for the **official Kindle Scribe 3 notebook app** (`KPPMainAppV2`, firmware **`5.20.1.0.2`**) — keeping 100% native notebooks, native stroke storage, and native Kindle sync intact.

One `./install.sh` installs and activates all three features together:

1. **Continuous Notes (`continuous-notes/`)**
   - **1/4-page vertical finger scrolling**: swipe vertically to step smoothly through `3/4 + 1/4`, `2/4 + 2/4`, `1/4 + 3/4`, and full next/previous pages.
   - **Crisp page seam divider**: renders a 4 px solid black horizontal line between the two visible pages so page boundaries stay unmistakably clear.
   - **Auto-add page at the bottom**: swiping up at the bottom of the last page automatically creates a new native page via `EditorManager::addPage`.
   - **Continuous cross-seam writing & erasing**: strokes and eraser gestures crossing the black divider are transparently split in stroke space and routed to the top and bottom native pages with zero wet-ink ghosting.
   - Pure vtable hooks (7 slots, zero `.text` instruction patching).

2. **Notebook Recorder (`recorder/`)** — integrated from [kindle-notebook-recorder](https://github.com/wyxu95/kindle-notebook-recorder)
   - Adds a native **microphone / stop button** directly into the Kindle notebook toolbar.
   - Records 16 kHz mono WAV audio via `arecord` under `documents/Recordings/<NotebookId>/<PageId>/` (visible over USB).
   - Uses a dedicated privilege-separated `luajit` Unix-socket bridge (`bridge.lua`) accepting only UID `9000` (`framework`).

3. **Pen Pressure (`pen-pressure/`)** — integrated from [kindle-pen-pressure](https://github.com/wyxu95/kindle-pen-pressure)
   - Configures `WetInkHandler`'s LIPC `thicknessPressureControlPoints` curve so the regular **Pen** responds naturally to stylus tip pressure.

---

## Requirements

- **Device**: Kindle Scribe 3 on firmware **`5.20.1.0.2`** with root SSH access (e.g. host alias `kindle`).
- **On Kindle**:
  - `gdb` (for attaching session hooks to `KPPMainApp`)
  - `luajit` (automatically discovered from KOReader at `/mnt/userstore/koreader/luajit` or `/mnt/us/koreader/luajit`, needed for the recorder bridge)
- **On Host (macOS / Linux)**:
  - `zig` (`brew install zig` or `pip install ziglang`, used to cross-compile ARM32 hard-float `.so` modules)

---

## Quick Start

```bash
# Build, deploy, and enable all 3 features on SSH host "kindle"
./install.sh install kindle

# Check live status of all 3 features
./install.sh status kindle

# Revert all hooks and restore stock pen pressure curve
./install.sh remove kindle
```

### Selective Installation

You can enable any subset of the three features:

```bash
./install.sh install kindle --no-recorder     # Continuous Notes + Pen Pressure only
./install.sh install kindle --no-pressure     # Continuous Notes + Recorder only
./install.sh install kindle --no-continuous   # Recorder + Pen Pressure only
```

If you use Python's `ziglang` package instead of a global `zig` binary:

```bash
ZIG="python3 -m ziglang" ./install.sh install kindle
```

---

## Architecture & Compatibility

All three modules operate in disjoint layers and coexist cleanly inside a single `KPPMainApp` session:

| Feature | Mechanism | Runtime Directory | Reversible? |
| --- | --- | --- | --- |
| **Continuous Notes** | 7 pure vtable hooks in `KPPMainAppV2` | `/var/run/kindle-continuous-notes` | Yes (`./install.sh remove` or reboot) |
| **Notebook Recorder** | 2 toolbar hooks in `KPPMainAppV2` + `luajit` socket bridge | `/var/run/kindle-notebook-recorder` | Yes (`./install.sh remove` or reboot) |
| **Pen Pressure** | LIPC `com.lab126.wetinkhandler setAllInOneCustomConfig` | `/var/run/kindle-pen-pressure` | Yes (`./install.sh remove` or reboot) |

Nothing on the root filesystem is modified permanently. All hooks validate exact binary SHA-256 checksums for firmware `5.20.1.0.2` before touching process memory (both stock `KPPMainAppV2` and translation-patched `KPPMainAppV2` are supported).

---

## Project Layout

```text
kindle-notebook-plus/
├── install.sh                 # Unified build, deploy, status, and remove CLI
├── Makefile                   # Cross-compiles both ARM32 .so modules via Zig
├── continuous-notes/
│   ├── continuous_notes.c     # 1/4-page scroll, stroke split, divider, auto-add page
│   ├── divider.svg            # 4 px black page seam divider
│   └── hook.sh                # 7-slot vtable installer / remover
├── recorder/
│   ├── native-toolbar.c       # Native toolbar button hook
│   ├── bridge.lua             # UID-checked Unix socket bridge
│   ├── recording.sh           # arecord worker & state management
│   ├── active-page.sh         # Active notebook page resolver
│   ├── hook.sh                # Toolbar hook installer / remover
│   ├── microphone.svg         # Idle toolbar icon
│   └── stop.svg               # Recording toolbar icon
└── pen-pressure/
    └── pen-pressure.sh        # WetInkHandler LIPC pressure curve toggle
```

## License

MIT — see [LICENSE](LICENSE).
