# EZBG

**B3hnam's Edition**

[![The EZBG launcher](docs/img/launcher.png)](docs/img/launcher.png)

EZBG is a Windows launcher and toolkit that runs the Xbox Series build of *Grand Theft
Auto VI* on an NVIDIA PC, from the files you already own. It does not include or download
the game, and it is not an emulator: it builds a translation layer that turns the Xbox
calls and the console's AMD shaders into Direct3D 12, then plays the game through it.

One window, every setting a click away, and a receipt for every run.

---

## At a glance

| | |
|---|---|
| **The base** | [VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA) at `41adb551`, with EZBG's own five patches on top |
| **Measured on** | Ryzen 7 5800X, 32 GB, RTX 3080 10 GB, 3440x1440 |
| **Native** | **17 fps** median in the opening room, the card at about half used |
| **DLSS + FSR 3 frame generation** | 14 fps real, **29 shown** |
| **Start to play** | `EZBG.cmd`, check the doctor, build, play |
| **Tests** | the launcher's logic: 251 checks, no window; a hands-free run's dead-man switch |
| **Licence** | GPL-3.0-or-later |

A smaller card tightens the profile by itself; a larger one relaxes it.

---

## Contents

- [First run, step by step](#first-run-step-by-step)
- [The launcher](#the-launcher)
- [Profiles](#profiles)
- [The HUD](#the-hud)
- [Runs and receipts](#runs-and-receipts)
- [Commands](#commands)
- [What EZBG adds to the base](#what-ezbg-adds-to-the-base)
- [Troubleshooting](#troubleshooting)
- [Limits, honestly](#limits-honestly)
- [Legal](#legal) (sources and credits)
- [Where this comes from](#where-this-comes-from)

---

## What you need

- **A PC** with Windows 11 x64, an NVIDIA RTX card with Shader Model 6.6 and mesh
  shaders, and a CPU with AVX2. 32 GB of RAM and an RTX 3080 or better is what the
  default profile is measured on; smaller cards tighten it by themselves.
- **Your own dump** of the Xbox Series build of the game, extracted: the
  `game_scarlett_master.exe` and every `.rpf` beside it. EZBG reads it where it is and
  never moves or ships it.
- **The build tools**, once: Rust (`winget install --id Rustlang.Rustup -e`), the MSVC
  build tools ("Desktop development with C++" in the Visual Studio installer) and
  PowerShell 7 (`winget install Microsoft.PowerShell`).
- **Room**: 33 GB of free commit (RAM plus paging file; `ezbg fix -Pagefile` arranges
  most of it), 40 GB of disk, and a little patience for the first shader translation.

Tell EZBG where things are in `toolkit.json`: the dump folder, and a work folder for the
sources, caches and runs. Then:

## First run, step by step

```powershell
git clone <this repository> EZBG
cd EZBG
.\EZBG.cmd
```

`EZBG.cmd` shows the machine status, then a menu. From a shell the same thing:

```powershell
.\ezbg.ps1 doctor          # read every gate, changes nothing
.\ezbg.ps1 fix -All        # run once, in an elevated shell: pagefile, TDR, Defender, power, long paths
.\ezbg.ps1 build           # clone the pinned commit, verify it, patch, build (10-25 min)
.\ezbg.ps1 prepare         # translate every shader and build pipelines (once, long, resumable)
.\ezbg.ps1 play            # launch
```

`fix -All` sets `TdrDelay=60` (slow frames need it), puts a 32-48 GB pagefile on
`D:`, excludes the game, cache and source folders from Defender, switches to the
High performance plan and enables long paths. Reboot once so the commit limit
and TDR change take effect.

Do the first three steps in an **elevated** shell, but launch the game from a
**normal** one: an elevated process keeps its driver shader cache elsewhere and
rebuilds it every run.

## The launcher

Double-click `EZBG.cmd` (PowerShell 7). A window over the same `ezbg` commands - ten
pages, one per thing you would otherwise type:

| Page | What it holds |
|---|---|
| **Play** | presets (Console S, Console X, Sharp), console, FPS cap, output size, upscaler (the game's FSR, DLAA, DLSS Quality / Balanced / Performance), frame generation, profile, HUD and mouse camera. It names programs that take CPU or video memory from the game (browsers, Discord, Steam's web helper) before a start. |
| **Picture** | the console, internal-resolution, DLSS mode, DLSS model and FPS-limit choices the game's F1 menu shows, written to the same `victory-settings.txt`: change them here or in F1, both agree. |
| **Frame gen** | off to 6x, and the generator: DLSS on RTX 40 and newer, AMD FSR 3 on older cards, FSR 4 as a mod. "Auto" follows the card. The page says which generator will run and why when one cannot. |
| **Lighting** | the game's ray tracing on or off, the light estimate that stands in for it, gray shadow lift and the fog cap. |
| **Speed** | the VIctory-NVIDIA speed switches (early depth, skip big copy-backs, soft views, texture no wait, thin lists), a shader preload button and a shader-cache reset. |
| **Bench** | a hands-free run of 20 s to 10 min with the Play settings. |
| **Runs** | every run's median and low frame rate and verdict; opens its report. |
| **Saves** | the save-folder copies each run keeps; back up now, or restore one (the folder in use is copied aside first). |
| **Tools** | doctor, page file fix, prepare shaders, build, warm pipelines, status, the DLSS + FSR files, DXC 1.8 (Microsoft's shader validator), and the optional MFG Unlocker mod (with a warning, hash checked). |
| **Advanced** | tearing present, the DirectStorage cache, `VICTORY_PORT_CONSTANTS`, letting the F1 file decide console/DLSS/frame-gen for runs, and any extra `NAME=value` switches; open or reset the F1 settings file, restore every launcher default. |

Choices are kept in `state\launcher.json`; every button opens a console that runs the
`ezbg` command shown under Play, so a run made from the launcher is the same as one typed.
The launcher also keeps `%LOCALAPPDATA%\victory\victory-settings.txt` current - the file
the game's F1 menu saves and `victory play` reads - so the launcher, the F1 menu and the
command line never disagree.

## Profiles

`play` takes a profile. On the default source (vnv) the default is `vn`; on
foxhound it is `fh`; on the megafork `mf`; on the other sources `balanced`. None needs
switches.

| Profile | What it does | When |
|---|---|---|
| `vn` | VIctory-NVIDIA's own tested set (Series S, 720p inside, 1080p out), with EZBG's one measured addition: the card's copies of title buffers are sized to the card (`VICTORY_CARD_BUFFERS_MB`, a third of its memory up to 3072; the set was written for a 12 GB card). On the 10 GB RTX 3080 that one value is 8 -> 17 fps median, 1% low 6-9, the card at about 50% and room to grow. Texture room and pipeline workers are left to vnv's own rules, which scale with the card and the CPU | **default** |
| `fh` | foxhound's author set (Series S, 720p inside, 1080p out), deferred list recording (`THIN=1`) with every shader write declared (`WRITE_SKIP=0`, so faces are drawn on NVIDIA), 60 fps cap, mouse camera. 14 fps median in the test room on the 3080, the card at 98-99% | the fallback; compare against |
| `fhsafe` | `fh` with direct list recording (`THIN=0`): the title's threads translate their own calls; 12-14 fps | fallback if a deferred-recording bug shows |
| `mf` | the megafork's measured NVIDIA set: Series S 1080p at half scale, rays end at the root, compare work on the card, direct list recording (`THIN=0`), 60 fps cap | `-Source megafork` |
| `mffast` | `mf` with deferred list recording (`THIN=1`), the megafork's speed set before 79f36b3 | A/B only: can wash the 3D scene white on NVIDIA |
| `mfq` | the same, no card steps, stage-1 relay, waiting refreshes | no stretched bodies, no rainbow skin, ~7 fps slower |
| `mfrt` | `mf` with the ray-tracing passes kept | show off interiors |
| `safe` | older, slower paths; 1080p; no ambient stand-in; DRED full | first thing to try when something is wrong |
| `balanced` | cool_fox-family default: NVIDIA-safe, 1440p at 2/3 scale, VRAM pinned for 10 GB | other sources |
| `max` | 0.8 scale, 60/s clock, extra buffers, more workers | once frames are above 40/s |
| `rt` | the title's own ray tracing, 1080p at half scale | showing off interiors, expect a third less speed |
| `diag` | diagnostics build, DRED full, F3 in-game panel | chasing a bug |
| `handheld` | Series S path, 720p, tiny budgets | a 4-8 GB card |

Every value can be forced for one run without editing anything:

```powershell
.\ezbg.ps1 play -Resolution 720 -Set @{ VICTORY_DYNAMIC_SLOTS = '400000' }
```

On the megafork the picture size is set by the console model: Series S always
outputs 1080p, Series X 2160p. `-Resolution` is the height it renders at before
the title's own upscaler (`2160`, `1440`, `1080`, `720`, `540`, `480`; default
540 on Series S). `-Scale` sets the same thing as a fraction. `-Adapter 3080`
picks a card on a PC with more than one.

`-Fps 60` unlocks the title's 30 fps cap (EZBG patch `0003`, see below): the
game's own frame-rate setting, its frame clock and its simulation step all
follow, so menus and videos run at 60 and the game does not speed up. In the
world it only matters once frames are above 30.

**Start save.** `toolkit.json` `paths.save_seed` (here `D:\ABDM\GTA6\saves`) is put
into the source's save folder before every run, so every test starts at the
same place (the game autosaves over it; what was there is moved to
`saves-<time>`). `-KeepSave` keeps the game's own save.

**Auto-Enter.** The HUD presses Enter for you: every 3 s on the player screen,
menus and loading screens; held 2 s every 6 s during the first 3 minutes of 3D
(skips cutscenes). It stops for good at the first movement or camera key you
press; `F8` turns it on or off; `-NoAutoEnter` leaves it off. On foxhound the
keys go through the runtime's `VICTORY_KEYS_FILE`, so the game does not need focus.

**Mouse (foxhound).** Mouse = camera (right stick), left button = right
trigger, right button = left trigger. The cursor is hidden and held in the game
window while it has focus. **Hold Alt** to free the cursor (move or resize the window, reach other programs); **F7** turns the mouse camera off and on; Alt+Tab also frees it. Faster or slower:
`-Set @{ VICTORY_MOUSE_SPEED = '200' }` (counts a second for a full stick,
lower = faster; `fh` uses 300). Off: `-Set @{ VICTORY_MOUSE = '0' }`.

**Hands-free benchmark.** `play -Seconds 60` loads the start save, lets auto-Enter
through the menus and stops it at the 3D scene (no key held, the camera stays
where the save puts it), waits for 10 steady samples with no pipelines reported
compiling, measures 60 seconds, and writes
`bench.json` (median, 10 % low, 1 % low, mean, draws, VRAM) into the run folder.
If compilation resumes or the HUD's compiler status goes stale during the
measurement, EZBG discards that interval and waits for the scene again.
The HUD then has up to seven seconds to capture screenshots before the game closes.
Check that both runs arrived at the same view before comparing two settings
(`-Set @{...}`) or two builds. Do not touch the game window while it runs.

`-Output` exists only on the cool_fox-family sources. `-Output`
accepts the title's own modes (`1280x720`, `1664x936`, `1920x1080`,
`2560x1440`, `3840x2160`); on the megafork EZBG says so and ignores them.

## The HUD

`play` starts a click-through overlay in its own process. It sits on the game window (top-left by default), follows it when you move or resize it, and hides while the game is minimised. It cannot take focus,
and if it fails the game keeps running. Preview it any time with made-up numbers:
`.\ezbg.ps1 hud` (`-Detailed` for the large layout).

| Key | Action |
|---|---|
| `F8` | auto-Enter on / off |
| `F9` | move to the next corner of the game window |
| `F10` | hide / show |
| `F11` | compact / detailed layout |
| `F12` | save the focused game window with its visible HUD as a PNG in `shots` |

Runs with the HUD save up to three automatic game-plus-HUD PNGs in `shots` once
gameplay is visible and the window is focused. Benchmarks capture only after
measurement, so screenshots don't enter the FPS sample.

What it shows, and where each number comes from:

| Line | Source | Updates |
|---|---|---|
| FPS, ms | the game window's caption | every second |
| session median / 10% low / 1% low | every caption reading since start | every second |
| frame-time strip, 20/30 fps guides | the last 90 caption readings | every second |
| bottleneck bar | the runtime's frame report: time waiting for the GPU (blue), the runtime preparing the frame (orange), the game's own code (green). GPU-bound only when the CPU really waits for the card; COMPILING while 20+ pipelines are being built | every 5 s |
| VRAM, GPU %, C, W | `nvidia-smi`, started once and kept running | every second |
| IN RAM | the game's video memory in system RAM (Windows "GPU Process Memory" shared usage): high means VRAM is full and the card reads over PCIe | every 2 s |
| COMMIT | Windows commit charge and limit (RAM + pagefile) | every second |
| PIPELINES: draws, missing, compiling, left out + 90 s graph | the frame report. A draw needs a pipeline (the game's shader translated and compiled by the driver). **compiling**: being built, appears soon. **missing**: no pipeline and none being built, never drawn. **left out**: skipped on purpose (ray-tracing stages, leave-out list) | every 5 s (graph every second) |
| log warnings / errors | WARN and ERROR lines in the runtime's log | live |
| detailed: clock, fan, P-state, power limit, game CPU %, private bytes, copy/texture ms | `nvidia-smi`, the process, the frame report | every 1-5 s |

FPS is green at 30+, white at 20+, amber at 12+, red below. VRAM and COMMIT
turn amber at 85 % and red at 95 %. The status chip reads STARTING, LIVE,
LOADING / STALLED, or the verdict (DEVICE LOST, OUT OF MEMORY, CRASH). The HUD
also writes `hud.csv` (one row a second) into the run folder.

Turn it off with `play -NoHud`.

## Runs and receipts

Each run gets `work\runs\<timestamp>-<profile>\`:

| File | What |
|---|---|
| `meta.json` | every switch the run used, the machine, GPU and commit before |
| `raw\stdout.log`, `raw\stderr.log` | the runtime's own output |
| `samples.csv` | every 2 s: process and private memory, commit and limit, threads, game CPU %, VRAM, GPU %, C, W, clock |
| `hud.csv` | every 1 s: caption fps/ms/draws, CPU and GPU ms, the machine numbers |
| `frames.csv` | every runtime frame report: fps, ms, CPU ms, GPU ms, copies, textures, draws, dropped, compiling |
| `summary.json` | verdict, fps median / low (p10) / min, frame time median and p90, bottleneck, % of time under 20 fps, VRAM and commit peaks, grouped warnings |
| `report.html` | the page below |
| `crashes.log` | copied in when the runtime wrote one during the run |

When the game closes, EZBG opens `report.html`. It works offline and contains
six headline tiles (median fps with the change from the last run of the same
profile, low fps, frame time, bottleneck with what to do about it, peak VRAM,
peak commit) and six charts with a hover readout: fps over time, CPU vs GPU
frame time, VRAM, commit against the limit, dropped draws vs shaders
compiling, and GPU load with temperature. It also lists the grouped warnings
and every setting the run used.

```powershell
.\ezbg.ps1 runs                 # every run in one table
.\ezbg.ps1 report               # newest run's page (-Run <name> for another, -NoOpen to only write it)
```

`.\ezbg.ps1 bench megafork,cool_fox` runs two sources one after the other with
the same profile and prints both rows.

## Commands

Every command the launcher runs, for a shell:

| Command | What it does |
|---|---|
| `ezbg status` | machine, pins, builds, cache, gate summary |
| `ezbg doctor` | every gate with its exact fix; changes nothing |
| `ezbg fix -All` | apply every safe machine fix (admin): pagefile, TDR, Defender, power, long paths |
| `ezbg sync` / `build` / `prepare` / `warm` | clone and verify the pin; build it; translate every shader and build pipelines; warm the pipelines earlier runs used |
| `ezbg play [name]` | launch. `-Profile p`, `-Console x\|s`, `-Fps n`, `-Set @{NAME=value}`, `-Dry`, `-Seconds n` (a hands-free bench) |
| `ezbg runs` / `report` | every run's verdict; one run's report (`-NoOpen` to not open the browser) |
| `ezbg hud` | the HUD alone, over a game already running |
| `ezbg bench a,b` | two sources, same profile, one after the other |
| `ezbg get-dxc` | Microsoft's DXC 1.8, the DXIL validator |
| `ezbg clean` / `clean-shaders` | the caches (`-All`: sources and targets too; asks first); the translated shaders of one source |

Sources: `vnv` (**default**), `foxhound`, `megafork`, `cool_fox`, `belobug`, `p1nkman`,
`anyxboxx`, `vice_tay`, `vitria`, `klbf`. `status` shows the pin every source is on;
`sync -Latest` moves it and records the move.

## What EZBG adds to the base

- Three merged fixes for the 0x8007000E commit OOM from WASDeKeys/victory-low-end-pc
  (commit-aware staging and RAM caches, a prelude pool that stops a ~4.4 GB
  growth) and the texture-room default by card budget.
- A pin verifier: every build proves `HEAD` equals the reviewed commit and
  refuses a moved tree; a dirty one (uncommitted local changes) is warned about
  and listed in the log, and the build goes on.
- One patch, `patches/cool_fox/0001-texture-room-by-card-budget.patch`: the
  default texture-room line follows the card's local budget (94 % at 12 GiB and
  below, 90 % above) instead of a flat 90 %, so a 10 GB card keeps the room the
  card copies of title buffers need. The switch still overrides it.
- Profiles per source: the megafork's measured set, and the cool_fox set that
  keeps `THIN`/`JOIN_PARTS` off, capped at 1440p and 2/3 scale.
- Preflight that refuses to start at under 33 GB of free commit, a TDR delay
  under 30 s or a missing title DLL, instead of failing an hour later in the
  world. Low free video memory (under 8.6 GB) and an old driver are warnings:
  which apps to close is your call, and the doctor names them.
- The HUD, the receipts, the profile A/B and the revertible machine fixes.

## Troubleshooting

| Symptom | Do |
|---|---|
| `crashes.log` says error 1455 | commit is full: `ezbg fix -Pagefile`, reboot, close apps |
| Screen goes black for a second, run ends | the driver reset the GPU (TDR). `ezbg fix -Tdr`, reboot, use `-Profile safe` |
| Out of memory in the log | too much else open, or the pagefile is not active: `ezbg doctor`, close browsers, `-Resolution 480` |
| Faces render as eyes and teeth only | you are on the Series S path with a healthy card: use `-Console x` (profile `balanced` does) |
| Shader translation restarts every launch | you are running elevated, or `VICTORY_CACHE_DIR` moved |
| Everything is dark | no ray tracing and no stand-in: profile `balanced` sets the ambient stand-in; `rt` lights it properly for a third less speed |
| `resolution: not patched` in the log | another game build than `1.0.2.1`; the patch refuses rather than corrupt the image |
| Build fails on `ml64` with `A1009` | long path: EZBG already builds in `D:\g6t`; keep the repo shallow |
| No picture at all, only the HUD | the world has not loaded yet: the load is about a minute and the first frames are near 1 fps |

## Limits, honestly

This is not a finished port. On the reference class expect single-digit to
low-double-digit frames in the open world, a minute of loading, missing ray-traced
shadows unless you ask for `rt`, and possible driver resets. Everything EZBG says
in a receipt is measured on this machine; nothing is copied from a README.

## Legal

This repository contains no game code, assets or executables. You need your own
copy of the game. EZBG is GPL-3.0-or-later; the runtimes it builds are
GPL-3.0-or-later upstream. See [LICENSE](LICENSE).

### Where this comes from

EZBG is not a new compatibility layer. It is a launcher, a tuning set and a
patch on top of other people's work, all GPL-3.0-or-later. Every project used or
merged is named here, with its licence and the commit EZBG pins.

| Project | Licence | Commit | What EZBG takes |
|---|---|---|---|
| [readmet3xt-lab/foxhound](https://github.com/readmet3xt-lab/foxhound) | GPL-3.0-or-later | `454ffead` | **The base until 2026-11-30; still built, the `fh` / `fhsafe` profiles.** Tested by its author on an RTX 4070 SUPER: NVIDIA water fixes in the shader translator, reflections stand-in, early depth kept, write-combined copies kept on the card, leave-out list, soft views, frame-rate setting, pipeline book and warm-up. On the 3080: 14 fps median, the card at 98-99% |
| [amirshaker000/PAG6Port](https://github.com/amirshaker000/PAG6Port) | GPL-3.0-or-later | `22bd90d` | The mouse as the camera (`mouse.rs`, commits 398c81e, 4a20a15, cb04b61; itself from XCL's `kbm.rs`). Merged as EZBG patch `patches/foxhound/0001-mouse-camera.patch` |
| [rorodev6/victory-nvidia-megafork](https://github.com/rorodev6/victory-nvidia-megafork) | GPL-3.0-or-later | `79f36b3b` | **Second base** (was the base until 2026-11-27). NVIDIA fixes measured at 21.8 fps on an RTX 5070: dynamic-slot pool on capped heaps, Series S interface composition, integer face skinning, video ring fix, ray walks end at the root, NaN scrub, wait-once pipelines, byte-gated title hooks |
| [trustno1-coder](https://github.com/trustno1-coder) + 8 merged PR authors (Indy2l, jeremygold02, superboynick, LucaruluDev, Filip Michalski, rorodev6, Codex) | GPL-3.0-or-later | merged into the above | the fixes themselves and the Windows 10 Agility setup |
| [trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA) | GPL-3.0-or-later | `41adb551` | **The base (default since 2026-11-30), source `vnv`** (its main line, FoxHound v0.8 ports + the community PRs). 17 fps median on the 3080 with the card at about 50%, against foxhound's 14 (docs/FINDINGS.md, "vnv adopted"). Our launcher's Picture / Frame gen / Lighting pages mirror its F1 menu item by item (`crates/victory-gpu/src/host/menu.rs`) and write the same `victory-settings.txt`; the settings precedence is read from its `apps/victory/src/play.rs`; its mouse look and the `vn` profile's switch set are its own; EZBG adds the card-scaled `VICTORY_CARD_BUFFERS_MB` (a third of the memory up to 3072 MB; 8 -> 17 fps on a 10 GB card) and leaves texture room and pipeline workers to its own rules |
| [DoubleGhosty/cool_fox](https://github.com/DoubleGhosty/cool_fox) | GPL-3.0-or-later | `cf3f6156` | **Second base.** Desktop launcher switches, pareto VRAM residency, `VICTORY_OUTPUT` / `VICTORY_RENDER_SCALE`, renderer ports 1 and 5, upload-ahead, card buffers, the measured NVIDIA rule (asynchronous submission off), TDR/DRED logging, the shader/`warm` machinery |
| [WASDeKeys/victory-low-end-pc](https://github.com/WASDeKeys/victory-low-end-pc) | GPL-3.0-or-later | `494e574` | Compile-time defaults for the 0x8007000E commit OOM: staging retention capped, commit-aware idle caches, prelude pool. Merged as EZBG patches |
| [Marvisak/VIctory](https://github.com/Marvisak/VIctory) | GPL-3.0-or-later | `63bcca43` | Origin of the loader, HLE platform, Direct3D 12 back end and shader recompiler |
| [fxceless/victory-fork](https://github.com/fxceless/victory-fork) | GPL-3.0-or-later | `52ac4ec0` | cool_fox's own base: thin lists, texture read-back, card-side buffer copies, descriptor-slot work |
| [DexNom/VIctory](https://github.com/DexNom/VIctory) | GPL-3.0-or-later | `64bd58f` | Wave64 lowering, scalar recovery, cube gradients, sparse ranges, DXR work |
| [Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD) | GPL-3.0-or-later | `cd8dfc06` | Ambient stand-in, pipeline workers, constant-buffer bookkeeping, magenta filter, VRAM eviction, keep_shown guard, FSR 4.1.2 (`-Fsr4K`) |
| [avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX) | GPL-3.0-or-later | `126acb35` | Multi-threaded list recording, frame-rate unlock, renderer ports, `PORT_CONSTANTS_ORDER` |
| [codec-d / CGBJ](https://github.com/DoubleGhosty/cool_fox) | GPL-3.0-or-later | upstream | Pareto residency architecture, 32 GB RAM support |
| [p1nkman/p1nkman-VI](https://codeberg.org/p1nkman/p1nkman-VI) | GPL-3.0-or-later | `4ee24939` | NVIDIA mid-range integration experience, boat-mission null-read workaround, paired-wave translator, PT-BR panel (alternate source) |
| [TaynanGT/Vice-Tay](https://github.com/TaynanGT/Vice-Tay) | GPL-3.0-or-later | `cdb1b4df` | Fork with the best public play numbers (21.6 fps median, RTX 4090); alternate source |
| [PastiiJay/klbf-lab](https://github.com/PastiiJay/klbf-lab) | GPL-3.0-or-later | `0c529ca0` | Prologue-in-control findings, BM-v1 benchmark harness; alternate source |
| [uiliannn/VItoriaBr](https://github.com/uiliannn/VItoriaBr) | GPL-3.0-or-later | `1361e190` | Table-UAV and descriptor fixes; alternate source |
| [LooperSalty/AnyXboxX](https://github.com/LooperSalty/AnyXboxX) | GPL-3.0-or-later | `37d46867` | Neptune-line NVIDIA tuning that i95's list rates first for NVIDIA; alternate source |
| [DesignWithTommy/i95](https://github.com/DesignWithTommy/i95) | GPL-3.0-or-later | `7550829e` | Ideas for job containment, keep-awake and log supervision (own code here) |
| [stellarr-studio/kelvaroq](https://github.com/stellarr-studio/kelvaroq) | GPL-3.0-or-later | `e062a82e` | Unified-memory research we read for the runbook, not merged |
| [ivall/xcl](https://github.com/ivall/xcl) | GPL-2.0-only | - | Second route (older, general Xbox layer), not the default |
| [R0Y00/Xbox2Windows](https://github.com/R0Y00/Xbox2Windows) | MIT | - | Static recompilation research, evaluated only |
| `brcly/TuxBox` | Apache-2.0 | - | Linux/Proton route, evaluated only |

The full line-by-line review notes that drove these choices are in
[docs/REVIEW.md](docs/REVIEW.md). The switch-by-switch reference is
[docs/OPTIONS.md](docs/OPTIONS.md).

Third-party game data is never in this repository: no archives, no `exe`, no
shaders. Your dump stays where it is and EZBG only reads it.

### Frame-rate unlock (patch `patches/megafork/0003-frame-rate-unlock.patch`)

`crates/victory-loader/src/frame_rate.rs` and the `VICTORY_FRAME_INTERVAL_MS`
clock in `crates/victory-gpu/src/frame.rs`, taken unchanged from
[DoubleGhosty/cool_fox](https://github.com/DoubleGhosty/cool_fox) (originally
[Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD)
commit `49cb83b`), both GPL-3.0-or-later, wired into `apps/victory/src/run.rs`.
Three reads of the title's frame-rate setting (`game_scarlett_master.exe`
1.0.2.1 at +0x1e0fc62, +0x224359a, +0x2241fdb) are compared byte for byte and
only then made to read the asked rate; a different build is left alone and
logged. Found through a friend's audit of the willy/foxhound forks.

### foxhound patches

- `patches/foxhound/0001-mouse-camera.patch`: the mouse as the right stick, from
  amirshaker000/PAG6Port (GPL-3.0-or-later), stick mode only; the GameInput
  mouse-device mode was left out (the title does not read it for the camera).
- `patches/foxhound/0002-window-caption.patch`: the megafork caption patch below,
  applied unchanged.
- `patches/foxhound/0003-mouse-release.patch` (EZBG): Alt held, F7, or the window
  being moved or sized let the mouse cursor go.
- `patches/foxhound/0004-wide-threads.patch` (EZBG): `VICTORY_WIDE_THREADS=<n>`
  (1-15) sets the helper threads the submitting thread hands its memory refreshes
  to (default: a quarter of the logical processors, 2-6).
- `patches/foxhound/0005-indirect-signature-cache.patch` (EZBG): opt-in fast lookup
  for D3D12 command signatures used by the Xbox `ExecuteIndirect` translation.
  Enable with `-Set @{ VICTORY_EZBG_INDIRECT_SIGNATURES = '1' }` after rebuilding
  foxhound. Off by default; no in-game gain verified yet.
- `patches/foxhound/0007-bvh-feed-skip.patch` (EZBG): drops the 41 compute programs
  that only build geometry for the ray-tracing structure builder while that builder
  is off (it is unless `VICTORY_BVH_BUILDER=1`). On by default;
  `VICTORY_BVH_FEED_SKIP=0` turns it off. The program list comes from
  [ZigZagBoi1/ScarlettPort](https://github.com/ZigZagBoi1/ScarlettPort) #399
  (GPL-3.0); the code is our own and also covers indirect dispatches.
- `patches/foxhound/0008-descriptor-slot-leaks.patch` (EZBG): two descriptor-slot leaks
  (the runs that seemed to end in `descriptor-exhausted` were the bench closing the
  game; the leaks were real all the same). Lists a split
  submission runs at once now give their tables' slots back, as the cut path already
  did; placed views and their resources drop the description words the title leaves
  unwritten (padding, unused union words), so one view stays one shape. Found in
  trustno1-coder/VIctory-NVIDIA (1d3b414, 144aca0; GPL-3.0); our own code and tests.
- `patches/foxhound/0009-dstorage-decode-cache.patch` (EZBG): decoded results of
  compressed reads from the game's files are kept and copied again instead of being
  decoded again (`VICTORY_DSTORAGE_CACHE_MB`, default a sixteenth of RAM up to 1536;
  `0` turns it off). Idea and measurement from
  [PastiiJay/klbf-lab](https://github.com/PastiiJay/klbf-lab) (kroeeee-eeee's work,
  GPL-3.0); our version splits the cache into 16 locks so the loading threads do not
  queue on one.
- `patches/foxhound/0010-victory-nvidia-fixes.patch`: fifteen fixes from
  [trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA)
  (GPL-3.0), each read line by line: the console thread ticket (`VICTORY_THREAD_TICKET=0`
  restores the old numbering; shaders are translated once more), four shader-math fixes,
  and GPU robustness (aliased textures held during copies, fenced timestamp slots, fence
  wait errors reported, a panicking pipeline build refused, page numbers reused under 21
  bits, MSAA block-compressed layouts refused, console formats 189-191, tiled views keep
  their minimum level). Commits listed at the top of the patch.
- `patches/foxhound/0011-tearing-and-underwater.patch`: `VICTORY_TEARING` (on unless `0`)
  shows each frame as soon as it is ready instead of at the next refresh (a focused
  window otherwise waits a refresh per frame); off whenever frame generation runs. Plus
  VIctory-NVIDIA's second try for the underwater shader without loop waves.
- `patches/foxhound/0012-alloc-retry.patch` (EZBG): `VICTORY_ALLOC_RETRY` (on unless `0`):
  an allocation Windows refuses for a moment is asked again every 25 ms for up to 4 s
  instead of closing the game. Idea from klbf-lab (computermakemegta6); our code.
- `patches/foxhound/0013-fsr3-frame-generation.patch`: AMD FSR 3 frame generation for
  cards without DLSS Frame Generation (RTX 20/30, AMD, Intel): `VICTORY_FSR_FRAMEGEN=1`
  together with `VICTORY_DLSS=1` (with the game's own upscaler it stops the game a few
  seconds in), AMD's DLLs from `VICTORY_FIDELITYFX_DIR`. The frame generation module is
  VIctory-NVIDIA's; the hooks are written for this tree.

### DLSS and frame generation files

foxhound already drives DLSS and DLSS Frame Generation through NVIDIA Streamline
(`VICTORY_DLSS=1`, `VICTORY_DLSS_MODE=dlaa|quality|balanced|performance|ultraperformance`,
`VICTORY_STREAMLINE_DIR`). EZBG does not ship vendor files: `scripts\get-upscalers.ps1`
(or the launcher's Tools > DLSS + FSR files) fetches NVIDIA Streamline SDK v2.14.16 and AMD
FidelityFX SDK v2.4.0's frame generation DLLs from the vendors' GitHub into `<work>\sdk`,
checks NVIDIA's zip against GitHub's published SHA-256 and AMD's DLLs against the hashes of
the tested copies; the runtime loads them only with the vendor's valid signature. On this
layer the CPU sets the frame rate, so DLSS and DLAA give a sharper picture, not more frames;
frame generation is what raises the frames shown. DLSS Frame Generation needs an RTX 40 or
50; FSR 3 frame generation runs on RTX 20 and 30 too.

### DXC 1.8 (the DXIL validator)

The translator validates its DXIL output with Microsoft's `dxil.dll`. The Windows SDK
ships 1.7.2308; `scripts\get-dxc.ps1` (or Tools > DXC 1.8, or `ezbg get-dxc`) fetches
Microsoft's own release [v1.8.2405](https://github.com/microsoft/DirectXShaderCompiler/releases/tag/v1.8.2405)
(`dxcompiler.dll` 1.8.2405.15, `dxil.dll` 101.8.2405.17, the pair the GDK ships) into
`<work>\sdk\dxc\1.8.2405`, and keeps it only if both DLLs carry a valid Microsoft signature.
Nothing is installed. Doctor prefers it over the SDK's; `ezbg prepare -All` hands it to the
pipeline pass as `VICTORY_DXIL`. The live game does not use it (the driver compiles, not DXC).
`ezbg get-dxc 1.9.2609` fetches the newest public release instead.

### Research tools (`scripts\`)

Read-only helpers, each with a header comment saying what it reads and why. Findings they
produced: `docs/FINDINGS.md`.

- `test-launcher.ps1` - the launcher's regression test, no window: every upscaler x frame
  generation multiplier x generator type x card, the state fold between the pages and the
  saved file, and the whole path from a launcher choice to the environment the game reads.
  `pwsh -File scripts\test-launcher.ps1`; exit code 1 on any failure. Run it after any
  change to `launcher\ezbg-launcher.ps1` or `lib\Profiles.ps1`.
- `test-deadman.ps1` - proves a hands-free run (`play -Seconds`) can never leave the game
  running: a stand-in process is put in the kill-on-close job and its launcher is killed
  from outside; the child must end by itself, and an identical child in no job must
  survive. No game needed. Run it after any change to `lib\Evidence.ps1`'s `Invoke-Run`.
- `hud-summary.ps1` - one table of a run's fps, 1% low, draw count and GPU load from its
  `hud.csv`, so two benches are compared scene for scene (`-Runs id,id` or the newest N).
- `abi-check.ps1` - vnv's hand-derived D3D12 vtable offsets against Microsoft's own
  `d3d12_xs.h` (device, command list, command queue). Re-run it at every re-pin; it needs
  the header of a GDK(X) install at `<work>\sdk\gdkx-<version>\include`.
- `symbolize-crash.ps1` - the frames of a run's `crashes.log` through `dbghelp` and the
  build's PDB. Frames in `victory-image-*.dll` are the title's own code and stay unnamed.
- `decode-packets.ps1`, `decode-gfx-packets.ps1`, `pso-packet-hashes.ps1`,
  `pso-hash-rule.ps1`, `pso-lookup-test.ps1` - the serialized pipeline packets the title
  hands to the `Deserialize*PipelineStateX` calls (device slots `0x1c8` / `0x218`), read
  from a run's stderr log. They closed that line of work: see FINDINGS, "Serialized
  pipeline packets".
- `pe-exports.ps1`, `gdkx-read.ps1` - a PE's export table without loading it; single files
  out of the GDKX doc and tools zips.

### Window title (patch `patches/megafork/0004-window-caption.patch`)

`VICTORY_CAPTION` replaces the window's title; EZBG sets `EZBG | B3hnam's Edition`.
The frame rate stays after it (the HUD reads it); `VICTORY_CAPTION_STATS=0` drops it.

### Left-out passes (from [readmet3xt-lab/foxhound](https://github.com/readmet3xt-lab/foxhound), GPL-3.0-or-later)

The decal heap's defragmentation `02384a60fda6f2d0` (5-12 ms of GPU a frame) and the
heat-haze pass `731a39171b568298` (smeared blocks) are skipped on `mf*` profiles through
the megafork's own `VICTORY_SKIP_PIPELINES`; `-NoLeaveOut` keeps them.