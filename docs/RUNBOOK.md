# Runbook: measuring and tuning on this machine

Reference PC: Ryzen 7 5800X / 32 GB / RTX 3080 10 GB / 3440x1440 / Windows 11.
TdrDelay is 60 s, the D: pagefile 32-64 GB, so a slow frame costs a hitch, not
a reset. Play from a normal shell; build elevated.

## Protocol

One change at a time, `last` between runs, and never two runs at once (the
runtime reserves the title's address space and both would fight for commit).

1. `ezbg doctor` - all gates green except known notes.
2. Launch with the profile under test, play the same 10-minute save window
   (same spawn, same route, no menu detours except the first 60 s of load).
3. Read the report EZBG opens (or `ezbg report`): median and low fps, bottleneck, verdict, VRAM and commit peaks. `ezbg runs` compares runs.
4. Keep a change only if the median rises without a new verdict
   (`device-lost`, `out-of-memory`, `descriptor-exhausted`,
   `texture-allocation-failed`).
5. Record the run id and the numbers in the table at the bottom.

A run is only comparable if the profile, output, scale and save are the same.
`bench` runs two sources back to back on one save.

## Profiles and what they are for

| Profile | Purpose | Expectation on this card |
|---|---|---|
| `mf` (default) | megafork speed set, Series S 1080p at 0.5 scale, rays end at the root | the fastest honest picture; stretched bodies possible |
| `mffast` | `mf` with `THIN=1` | A/B only; whiteout risk on NVIDIA |
| any + `-Fps 60` | unlocks the title's 30 cap (patch 0003) | 60 in menus and videos; in the world only once above 30. Check the log for `3 of 3 reads ... patched` |
| `mfq` | same, no card steps, stage-1 relay, waiting refreshes | ~7 fps slower (megafork's own figure), bodies and skin clean |
| `mfrt` | `mf` with the ray-tracing passes | slower, correct bounce light |
| `balanced` (cool_fox) | 1440p at 0.667, no async submission | different lineage; A/B only |
| `safe` | least concurrency, DRED full | diagnosis |

## Reading a receipt

| Field | Good | Act when |
|---|---|---|
| `verdict` | `closed-cleanly` | anything else: see the table below |
| fps median | rising across runs | falls: revert the last change |
| fps low (p10) | close to median | far below: frame spikes; check the dropped-draws chart (shaders compiling) before blaming settings |
| bottleneck | - | GPU-bound: lower `-Resolution`; CPU-bound: close apps, avoid `mfq` |
| `samples.csv` `vram_used_mib` | below 9,500 | above: `-Scale 0.5`, close apps |
| `samples.csv` `committed_gib` | below 34 | above: close apps, `ezbg fix -Pagefile`, reboot |
| warnings | few | `no shared buffer`, `no free dynamic slot`, `no block of texture memory` |

## When a run ends early

| Verdict / symptom | First | Then |
|---|---|---|
| `out-of-memory`, error 1455 | close browsers, `ezbg doctor` (commit, pagefile) | `-Resolution 480` |
| white 3D scene, HUD/minimap fine | profile is `mffast` or `VICTORY_THIN=1` | back to `mf` |
| D: pagefile set but commit limit unchanged after reboot | `ezbg doctor`: if it says D: is BitLocker-encrypted, Windows skips pagefiles on that drive at boot, silently | admin: `manage-bde -off D:` (files are kept), wait until `manage-bde -status D:` shows 0%, then `ezbg fix -Pagefile` adds it at once (no reboot); Windows creates it at every boot after that |
| `device-lost`, screen blinks | `ezbg doctor` (TDR) | profile `mfq`, `-Set @{VICTORY_DYNAMIC_SLOTS=262144}` |
| `descriptor-exhausted` | raise slots: `-Set @{VICTORY_DYNAMIC_SLOTS=400000}` | profile `mfq` (fewer tables a frame) |
| `texture-allocation-failed` | `-Set @{VICTORY_TEXTURE_ROOM_PERCENT=92}` | `-Resolution 480` |
| `missing-dlls` | copy the whole package beside the exe | - |
| frozen > 3 min, HUD alive | wait (world load) | check `samples.csv` for VRAM 0 growth |

## Things not to do

- Do not raise `VICTORY_THIN`/`VICTORY_JOIN_PARTS` on a profile that already has
  them without re-testing bodies (the megafork's own fault list).
- Do not raise `VICTORY_CARD_BUFFERS_MB` above 1024 on 10 GB; the megafork's
  1536 is for 12 GB and up.
- Do not set `VICTORY_RAW_VIEWS=1` expecting twins: they need a 4M-view heap,
  NVIDIA caps at 1M.
- Do not change several `VICTORY_*` values and the profile at once.
- Do not run `prepare` while a game is running.

## Escalation to code

If the megafork's own set holds up and the remaining defects are in the way,
port in this order (see docs/REVIEW.md open items): `ds_permute` barrier,
indirect-window close on dispatch, dynamic-slot release at completion
(Belobug `release_tables`), prelude uploads. Each is a patch under
`patches/megafork/` with a rebuild and an A/B.

## Log of measured runs

| Run | Profile / source | Render height | Median fps | Low (p10) | Bound | Verdict | Note |
|---|---|---|---|---|---|---|
| 20261127-021024-mf | mf / megafork c4f166b diag | 540p (0.5) of 1080p | 7.0 (scene) | 1.0 | GPU (99 %) | out-of-memory after 9.3 min, exit 0xC0000409 | first run: no shader cache, D: busy decrypting, commit limit 39.9 GB (pagefile inactive); peaks VRAM 9,680 MiB, commit 39.9 GB, game private 21.3 GB |
| 20261127-023752-mf | mf -Fps 60 / megafork 79f36b3 diag + 0003 | 540p (0.5) | 60.0 (menus) | 43.3 | GPU (90 % 3D engine on menus) | out-of-memory at 2 min (Rust allocation failure, os error 1450) | 60 fps unlock confirmed: 3 of 3 sites patched, title asks 16.667 ms; world streaming behind the menus hit the 40 GB commit limit |
| 20261127-025253-mf | mf -Fps 60 + leave-out / 79f36b3 + 0001-0004 | 540p (0.5) | 60 (menus), 4.9 (scene, 3 reports) | 0.9 | GPU, then stalls | crash 3.2 min: the title's watchdog (write to 0 at +0x23cf683) after 8 s frames | apps closed (commit 14 GB idle); pipeline library: 0 dropped at world load (866 in run 1); VRAM peak 10,016 MiB (full), commit peak 38.8 GB |
| 20261127-122648-mf | mf -Fps 60 / 79f36b3 + 0001-0004, pagefile live | 540p (0.5) | 11.3 (scene) | 4.7 | GPU 99 % | ended by hand at 8 min (game ignores WM_CLOSE) | warm 1,898 pipelines; VRAM full 10,025 MiB, 6.9 GB spilled to shared memory; blocky tile lighting; commit peak 42.1 GB |
| 20261127-124339-mf | mf + CARD_BUFFERS_MB 512 + SKIP_NAMED=CS_ScreenProbes_ActivateRays | 540p (0.5) | 6.0 (scene) | 2.3 | GPU + runtime prep (prep 64-77 ms) | ended by hand at 4.8 min | blocks gone but rooms dark; 512 moved memory compares to the CPU, no VRAM saved. Both reverted |
| 20261127-124957-mf | mf + AMBIENT_MOST 1 (was 2) | 540p (0.5) | 10.3 (scene) | 5.8 | GPU | ended by hand at 3.7 min | blocky tile lighting gone, room still lit. ADOPTED into mf |
| 20261127-125354-mf | mf -Resolution 480 | 480p (0.444) | 10.9 (scene) | 6.7 | GPU | ended by hand at 2.2 min | VRAM still 9.2-9.7 GB: cost is resolution-independent. Not adopted |
| 20261127-125629-mf | mf with the 34 traced-shadow passes running (SKIP_PIPELINES = leave-out only, SKIP_NAMED=CS_RaytracingResolve) | 540p (0.5) | 4.9 (scene) | 4.3 | GPU 100 % | ended by hand at 2.4 min | WORSE: rooms darker, characters black silhouettes, blocks on the right-hand woman remained. Keep rt_off skip list. HUD process ran (hud.csv 129 rows) but overlay was not on screen; HUD 0.2.1 now re-finds the game window and writes hud.log |
| 20261127-134421-fh | fh (THIN=1) / foxhound 454ffea release, start save | 720p inside (Series S) | 14 (settled) | 12 | GPU 99-100 % | ended by hand | first run of the build: 5,845 draws dropped while compiling, then 239; VRAM 8.2 GB (mf 9.5-10); NOT washed white, but people's head skin missing (eyes, teeth only); white speckle/frost on surfaces |
| 20261127-134802-fhsafe | fh with THIN=0 | 720p inside | 12 (settled) | 7 | GPU 100 % | ended by hand | warm worked: 174 dropped at load (was 5,845); faces drawn; VRAM 7.7 GB; frame 79-84 ms, prep 52-56 ms (copies 25 ms, 115-120 MB a frame); 302 dropped with none being made + 939 left out on purpose. ADOPTED as fh |
| 20261127-135217-fhsafe | THIN=0 + VICTORY_AMBIENT_SPECULAR=0 | 720p inside | 14 (settled) | 9 | GPU 100 % | ended by hand | frost on floor stayed; eyes and fish tank glow white (bright-sky reflections). Stand-in is not the frost: keep it on |
| 20261127-142947-fhfast | THIN=1 + VICTORY_WRITE_SKIP=0 | 720p inside | **15.0 (settled, 101 s)** | 11 | CPU: runtime prep 48 ms, wait GPU 5 | ended by hand | **faces drawn with deferred recording**; 68-73 ms frames; VRAM 8.1 GB. ADOPTED as fh (THIN=1 + WRITE_SKIP=0); THIN=0 moved to fhsafe |
| 20261127-143935-fh | fh + build.optimize=native (fat LTO, 1 codegen unit, target-cpu=native) | 720p inside | 14.0 (settled, 86 s) | 8 | CPU: runtime prep | ended by hand | no gain over the plain build (15.0): the frame is waits, not instructions. build.optimize back to off |
| 20261127-144218-fh | same build + VICTORY_FAULT_UNLOCKED=1 | 720p inside | 14.0 (settled, 83 s) | **13** | CPU: runtime prep | ended by hand | lows much better (p10 8 -> 13): write faults no longer queue on the one guards lock. ADOPTED in fh |

### Hands-free benchmarks (`play -Seconds 60`: start save, no input, 60 s after 10 steady s)

| Run | Settings over fh | Mean fps | Median | 10% low | 1% low | Draws |
|---|---|---|---|---|---|---|
| 20261127-145902-fh | (none: 4 wide threads, 8 thin threads) | **15.64** | 15 | 15 | 14 | 6,818 |
| 20261127-150118-fh | VICTORY_WIDE_THREADS=7 (patch 0004) | 15.13 | 15 | 15 | 14 | 5,819 |
| (15:06) | VICTORY_WRITE_SKIP=1 (faces broken; cost check) | 13.19 | 13 | 13 | 9 | 6,886 |
| (15:08) | VICTORY_THIN_THREADS=12 | 14.73 | 15 | 14 | 14 | 5,801 |
| (15:11) | VICTORY_THIN_THREADS=6 | 13.23 | 14 | 12 | 3 | 6,798 |
| 20261129-044053-fh | patch 0007 feed skip on (direct path counted only) | 15.0 | 15 | 14 | 5 | 7,029 |
| 20261129-044646-fh | patch 0007 feed skip on (~90 dispatches a frame dropped) | 14.19 | 14 | 13 | 11 | 7,296 |
| 20261129-044928-fh | control: `VICTORY_BVH_FEED_SKIP=0` | 14.56 | 15 | 13 | 8 | 5,749 |
| 20261129-050244-fh | patches 0001-0009 (slot fixes 0008, DirectStorage cache 0009), **180 s** | **16.78** | 15 | 13 | 9 | 6,010 |

Declaring every write is +16 % (not a cost: the skipped declarations made later
refreshes redo work); 8 thin threads and 4 wide threads are the best of those tried.
fh is at the optimum of every switch tried here.

Patch 0007 (ScarlettPort #399 feed skip, 2026-11-29): it fires (8 of the 41 programs run
here, ~90 dispatches a frame, mostly through ExecuteIndirect) but shows no mean-fps gain on
foxhound (14.19 / 15.0 on against 14.56 off; within run-to-run noise). ScarlettPort's +60 %
was on a tree with 124 ms frames; foxhound already translates these dispatches cheaply. Kept
on: less GPU work, no harm seen, 1 % low 11 vs 8. All three runs ended at ~2 min with
`descriptor-exhausted` (see the correction below: that was the bench closing the game).

**Correction (2026-11-29): there was no 2-minute crash.** Every hands-free run ends with EZBG closing the game
once the bench has its data (exit -1 is our own kill). The `descriptor-exhausted` verdict came from one
warning per run during loading (`no free dynamic descriptor slots: a table is not made`, n=9, about 53 s in,
also in the 27 Nov baseline). `Get-Verdict` now reports `closed-by-bench` and counts that warning as
`descriptor-slots-short-xN` (`descriptor-exhausted` only from 20 on).

Patches 0008 + 0009, run 20261129-050244-fh: mean 16.78 fps over 180 s, against 14.19-15.0 with 0007 alone and
the 15.64 baseline; the HUD showed 17-19 fps in the room. The DirectStorage cache copied 131,072 results and
decoded 106,461 by 4 minutes: more than half of all decompressing requests now skip decoding.
Settings: Series S profile, 1280x720 inside, 1080p window, the title's own FSR (its FSR4 hardware path is
refused and falls back to the generic shaders), no DLSS, no frame generation, 60 fps cap.

### Translation experiments

| Run | Candidate | Mean fps | Median | 10% low | 1% low | Median draws |
|---|---|---:|---:|---:|---:|---:|
| 20261127-152711-fh | Unchanged release | 13.20 | 14 | 12 | 4 | 6,325 |
| 20261127-153403-fh | Refresh folding off | 13.63 | 14 | 11 | 3 | 5,081 |
| 20261127-153620-fh | Refresh folding on | 10.53 | 13 | 3 | 2 | 6,737 |
| 20261127-154837-fh | Indirect signature cache off | 14.80 | 15 | 14 | 13 | 5,701 |
| 20261127-155056-fh | Indirect signature cache on | 14.08 | 14 | 13 | 5 | 4,878 |
| 20261127-160935-fh | Unchanged release (0006 control) | 14.05 | 14 | 12 | 10 | 6,811 |
| 20261127-161154-fh | Indirect arguments and binding (0006) | 9.82 | 12 | 3 | 2 | 7,220 |

None of these live comparisons establishes a gain. The signature-cache trial used the
same release build for both runs, but its `shots/game-hud-03.png` files show
the indoor TV (off) and the balcony (on). The benchmark's steady-draw gate
does not verify camera position or scene. Use matched views before adopting
the cache or assigning a performance regression to it.

The 0006 runs also show different camera views (round table vs. fish tank)
and both logged `no free dynamic descriptor slots`. Each captured three
post-benchmark HUD PNGs. The candidate's `shots/game-hud-03.png` shows the
floor and aquarium artifacts together. The installed build was restored;
0006 remains an experimental patch, not part of the default build.

**Check of the 2026-11-29 night session (2026-11-30).**
- Every exe in `state\builds` (foxhound release and diag, megafork diag, vnv release) carries rustc commit
  `48a229ce` = Rust 1.98.1 MSVC; the standalone GNU 1.97.1 is `8bab26f4` and is in none of them. So the earlier
  foxhound runs (14.9 / 15.69 / 16.78 fps) were MSVC builds and stay valid; 14.08 (20261129-224438-fh) is one more
  run, not a corrected baseline. The cargo full-path fix in `lib\Source.ps1` (Invoke-Build) is still right: a bare
  `cargo` resolved on the parent PATH, which is what made the vnv build target GNU and fail with LNK1107.
- The launcher defaulted ray tracing ON (`bvh = $true`) and wrote `VICTORY_BVH_BUILDER=1` into
  `%LOCALAPPDATA%\victory\victory-settings.txt`. EZBG's `victory run` does not read that file, so benches were not
  affected, but the F1 menu and `victory play` were. Default is now off and the file line was cleared.
- VIctory-NVIDIA main is 38 commits past our vnv pin 55d06914 (origin/main 41adb551), among them render-target
  aliasing off by default (block artifacts), foliage flicker and tree flashing fixes, 393,216 dynamic slots, and
  write-watch speed work. Worth moving the pin before the vnv bench.
