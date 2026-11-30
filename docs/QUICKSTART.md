# EZBG quickstart (first run to first frame)

Times below are for the reference machine (5800X / 32 GB / RTX 3080). A slower
PC takes longer on build and prepare only; play time is the same.

## 0. Before you start

- Your game dump: a folder containing `game_scarlett_master.exe`, `shaders.rpf`,
  `data.rpf`, `levels.rpf`, the title DLLs and `MicrosoftGame.config`.
- Installed: PowerShell 7, Rust (rustup) with the MSVC toolchain, Visual Studio
  2022 Build Tools with "Desktop development with C++", NVIDIA driver 566+.
- Not elevated when playing. Elevated once, later, for `fix`.

## 1. Get EZBG

```powershell
git clone <this repo> EZBG
cd EZBG
.\EZBG.cmd
```

You should see the EZBG banner and the machine line: CPU, GPU, driver, VRAM,
commit. If pwsh is missing the .cmd tells you the winget line to fix it.

## 2. Doctor (read-only)

```powershell
.\ezbg.ps1 doctor
```

Each gate says what it wants and the exact command to fix it. Do not continue
until the red ones are fixed. Typical first-timers:

- `Commit headroom: FAIL ... need 33 GiB` - run `.\ezbg.ps1 fix -Pagefile`,
  reboot, check again. The paging file on D: is set to 32-64 GB.
- `TDR delay: default 2 s` - run `.\ezbg.ps1 fix -Tdr`, reboot. Slow frames
  otherwise reset the driver.
- `Free VRAM` - close hardware-accelerated apps (browsers count).

## 3. One-time fixes, then reboot

```powershell
.\ezbg.ps1 fix -All
```

Sets: TDR level 3 / delay 60 s, pagefile on D:, Defender exclusions (if
Defender runs), High performance plan, long paths. Reboot once.

## 4. Build the runtime (10-25 min, once)

```powershell
.\ezbg.ps1 build
```

Does, in order: clone the pinned source, prove the checkout equals the pin,
apply EZBG's patch, build with the repo's own pinned Rust toolchain into
`D:\g6t\<source>`, and record a receipt with the exe's SHA-256. Re-running it
after nothing changed takes seconds.

## 5. Prepare shaders (once; resumes if interrupted)

```powershell
.\ezbg.ps1 prepare
```

Translates every console shader into the cache. The title ships over 25,000
programs; this is the long step (expect 20-90 minutes the first time, much less
after that). If you stop it, run it again: it resumes from what is already
translated. Pipelines are built when the game first needs them and kept in a
pipeline library (`cache\<source>\pipelines\host-pipelines.bin`). Every `mf` run
also writes down the pipelines it used (`VICTORY_PIPELINE_BOOK=1`), and the next
`play` warms them first: it builds any that are not in the library yet before the
game starts, so the first visit to a place does not stall. `-NoWarm` skips it;
`.\ezbg.ps1 warm` does it on its own. (`prepare -All` also makes a pipeline for every shader, a
very long pass that only fills the driver's cache.)

## 6. Play

```powershell
.\ezbg.ps1 play
```

Preflight runs again (30 s), the HUD appears on the game window's top-left corner (click-through), and the
game starts. First world load is about a minute with frames near 1 fps; that
is the title reading its world, not a hang (the HUD says LOADING / STALLED).
F9 moves the HUD to another corner of the game window, F10 hides it, F11 shows the detailed
layout, F12 saves a PNG into the run's `shots` folder.

When you close the game, EZBG writes the receipt into `work\runs\<time>-<profile>\`,
prints the verdict and opens the run's report page. `.\ezbg.ps1 runs` lists every
run; `.\ezbg.ps1 report` opens the newest page again.

## 7. First tuning steps

One change per run, and read the report between runs. Its Bottleneck tile tells
you which side to work on:

1. If it crashed or the screen went white: back to the default `mf`, then `-Profile mfq`.
2. GPU-bound and under 20 fps: `-Resolution 480` (renders 480p, still outputs 1080p).
3. GPU-bound and over 30 fps: `-Resolution 720` for a sharper picture.
4. CPU-bound: close background apps; `mfq` costs more here, `mffast` less (watch for a white scene).
5. Stretched bodies or rainbow skin: `-Profile mfq` (about a third slower).
6. VRAM above 9,500 MiB on the HUD: `-Resolution 480`.
7. Lit interiors: `-Profile mfrt` (keeps the ray-tracing passes; rooms can go white).

## Where things are

| Path | What |
|---|---|
| `work\src\<source>` | the pinned source tree |
| `work\cache\<source>` | translated shaders, pipelines (safe to delete, `prepare` rebuilds) |
| `work\data\<source>` | saves, settings, `crashes.log` (back this up) |
| `work\runs\` | one folder per run: env, logs, samples, verdict |
| `D:\g6t\<source>` | build output (safe to delete, `build` re-creates) |
| `state\` | pins, build receipts, EZBG's own logs |
| `patches\` | EZBG's own patches on top of the base |

## If something goes wrong

| What you see | Do |
|---|---|
| `missing dlls` at start | the dump is incomplete: copy every file of the package next to the exe |
| `error 1455` in `crashes.log` | commit full: `fix -Pagefile`, reboot, close apps |
| screen blinks, run ends | driver reset: `fix -Tdr`, reboot; try `-Profile safe` |
| `out of memory` | `ezbg doctor` (commit and pagefile), close browsers, `-Resolution 480` |
| commit limit unchanged after setting the pagefile | `ezbg doctor` names it: D: is BitLocker-encrypted, Windows skips pagefiles there. `manage-bde -off D:` as admin (files are kept), then reboot |
| whole 3D scene white, HUD/minimap fine | you are on `mffast` or set `VICTORY_THIN=1`: use `mf` |
| shader translation redone every launch | you are playing elevated, or the cache path moved |
| everything dark | `-Profile balanced` (ambient stand-in); `-Profile rt` for real light |
| `resolution: not patched` | a different build than 1.0.2.1; the patch refuses rather than corrupt |
| black screen, HUD alive | the world is still loading; give it a minute |
| build error mentioning `dlltool` | another Rust is shadowing rustup; EZBG already prefers the shims - check PATH |

## Playing by hand (without EZBG)

Everything EZBG does is switches you can set yourself; the exact set of any
profile is printed before launch (`play` logs each `VICTORY_...=...` line), and
`docs/OPTIONS.md` explains all of them. The binary you need is
`state\builds\<source>-<commit>-release.exe`, or `D:\g6t\cool_fox\release\victory.exe`
right after a build.

```powershell
cd work\src\cool_fox
$env:VICTORY_GAME_DIR='D:\ABDM\GTA6'; $env:VICTORY_CACHE_DIR='D:\ABDM\GTA6\Work\cache\cool_fox'; $env:VICTORY_DATA_DIR='D:\ABDM\GTA6\Work\data\cool_fox'
$env:VICTORY_OUTPUT='2560x1440'; $env:VICTORY_RENDER_SCALE='0.667'; $env:VICTORY_THIN='0'; $env:VICTORY_JOIN_PARTS='0'
D:\g6t\cool_fox\release\victory.exe run D:\ABDM\GTA6\game_scarlett_master.exe --execute
```

A run without the profile's other switches is how you A/B one change.

## Updates

```powershell
.\ezbg.ps1 sync -Source cool_fox -Latest   # move the pin to upstream's newest commit
.\ezbg.ps1 build                           # rebuild at the new pin
```

`status` shows which pin each source is on. A pin move is recorded in
`toolkit.json`, so a later `build` proves the bytes again.
