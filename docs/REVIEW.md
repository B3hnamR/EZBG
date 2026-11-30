# Review: every repository, what it does, what we took

Read-only review of each project, code file by file with `path:line` evidence.
Each was re-cloned at its latest commit before reading; the pins are in
`toolkit.json`. Nothing here is from a README alone: the README claims are
checked against the code and the verdict says whether they hold.

Machine under review: Ryzen 7 5800X (8C/16T, 32-lane waves only), 32 GB RAM,
40 GB commit limit, RTX 3080 10 GB, Windows 11, 3440x1440.

## Verdicts

| Source | Verdict | Why |
|---|---|---|
| victory-nvidia-megafork | **base (adopted)** | the only fork measured on NVIDIA (21.8 fps on an RTX 5070, no device loss); fixes dropped draws, black menus, frozen faces, video ghosts, ray white-out; byte-gated title hooks |
| cool_fox | second base | pareto VRAM residency, forced output/scale, renderer ports; older NVIDIA work |
| victory-low-end-pc | merged | the 0x8007000E commit-OOM fixes, cherry-picked as EZBG patches |
| Belobug | keep as A/B source | vendor-neutral anti-pop and eviction work; FSR 4.1.2 is RDNA4-only |
| p1nkman | keep as A/B source | NVIDIA switch map and boat-mission workaround; its patches live in soldsawn, not here |
| AnyXboxX | keep as A/B source | Neptune-line NVIDIA tuning; launcher's resolution selector is inert on this base |
| Vice-Tay, klbf, VItoriaBr | A/B only | measured elsewhere, thin deltas |
| i95 | ideas only | launcher patterns (job object, keep-awake, tee) reimplemented here |
| kelvaroq | research only | unified memory is patch-only and off by default |
| 7900XTX, BRVic | port list | in-place ports, copy queues, list-pool caps |
| XCL (also shipped as `TOP ONES\XSEmu`) | evaluated | Rust HLE layer, native x64 + RDNA2→HLSL recompiler; boots Fortnite/Minecraft/XDefiant, no graphics-list replay for a 2025 title yet |

## Findings that shaped EZBG

- **NVIDIA descriptor ceiling**: 1,000,000 views per shader-visible heap; the
  code probes it and clamps every out-of-range index to a null slot
  (`crates/victory-gpu/src/descriptor/host.rs:1399-1470`). Dynamic slots (2^18)
  are then carved out of the title's own range (`:1485-1505`), so
  `VICTORY_DYNAMIC_SLOTS` is dead on NVIDIA and the title's heap is truncated
  when it passes ~737,000 slots. Exhaustion drops a draw, never mis-binds
  (`draw.rs:3869-3877`).
- **Wave64 on 32 lanes**: DPP rows, `ds_swizzle`, `v_permlane16/x16` are
  half-confined by the ISA and lowered per half; anything crossing halves
  (`v_mbcnt`, `v_readlane`, `v_writelane`, `ds_bpermute`, masks as data)
  either exchanges through LDS or is refused
  (`victory-shader/src/emit/lower.rs:1439-1458`, `8885-8903`, `5015-5031`).
  Two gaps: `ds_permute` is lowered as a plain LDS store with no barrier in
  front of it (`lower.rs:5369-5373`), and a guarded partial last group can put
  a group barrier behind a non-uniform `Ret` (`lower.rs:2332-2356`).
- **Indirect window staleness**: a dispatch or buffer-storing draw between two
  windowed draws does not close the window (`draw.rs:4222-4235`), so the later
  draw can read a record clamped before the writes. Mitigated because a
  successful batch clears the window.
- **No device-loss recovery anywhere**: the device is queried, DRED logged,
  process exits. Flush/`SHOW_AFTER`/`KEEP_FREED` prevent rather than recover.
- **VRAM policy is budget-derived and already tight on 10 GB**:
  `<=12 GiB` gets 16 MiB minimum / 512 MiB maximum card buffers
  (`shadow.rs` resolve limits) and 94 % is documented as the line that gives
  buffer copies their room back. Hence our patch.
- **Host commit is the real limiter**: the title asks ~6.1 GiB up front and the
  working set reaches ~30 GB; with a 40 GB commit limit the 64 GB pagefile and
  the 33 GiB gate matter more than any switch.
- **Belobug (AMD flagship)**: magenta-filter fix is a five-line conservative
  test of leftover probe light (`ambient.rs:406-407`) and is vendor-neutral;
  eviction bands 3 s/5 s at 85/93 % (`host.rs:168-223`) are tuned for 16-20 GB
  cards and churn at 10 GB; `keep_shown` pins the old view until the new upload
  runs and is dropped when VRAM is short (`descriptor/host.rs:2363,3343`);
  compiler-crash VEH parks the thread and bans the pipeline permanently
  (`pipeline/make.rs:192-321`); FSR 4K requires RDNA4 and aborts cleanly on a
  3080 (`victory-hle/src/modules/fidelityfx.rs:346-349`).
- **p1nkman**: the boat-mission workaround is a correct memcpy-ABI vectored
  handler (`victory-loader/src/crash.rs:398-457`) but its gate accepts any
  null-source copy under 4 KiB from vcruntime into the title, broader than the
  documented single return offset. Turbo sets card budgets 3072/1280 MB, above
  what a 10 GB card should hold.
- **AnyXboxX**: `--quality` raises card buffers to 1024 MB, over the 512 MB the
  card class gets; the resolution option writes `VICTORY_DISPLAY_MODE`, which
  this base ignores in favour of `VICTORY_OUTPUT`; `VICTORY_RESIDENCY` is never
  set by its launcher.
- **i95**: catalog and zips are fetched without hashes and the toml is executed
  as code; build stamps fall back to mtime; presets are spliced into argv.
  Good parts reused: kill-on-close job object, keep-awake, tee-to-log
  supervisor, tiered GPU preflight.
- **kelvaroq**: UMA exists only as patches, every unit test is `#[ignore]`,
  `VICTORY_UMA=1` alone places nothing, and a double engine launch precedes the
  game. Research value only.
- **7900XTX / BRVic**: `VICTORY_PORT_CONSTANTS_ORDER` is an ordering-only fix
  worth having if port 1 is used; list-pool caps attack real idle waste; memory
  growth (25 to 32 GB in ten minutes) is acknowledged and unfixed.

## What EZBG does about it

- Ships cool_fox as the base and keeps the NVIDIA-safe rule (`THIN=0`,
  `JOIN_PARTS=0`).
- Patches `room_percent` to follow the card budget (94 % at 12 GiB and below).
- Pins VRAM budgets from the measured card instead of the 90 %/1024 MB
  assumptions of other launchers.
- Gates commit, TDR, pagefile and DLLs before a launch.
- Records evidence per run so every later change is measured, not guessed.

## Open items (next passes)

0. Run and measure `mf` against `cool_fox` on the same save; record fps and verdicts in docs/RUNBOOK.md.

1. Barrier before `ds_permute` stores, or refuse it across halves.
2. Group barriers for partial last groups (hoist above the `ran` guard).
3. Close the indirect window on dispatch/storing draws.
4. Port the Belobug prelude uploads and `Detached::release_tables`.
5. Port the p1nkman `null_copy` handler with a tightened RIP gate.
6. Port BRVic `forget_heap` and the list-pool caps.
7. Measure `-Fsr4K` unsupported-adapter path on 610.88.
