# EZBG options

Everything EZBG can be told, and why the default is what it is. Switch names
starting with `VICTORY_` belong to the runtime; `EZBG` never invents its own
names for them, so the same values work if you launch `victory.exe` by hand.

Never set `VICTORY_*` in your Windows environment permanently: a leftover value
from another fork is the most common cause of a weird run. `play` clears them
and applies only the profile below.

## Machine settings - `toolkit.json`

| Key | Default | Meaning |
|---|---|---|
| `paths.work` | `D:\ABDM\GTA6\Work` | root for sources, cache, data, runs |
| `paths.src` | `<work>\src` | clones; one folder per source |
| `paths.cache` | `<work>\cache` | translated shaders and pipelines, per source |
| `paths.data` | `<work>\data` | saves, settings, `crashes.log` |
| `paths.runs` | `<work>\runs` | receipts |
| `paths.cargo_target` | `D:\g6t` | short build dir; long paths break `blake3`/`ml64` |
| `paths.game_dir` | `D:\ABDM\GTA6` | the dump; `game_scarlett_master.exe` lives here |
| `default_source` | `vnv` | what `play`/`build` use without `-Source` |
| `thresholds.vram_free_mib_min` | 8600 | warn below this free VRAM (doctor names the GPU apps); a run starts all the same |
| `thresholds.commit_free_gib_min` | 33 | refuse to start below this free commit |
| `thresholds.disk_free_gib_min` | 40 | refuse to build below this free disk |
| `thresholds.driver_min` | 566.36 | warn below this driver |
| `thresholds.tdr_delay_min` | 30 | refuse to start below this `TdrDelay` (Windows' default is 2 s) |
| `thresholds.pagefile_d_gib_min` | 32 | warn below this `D:` pagefile |

`sync -Latest` rewrites `sources.<name>.pin` in this file. Keep the file if you
fork EZBG; a pin is a promise that the reviewed bytes are the built bytes.

## Profiles

| Profile | Switch set | Notes |
|---|---|---|
| `safe` | `RELAY=1`, `CARD_STEPS=0`, `UPLOAD_AHEAD=0`, `PORT_CBV=0`, `PORT_CONSTANTS=0`, `TEXTURE_NO_WAIT=0`, `TEXTURE_ROOM_PERCENT=90`, `AMBIENT=0`, 1080p, `DRED=full` | least concurrency, most checks |
| `balanced` | base + `PORT_CONSTANTS=1`, `PORT_CBV=1`, `UPLOAD_AHEAD=1`, `LEVELS_ON_DEMAND=1`, `AMBIENT_AIR=1.2`, 1440p, scale 0.667, 30/s | default on every source but vnv, foxhound and the megafork |
| `max` | `balanced` + scale 0.8, `FRAME_INTERVAL_MS=16.667`, `CARD_WINDOWS_MB=768`, `WINDOWS_BAR_MB=256`, `TEXTURE_STAGE_MB=192`, `PIPELINE_WORKERS=8` | needs headroom |
| `rt` | `BVH_BUILDER=1`, 1080p, scale 0.5, `AMBIENT=0`, `CARD_ROOM_FOR_TARGETS_MB=2048` | the title's rays |
| `diag` | `LOG=info`, `DRED=full`, diag build | F3 panel is one key away |
| `handheld` | 720p, scale 1, `CARD_BUFFERS_MB=256`, `TEXTURE_ROOM_PERCENT=92`, Series S | 4-8 GB |
| `mf` | megafork measured set (play-nvidia.ps1 at 79f36b3): `THIN=0`, `JOIN_PARTS=8`, `UPLOAD_AHEAD=1`, `WIDE_BACK=1`, `TITLE_PRIORITIES=0`, Series S 1080p at 0.5, `OWN_UPSCALER=1`, `BVH_MISS=1`, `COMPOSE=1`, `DYNAMIC_SLOTS=524288`, `CARD_BUFFERS_MIN_MB=1`, `AMBIENT=0.8`, `AMBIENT_AIR=1.5`, `AMBIENT_MOST=1`, `NAN_SCRUB=1`, `PIPELINE_WAIT_MS=10000`, skip list on (diag build) | default on megafork |
| `mffast` | `mf` with `THIN=1` (deferred list recording) | A/B only: faster on some cards, can wash the 3D scene white on NVIDIA (7900XTX fork issues 112, 62) |
| `mfq` | `mf` with `RELAY=1`, `CARD_STEPS=0`, `TEXTURE_NO_WAIT=0` | no stretched bodies, no rainbow skin |
| `mfrt` | `mf` with the skip list off, keeping the ray-tracing passes | bounce light, slower |

Auto tuning fills the card-budget values first, from the measured VRAM: card
buffers a third of the card's memory, in 128 MiB steps and never more than
3072 MiB (3072 on 10 GB and up, 2688 on 8 GB, 2048 on 6 GB); snapshots 128 or
256 MiB; target room 2 or 3 GiB. A profile that pins one of those keys wins
over it, and a run's `-Set` wins over both. Texture room and pipeline workers
are not auto-tuned.

Who gets the scaled card-buffer value, in practice:

| Profiles | Card buffers |
|---|---|
| `vn`, `fh`, `fhsafe` | no pin. `vn` gets the scaled value (3072 on a 10 GB card, measured there: 8 fps at the old 512, 17 at 3072); `fh*` skip auto tuning, and foxhound does not use the switch |
| `safe`, `balanced`, `max`, `rt`, `diag` | pinned at 512, whatever the card |
| `mf`, `mffast`, `mfq`, `mfrt` | pinned at 1024 |
| `handheld` | pinned at 256 |

The 512 and 1024 were set before the 10 GB measurement and were not measured
on that card for those sources; `-Set @{VICTORY_CARD_BUFFERS_MB=3072}` tries
the scaled value on any profile.

## Runtime switches EZBG sets

| Switch | EZBG value | Why |
|---|---|---|
| `VICTORY_FRAME_INTERVAL_MS` | unset (`-Fps 60` sets `16.667`) | our frame clock's interval and, through patch 0003 on the megafork, the rate the title is given in place of its 30 (its frame time, own limiter and simulation step follow). `0` = no limit. Unset = the title's 30. |
| `VICTORY_CAPTION` | `EZBG | B3hnam's Edition` | the game window's title (patch 0004), in place of the title's own name and "VIctory"; the frame rate follows it, which the HUD reads every second. |
| `VICTORY_CAPTION_STATS` | unset | `0`: the name alone, no frame rate after it (the HUD then updates every 5 s). |
| `VICTORY_SKIP_PIPELINES` + leave-out | `mf*`: the ray-tracing list (not `mfrt`) plus `02384a60fda6f2d0` (decal heap defrag, 5-12 ms of GPU a frame) and `731a39171b568298` (heat haze, smeared blocks), from foxhound | `-NoLeaveOut` keeps the two. |
| `VICTORY_SKIP_NAMED` | unset | patch 0005: pipelines whose console shader carries one of these names are skipped (e.g. `CS_ScreenProbes_ActivateRays`, the screen probes' ray activation that foxhound leaves out while the structure builder is off). Comma-separated. |
| `VICTORY_TITLE_FPS` | unset | overrides the rate given to the title (`off` leaves the title at 30 and changes only our clock). |
| `VICTORY_TIMER_LOG` | unset | `1` logs the title's timers once a second and frame pacing every 5 s (diag build), to check game time keeps to the wall clock. |
| `VICTORY_THIN` | `0` | on NVIDIA the asynchronous list translation leaves the head skin of people in play undrawn (eyes and teeth only). |
| `VICTORY_JOIN_PARTS` | `0` | on NVIDIA it repeats frames of the opening video. |
| `VICTORY_PORT_CONSTANTS` | `1` (not `safe`) | the title's 32-bit constants are given to the card in place, one copy less per draw. |
| `VICTORY_PORT_CBV` | `1` (not `safe`) | shaders read constant buffers as raw bytes, about 23,000 copies less a frame. |
| `VICTORY_UPLOAD_AHEAD` | `1` (not `safe`) | first texture uploads go on a copy queue of their own, ahead of the draws that need them. |
| `VICTORY_LEVELS_ON_DEMAND` | `1` (not `safe`) | mip levels are made when a shader first reads them. |
| `VICTORY_RELAY` | `2` | what shaders wrote comes back on its own thread, beside the frame. |
| `VICTORY_RELAY_COPY` | `1` | the relay copies instead of waiting. |
| `VICTORY_JOIN_COPIES` | `1` | adjacent card-side copies are joined into one. |
| `VICTORY_CARD_STEPS` | `2` (not `safe`) | steps that need bytes still on the card are done there instead of waiting for them. |
| `VICTORY_INDIRECT_WINDOW` | `1` | indirect argument windows are read as one span. |
| `VICTORY_INDIRECT_BATCH` | `2` | indirect records are handled in batches. |
| `VICTORY_EZBG_INDIRECT_SIGNATURES` | unset (off) | Experimental foxhound patch 0005. Set `1` to avoid the shared lookup lock for cached draw, indexed draw, dispatch, and mesh signatures with 4-byte-aligned strides through 256 bytes. Misses and other strides keep the original path; command order and validation are unchanged. |
| `VICTORY_CARD_REHASH_RUNS` | `1` | neighbouring changed runs are hashed together. |
| `VICTORY_TEXTURE_NO_WAIT` | `1` (not `safe`) | texture refreshes do not wait for title memory to stand still. |
| `VICTORY_MAP_THREADS` | `1` | pages are mapped on one thread; more threads mapped no more and made frames longer. |
| `VICTORY_CARD_AWAKE` | `1` | the card is kept out of idle while we own the frame. |
| `VICTORY_SHOW_AFTER` | `1` | a texture slot is shown only after its upload ran; ended a 16-minute device loss. |
| `VICTORY_KEEP_FREED` | `1` | freed card memory stays with the card while there is room; reads into it no longer fault the device. |
| `VICTORY_MEMORY_CARD_MB` | `2048` | ceiling for card-side copies of title memory used by the ray-tracing structure builder. |
| `VICTORY_CARD_BUFFERS_MB` | auto | ceiling for card-side copies of the title's big buffers (auto: 512 on 10 GB). |
| `VICTORY_CARD_BUFFERS_MIN_KB` | `64` | from 64 KiB up, buffers get a card side; every shader load on a small buffer stops crossing the bus. |
| `VICTORY_TEXTURE_ROOM_PERCENT` | auto / patch | share of the card the texture queue may fill (auto 94 at 10 GB; the patch makes 94 the default there too). |
| `VICTORY_CARD_ROOM_FOR_TARGETS_MB` | auto | card room kept free for render targets that arrive with the world. |
| `VICTORY_KEEP_SNAPSHOTS_MB` | auto | PC memory for kept snapshots; 768 overflowed 32 GB hosts. |
| `VICTORY_TEXTURE_STAGE_MB` | auto | per-frame texture staging budget; a big backlog drains faster. |
| `VICTORY_PIPELINE_WORKERS` | auto | pipeline compiler workers; two thirds of the cores, 8 when RAM is tight. |
| `VICTORY_OUTPUT` | `2560x1440` | one of the title's modes; a 10 GB card cannot feed 4K. |
| `VICTORY_RENDER_SCALE` | `0.667` | 2/3 is the console's own 4K internal scale; below it the title clamps anyway. |
| `VICTORY_WINDOW_MAX` | same as output | bounds the top-level window; scales the image, not the buffers. |
| `VICTORY_FRAME_INTERVAL_MS` | `33.333` | pins the clock at 30/s so slow frames do not drift the pace; `16.667` unlocks 60/s. |
| `VICTORY_AMBIENT` | `constant:0.8` | stand-in for the missing indirect light; a constant because the estimate washed out doorways. |
| `VICTORY_AMBIENT_AIR` | `1.2` | bounds how much light the air scatters; without it interiors haze brown. |
| `VICTORY_D3D12_DRED` | `light` / `full` | GPU breadcrumbs on a device loss. |
| `VICTORY_D3D12_BACKGROUND` | `0` | stops the driver recompiling in background threads while a world frame is fighting for the CPU. |
| `VICTORY_LOG` | `warn` / `info` | `warn` keeps the log small; receipts still parse frames, `info` adds the frame line's detail. |
| `VICTORY_SKIP_PIPELINES` | `none` | skip a named pipeline hash once you know it is bad. |

## Switches worth trying by hand

| Switch | Effect | Cost |
|---|---|---|
| `VICTORY_PANEL=1` | in-game numbers (F3 toggles in diag builds) | some frames |
| `VICTORY_WAVE_WHY=1` | one line per shader that keeps 64-lane waves and why | translation only |
| `VICTORY_RDNA_FLOAT=1` | exact console float rules | about 1 ms a frame |
| `VICTORY_WAVE_WIDE=0` | stop loop widening; known TDR risk | a little speed |
| `VICTORY_BVH_SIZES_WAIT=1` | wait for structure sizes before going on | about 20 ms a frame |
| `VICTORY_CARD_WINDOWS_MB=<n>` | title windows in card memory instead of shared memory | card memory |
| `VICTORY_WINDOWS_BAR_MB=<n>` | windows filled over the bus in card memory, no copies | card memory, experimental |
| `VICTORY_DYNAMIC_SLOTS=<n>` | more dynamic descriptor slots; on the megafork this works on NVIDIA's capped heap (clamped to half of it, 500,000 max) | heap headroom, the title's in-place slots |
| `VICTORY_RAW_VIEWS=0` | no raw twins (they need 4M view heaps; NVIDIA already caps at 1M) | picked buffers read title slots |
| `VICTORY_SKIP_CPU_CHECK=1` | bypass the AVX2 check | - |
| `VICTORY_UNWATCHED_FRAMES=<n>` | do not watch title memory for so many frames | stale copies |
| `VICTORY_KEYS=30:Enter` | press keys at seconds | - |
| `VICTORY_STAGING_KEPT=<n>` | idle staging blocks kept (64 MiB of commit each, default 8, halved under 2 GiB commit) | RAM, upload churn |
| `VICTORY_MAX_PRELUDES=<n>` | idle preludes kept (default 64, 0 none, ~5 MB commit each) | RAM, first-transition hitches |
| `VICTORY_STACKS=20,60` | dump every thread's stack at those seconds (diag) | - |
| `VICTORY_WATCH=<rva>` | log a title u32 when it changes (diag) | - |
| `VICTORY_POKE=<rva>:<byte>` | write a title byte twice a second (diag) | - |
| `VICTORY_CAPTURE=1` | record a frame for `replay` (diag) | large |
| `VICTORY_D3D12_WARP=1` | software adapter, for diagnosis | very slow |

## Console model

`-Console x` is Geometry/4K-capable Series X; `-Console s` is the smaller
memory model with its own upscaler path. On an 8 GB card the Series S path drops
head and skin meshes (faces become eyes and teeth), so `balanced` keeps Series X
even at low resolution. Use `handheld` when you must have the memory.

## The F1 settings file

`%LOCALAPPDATA%\victory\victory-settings.txt` is one file with three writers:
the game's F1 menu, `victory play`, and the EZBG launcher. Every line is
`VICTORY_<NAME>=<value>`; the last line wins; an empty value means the switch
is off (that is how the F1 menu saves OFF). The launcher rewrites only the keys
it manages - console (`VICTORY_MENU_CONSOLE`), picture sizes
(`VICTORY_MENU_S_RES` / `VICTORY_MENU_RES`), DLSS (`VICTORY_MENU_DLSS`,
`VICTORY_DLSS_PRESET`), frame generation (`VICTORY_MENU_FRAMEGEN`,
`VICTORY_MENU_FG_TYPE`), the FPS cap (`VICTORY_MENU_FPS`), ray tracing
(`VICTORY_BVH_BUILDER`), the light estimate and shadow lift
(`VICTORY_AMBIENT`, `VICTORY_SHADOW_LIFT`) and the MFG Unlocker mod
(`VICTORY_MFG_UNLOCKER`) - and keeps any other lines (pad keys, bindings) it
finds. On the vnv source `victory play` applies this file over its own options
at every start; on foxhound it is written for the F1 menu only. "Restore
defaults" on the Advanced page deletes the file: the game's own F1 choices are
reset too, game saves are kept.

## Files EZBG writes

- `work\cache\<source>` - translated shaders, pipeline library. Safe to delete;
  re-running `prepare` rebuilds it.
- `work\data\<source>` - saves, settings, `crashes.log`. Back this up.
- `work\runs\...` - receipts. Safe to delete.
- `state\` - pins, build receipts, logs of EZBG itself.
- `D:\g6t\<source>` - build artifacts. `clean -All` removes them.
- `work\sdk\dxc\<version>` - Microsoft's DXC release (`ezbg get-dxc`), Microsoft-signed
  only. Doctor's DXC gate reads it; `prepare -All` passes its `dxil.dll` as `VICTORY_DXIL`.
- `work\sdk\{streamline,fidelityfx}` - the vendor files of `get-upscalers.ps1`.

## Exit codes

`0` clean close, `1` build/preflight refused, the runtime's own code otherwise.
A receipt's `verdict` names device loss, out-of-memory, missing DLLs, crash,
hang, refused resolution patch, descriptor exhaustion or failed texture
allocation independently of the exit code.
