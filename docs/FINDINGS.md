# Full review findings (raw evidence)

Companion to REVIEW.md. Everything the line-by-line code reviews found, kept
with `path:line` so a claim can be checked. Reviews still running are marked
PENDING and get filled in here when they land. Pins are in `toolkit.json`.

Machine context for every finding: Ryzen 7 5800X (8C/16T, 32-lane waves),
32 GB RAM, 40 GB commit limit (now 64 GB pagefile on D:), RTX 3080 10 GB
(driver 610.88), Windows 11 26200, 3440x1440.

## cool_fox (BASE) - pin cf3f615

What it is: unified continuation of the highest-ranked fork. Pareto VRAM
residency, `VICTORY_OUTPUT` / `VICTORY_RENDER_SCALE` / `VICTORY_UPSCALER`
patches, renderer ports 1 and 5, upload-ahead, card buffer copies, ambient
stand-in, `warm` pipeline pre-builder, honest per-frame log lines.

### Resolution and pacing
- `crates/victory-loader/src/resolution.rs`: five title modes only
  (1280x720, 1664x936, 1920x1080, 2560x1440, 3840x2160); `VICTORY_RENDER_SCALE`
  0.5..1.0 replaces the title's own 2/3; below 2/3 the title clamps anyway;
  back-buffer pool `int3` self-check is bypassed for any non-4K output.
- `crates/victory-loader/src/frame_rate.rs`: `VICTORY_FRAME_INTERVAL_MS` is our
  clock; the title's rate setting is patched from it, clamped to [1/rate,
  1/15]. At 1 fps real frames the game still advances 66 ms per frame, so slow
  frames do not slow-mo the game.

### VRAM policy (why our patch exists)
- `crates/victory-gpu/src/shadow.rs` `resolve_card_limits`: budgets derive from
  the WDDM budget drop documented as 11,242 -> 10,300 MB at first world frame;
  `<=12 GiB` cards get min 16 MiB / max 512 MiB card buffers.
- `crates/victory-gpu/src/resource.rs` `room_percent()`: flat default 90.
  Docs say 94 gives textures that much back on small cards. Our patch makes
  94 the default at `<=12 GiB`.
- `crates/victory-gpu/src/host.rs` `limited_host_ram()`: true at `<=32 GiB`
  RAM; our machine (31.9 GiB usable) is treated as limited by design: pipeline
  workers become 3/4 of cores clamped to 8.
- `residency.rs` `has_growth_reserve` keeps 1024 MiB commit for speculative
  growth; `pool.rs` keeps 8 staging blocks (512 MB PC memory) with
  `VICTORY_STAGING_IDLE_MS` / `VICTORY_WINDOW_IDLE_MS` / `VICTORY_READ_KEEP_MB`
  to release them when idle (added in the pinned commit).
- `VICTORY_TEXTURE_SWEEP` (default on, `=whole` for full sweeps) evicts idle
  host texture copies; `VICTORY_BURY_LAG` defaults to 16 on limited RAM.

### Wave64 on 32 lanes (NVIDIA correctness engine)
- `crates/victory-shader/src/emit/lower.rs:1439-1458`: a console wave64 program
  whose cross-lane code stays inside 32-lane halves (DPP rows, `ds_swizzle`,
  `v_permlane16/x16`) runs exactly in waves of 32. Crossing the halves
  (`v_mbcnt`, `v_readlane`, `v_writelane`, `ds_(b)permute`, masks as data,
  lane-constant masks) forces the exchange form: two exchange dwords past LDS,
  a group barrier before every LDS access when LDS is split (`lower.rs:5369`
  excludes `permute` from that barrier - a gap), or refusal.
- `VICTORY_WAVE_WHY=1` prints one line per program that keeps 64-lane waves.
- `VICTORY_WAVE_WIDE` stays off: loop widening TDR'd the GPU (bug journal).
- `f32tof16` on NVIDIA rounds toward zero; exact rounds are emulated behind
  `VICTORY_F16_NEAREST` (`lower.rs:3813-3821`), off by default.
- `fcmp uno` folds under NVIDIA fast-math; integer NaN test at
  `lower.rs:3886-3895`; `fract` threshold at `lower.rs:3934-3950`.
- RDNA-only float rules (max/min -0/+0, `med3` NaN, D3D9 `0*x=0`) are gated by
  `host_rdna()` and off on NVIDIA (`host.rs:939-941`).

### NVIDIA-specific facts found in code
- Shader-visible view heaps cap at 1,000,000 views on NVIDIA
  (`descriptor/host.rs:1401`); the code probes (`:1436-1472`), falls back to
  `PORTABLE_VIEWS`, and clamps every view index to a null slot from the first
  shader on. Raw twins need 2^22 heap slots and never fit on NVIDIA, so
  `VICTORY_RAW_VIEWS` is inert here and picked buffers read the title's slots.
- `DYNAMIC = 1<<18` dynamic descriptor slots are carved from the title's range
  (`:1485-1505`); `VICTORY_DYNAMIC_SLOTS` is dead on NVIDIA (returns DYNAMIC
  whenever the null slot is below PORTABLE_VIEWS). 2^18 ran out in the world
  upstream; on NVIDIA it cannot be raised. Exhaustion drops the draw
  (`draw.rs:3869-3877`) after one settle retry.
- 16-bit BGR/BGRA render targets do not exist on NVIDIA: RGBA8 stand-ins and
  skipped copies (`resource.rs:254-306`) - a pass needing that copy silently
  reads wrong bytes.
- Structured reads through raw views give zeros (upstream PR #193 workaround,
  `descriptor/host.rs:3803-3812`); all untyped buffers read as raw bytes.
- `VICTORY_INDIRECT_WIDE` caps indirect dispatches at 65,535 groups on
  non-AMD (`indirect.rs:283-286`); the title's tile classes ask 115,200 at
  2560x1440, so the lowest 1,905 tiles of the picture are lost on NVIDIA.
- `VICTORY_THIN=1` + `VICTORY_JOIN_PARTS=1` break NVIDIA (head skin gone:
  eyes and teeth; opening video repeats frames) - documented in
  Play-VIctory.cmd and kept off in every EZBG profile.
- Indirect window staleness: a dispatch or buffer-storing draw between two
  windowed draws does not close the window (`draw.rs:4222-4235`).
- `thin.rs` unsafe surface: `bytes_of`/`at_or` derive slices from title counts
  uncapped (`:499-517`), `record()` copies `size_of::<RtvRecord>()` from a
  title handle (`:521-531`), RESET fabricates a dangling allocator
  (`:746-750`).
- `VICTORY_D3D12_BACKGROUND=0` matters: driver background recompiles cost
  1,000-1,200 ms frames against 8 Zen 3 threads (`host.rs:911-928`).
- `VICTORY_TEXTURE_BACK` defaults on (water height/displacement read-back;
  boats sank without it) (`texback.rs`, findings.md:50-54).
- TDR is only logged, never set (`tdr.rs`); EZBG sets TdrDelay=60 itself.

### warm / prepare machinery
- `apps/victory/src/warm.rs`: pipeline pre-builder in child processes, 40
  pipelines each, 180 s hang watchdog, idle priority, resume via
  `warm-done.txt` keyed by translator fingerprint; `--used` restricts to what
  earlier runs drew with (needs `VICTORY_PIPELINE_BOOK=1` in runs).
- `victory shaders` precompiles the translation cache; `translate --pipelines`
  builds host pipelines. Correct prepare order: `shaders` then
  `translate --pipelines`, with `VICTORY_HOST_WAVE=32` and
  `VICTORY_VIEW_LIMIT=999999` so the cache keys match the runtime's probe.

## p1nkman (A/B source) - pin 4ee24939

- Boat-mission workaround: vectored handler `null_copy`
  (`crates/victory-loader/src/crash.rs:398-457`) catches ACCESS_VIOLATION reads
  where the fault address is inside the memcpy source range (len <= 4096, dst
  >= 0x10000, RIP in vcruntime140, return address in the title image),
  zero-fills dst, sets Rax=dst, resumes past the copy. Correct ABI; the gate is
  broader than the documented single return offset +0x3de6491 - a genuine null
  copy anywhere else is silently swallowed. `VICTORY_NULL_COPY=0` opts out.
- Their launcher (`iniciar-p1nkman.cmd`) is the best curated NVIDIA switch map:
  COPY_PLAIN, INDIRECT_GATHER, HEAP_WORKER, ALIAS_ONCE, JOIN_PARTS=1 (AMD
  safe), BACK_OWN_VIEW, INDIRECT_WINDOW_DRAWS, GUARD_HOLES_FRAME,
  COPY_CHANGED, CARD_WINDOWS_MB=2048..3072, CARD_BUFFERS_MB=1024..1280,
  WIDE_MERGE, TEXTURE_BACK, CLAMP_WAITS=0, TEXTURE_DROP_MIPS (8gb preset).
  Most of those switches do not exist in the cool_fox tree - porting is real
  code work, listed in REVIEW.md open items.
- `VICTORY_RELAY_OWN_QUEUE` is dead in their tree (set by two launchers, read
  nowhere).
- `VICTORY_HOST_MAX_WAVE` (translate.rs:247-251) vs `VICTORY_HOST_WAVE`
  (main.rs:169-171): two names for the same knob, one per command - doc trap.
- Warm keying hardcodes `VICTORY_VIEW_LIMIT=999999` - correct only while
  NVIDIA caps at 1M; harmless (a re-warm) if a driver lifts the cap.
- Paired-wave64 lowering is upstream PR #854; one soft spot at
  `lower.rs:1121-1122` (full 32 KiB LDS: wave counter takes LDS slot 0).
- No device-lost recovery: `host::fail` logs DRED then exits
  (`host.rs:554-578`, `d3d12x.rs:30-37`).
- Panel (painel.rs/debug_hud.rs) is a zero-GPU-cost GDI overlay with a separate
  caption thread; fpsbox and overlay default off.
- Save backup robocopy before every launch, unbounded `backup-saves\` tree.

## i95 (ideas only) - pin 7550829e

- Trust gaps: catalog fetched hourly from raw.githubusercontent.com, shape
  validation only (`fetch.rs:209-213`); pins are 40-hex from the catalog; the
  source zip has no sha256 and no zip-slip check (`fetch.rs:78-105`); the
  catalog toml is executable config (build/run/setup shell steps,
  `catalog.txt:397,1350-1351`) - a hostile entry runs powershell. Their update
  bot force-moves pins hourly. EZBG pins in a local file and verifies HEAD.
- Vendored trees have no `.git`; `build_stamp` resolves through the outer repo,
  degrading to mtime in a packaged release (`runtimes.rs:884-890`).
- Preflight (`preflight.rs`): DXGI high-performance adapter, D3D12 FL12.0,
  SM 6.6 required, mesh tier warn, VRAM <7.5 GB warn, RAM <15 GB warn, disk
  <20 GB warn on the cache volume; no CPU check at all; commit check defaults
  to 20 GB warn (`main.rs:684-707`); running elevated silently loses the
  driver shader cache (`runtimes.rs:1093-1112`) - EZBG's README says normal
  shell for play, elevated for fix/build.
- Reused patterns: kill-on-close job object (`main.rs:1459-1486`), keep-awake
  (`awake.rs`), tee-to-log supervisor with 200 ms poll (`runtimes.rs:
  1594-1668`), stage/restore with size check (`main.rs:1386-1451`), timeline
  and crash-explain heuristics (`timeline.rs`, `crash.rs`).
- Their catalog's numbers (author-reported, machine i5-14400F/RTX 4060 8GB/
  16GB RAM) are the closest published proxy to this machine: AnyXboxX ~14 fps
  in world; cool_fox 25 fps unconfirmed; Flamingo ~20 fps dark/flashy; Kitty6
  20.5 fps on RTX 4070.
- Dead: `--package` skipped list never filled (`runtimes.rs:171`);
  `splash::watch` never called; `progress.rs:116` precedence bug; forced 1080p
  rewrite of the title's settings.xml every run (`game_settings.rs:13-77`).

## kelvaroq (research only) - pin e062a82 (latest as of 2026-11-27)

- The engine is an out-of-tree victory-fork checkout pinned at
  `scripts/build_native.py:22` plus `native/patches/*.patch` applied in order
  (`:73-109`); nothing in this repo contains host.rs/shadow.rs.
- "Unified memory" is two mechanisms: rebar copies into CPU-writable
  GPU_UPLOAD heaps (0039:60-92) and in-place pagefile sections whose views are
  placed as D3D resources (0063:1806-1899, MapViewOfFile3 placeholders).
- Off by default and a trap: `VICTORY_UMA=1` alone places nothing because
  private reads need sections committed whole, which only the pool path sets
  (0063:678-687 vs 1873-1892); every UMA unit test is `#[ignore]`.
- No eviction by default: `VICTORY_TEXTURE_EVICT_FRAMES=0` makes
  `reclaim_for_uploads` a no-op (0054:283,425). Competing budgets (rebar 2 GiB
  + card buffers 1024 MiB + small read-only 128 MiB + FLOOR 2 GiB) each check
  the same 10 % headroom independently. In-place placement checks only
  `VICTORY_INPLACE_MB`, not the DXGI budget (0063:688-701).
- GPU_UPLOAD needs `D3D12_OPTIONS16.GPUUploadHeapSupported` (ReBAR in
  firmware); without it everything silently reverts (0039:95-108).
- DXR claim overstated: no DispatchRays/CreateStateObject in the checkout;
  traversal is translated compute with an emulated node test (0056:544-561),
  resident-box optimisation off, dynamic builder "yet to be verified".
- Portable gems (dependency-free, tested): `heap_ranges.rs` first-fit + merge,
  `dirty_ranges.rs`, `upload_pool.rs` size classes, `residency.rs` 64 KiB
  block probing with 256-address batches, `stats_ring.rs` seq-locked
  cross-process ring, `pacing.rs` nearest-rank present stats.
- Launcher defects: zero-size processor record hangs (`hardware.rs:130-132`),
  double engine launch before the game (`preload_process.rs:28-32`), profile
  rules skipped unless every capability probe passes (`Hardware.cs:152`).

## Belobug (A/B source, top AMD) - pin cd8dfc0 (branch rx9070xt)

- Magenta-filter fix (`ambient.rs:406-407`): the ambient stand-in zeroes the
  title's leftover probe light when green < half of min(red, blue) and
  max(red, blue) > 0.02. Unconditional, vendor-neutral, conservative; on a
  3080 worst case a genuinely magenta leftover is replaced by the estimate.
- VRAM eviction: `vram_keep` bands at 85 % / 93 % of budget
  (`host.rs:168-183`): <85 % keep 600 s; 85-93 % idle 5 s evict to 80 %;
  >=93 % idle 3 s evict to 84 %. Tuned on 16-20 GB cards; at 10 GB expect
  churn and pop-in. `over_cap` caps streamed texture sides at 1024 px, 512 px
  from 92 %, 256 px from 97 % (`resource.rs:1298-1326`).
- keep_shown (`descriptor/host.rs:4676-4689`, default 1): a rewritten slot
  keeps showing the old view until the new texture is made and uploaded;
  dropped when `room_lately()` is false (added in e942896 at `:2363,3343,3373`).
- Compiler-crash VEH (`pipeline/make.rs:192-321`): catches amdxc64.dll AVs,
  parks the thread forever, bans the pipeline via warm-bad.txt, spawns a
  replacement. Risks: one parked thread per crash, cap 128 slots, a genuine
  null-deref while COMPILING bans a pipeline permanently. EZBG should clear
  warm-bad.txt when switching GPUs (shared cache dir hazard).
- FSR 4.1.2 at 4K (`apps/victory/src/fsr_4k.rs` + `fidelityfx.rs`): byte-patch
  of the retail 4K SDR display profile, forces renderer 7, needs
  `VICTORY_FIDELITYFX_DIR` with the PC provider; `select_version` fails
  cleanly on non-RDNA4 (`fidelityfx.rs:346-349`) - on the 3080 it aborts the
  launch with a message, not a crash.
- Vendor-neutral wins worth porting: prelude texture uploads + aliasing
  barrier (`host.rs:6899-7040`, `texture.rs:798-921`), `Detached::
  release_tables` (`list.rs:203-210`), pooled indirect-batch UAVs
  (`host.rs:1276-1310`), `from_base` mip clamping fix
  (`descriptor/host.rs:4570-4601`).

## 7900XTX / VItoriaBr / BRVic (port lists)

- 7900XTX (avatarmanz): thin multi-threaded recording (list/thin.rs), async
  submit lane (queue/behind.rs, above-normal priority, depth 64), renderer
  ports 1/2/5 (port.rs, port_descriptors.rs, port_cbv.rs),
  `VICTORY_PORT_CONSTANTS_ORDER` (draw.rs:326-337, ordering-only fix for
  vanishing palms/trees, 2-5 ms cost), `VICTORY_AMBIENT_RT` (ambient.rs
  64x36 radiance cells + SH at 160x90, band-clamped 0.7-1.5x, hardcoded root
  slots), frame-rate unlock patching three sites byte-verified
  (frame_rate.rs:113-143). Measured ~30 GB private RAM + 10.5 GB VRAM for the
  RT goal - over our commit limit.
- VItoriaBr (uiliannn): copy queues with per-lane fences (queue2.rs, sound
  ordering argument), guarded `rep movsb` copies with VEH rewind and a 64 KiB
  blacklist for 2 s (plaincopy.rs), driver-error watchdog via EvtSubscribe on
  nvlddmkm (drvwatch.rs), DYNAMIC 2^18 on 1M heaps, SLOT_VIEWS root SRV at
  slot 252 (shader.rs:37-39), NVIDIA validation fixes (interp reconciliation,
  cubemap grads=2, MIMG a16 bias), anti-TDR per-list fence waits
  (host.rs:6020-6080) that crater throughput - debug mode only.
- BRVic (ka1qux): `forget_heap` fixes a stale-key reuse UAF class
  (memory.rs:891-903), list pool caps/trim (list.rs:238-315, idle waste was
  3.7 GB), snapshot/read-buffer release switches, BC7 rotation fix for modes
  4/5 (bcpack.rs:729-731), external title-profile pattern file, x86-64-v3
  build. Memory growth 25 -> 32 GB in ~10 min acknowledged and unfixed.

## AnyXboxX (A/B source) - pin 37d46867

- i95's first recommendation for NVIDIA (~14 fps in world on a 4070 SUPER).
  Restructured victory fork: Rust crates layer over patched third_party/victory
  (avatarmanz + cool_fox combined at 5c63f8a).
- TUNED env set measured on RX 7900 XTX only (`run/settings.rs:9-13`);
  `windows-nvidia` marked unmeasured (profiles.toml:29).
- `--quality` raises card buffers to 1024 MB - beyond the 512 MB a <=12 GiB
  card gets by default (shadow.rs:189-192); counterproductive on a 3080.
- Launcher resolution option writes `VICTORY_DISPLAY_MODE`, which this base
  ignores in favour of `VICTORY_OUTPUT` (resolution.rs:19,48-61) - inert.
- Smooth Motion toggle writes NVAPI DRS settings that only RTX 40/50 honour
  (smooth_motion.rs:2) - silent no-op on Ampere.
- `VICTORY_RESIDENCY` exists in the runtime but is never set by their launcher
  or profiles - on our 40 GB commit box it is the one switch to add.
- Frame pacing late-wait fast path avoids the 16 ms/frame sleep tax at low fps
  (frame.rs:171-184).
- `VICTORY_LATE_WAITS` vs `VICTORY_LATE_WAIT` are different switches (frame.rs
  vs host.rs) - A/B trap.
- Rust xmem/xgameruntime/xcrdapi crates are solid but shadowed by TomBox DLLs
  in native mode (redirect.rs:79-81).

## victory-nvidia-megafork (ADOPTED as default) - reviewed at c4f166b, pin now 79f36b3

Fork of avatarmanz/VIctory-7900XTX by rorodev6, with trustno1-coder's NVIDIA
work and eight merged community pull requests. Measured by its authors on an
RTX 5070 12 GB / 9800X3D: 6.0 fps before, 21.8 fps after, no device loss.
Every claim below was checked in code.

What it fixes, with evidence:

- **Dropped draws on NVIDIA** (`crates/victory-gpu/src/descriptor/host.rs:
  1463-1478`). `VICTORY_DYNAMIC_SLOTS` was dead whenever the heap was capped
  (`null < PORTABLE_VIEWS`, always on NVIDIA, 1,000,000): it returned the fixed
  2^18. Their play set asks 524,288; the code clamps to `DYNAMIC..=null/2`
  (500,000) and logs `title_in_place`. Their measurement: 1,100-4,800 of
  12,000-16,600 tables a frame refused before, 0-33 after. This was the
  "picture rarely updates, character jumps" defect.
- **Black menus on Series S** (`crates/victory-gpu/src/compose.rs`, whole file,
  244 lines; `queue.rs:1015-1027`). A Series S title presents two planes, game
  and 4K interface; the host showed only the first, so menus, loading screens
  and subtitles were black. One compute pass lays the interface over the game
  into a texture of ours, three-deep descriptor ring (`compose.rs:22-23`),
  linear sampler, straight alpha (`VICTORY_PLANE_PREMULTIPLIED` for the other
  convention). Port of fxceless PR #1189.
- **Faces frozen** (`crates/victory-shader/src/emit/halves.rs`, 148 lines;
  `lower.rs:28-31, 308-315, 2355`; `descriptor/host.rs`; `draw.rs`). The face
  network moves 16-bit values through integer views; they were read as floats
  and came back as zeros on NVIDIA, so no face moved. `read_only_as_halves`
  proves by use-def walk that only a half of a dword load is read, and if so
  the view is bound as `R16_UINT` (`half_views`). Port of fxceless PR #927.
- **Intro video flicker and colour ghosts** (`texture.rs:68-71, 118-130, 809-822`).
  Video picture planes are linear one-level R8 textures written through another
  view of the same pages; the guard cannot stand for their hash, so the copy
  was recorded a list late and the three-frame ring showed earlier frames.
  `guard_view` false for them forces the copy at the call, and
  `VICTORY_VIDEO_HOT_FRAMES` (1,024) keeps caught textures hot instead of 64.
- **Ray tracing that whites out rooms** (`rt_off_hashes.txt`, 17 KB, ~1,034
  `CS_RaytracingResolve` and traced-shadow hashes, applied through
  `VICTORY_SKIP_PIPELINES`; `intersect.rs:62-67, 202`). The structure builder's
  wave64 programs are refused on NVIDIA so every ray missed, and the resolve
  passes turned misses into white haze by view angle. `VICTORY_BVH_MISS=1`
  ends the walk at the root instead: ~10 ms a frame, at the cost of bounced
  light. Screen-probe and visibility traces stay on (skipping those gave
  rainbow glitter).
- **NaN spread** (`lower.rs:103-110, 12200, 12406-12435`). A NaN a shader writes
  is smeared by blur and the temporal upscaler into black blobs; `VICTORY_NAN_SCRUB=1`
  zeroes colours and image stores carrying NaN, and clears the fog volume.
- **Pipeline wait storm** (`pipeline/make.rs:280-345`). A pipeline slower than
  `VICTORY_PIPELINE_WAIT_MS` was waited for again every frame it was in view and
  the picture stopped; `VICTORY_PIPELINE_WAIT_ONCE` (on) waits once, then drops
  the draws. `b5fc030` also completes failed pipeline jobs after a Rust panic.
- **Overbright interiors** (`ambient.rs:116-122`): `VICTORY_AMBIENT_MOST`
  (default 2, was 4) bounds what the title left against the estimate, and
  `VICTORY_AMBIENT_AIR=1.5` bounds fog scatter.
- **Card-side memory compares** (`VICTORY_CARD_BUFFERS_MIN_MB=1`,
  `CARD_BUFFERS_MB=1536`): compares of 1 MiB and up move to the card, copy-back
  27 to 10 ms a frame, 11 to 21.8 fps. Costs card memory the 10 GB card does
  not have at 1536 MiB, so EZBG drops it to 1024.
- **PCIe BAR windows for 16 GB PCs** (`play-nvidia.ps1:104-116`): under 24 GB
  RAM it sets `VICTORY_WINDOWS_BAR_MB=3072`; a 16 GB PC filled the 3 GB and the
  card shared half the RAM, OOM then driver fault. Our 32 GB box keeps 0.
- **Adapter choice** `VICTORY_ADAPTER` (card name part or `#index`), mouse HLE
  device (`12b1d16`), F9 capture (`capture.rs`), `VICTORY_CONSTANT_MARKS`
  (fxceless PR #1216), `VICTORY_TARGET_VARIANTS` (fxceless a35c557393), all off
  by default.
- **Windows 10**: app-local D3D12 Agility SDK via `xtask/src/agility.rs` and
  `apps/victory/src/agility.rs`.

Title hooks (`crates/victory-loader/src/hooks.rs`, 258 lines) are byte patches
gated by the executable's BLAKE3 prefix `b99f876b74d4a77f` and by the exact
bytes they replace: watchdog disarm (30 s tick guard killed slow frames),
forced render scale (own-upscaler min/max, FSR constant and size), and the
own-upscaler selection. Anything else is a no-op.

Risks we keep in view: `VICTORY_THIN=1`/`JOIN_PARTS=8` were ON in their speed set until 79f36b3 (THIN is now 0, see below)
(against the old cool_fox NVIDIA rule) and their own README lists stretched,
jumping bodies as the price; `-Quality` (our `mfq`) trades ~7 fps to fix it.
The 1536 MiB buffer cap is over our card's class. The hooks are pinned to one
build. The tree drops cool_fox's pareto residency and renderer ports 1/5.

### Merged into our version from WASDeKeys/victory-low-end-pc

The megafork predates the commit-OOM fixes, so all three came over:
`commit.rs` (new, `ullAvailPageFile` sampled at most every 32 ms, scarce < 2 GiB,
critical < 1.5 GiB), the staging pool capped at `VICTORY_STAGING_KEPT` (8 blocks,
256 MiB under pressure) instead of inheriting the VRAM spare limit of 4 GiB, and
`ram_idle_for` treating commit scarcity as low memory. Plus the prelude pool
(`PRELUDE_IDLE`, `VICTORY_MAX_PRELUDES`, 64 idle at most) which stops the 126 to
876 prelude growth (~4.4 GB) that OOM'd their run, and our texture-room default
by card budget. Patches: `patches/megafork/0001`, `0002`.

## XSEmu (TOP ONES) - actually the XCL codebase - reviewed

Not a CPU emulator: the title's x64 PE runs natively inside xcl.exe
(`host.rs:192-202`); RDNA2 console shaders are decoded and recompiled to HLSL
then DXIL (`recomp/mod.rs`, tables from AMD ISA XML). UMA is up to 4x4 GiB
windows, three sparse (64 KiB tiles from 64 MiB pools) and one committed
coherent window opened as a D3D12 heap (`uma.rs:186-228`).

- Working titles per code comments: Fortnite, Minecraft, XDefiant. No 2025
  flagship claimed to boot end to end (`recomp/mod.rs:111-115`).
- Wave64 on 32 lanes: mandatory split form exchanging masks/lane values via
  groupshared memory (`recomp/mod.rs:507-514`, `pso.rs:805-835`); remaining
  hazards enumerated at `recomp/mod.rs:1287-1370`, VS/PS upper-lane reads only
  partially resolved (`recomp/mod.rs:1260-1265`) - potential pixel diffs.
- Graphics console-list replay does not exist (compute only, opt-in,
  `console_list.rs:1-13`); GDS, sampler/ROV/SVM quirks, swizzle-mode
  DirectStorage destinations refused (`dstorage.rs:26-31`).
- Heap-open assumption `<=4095 MiB` regions measured on RX 9070 only
  (`uma.rs:11-14`) - unverified on NVIDIA drivers.
- 10 GB VRAM: tile-pool thrash when the title commits near console budget;
  coherent window fully resident, 17 GB commit gate (`uma.rs:794-806`) - on
  our 40 GB commit box that gate is the binding constraint.
- Sync hygiene: GPU waits bounded 2 s with watchdog + CPU release
  (`list_x.rs:58-147`); hot-path `Mutex::lock().unwrap()` panics rather than
  recovering (`list_x.rs:157`); implicit lock order across uma/sparse/memmap.
- Reusable for EZBG: RDNA2 recompiler and `memmap` record are the two most
  portable pieces; the whole loader/TLS/EH/VFS stack is title-agnostic.
- ~190 XCL_* switches; CLI run/inspect/shaders/warm-up/minidump
  (`main.rs:227-265`). GPL-2.0-only.
## TuxBox - PENDING
## XCL / xcl-theaustinayers / Xbox2Windows - PENDING
## Neptune-GDeflate - PENDING
## VI-BR-PORT / PAG6Port - PENDING
## flamingo (realblastex vs havefun) - PENDING
## victory-low-end-pc (WASDeKeys, 494e574 "lower defaults to fix 0x8007000E
commit OOM") - PENDING, directly targets our commit limit
## VIctory / DexNom / fxceless upstreams - PENDING (delta review vs cool_fox)

## Machine fixes applied by EZBG so far

- TdrLevel=3, TdrDelay=60, TdrDdiDelay=60 (registry, needs reboot).
- D: pagefile 32 GiB initial / 64 GiB max (was 16/32); C: keeps 8 GiB fixed.
- Power plan High performance; LongPathsEnabled=1.
- Defender service is disabled on this machine (tamper protection or tweaked
  image, sc start fails 1058/0x800106ba); exclusions cannot be set while it is
  off - runs are unaffected, doctor notes it instead of failing.
- Commit limit observed 39.9 GiB before the pagefile change; 26.5 GiB was in
  use by dev sessions during the first doctor run.

## victory-nvidia-megafork 79f36b3 (2026-11-26 22:49 +0100) - reviewed 2026-11-27

One commit on top of c4f166b, "Disable deferred list recording by default on
NVIDIA". It touches `README.md`, `scripts/play-nvidia.ps1` and `scripts/play.ps1`
only; no Rust file changed, so a c4f166b build is the same runtime.

- `play-nvidia.ps1:38-39` and `play.ps1:20-21`: `VICTORY_THIN='0'` in both
  launchers (was `'1'` in the speed set). Reason in the script: deferred list
  recording can wash out the whole 3D scene on NVIDIA (7900XTX fork issues #112
  and #62). `JOIN_PARTS=8` and `UPLOAD_AHEAD=1` stay on.
- README: the 18-22 fps figure was measured with THIN=1; compare with
  `-More @{VICTORY_THIN='1'}`. New troubleshooting row: white 3D scene with a
  visible HUD/minimap -> THIN=0, diagnostics build.
- `queue/behind.rs:646`: THIN also turns on asynchronous submission
  (`crate::list::thin::wanted()`), which is the path the old cool_fox NVIDIA rule
  kept off. THIN=0 brings the megafork back in line with that rule.

EZBG: pin moved to 79f36b3; `mf` now matches the upstream launcher exactly
(THIN=0, plus `UPLOAD_AHEAD=1`, `WIDE_BACK=1`, `TITLE_PRIORITIES=0`, which `mf`
had missed); the old speed set is kept as `mffast` for A/B.

Facts checked in the megafork source while wiring EZBG to it:

- No `VICTORY_OUTPUT` and no frame limiter (`VICTORY_FRAME_INTERVAL_MS`) exist
  in this tree. Output size comes from the console model (`--console series-s`
  = 1080p, series-x = 2160p); sharpness is `VICTORY_RENDER_SCALE` only
  (`play-nvidia.ps1` `-Resolution` divides by the output height).
  `VICTORY_PORT_CBV` / `VICTORY_PORT_CONSTANTS` do not exist here either.
- `--console` takes `series-x` / `series-s` (`apps/victory/src/main.rs:144-169`,
  clap ValueEnum). Anything else exits before the title starts.
- Logs go to stderr through tracing-subscriber with ANSI colour
  (`victory-core/src/logging.rs:30-32`); parsers must strip escape codes.
- The frame report is logged every 5 s at info under `victory_gpu::host`
  (`host.rs:8761`, `8849-8856`): fps, ms, CPU preparing ms (copies, textures),
  GPU ms, copy-back, draws/frame, dropped draws without a host pipeline,
  pipelines being made, indirect. The window caption is updated every second
  with `VIctory <fps> fps <ms> ms/frame <draws> draws/frame` (`host.rs:8907`).
- `crashes.log` is written to `<data>/<TITLE ID>/crashes.log`
  (`apps/victory/src/run.rs:101,176`), not to `<data>/victory`.
- `translate --pipelines` (`translate.rs:236-364`) makes a host pipeline per
  shader with a stub pixel shader only to fill the driver cache, and prints its
  summary only at the end; `warm --used` (`main.rs:109-130`) is the targeted
  form once a run with `VICTORY_PIPELINE_BOOK=1` exists.

## EZBG self-review, 2026-11-27 (line by line, all fixed in 0.2.0)

Launch-breaking:

- `play` passed `--console x` (`Evidence.ps1` Invoke-Run): the runtime only
  accepts `series-x`/`series-s`, so no run could start. The forced Series S for
  `mf*` was also never passed down (`$Console` set in Invoke-Play, not given to
  Invoke-Run).
- HUD launch: `Start-Process -ArgumentList @(...)` does not quote, and the HUD
  path contains spaces (`MY OWN PROJECT`), so the HUD never started from `play`.
- Sampler thread job declared `param($file, $pid)`: `$PID` is read-only, so
  `samples.csv` was never written.
- `prepare` and `warm` looked for a release exe; the megafork needs the diag
  build, so both failed with "no build".
- `Get-Gpu` accepted 6 fields and read the 7th (StrictMode error on a short
  nvidia-smi line).

Wrong data:

- `[math]::Min(1, [math]::Max(0, $x))` with an integer first argument picks the
  integer overload: 0.5 becomes 0, 0.58 becomes 1. Every gauge in `status` and
  every HUD bar was empty or full, and the HUD frame-time strip was flat.
- `-Output` and `-Fps` were applied to the megafork, which has neither switch.
- fps "p90" was the 90th percentile of fps (the fast frames); the low figure is
  now p10. Loading-screen reports (fps < 0.5) no longer skew CPU/GPU medians.
- Base profiles logged at `warn`, which hides the info-level frame report: the
  HUD and receipts had no fps outside `mf`. Now `warn,victory_gpu::host=info`.
- `hang` verdict matched any line with "timeout"; tightened to DXGI hang text.
- Warnings were matched as `' WARN '`, which the ANSI-coloured log never has.
- Crash log path was `data\victory\crashes.log` (wrong folder; also a one-argument
  `Join-Path` that throws).
- `Get-KnownBuild` returned the newest build even after the pin moved; it now
  prefers the build of the pin and warns otherwise.

Robustness and UX:

- `Invoke-Tool` buffered all output until exit (long steps looked frozen; a
  killed step logged nothing). It now streams line by line.
- HUD: four meters were drawn at the same x (`$mx -= 0`); fonts and brushes were
  created on every repaint (GDI leak at 7.7 repaints a second); `Get-Counter` and
  `nvidia-smi` ran on the UI thread (about a second of freeze each tick); "no
  frames" stuck once set; GPU at 96 % showed red. Rewritten: caption fps every
  second, CPU/GPU bottleneck bar, dropped/compiling counters, session median and
  low, corner switch (F9), `hud.csv`, persistent `nvidia-smi -lms 1000`,
  `GetPerformanceInfo` for commit.
- `clean -All` ignored `-All` (only `-Clean` worked) and deleted without asking.
- Source and toolkit messages still said `forge`; a hard-coded user path in the
  build; `$channel` unset under StrictMode when a repo has no
  `rust-toolchain.toml`; `requires_diag`/`skip_list` read directly on sources
  that lack them (StrictMode error for every non-megafork source).
- Single-run lists (`Get-RunDirs 1`) crashed on `.Count`.
- `ezbg fix -Pagefile` reported OK on a BitLocker-encrypted D:, where Windows
  silently skips the pagefile; `doctor` now checks the pagefile is live and names
  BitLocker as the cause.
## First launch on this PC, 2026-11-27 (run 20261127-021024-mf)

megafork c4f166b diag + EZBG patches, profile `mf`, Series S, render scale 0.5,
launched with `-Force` (commit gate failing: D: pagefile not active yet).

- End to end works: preflight, launch with `--console series-s`, HUD, sampler,
  title boot, menus, world load, the opening cutscene rendered with correct
  lighting, hair, skin and faces (textures arrive late while D: is busy).
- Load: about 2.5 min on menus/loading at a capped 30 fps with 1-20 draws, then a
  480-pipeline compile storm (0.2 fps, 866 draws dropped) on the first world
  frames, then 1,700-4,900 draws a frame at 1-9 fps.
- Memory is the wall: game private bytes 3.8 -> 21.3 GB, commit 39.9 of 39.9 GB,
  VRAM 9,680 of 10,240 MiB, paging up to 12,800 pages/s, then `0x8007000E` on
  upload/shared buffers and texture blocks, DirectStorage reads failing with
  "insufficient system resources", and exit 0xC0000409 at 9.3 min.
- The GPU sat at 99 % while the runtime's "waiting for GPU" time read 0.0:
  with `RELAY=2` the submitting thread never waits, so the frame report's GPU
  figure cannot show a GPU limit. EZBG now calls GPU-bound from utilisation.
- 208 warnings "texture picked by index changed after its upload ... uploaded
  again": re-uploads, a cost worth measuring once memory is not the limit.

Next run after D: is decrypted and the 64 GB pagefile is live (limit ~72 GB):
same profile first for a clean baseline, then `VICTORY_CARD_BUFFERS_MB=512`
to take VRAM below 9 GB.

## Frame-rate unlock ported into our megafork build (patch 0003), 2026-11-27

Source: a friend's audit (their Unified fork measured 60 fps / 16.7 ms in menus,
40 fps / 24.9 ms after, `3 of 3 reads patched`). The code is the same
`frame_rate.rs` (336 lines) found in cool_fox, Belobug, 7900XTX, Vice-Tay,
BRVIctory and AnyXboxX's vendored tree; only the megafork lacks it.

- `frame_rate.rs:1-40`: the title's 30 is its graphics setting (+0x210). Two
  functions turn it into a frame time (+0x98f84ac), which sets the frame
  interval (`SetFrameIntervalX`) and the title's own QPC limiter; the
  simulation's shortest step is `1 / rate` from +0x2241fd0, so faster frames
  alone would run the game at double speed. All three reads are patched
  (`mov eax, rate ; nop`, and `mov eax, rate ; jmp` for the step).
- Each site's bytes (56, 58, 25) are compared before writing; checked against
  this PC's exe on disk through the PE section table: all three MATCH.
- No overlap with the megafork's own title hooks (+0x2215c27, +0x23cf683,
  +0x7e9426, +0x28f1e7e, +0x28f1e87, +0x6300ba8).
- megafork `frame.rs` is a strict subset of cool_fox's (diff: +127 -4, all
  additions: the `VICTORY_FRAME_INTERVAL_MS` override, zero-interval no-wait,
  `VICTORY_TIMER_LOG` pacing bands), so the file is taken whole.
- `cargo test -p victory-loader frame_rate`: 4/4 pass, including the one that
  writes the sites into executable memory and calls the patched step (60.0).

EZBG: `-Fps <n>` now sets `VICTORY_FRAME_INTERVAL_MS` on the megafork too, and
warns when the installed build predates patch 0003. Also fixed: `sync` now runs
`git clean -fd` after the reset, since files a patch created survived the reset
and made that patch refuse to apply on the next build.

### 60 fps test, run 20261127-023752-mf

`frame rate: our clock 16.667 ms; the title's rate 60 (3 of 3 reads of its
setting patched)`; the title then sets `interval=16.667ms title=16.667ms` (was
33.333). Menus and the loading art held 60.0 fps (16 of 20 reports at 55+,
median 60). One report at 32.5 on a screen change. The run still ended in
out-of-memory after 2 min: the world streams in behind the menus, and
`memory allocation of 2755037 bytes failed` plus DirectStorage os error 1450
under the 40 GB commit limit. EZBG's verdict now recognises both.

The GPU's 3D engine ran at 90 % (148 W, P0) for the game process with 1-10
draws a frame, at 30 fps too: compute work the draw counter does not count.
To be traced with the diag build's frame timeline once memory allows.

Warming: the runtime already keeps a pipeline library (`host-pipelines.bin`,
111 MB after two runs). `warm --used` needs the pipeline book
(`known-pipelines.bin`, `VICTORY_PIPELINE_BOOK=1`), which `mf` never set; it
does now, and `play` warms from it before launching.
## foxhound (readmet3xt-lab/foxhound @ 02fc18a, 723 commits) and Neptune-GDeflate - reviewed 2026-11-27

foxhound: "VIctory fork tuned for NVIDIA RTX", cool_fox lineage. Neptune-GDeflate
(dudegio, e74c007): GDeflate DirectStorage bridge plus DLSS through OptiScaler.

### VICTORY_LEAVE_OUT (foxhound `crates/victory-gpu/src/pipeline/make.rs:44-80`)

- A list of 16-digit shader hashes; any pipeline holding one is never queued,
  made or run, in every build (`ready()` returns None and counts it,
  make.rs:270-290; `now()` and `early()` skip it). Also skips the ~1,000
  `CS_RaytracingResolve` and `CS_ScreenProbes_ActivateRays` by name when the
  structure builder is off.
- `scripts/play-foxhound.ps1`: `VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'`:
  - `02384a60fda6f2d0` `CS_DefragHeap_ComputeRelocations`, the decal heap's
    defragmentation. Its 32-lane translation makes waves meet by spinning:
    11.85 ms of GPU a frame in the first gameplay area (their timing run of
    2026-11-26; 5.6 ms in the launcher note). Price: the decal heap is not
    compacted (decals may stop appearing late in a long session; not seen
    reported).
  - `731a39171b568298` heat haze: smeared blocks, and wrong motion vectors
    inside silhouettes (their dlss.md, Limits).
- No port needed: megafork's `VICTORY_SKIP_PIPELINES` (`pipeline.rs:488-525`,
  diag builds, which we always run) matches pipelines by the same shader
  hashes, compute included. Adopted: `toolkit.json` `leave_out`, appended to the
  skip list on every `mf*` profile (`-NoLeaveOut` keeps them). Likely related:
  the 90 % GPU 3D-engine load on menus with 1-10 draws (a spinning compute
  pass is exactly that shape); to confirm on the next run.

### DLSS, two routes

1. Neptune (`crates/victory-hle/src/modules/fidelityfx.rs`, 430 lines, read in
   full): with `VICTORY_FSR_DLL=<pc amd_fidelityfx_upscaler_dx12.dll>` the title's
   `amd_fidelityfx_*_xbox.dll` are not mapped; the five FidelityFX API exports
   forward to the PC DLL with the console device, command list and textures
   swapped for host ones for the call and restored after (`Patches` drop).
   OptiScaler (third-party, loaded as `dxgi.dll` beside a copy of the exe,
   play.ps1 `Initialize-Opti`) then turns the PC FSR calls into DLSS.
2. foxhound native (`streamline.rs` 1,884 + `streamline/abi.rs` 679 +
   `streamline/plan.rs` 515 + `fidelityfx.rs` 508 + `native_1440p.rs` 214 +
   `external.rs` 51; `docs/dlss.md` 303, read in full): NVIDIA Streamline loaded
   at run time from the user's SDK folder (Authenticode checked); the title's
   upscale `ffxDispatch` (type 0x10001) is replaced in place by
   `slEvaluateFeature` with the same colour, depth, motion vectors, exposure and
   reactive mask; jitter, MV scale and camera planes taken from the dispatch;
   `VICTORY_DLSS_MODE`, `VICTORY_DLSS_PRESET`. Frame generation (RTX 40+) on our
   present. On Series X it patches the renderer choice to the FidelityFX path
   (DexNom's `prepare_fsr_4k`).

Fit for our build:

- The megafork forces the title's own upscaler on Series S
  (`hooks.rs` OWN_UPSCALER: NOPs the `cmovne` that picks FSR). Both DLSS routes
  hook the FSR path, so `VICTORY_OWN_UPSCALER` would have to go off and the FSR
  path be proven on NVIDIA in this tree first.
- The megafork has neither `fidelityfx.rs` nor `external.rs`/`list::external`.
  foxhound's Streamline is wired into 14 places of its `host.rs` (device,
  queue proxy, swap-chain factory, present), 3 of `draw.rs`, and uses
  `crate::host` x11, `crate::resource` x6: a different `host.rs` lineage from
  the megafork's. A port is several thousand lines into the hottest file, and
  needs the NVIDIA Streamline SDK (NVIDIA RTX SDK licence: the user downloads
  it; it cannot ship with EZBG).
- RTX 3080: DLSS Super Resolution yes, frame generation no (RTX 40+).
- Gain: picture quality at the same render size, or the same quality at a
  lower one (DLSS Performance ~ our 0.5 scale). Not a frame-rate fix while the
  run is memory- and compute-bound.

Recommendation: keep LEAVE_OUT (done). For DLSS, do not port into the megafork
now; add foxhound as an EZBG source after the memory fix and A/B it against
`mf` (EZBG already builds and runs several sources side by side). Also worth an
A/B from foxhound's launcher: `VICTORY_EARLY_DEPTH=1` (console early depth test
kept), `VICTORY_PIPELINE_WAIT_SHARED` (one wait budget per frame, not per
thread: 2.5 s waits in runs 34-49).
### Run 20261127-025253-mf: the title's watchdog, not the runtime, ended it

Apps closed first (commit 14.0 GB idle, 26 GB free). With the pipeline library
from the earlier runs the world load had 0 dropped draws and nothing compiling
(run 1: 866 dropped, 480 being made at the same point). In the world: 8.8 fps
at 2,332 draws, then VRAM reached 10,016 of 10,240 MiB and commit 38.8 GB, and
frames went to 8.3 s and 24.9 s. Then `unhandled exception 0xc0000005 at
+0x23cf683 (write 0x0)`, stack `+0x23cf683 <- +0x2215c35 <- +0x2215eca`: the
title's watchdog (no main-loop tick for ~30 s) and its deliberate fault.

The megafork disarms exactly these two sites (`crates/victory-loader/src/hooks.rs`
WATCHDOG, +0x2215c27 and +0x23cf683), but only with `VICTORY_NO_WATCHDOG` set
(`windows.rs:88`), which neither its launcher nor our `mf` set. `mf` sets it
now. The HUD's CRASH chip and the verdict `crash` were right.

Window title: patch 0004 now also sets `VICTORY_CAPTION` when the title makes
its top-level window (`crates/victory-hle/src/modules/lifecycle.rs`, `brand`),
so "Americas" no longer shows for the first seconds.

## Wave-map readback and renderer optimizations (2026-11-27)

Fetched the current `main` refs for this comparison. Megafork was at the EZBG
pin `79f36b3`, Avatar Mans's 7900XTX fork at `014d52d`, and Hyphen's fxceless
fork at `1f5d17a`. The scope was the four paths below in the patched runtime,
the launcher profile and existing run receipts.

- **Ocean readback is active.** Geckomacabre wrote the original fix
  (`vx-layer` `eee5667d`). `cxy0072019-sketch` ported it with allocation
  lifetime checks and Hyphen (`fxceless`) merged it in [PR #999][wave-pr].
  The 7900XTX port (`23925a4`) is in the megafork pin. `texback.rs:29-58`
  enables four size/format pairs by default. `draw.rs:4305` marks shader
  writes, `host.rs:6580-6603` records the GPU copy at list close, and
  `texback.rs:232-267,277-341` maps the finished copy and retiles it into
  title memory. The megafork's `2d1dc38` puts the tiling and write on a
  separate thread by default (`VICTORY_TEXBACK_ASYNC=1`).
- **Observed on the RTX 3080.** `20261127-025253-mf/raw/stderr.log` lines
  10984 and 13994 report completed writes of 349,952 bytes. During one
  reporting window (line 13666) the writer averaged 3.1 writes per frame,
  39.61 ms waiting for mapping locks and 0.73 ms tiling and writing per
  frame. These are writer-thread totals per frame. The gameplay acceptance
  check is still open: keep the boat afloat after handoff, advance from
  **Follow the plane** to **Collect the package**, and check the seaplane
  landing separately.
- **Missing follow-up for remapped textures.** The pinned
  `host.rs:6580-6589` deduplicates by resource owner even when its existing
  ticket has been invalidated. A second write in the same list after its
  allocation changes keeps the stale target, and `texback.rs:144-147` drops
  the copy. Hyphen's tree has [spk's `86d446b`][wave-ticket], which renews the
  target on the next write and includes a test that checks one GPU copy is
  recorded at close. This is a targeted correctness candidate. Existing
  EZBG runs do not establish that this sequence occurred in gameplay.
- **Selective texture and descriptor work is active.** The inherited code
  mirrors shader-referenced entries for ordinary tables (`draw.rs:3156-3175,
  3262-3267`). The draw takes directly refreshed textures out of the separate
  indexed-texture queue (`descriptor/host.rs:2372-2414`), and the runtime
  skips identical texture uploads (`8d79927`) and reuses ready table entries
  (`a1bdba4`). Fresh tables still mirror the required span for dynamically
  indexed arrays (`draw.rs:3419-3428`). This verifies selective work in `mf`.
  The claimed speedup of that change alone remains unverified on EZBG.
- **Dedicated submission preparation exists and is off in `mf`.** Avatar
  Mans's `b8b30d1` adapts the idea from Hyphen's `f85101b6`.
  `queue/behind.rs:635-685` starts the lane on `VICTORY_ASYNC_SUBMIT=1` or
  `VICTORY_THIN=1`, subject to relay and list-cut prerequisites. Standard `mf`
  sets `THIN=0` and leaves `ASYNC_SUBMIT` unset. `RELAY=2` is a separate path.
  The only `host::joins()` caller is the lane (`queue/behind.rs:461-490`), so
  `JOIN_PARTS=8` is inert in standard `mf`.
- **Parallel list translation exists and is off in `mf`.** Avatar Mans's
  `3a99ee6` records call arguments in batches and translates separate lists
  concurrently (`list/thin.rs:40-59,98-159,231-261,302-327`). It uses eight
  workers by default when enabled. `mffast` enables both this path and the
  submission lane. `79f36b3` turned thin recording off by default on NVIDIA
  due to the white 3D scene regression. After the stable baseline, a
  submission-only A/B (`ASYNC_SUBMIT=1`, `THIN=0`, `JOIN_PARTS=1`) can isolate
  the lane. Check the startup log for lane activation, then compare frame
  times, visibility, faces and video on the same route. The reported 46 ms
  is about 22 FPS and is an upstream figure.

[wave-pr]: https://github.com/fxceless/victory-fork/pull/999
[wave-ticket]: https://github.com/fxceless/victory-fork/commit/86d446b74fbd0aa74780ec4bb5020435172d8cab

## D: pagefile, resolved 2026-11-27

Decryption ended ("Fully Decrypted", BitLocker Version None; started 01:46, done
before 12:18). The restart at 12:19 still came up with C: only and no event at all,
though the setting (`D:\pagefile.sys 32768 65536`) was right and D: reported
BitLocker off: most likely BitLocker removed its metadata lazily, after the
session manager had set up pagefiles on that boot (no completion event exists to
prove the timing). `NtCreatePagingFile('\??\D:\pagefile.sys', 32 GiB, 64 GiB)`
from an elevated process returned STATUS_SUCCESS and the commit limit went from
39.9 to 71.9 GB at once. `ezbg doctor`: commit 58.3 GiB free of 71.9, pagefile ok.

BitLocker's management log shows the volume was set up in November 2025 (event
810 entries of 2025-11-21/24), a year before any of the agent sessions: earlier
agents did not cause it, they did not check for it.

EZBG: `ezbg fix -Pagefile` now adds the pagefile live through
`NtCreatePagingFile` (`lib\Hardware.ps1` `Add-PagefileNow`) when it is set but not
active, and refuses with the decrypt hint while the drive is still encrypted.
## Baseline run 20261127-122648-mf (pagefile live) and what followed

`mf -Fps 60`, warm built 1,898 pipelines in 126 s before launch (7 without a
host pipeline). Scene-only: median 11.3 fps, p10 4.7, best 24.4, 97 % of
reports under 20; frame 88 ms median (prep 41.6, game code ~47); GPU 99 %,
CPU 41 % of 16 threads (33 busy threads, top 69 % of a core: not CPU-bound).
VRAM peak 10,025 MiB: Windows cut the budget from 8,894 to 8,253 MB while
8,874 was in use, 6.9 GB of shared (system) memory in use by the card,
"a texture already on the card is brought up to date although the card has no
room for new ones". Commit peak 42.1 of 71.9 GB (solved). The game ignores
WM_CLOSE: ended with Stop-Process (exit 0xFFFFFFFF).

Drops by reason (diag "dropped N/frame without a host pipeline"), summed over
2,960 lines: structure builder stages 40,290.5, the skip lists 10,622.8,
"being made" 175.5, nothing else: no shader the title needs is refused away.

Visual faults seen: hard-edged lit squares on a grid (jacket, hair, a guard's
arm), a flat red-brown haze in the corridor. Reading: the title lights with
screen probes (tiles that trace rays); with the builder off every ray misses
(`VICTORY_BVH_MISS=1`), so each tile takes a wrong value. foxhound leaves
`CS_ScreenProbes_ActivateRays` out by name while the builder is off
(pipeline/make.rs left_out). shaders.rpf: one container named
`indirect_diffuse_lighting:CS_ScreenProbes_ActivateRays_d60186e6_Wrapped`
(offset 0xc276f2c), 32 `CS_ScreenProbes` names, 1,004 `CS_RaytracingResolve`.
The megafork skip list needs runtime hashes, so patch 0005 adds
`VICTORY_SKIP_NAMED` (match in the shader's console container bytes).

The 13 "placed unordered texture view not mirrored" warnings are the same
shortcut in foxhound (renamed "placed texture view not mirrored"): not the
difference between them.

Codex notes checked against the megafork: Gecko's wave-map read-back is in
(commit 23925a4, fxceless PR 999 / Geckomacabre, texback.rs, on by default);
avatarmanz's work is in (79fac1a, 33 PRs of VIctory-7900XTX merged); his
"parallel command translation" is `VICTORY_THIN=1`, off on NVIDIA (whiteout).

`mf` card buffers now follow Get-AutoTuning: 512 MiB on 8-12 GB cards (was
1024 pinned).
### A/B run 20261127-124339-mf: card buffers 512 + VICTORY_SKIP_NAMED=CS_ScreenProbes_ActivateRays

- Screen-probe ray activation skipped: the hard-edged lit squares on the jacket
  and hair are gone (screenshots), but rooms go fully dark: the pass is the
  title's indirect light. Not a default; kept as an option.
- Card buffers 512: prep 40 -> 64-77 ms and session median 11 -> 4 fps in the
  same room, VRAM still 9.7 of 10 GB (budget 8,650, 9,335 used, 6.1 GB shared).
  Memory compares went back to the CPU. Reverted to 1024.
- Drops in this run: structure builder 13,512, skip lists 1,300: nothing new.

Fork sweep (docs\FORK-SWEEP-2026-11-27.md, Haiku): none of these is in the megafork
(subjects searched in its log, switches searched in our source):
Marvisak e04c078 constant table after instructions ("GBs of NVIDIA video memory",
the reasoning is about vkd3d-proton/NVIDIA Vulkan; to check for native D3D12);
victory-fork 0e006f0 VICTORY_MASKED_PATCH / MESH_LAUNCH (card wait 21 -> 2 ms,
frame -10..15 ms on their runs); foxhound 41b4a05 VICTORY_EARLY_DEPTH;
victory-fork 83a5593 copy_mapped fallback under no_wait (half-updated textures);
cool_fox 27b76de VICTORY_AMBIENT_MARCH (haze held to the room's light);
victory-nvidia-8gb e94e414 minimum indirect light with rays off (441 lines, from
Belobug ambient.rs); victory-scarlett 183ac80 VICTORY_PROBE_RAYS +
VICTORY_PLANE_NOW ("material-class plane current for tiling", 652 lines, 18 files).
### The blocky lighting, fixed: VICTORY_AMBIENT_MOST=1 (run 20261127-124957-mf)

The megafork's own `crates/victory-gpu/src/ambient.rs` header names the fault:
with the builder off, the screen probes' temporal resolve
(`CS_ScreenProbes_TemporalResolve_*`) leaves "in blocks of the picture's tiles,
what the probes' memory held"; the stand-in then raises the light to an
estimate and bounds the title's value by `most()` times it
(`VICTORY_AMBIENT_MOST`, 4 unset, 2 in upstream's launcher; ambient.rs:115-125,
passed to the pass as word 9). At 2 a stale tile up to twice the estimate passed:
the hard-edged lit squares. At 1 (with `VICTORY_AMBIENT=0.8` as the floor) every
tile sits between 0.8 and 1.0 of the smooth estimate. Screenshot of the same room:
squares gone on jacket and hair, the room still lit (unlike skipping
`CS_ScreenProbes_ActivateRays`, which went dark). 10-11 fps there, prep 37 ms.
`mf` now sets `VICTORY_AMBIENT_MOST=1`.

victory-scarlett 183ac80 was read for this and is NOT the fix: its
`VICTORY_PROBE_RAYS` is what the megafork's `VICTORY_BVH_MISS` already does
(every ray answered as missing), and `VICTORY_PLANE_NOW` (code from an earlier
commit) is for purple patches / streaks / shiny skin.
### Traced shadows run, rejected (run 20261127-125629-mf)

Test: let the 34 traced-shadow passes from `scripts/rt_off_hashes.txt` run, keeping
only the two leave-out hashes in `VICTORY_SKIP_PIPELINES` and skipping
`CS_RaytracingResolve` by name (patch 0005). Result in the same room: 4.9 fps median
(p10 4.3) against 10-11 with the full skip list; GPU 100 %; rooms darker, characters
drawn as black silhouettes, and the lit blocks on the right-hand woman stayed. With
the RT structure builder off those passes trace against nothing useful, so they cost
GPU time and return "fully shadowed". Verdict: keep the original rt_off list; real
shadows need the builder (or a screen-space stand-in), not these passes.

### HUD not on screen while running (same run)

The HUD process ran and wrote hud.csv (129 rows), but no overlay was visible. Cause
found in `hud/hud.ps1` Get-Anchor: it held the first game window it found and never
looked again while that handle existed; if that window was later hidden or replaced,
the HUD stayed hidden for the whole run. Fixed: when the held window is unusable it
re-scans (at most once a second), and anchor changes plus F10 presses are written to
`<run>\hud.log`, so a future case shows which it was.

## foxhound 454ffea (history squashed by the author) - reviewed 2026-11-27

The author replaced the 723-commit history with one commit, "the layer as of
2026-11-27" (454ffea); our reviewed 02fc18a is no longer on GitHub (the local clone
in Work\latest keeps it). Code diff 02fc18a -> 454ffea read line by line (20 files,
+825/-66; README/docs skipped):

- Renames only ("Grand Theft Auto VI" -> "the game") in comments: compose.rs, files.rs,
  lifecycle.rs, xmem.rs, frame_rate.rs, run.rs, native_1440p.rs.
- Tools only: `victory shaders` gains VICTORY_SHADER_ONLY / VICTORY_SHADER_SAVE;
  replay gains VICTORY_HOST_WAVE / HOST_RDNA, VICTORY_REPLAY_VENDOR / KEEP / LEAN /
  STEPS (replaying a capture on another vendor's card). Not used in a run.
- draw.rs: reflections stand-in now on for the alpha layer by default
  (VICTORY_AMBIENT_SPECULAR_ALPHA=0 turns it off) - glass in a dark room no longer
  mirrors the bright sky; and when the miss program's own slots have no depth (opening
  cutscenes) the picture's depth is searched in the frame's table (offsets 0..1600, step
  8; D32S8 first, then D32). Bounded, read-only.
- dstorage.rs: unpack workers below normal priority (VICTORY_DSTORAGE_PRIORITY,
  default -1; VICTORY_DSTORAGE_WORKERS) so frame threads are not starved while a scene
  streams in.
- play-foxhound.ps1: VICTORY_HELPER_PRIORITY=1 added to the set; the launcher now
  translates shaders and warms pipelines before each start with the run's own switches
  ("translations made with other switches are not found by the run") and
  VICTORY_HOST_WAVE=32 on NVIDIA.
- Shader translator (NVIDIA water fixes, all from captures on an RTX 4070 SUPER):
  - VICTORY_LOOPS_WAVE (default on for wave64 compute on a 32-lane host): branches that
    close or leave a loop are taken per host wave, so cross-lane code after the loop sees
    the whole wave. Fixes CS_TransmissionVolumetrics_GenerateTiles: dark rectangles on
    water beside lit objects. Only used if the retranslation needs no wider wave.
  - VICTORY_LDS_FIRST_INIT (default on): a group's shared-memory set-up done by thread 0
    under v_cmpx runs even when that lane is off. Fixes dark slabs along the horizon and
    beside rocks/plants/hulls (71 of 124 such tiles wrote nothing). Pattern-matched
    narrowly (v_cmpx_eq_u32 vs the thread id, constant address and data).
  - ir.rs: a wave64 skip around a loop that never ends with no lane left is kept (a 20,000
    state search). Fixes flickering dark water tiles (59 of 3,364 per frame).
  Verdict: safe, every path has an off switch. Adopted: EZBG source `foxhound` pinned at
  454ffea, profile `fh` = play-foxhound.ps1 -SeriesS -Dlss off; `ezbg prepare foxhound`
  translates under the fh switches; warm sets VICTORY_HOST_WAVE=32.

## foxhound vs megafork on the 3080 (2026-11-27, start save, same room)

Settled fps (HUD 1 s samples with >= 3,000 draws and >= 5 fps):
foxhound fh THIN=1 14 (p10 12), 8.2 GB; THIN=0 12-14 (p10 7-9), 7.7-7.8 GB;
megafork mf 10-11 (p10 5-6), 9.5-10 GB with up to 6.9 GB spilled to shared memory.
foxhound is at least as fast and uses about 2 GB less VRAM; it also has the NVIDIA
water fixes. New default for play: foxhound `fh`, now with THIN=0 (THIN=1 leaves
people's head skin undrawn on this card: eyes and teeth float under the cap; the
same symptom the base profile notes for the async paths). `fhfast` keeps THIN=1.
- 60 fps menus: foxhound's frame_rate.rs is the code our megafork patch 0003 was
  ported from; VICTORY_FRAME_INTERVAL_MS=16.667 is now in mf and fh (60.0 measured).
- Reflections stand-in (VICTORY_AMBIENT_SPECULAR=1) costs about 1-2 fps and is
  needed: off, eyes and glass mirror the bright sky (glow white).
- Still open: white frost/speckle patches on floors and counters (not the
  reflections stand-in); bright window bloom. Next: a diagnostics-build run to name
  the 302 draws dropped with no pipeline being made (on megafork these were
  ray-tracing builder stages) and to find the pass behind the frost.
- Pipeline book + warm: first run of a build dropped 5,845 draws while compiling;
  the next, warmed, 174 at load. NVIDIA shader cache set to Unlimited by the user.

## Where the frame goes: foxhound diag timeline (run 20261127-140733-fh, 180 s, 4 frames)

`VICTORY_TIMELINE=120+180,4,<file>` on the diag build (foxhound-454ffea-diag, start
save, the room). Frames about 120 ms in the diag build. The chain each present came
out of, averaged by cause:

| cause | ms / frame |
|---|---|
| recording: inside our list calls (translating the title's command lists, on title threads) | 22.2 |
| a long list call (single calls of 50 us or more) | 19.1 |
| the title's XMemMapPhysicalPages (one 74 ms spike in 4 frames) | 12.6 |
| a copy's refresh (title memory re-copied for the card) | 6.1 |
| closing a host list | 5.5 |
| submit: the lists' steps | 4.6 |
| recording: between list calls (the title's own code) | 4.1 |
| the card running submissions | 0.4 |

**The game is CPU-bound in the runtime's list translation; the card is 0.4 ms of the
critical path.** That is why 480p changed nothing and why the HUD's old GPU-bound
verdict (GPU util >= 90 %) was wrong (fixed: GPU-bound only when the CPU waits).

Long list calls by site (dbghelp on the diag PDB), CPU ms a frame over all threads:
`list::execute_indirect` ~115 (list.rs:1977; per call: argument copy refresh, clamp
pass, batch/window), `list::state::dispatch` ~58, `dispatch_mesh` ~18, `draw` ~5.

victory-fork 9a9091d (fxceless) was read for this: its status reports ~11 fps on an
i7-14700KF + RTX 4070, limited by "the thread that prepares submissions" too; its ray
tracing runs at 0.2-3 fps. Its masked patch / mesh launch cut *card waits*, which are
~0 here. Not a shortcut. Every fork is CPU-bound in list translation; foxhound on the
5800X (12-14) is at the front. 25 fps needs optimization inside the runtime:
next is the sampling profiler (`VICTORY_PROFILE=<from>,<to>,<ms>,<file>`) to rank the
functions inside execute_indirect/dispatch, then patches for the top ones; and the
THIN=1 face bug (deferred recording moves this work off the title threads: +2 fps
measured, but head skin is not drawn on NVIDIA).

## Sampling profile (run 20261127-142020-fh, diag, 120-240 s, every 5 ms)

`VICTORY_PROFILE=120,240,5,<file>` (diagnostics builds only; the release build
ignores it). 344,580 samples on the title's threads; the 7 busiest title threads
used ~65 s of CPU each in 120 s. NVIDIA's 4 "D3D Background Thread"s ~30 s each.
Symbolised with dbghelp against `D:\g6t\foxhound\diag\deps\victory-*.pdb`.

Runtime functions on the title threads' stacks (share of all title-thread samples,
waits included): `draw::State::bind` 11.8 %, `State::prepare_for` 10.2 %,
`list::execute_indirect` 10.2 %, `HostHeap::make_listed` 4.6 %, `queue::execute`
4.3 %, `Host::submit` 3.6 %, `Mutex::lock_contended` 2.6 %, `draw::readable` 2.6 %,
audio (Opus decode) 1.1 %.
Inside `bind`: `HostHeap::make_listed` 39 %, `readable` 22 % (nearly all at
draw.rs:1959, `self.tables(...)`: descriptor tables for each stage of each draw),
NVIDIA driver 13 %. The table cache (`fresh_tables`, `VICTORY_READY_ONCE` on) is
already there; the cost is the misses after the list's epoch moves
(`HostList::changed_something`: texture state changes, twins, deferred copies).
Every speed switch in this path (BIND_CACHE, READY_ONCE, QUICK_MIRROR,
SPANS_QUICK, TABLED_REREAD, ...) is already on in `fh`. No env-only win left here.

Routes to 25 fps, honestly: (1) deferred recording (THIN=1) takes this off the title
threads: measured +2 fps, blocked by the missing head skin on NVIDIA; finding that
bug is the most direct gain. (2) Engineering in the descriptor-table path (fewer
epoch moves, cheaper make_listed): uncertain, days, needs an instrumented run per
step. Neither is a switch.

## Faces with deferred recording: VICTORY_WRITE_SKIP=0 (run 20261127-142947-fhfast)

THIN=1 lost people's head skin (eyes and teeth only). foxhound's own notes: the
skinning passes write their results through a view of the title's whole 174 MB heap
at places known only when they run (host/card_steps.rs). The write skip
(`draw.rs` `write_skip()`, on by default) leaves the writes of shaders the translator
marks as not storing undeclared; with the title's lists translated later and several
at a time (list/thin.rs), a draw's refresh of title memory then copied the stale
bytes over what the skinning pass wrote. `VICTORY_WRITE_SKIP=0` declares them:
faces drawn, **median 15.0 fps settled** in the test room (p10 11), against 12-14
with THIN=0. `fh` is now THIN=1 + WRITE_SKIP=0; `fhsafe` is THIN=0.
Open: our own narrower fix (declare only what deferred lists need, keep the skip
elsewhere) could give back part of the skip's saving.

Mouse patch 0003 (EZBG code): Alt held, the window being moved or sized
(WM_ENTERSIZEMOVE/EXITSIZEMOVE), or F7 (toggle) let the cursor go.

## Build optimization and the guards lock (2026-11-27)

- `toolkit.json build.optimize` (EZBG, lib/Source.ps1): `lto` = fat LTO + 1 codegen
  unit, `native` = + target-cpu=native. Native build: 14.0 median against 15.0 for
  the plain build in the same room: no gain. The CPU time on the critical path is
  waiting (locks, driver, title threads), not instruction throughput. Default off.
- Lock contention on title threads (profile above, 2.6 % of samples): 60 % the
  write-watch guards lock (`watch::guards` from `install::on_write`), 12 %
  `host::retire_resource` from `HostHeap::keep`. foxhound already has a lock-free
  fault path, off by default: `VICTORY_FAULT_UNLOCKED=1`. Run 20261127-144218:
  median 14.0, **p10 8 -> 13**. Adopted in fh.

## Timeline with the new fh (THIN=1, WRITE_SKIP=0, FAULT_UNLOCKED=1) - run 20261127-144525-fh

Two captures of 4 frames (diag build): 52.8 ms a frame (3,000 draws) and **46.3 ms
(21.6 fps)**. The critical path changed completely against THIN=0 (120 ms, 42 % list
translation on the title threads):
- largest now: the title's own code on two of its threads (13.7 + 8.7 ms; 5 + 5 ms in
  the lighter capture);
- `victory-submit` thread: 8.9-12.4 ms (copy refreshes, the lists' steps,
  ExecuteCommandLists, write watch) - the largest runtime piece left;
- texture refreshes 1-4.5 ms, the card 1.4-3.8 ms;
- the list translation (`execute_indirect` 62 ms of CPU a frame) runs on our
  `victory-list-*` threads, mostly off the critical path.
Next: a THIN=1 profile of `victory-submit` (run 2 under way).

## The submit thread with THIN=1 (profile run 20261127-145006-fh, 130-230 s)

`victory-submit` used 75.9 s of CPU in 100 s (76 %), the busiest thread; the 8
`victory-list-*` threads ~43 % each. Its time, by first runtime frame (diag build):
Host::submit 9.8 % CPU + 7.2 % driver; shadow::wide 7.4 % waiting for helpers + 4.2 %
own; send_late 6.5 %; safe copies 4.8 %; write watch (ask_run, guards, ask_once,
cover, protect) ~11 %; card_steps::record 3.3 % driver; copystat alloc/realloc 5.8 %
(diagnostics only). Spread thin: no piece above ~10 %.
Hands-free benchmarks of the switches that touch it (RUNBOOK) found the defaults
best; patch 0004 (VICTORY_WIDE_THREADS) 7 helpers 15.13 vs 4 helpers 15.64.
Windows checked: High performance plan, core parking off (CPMINCORES 100 %), Game
Mode on. **Plateau: ~15.6 fps steady in the test room (hands-free bench) on the
5800X**, from 10-11 this morning. What is left are steps of a few percent each in
the submit path, and the title's own code (now the largest part of the frame).

## Indirect command translation (EZBG patch 0005)

`draw::State::execute_indirect` is a measured translation hotspot, not a GPU
utilization figure. Its command-signature lookup took a shared mutex even on a
cache hit. The experimental `VICTORY_EZBG_INDIRECT_SIGNATURES=1` fast path reads
an initialized slot for a common `(kind, stride)` without that mutex. First use
still goes through the original creation path and only successful creation is
cached. The indirect clamp, arguments, resource writes and order are unchanged.
The aggregate hotspot profile does not establish how much time signature lookup
accounts for. Eight focused signature tests passed, and the isolated release
build succeeded. The same-binary 60-second trial averaged 14.80 fps off and
14.08 fps on, but the post-measurement screenshots show different views: the
control ended at the indoor TV and the candidate ended on the balcony. This
does not measure the optimization's effect. It stays off by default; the
installed release binary was restored.

The control's `20261127-154837-fh/shots/game-hud-03.png` shows the bright
speckled floor with the HUD reporting zero pipelines still compiling at the
time of capture. The artifact is present without the experimental signature
lookup enabled; the screenshot alone does not identify the producing pass.

An earlier submit-refresh folding experiment was not adopted. The fresh
unmodified run averaged 13.20 fps, and the same-binary off/on trial averaged
13.63 / 10.53 fps at 5,081 / 6,737 median draws. The off screenshot shows the
balcony, not the intended indoor test view, so these are not controlled scene
comparisons. The installed release binary was restored.

## Indirect arguments and resource binding (EZBG experiment 0006)

The argument batch writer packs the validated source, byte offset and command
kind into one key and uses one map entry lookup. The shader still receives the
same job words, execution counts and scratch offsets. In a release CPU-only
benchmark with the same 48 calls, the complete tables matched. Median times
were 21.4 -> 7.6 ns/call (one unique record), 43.4 -> 17.3 (24), and
63.6 -> 22.6 (48). These timings cover job-table construction, not shader
clamping or frame time. Run `cargo test -p victory-gpu --release --lib
indirect_batch_cpu_cost -- --ignored --nocapture` on the patched source.

The binding change indexes cached views by their recording-local slot after
the initial record lookup. It does not suppress descriptor copies, texture
refreshes, GPU writes or depth checks. Tests covered the packed-key edge cases,
batch table output, host execution and cached descriptor state across
recordings. A WARP budget test failed the same way on unmodified foxhound.

The combined live trial was not adopted: baseline 14.05 fps, candidate 9.82
fps, with different indoor views and dynamic descriptor exhaustion logged in
both runs. The candidate HUD shot captures both floor frost and fish-tank
pixelation; it does not establish their cause. The original release executable
was restored. The `.patch.experimental` suffix keeps 0006 out of normal builds.

## Floor and aquarium render captures

Diagnostic run `20261127-162329-fh` dumped frame images, render targets, and
command traces to `D:\ABDM\GTA6\Work\capture-ezbg-visual-01`. Frame 3250
shows floor speckle and aquarium corruption; the speckle is already visible
in `frame-3250-02-0x2c28a532e90-1280x720-f10.png`, an RGBA16F scene target.
It is not introduced solely at final presentation. The reports immediately
before and after frame 3250 both say zero pipelines were being made. A
frame-end target with several writers cannot identify the first faulty pass.

Run `20261127-162907-fh` captured a D3D12 replay at frame 3213. The preceding
report showed 88 pipelines being built. The recorder also reported 52 missing
barrier calls and two resources that may have lost their initial contents.
Unmodified replay failed with `0x887A0006` (`DXGI_ERROR_DEVICE_HUNG`). Do not
use this capture as a reference or either diagnostic run as an FPS comparison.
Both runs kept their post-measurement HUD screenshots.

Descriptor allocation was refused during the opening burst. In the interval
around frame 3250, diagnostics reported about 18,000 table requests per frame,
zero reported refusals per frame, and 3.6-3.7 ms/frame searching across the
recording threads. Allocation pressure is worth addressing, but this does not
establish it as the cause of the persistent speckle, nor are those thread times
directly recoverable frame latency.

Next visual test: capture selected targets around a suspect lighting or
reflection dispatch in an otherwise unmodified live frame, after compilation
settles. For performance, measure descriptor construction by view type before
splitting stable SRV tables from per-draw constants. Preserve readiness checks,
resource generations, and GPU-fence lifetimes on any reused table.

The frame 3250 trace contains 219 commands that name the speckled HDR image
as their first render target. The pipeline book links four of those commands
(84, 91, 93, and 105) to `PS_ResolveDeferred_0` through `PS_ResolveDeferred_3`,
all paired with `VS_WaterResolveTiled_Variant`. There are also textured mesh
and particle draws targeting that image. Capture before and after the deferred
resolve variants as a first pass-level check. The trace identifies writers;
it does not show where a particular damaged pixel first changed.

## Floor frost bisection (2026-11-29, hands-free bench, same save, 20 s each)

Tool: a hash -> program-name map rebuilt from `cache\foxhound\pipelines\known-shaders.bin` (each DXBC
container's BLAKE3, first 16 hex = the log's hash; 14,728 of 19,129 named). Script and lists in `state\`.

| Run | Off | Frost |
|---|---|---|
| 20261129-051316 A | nothing | yes |
| 051509 B | reflections stand-in (`VICTORY_AMBIENT_SPECULAR=0`, `_ALPHA=0`) | yes |
| 051740 C | screen-space reflection resolves (130d3d04172e5456, 4be59685cba35bdf) | yes |
| 052208 D | whole light stand-in (`VICTORY_AMBIENT=0`) | yes, plus a white haze over the room |
| 052524 | `VICTORY_ACTIVATE_RAYS=1` (CS_ScreenProbes_ActivateRays back in) | yes |
| 052805 E | ray-traced sun shadows (RaytraceShadows_Mixed, RTDistantShadow* incl. LeakPlug) | yes |
| 052946 F | CS_TraceShadowRays_Checkerboard | yes |
| 053204 G | all 120 TiledWeathering passes | yes |

Ruled out: our stand-in (diffuse and reflections), the game's SSR, probe ray activation, ray-traced
shadows, weathering. What the shots show: frost only on upward-facing surfaces, in large sun-patch shapes
with dark holes shaped like foliage shadows from outside, i.e. sun reaching indoor floors through the
roof while trees still shadow it. Working theory: the house's roof is missing from the sun's shadow map.

Other facts found on the way:
- Only one shader fails to translate: `CS_CollectTriangles_Meshlets` (6b82bc7d22016cb5, "no wave32
  lowering for this wave64 program"). It is the VFX triangle clip's (beside the decal heap defrag we leave
  out); flamingo widens it (`WAVE_WIDE_DEFAULT`); foxhound notes its LDS fills the host group. Not the frost.
- Device methods 0x1c8 (16,000+ calls in 90 s) and 0x218 (2,000+) are unimplemented in every fork we
  have; the title goes without those pipelines. 0x218 = precompiled compute (flamingo implements it for
  the upscaler's FSPX blocks). 0x1c8 descriptions hold native vertex + pixel code and their metadata plus
  a 0x184-byte state block: precompiled graphics pipelines. Unknown what the title draws with them.
- `HUD missing` (270-1,900 draws a frame) is not explained by failed translations or warm-up failures
  (`warm-bad.txt` empty).

Next: a diagnostics capture of the sun's cascade shadow map (`VICTORY_CAPTURE_FRAMES` +
`VICTORY_DUMP_TARGETS`, targets of `CS_ShadowRenderTiledCascades*`) to see whether the house is in it.

## 2026-11-30 - Serialized pipeline packets (the "GDKX / XPSF / offline PSO" idea)

Checked against the bytes in our own run logs (vnv 55d06914, runs 20261130-044054 and 052928).
The GDKX folder named in the idea (aco_compute_pso.h, aco_xbox.h, XBTC.h) is not on this machine;
nothing below depends on it. The "xg_oracle.rs style port" is misattributed: that file (XCL,
771 lines) compares texture layouts against the console's xg_xs.dll and has nothing to do with PSO.

### What the title actually does
- Device method 0x1c8 DeserializeGraphicsPipelineStateX: 16,384 calls per load.
  Device method 0x218 DeserializeComputePipelineStateX: 2,048 calls per load.
  Both are refused with E_NOTIMPL by vnv (device.rs:697 `unknown_pipeline`) and by every fork.
  The title goes on without those pipelines. 29 log lines (first 4 calls, then powers of two).

### Graphics packet (0x1c8), decoded from the log
- Part 1 "packet": 0x17c-0x200 bytes, the driver's context register block
  (starts 08 d8 05 40 = SPI_SHADER_PGM_RSRC1_PS-like words, BC01 02 06 at +0x74,
  DB_SHADER_CONTROL 30 01 fc 19 at +0x124). Blend/raster/depth state lives in here. Not decoded yet.
- Part 2 "metadata": 0x50-0xbc bytes. THIS IS THE INPUT LAYOUT, and it is trivial to read:

      +0x00 u32 pipeline hash (matches the 0x14-byte "metadata" of the compute packet)
      +0x14 u32 vertex element count     (first one after 0x1000_0000 flags)
      +0x4c "POSITION"  u8 fmt=6  u32 offset=0x00  u32 slot/class
      +0x70 "COLOR"     u8 fmt=6  u32 offset=0x1c
      +0x94 "TEXCOORD"  u8 fmt=9  u32 offset=0x10

  Names are ASCII; format codes are the console's FSSM usage codes (6 = float3, 9 = packed
  half2/short2) that victory-shader/native.rs already maps for ISG1. vnv's doc comment
  (device.rs:693 "the register block and input layout are not decoded") is half stale: the input
  layout is right there.
- Parts 3.. : per stage (PS, VS, GS, ES, HS, LS, FS) code + meta, the same RDNA2 ISA the
  DXIL containers carry (first dword of the code is a shader hash, then s_code_end preamble).

### Compute packet (0x218), decoded from the log
- Part 1 "packet": 0x1c bytes. +0x04 u16 x3 thread group, +0x10 u32 flags (bit 4 wave32),
  +0x14 COMPUTE_PGM_RSRC1 (VGPRs in granules of 4), +0x18 COMPUTE_PGM_RSRC2. All 13 captured
  are wave64, 31-171 VGPRs, 384 B to 129 KB of code.
- Part 2 "metadata": 0x14 bytes, a pipeline hash.
- CS meta: version 3, records from +0x38 (0x41 resource / 0x42 view / 0x43 hash-end).
  `victory_shader::loose_metadata` (native.rs:616) READS version 3. The WARN text
  "unknown loose metadata version" in the log and in upstream issues #3329 #3021 #2362 #2187
  comes from the logger in device.rs:768 passing the CS meta to `loose_metadata`; the
  compute path itself (`load_compute`, pipeline.rs:1089) uses `fspx_program` and is fine.

### Verdict on the idea
1. "Skip pipeline re-derivation / warm with perfect keys": already done by other means.
   The pipeline book (known.rs) records every pipeline the title creates; the 052928 run
   started with 1,539 early pipelines, loaded 1,464 from the library at 13 ms each, made 0.
   warm-done.txt 1,476 keys, early-pipelines.txt 1,717. The packets would add nothing here
   unless the refused 16k+2k deserializes are pipelines the title then RE-CREATES through
   CreatePipelineState (they would already be in the book) or DROPS (they would not be).
2. The 0x1c8 packets are worth decoding for a different reason: they are a correctness
   gap, not a speed gap. Each is a complete graphics PSO (shaders + blend/raster/depth
   registers + input layout) that we throw away. What those 16k draws look like when
   restored is unknown; this is the only real lead in the whole idea.
3. The 0x218 compute packets can be loaded today with VICTORY_DESERIALIZE_COMPUTE=1, but
   pipeline.rs:1052-1057 records why it is off: with it on, many of the title's compute
   pipelines came from console code the translator does not take, dispatches were dropped
   and the scene stayed grey (2026-11-28). The packets are not the problem; the translator's
   coverage of those programs is.
4. XBTC container: not found anywhere in the dump by name. vnv has BCPack tables
   (victory-formats/bcpack.rs, bcpack-tables.bin) and zlib streams; no XBTC reader and
   no evidence one is needed. Treat as unverified until a file with an XBTC header is produced.
5. GDK DXC 1.8.2405.15: doctor already flags our DXC 1.7.2308.16 and recommends 1.8+.
   Worth having, independent of everything else.

### What is needed to act on (2)
- One diagnostics run with VICTORY_DESERIALIZE_DUMP=<dir> (device.rs:818) to save up to 4,096
  whole descriptions (packet, metadata, each stage code+meta) instead of the 0x400-byte log cut.
- A decoder for the register block: cross-check the 0x184-byte graphics packet against
  D3D12_GRAPHICS_PIPELINE_STATE fields of the pipelines the title creates for the same shaders
  (match on the shader hash at the start of each stage's code).
- Then a DeserializeGraphicsPipelineStateX that builds a HostPipeline from packet + stages,
  behind a switch, and a frame comparison with it on/off.
### 2026-11-30 follow-up: can the 0x1c8 packets be turned into pipelines?
Decoded 14 whole graphics descriptions (packet + input layout + PS/VS code + stage
metadata all fit under the log's 0x400-byte cut) from run 20261130-044054.

The register block (0x184 / 0x18c / 0x200 bytes) is mostly constant; 7 dwords vary:
  +0x38  SPI_SHADER_PGM_RSRC1_PS   (low byte 0x41..0x47 = VGPR granules)
  +0x4c  SPI_SHADER_PGM_RSRC1_VS
  +0x58  bit 0x8000 varies with the 0x18c-length packets (extra state block)
  +0x05c 1..4    render target count?
  +0x084 0,2,4,6 (even)   depth/stencil format or sample count
  +0x0f4 0,3,4,5
  +0x178 0,2,7,0x402
  +0x17c 0, 0x10000700, 0x10000900, 0x10000a00, 0x403
Blend (8 x e5040504 at +0xd0) and most of the raster/depth block are constant across
the 14; a real mapping needs the 4,096-description dump (VICTORY_DESERIALIZE_DUMP).

The input layout part is fully readable (see above) and the per-stage metadata is
v2 loose metadata (records from +0x10: 0x41 resources, 0x42 views, 0x43 = the
stage's 16-byte hash). `loose_metadata` reads it as is.

BLOCKER, verified: the stage metadata holds ONLY resource records. There is no
PS input table (usage/row/mask/attr), no SPI_PS_INPUT_ADDR, no export patches, no
VS input/output tables. The FSSM layout that `native_programs` needs
(native.rs:840-853, ps_io/vs_io) cannot be built from a packet, so a packet's
code cannot be translated into linkable stages. The console driver baked the
signature into the ISA; the packet carries the driver's result, not a source.

Therefore the only honest route for 0x1c8 is a LOOKUP, not a translation:
  1. Build a table: stage hash (the 0x43 record, 16 B) -> the title's DXIL
     container whose XDAT kind 0x10 blob (native.rs:68 "0x10 is the shader hash")
     matches. All containers are in shaders.rpf / the exe; `victory shaders` walks them.
  2. At a 0x1c8 call: translate the packet's stages' hashes to cached containers
     (already translated, in the shader cache), build GraphicsState from the
     register block, hand_out(). The pipeline lands in known.rs and is warmed.
  3. Step 2 needs step 1 to hit for every stage; a miss refuses the pipeline as today.
Until step 1 is built and shown to hit, the 16k calls stay refused (harmless:
the title rebuilds or skips them, draws dropped for them were 0 in the 052928 run
after the first seconds).

What is NOT worth doing: translating a packet's raw GFX10 code (no IO signature).
### 2026-11-30 Step 1 result: the packet "shader hash" is NOT a lookup key. 0x1c8 closed.
78 stage hashes (the 0x43 record) extracted from runs 044054 and 052928 with
scripts\pso-packet-hashes.ps1, each beside the first 16 bytes of its stage's code.
scripts\pso-hash-rule.ps1 compares them byte by byte.

Finding: the 0x43 value is not a hash of the shader. Every GFX10 stage in a packet
begins with the same three instructions, two of them with a 32-bit literal:

    code  d580 cebf 03fe | 7f53 48e6 | d580 7a86 03fe    (s_getpc_b64 / s_setpc_b64 pairs)
    hash  6a41 cebf      | 7f53 48e6 | 1fdc 7a86  fdb6f05a

Bytes 0-1 of the hash equal bytes 0-1 of the code in 78/78 samples (the low half of
the first literal). Bytes 2-15 never match: they are the RELOCATED halves of the same
literals (the linker's resolved PC-relative targets: the stage's import and exit
addresses inside the console driver's code block). Byte 14-15 = the second s_getpc's
literal low half again. The hash is therefore a fingerprint of the LINKED stage, not
of the shader source, and it is only reproducible by the console's linker.

Consequences:
- It cannot be computed from the title's DXIL containers (their native code is
  unlinked: the literals still hold the compiler's placeholders). Verified: the
  same three instructions open the native PS/VS code, but the literal halves differ.
- It does not key the shader cache: the cache is BLAKE3 of the source container
  (translate.rs:216), a different space. `dxbc_hash` (loose_trace.rs:141) reads the
  DXBC HASH part (a DXIL-container digest), also a different space.
- vnv's `VICTORY_LOOSE_PSO_TRACE=1` correlation trace (loose_trace.rs) logs both
  spaces side by side but cannot join them; it only shows the two populations.
So the lookup route is dead: there is no key from a packet to a container.

What would still work, and why it is not worth it:
- Code identity: a packet stage's ISA (minus its relocation literals) IS the
  container's native ISA (unlinked). A matcher would have to mask the literal
  halves of every s_getpc/s_setpc and hash the remainder, over ~84k pipelines, at
  load, on the title's threads. Doable, but it buys only the things the normal
  path already gives (the title re-creates the pipeline from the DXIL container,
  which the pipeline book has already warmed: made=0 loaded=1464 in the 052928 run).
- The register block (blend/raster/depth): 7 varying dwords, decodable only with
  the 4,096-sample dump, and useful only if the stages could be identified first.

VERDICT: 0x1c8 / 0x218 deserialization is closed for EZBG. The 16k+2k refused calls
cost nothing visible (0 draws dropped from them after the first seconds; the
title rebuilds). The pipeline book + library already deliver what the packets
would have. No further runs or patches on this line.

Kept: scripts\pso-packet-hashes.ps1, scripts\pso-hash-rule.ps1 (the evidence),
decode-packets.ps1, decode-gfx-packets.ps1 (the packet decoders), should the
GDKX offline compiler ever become available to redo the link offline.
### 2026-11-30 Step 1 PROVEN against the dump (the test above was inference; this is data)
`victory shader-info --disasm` over shaders.rpf + the exe + XboxBvhBuilder + the
FidelityFX DLL: 26,599 containers, 26,209 with a first instruction indexed
(4.3 GB of listing, 5.5 min; scripts\pso-lookup-test.ps1).

Every container's native stage opens with the same prologue as the packets:
    000000: D58083E7 03FFBFB9 10866E4D   v_nop     <- not a nop: a relocation carrier
    00000c: D580302A 03FFF949 1403C063   v_nop
so the instruction pattern is shared, but the LITERALS are not:
  - packet stages: 44 unique hashes; each maps to one code size; none is shared by
    two stages. The 0x43 value is a stable per-stage id IN PACKET SPACE.
  - matching the prologue literal's low 16 bits against the containers:
    19 hits / 59 misses, and the hits are birthday collisions (expected 0.4 false
    hits per query for a 16-bit key over 26k containers): a CS packet "hit" a Ps
    container, a PS packet "hit" an Ms one. Stage agrees in 0 of 19.
  - so the packet's literals are the LINKED values (resolved per pipeline by the
    console linker), not the container's unlinked placeholders. No arithmetic on
    the container's code reproduces them.

VERDICT stands and is now evidence-backed: there is no key from a serialized packet
to the title's DXIL containers. 0x1c8 / 0x218 deserialization is closed for EZBG.
Tools kept: scripts\pso-packet-hashes.ps1, pso-hash-rule.ps1, pso-lookup-test.ps1,
decode-packets.ps1, decode-gfx-packets.ps1. Data: Work\pso-lookup\ (packet-hashes.csv,
lookup-report.csv, container-disasm.txt 4.3 GB, deletable).
## 2026-11-30 - GDKX 2026.10 (10.0.26100.9661): what it is, what it gives EZBG

Source: D:\ABDM\GTA6\storage-to-rl7aSKt07 (8 zips, 20.9 GB). Extracted, nothing installed,
into Work\sdk\gdkx-2026.10: Scarlett\xgs12_pc_xs.dll, xg_xs.dll, pixsc\aco_xbox.dll (19.6 MB),
pixsc\dxc.exe, dxil.dll 101.8.2405.17, dxcompiler.dll 1.8.2405.15; include\aco_xbox.h,
aco_compute_pso.h, XBTC.h, xg_xs.h, d3d12_xs.h (2 MB, 31,215 lines). All Microsoft-signed.
Licence of the aco headers: MIT (c) 2025 Microsoft. The rest of the kit is Microsoft
confidential GDKX; keep it out of anything EZBG distributes (it is the user's local SDK).

### The download blurb vs. the kit
- "XPSF/aco PSO parser": aco_compute_pso.h is 190 lines of the XPSF layout (magic
  0x58505346, 16 B header, 16 B entries, kinds 0 packet / 1 metadata / 6 CS ISA / 7 CS
  meta). vnv's native.rs:495 fspx_program reads this byte for byte already. Nothing to port.
- "PSO blob reuse = skip translation": there is NO function that reads a serialized PSO
  into anything. AcoOfflineSerializePipelineStateX(Ex) PRODUCES packets from a DXIL
  stream desc + root signature (the PC tool that ran on Rockstar's build PCs). The only
  consumer is the console driver itself (xgs12_pc_xs.dll: UMDCreateDevice12). This
  matches the 0x1c8 verdict: the packets are a driver output, not a source.
- "confirmed ABI facts": TRUE and the real value. d3d12_xs.h is the exact vtable ground
  truth. scripts\abi-check.ps1 cross-checks vnv's hand-derived tables against it:
    device  45/45 agree (0x1c8 DeserializeGraphics, 0x218 DeserializeCompute, all)
    queue   10/10 agree
    list    56/64 agree; the 8 (RSSetShadingRate, DispatchMesh, SyncTopOfPipeX,
            SyncBottomOfPipeX, ResetX, OMSetSampleMaskX, Barrier, AllocateFromCommandAllocatorX)
            are exactly the slots vnv's newer_slot() shifts by +2 for newer titles
            (list.rs:3903); the 2026.10 header is a third generation. Not a vnv bug.
- XBTC: XBTC.h + XBTC.exe/.dll + BCPack.dll present. The archive is a Microsoft build-time
  texture container (16 B header, per-stream Deflate then BCPack). The dump has no XBTC
  file by name; vnv already decodes BCPack and zlib. No action.

### Other things in the kit worth knowing
- ShaderRecompiler.exe (Scarlett), PhSO_pc_xs.dll, xdxrofflinebvh.dll, newbe_xs.dll,
  sc_dll_xs.dll, xbsc_xs.dll: PIX's PC-side console shader stack.
- xg_xs.dll: the texture-layout library XCL's xg_oracle.rs loads as ground truth.
- The GDK's own DXC pair = the public v1.8.2405 release already fetched by get-dxc.ps1.

### What EZBG does with it
- Nothing in the runtime. No patch. The ABI check is kept as a tool (abi-check.ps1) and
  can be re-run when vnv is re-pinned, to catch a vtable regression against Microsoft's
  own header instead of by inference from call shapes.
## 2026-11-30 - vnv adopted: the 10 GB card-buffer cap (8 -> 17 fps)

All runs 60 s, series-s, same save seed, Brave and Wallpaper Engine closed, shader cache
warm (hits=2061 misses=0; the "shader translated" lines are hits logged under that text).
Per-run table: scripts\hud-summary.ps1.

  run                 source    median  1% low  GPU util    frame   submitting thread
  20261129-224438-fh  foxhound  14.08   11      64-99%      65 ms   62 ms
  20261130-065847-vn  vnv        8.3    1      33-84%     120 ms   95 ms  (snapshots 17.3, after-sending 11.9)
  20261130-070205-vn  vnv        7      6      39-56%     146 ms   (CARD_STEPS=0: worse, the card does real work)
  20261130-070559-vn  vnv       17      9      37-64%      61 ms   51 ms   CARD_BUFFERS_MB=3072
  20261130-070849-vn  vnv       17      6      37-61%      59 ms   42 ms   committed profile, confirmation
  20261130-071802-vn  vnv       16      3      37-58%      59 ms           CARD_BUFFERS_MB=4096: fewer draws (3428-5300), slower warm-up; too much card memory taken from textures
  20261130-071200-fh  foxhound  14       8      97-99%      69 ms   fair control with CARD_BUFFERS_MB=3072: no change (foxhound never snapshotted)

Root cause (shadow.rs:306-328 default_card_limits_mb): on a <= 12 GiB card the copies of
title buffers that the CARD searches for shader writes are capped at 18% of the VRAM
budget (1.8 GB here). Full, the CPU compares the rest: 243 MB a frame in >= 1 MiB copies,
snapshotted and compared on the submitting thread (17 ms), then 54 ms "copying back" 8 MB.
The vn profile copied VIctory-NVIDIA's 5070 Ti set, whose 12 GB budget never filled.
VICTORY_CARD_BUFFERS_MB=3072 moves the search to the card: +477 MB of the card's own
memory (5.2 -> 5.7 GB of 9.3), CPU search gone, submit 95 -> 42 ms. 4096 overflows into
texture memory. Committed to lib\Profiles.ps1 'vn' with the measurement in the comment.

Why vnv and not the switch: foxhound with the same switch is unchanged (14). vnv at 17
runs the card at ~50% utilisation, foxhound at 14 runs it at 98-99%: vnv feeds the card
more efficiently and has CPU headroom foxhound cannot have. Adopted: toolkit.json
default_source=vnv, launcher default profile 'vn', state\launcher.json profile vn
(backups: state\toolkit.json.bak-20261130, state\launcher.json.bak-20261130).

Dropped draws are not a regression: the count includes the ray-tracing passes
BVH_FEED_SKIP leaves out on purpose (941 of 1621); "dropped for pipelines not made yet"
is 2 lines, first frames only.

A start crash (run 065433: 0x80000003 at image+0x31f50, the title's own int3 on its
watchdog thread +0x23cf104/+0x2215eca, "Game Init, Frame 0", 7 s in) did not recur in the
five runs after it, same exe and profile. vnv quiets the 30 s watchdog path (+0x23cf683,
run.rs:985) but not this early exit; the title printed nothing. scripts\symbolize-crash.ps1
(dbghelp + D:\g6t\vnv\release\victory.pdb) symbolizes vnv frames; these are the title's.

DLSS Quality (run 071434): 16 fps, but DLSS did NOT engage ("0.00 upscalings by DLSS").
DLSS loaded (Streamline 2.14.16, ngx 310.9.16); with DLSS on, vnv stops forcing upscaler 6
(victory-game lib.rs:57-68, run.rs:1516) and the title picks FSR 4, which needs AMD's
FidelityFX SDK DLLs (scripts\get-upscalers.ps1 -What fidelityfx, 2 files, ~30 MB,
SHA-256 pinned). Not downloaded: needs the user's per-file permission. Until then DLSS and
frame generation cannot be measured.
## 2026-11-30 - Where vnv's submitting thread spends its 54 ms (and what is not worth patching)

Run 20261130-154834-vn, VICTORY_AB=10,VICTORY_LIGHT_REFRESH (the sift flipped every 10 s
inside one run, same scene). The submit thread is the wall at 17 fps: the card is ~50% busy.

  submit thread, per frame (LIGHT_REFRESH on, the default):
    31.4 ms  the lists' steps: refreshes 19.5 + copies and fills 5.1 + the steps themselves ~7
     8.0 ms  copies in the card's memory
     4.3 ms  asking the write watch (GetWriteWatch)
     3.6 ms  planning the steps done on the card
     2.8 ms  the title's bytes put under flights' writes
     2.6 ms  sending the lists
     ~1.5    heaps' records, after the sending

CORRECTED (the VICTORY_AB runs below measured nothing):
- VICTORY_AB only drives switches written for it (ab::pick). LIGHT_REFRESH (watch.rs:1651)
  and RELAY_COPY (host.rs:4163) read their variable once and never ask it, so both
  "A/B" runs ran the stock profile only (the split line says "LIGHT_REFRESH is on" on
  every line of run 154834). The sift's cost is therefore NOT measured; the 50 -> 59 ms
  drift in that run was the scene warming, not the switch. The no-op refreshes (84% of
  7,300 a frame) are filtered before any thread is woken (host.rs:12615 nothing_new).
- The 19.5 ms of "refreshes" is ~1,100 real copies at ~18 us each. The path (shadow.rs:6414
  update_free -> watch::writes, watch.rs:1401) is layered with early-outs in the right
  order: ahead-journal, owned, published bits, an Asking hold, and only then the kernel's
  GetWriteWatch. It is not a naive per-copy syscall.
- ranged_lockfree reads a fixed 2-slot array (shadow.rs:54), not a list.

Conclusion: no single hot spot in the refresh path. It is ~7,300 operations of a few us
each. A per-copy generation counter (the patch sketched before measuring) would buy ~1 fps:
not worth a day and a divergence from upstream. Closed.

What is left, each a switch or a small change: the 8 ms of copies in the card's memory and
the 4.3 ms of write-watch asking. Tested below.- MEASURED properly (direct env, run 20261130-155634-vn, "LIGHT_REFRESH is off" on all 111
  split lines): stock on = submit 50-54 ms, refreshes 17-19 ms with ~6,200 of ~7,300
  sifted; off = submit 66 ms, refreshes 25 ms, lists' steps 41 ms (vs ~30), 16 fps.
  The sift is worth 12-16 ms of the submitting thread, and does its 6,200 skips in
  ~2-3 ms in all: about 0.4 us each. There is nothing to cut in the sift itself.
- Noise floor: identical settings give 17, 17, 16, 18 median (runs 070559, 070849,
  155305, 155634-with-the-switch). Any A/B under ~2 fps needs many runs to mean anything.

The lever that is left: 84% of the refresh STEPS are no-ops. Not the cost of skipping
them, the fact that they exist: each is built into a list's step list every frame and
visited (host.rs refresh_front 12563, refresh_ahead 12677, run_deferred) before
nothing_new rejects it. See the next section.
### 2026-11-30 - "vnv's GPU is half idle": closed, no patch
Read end to end: host.rs send path (8960-9080), refresh_front (12551), flush (12590),
refresh_ahead (12673), update (12523), defer_refresh (10900), take_coming (9845);
shadow.rs update_ranges (6243), update_free (6414), nothing_new (6286), ranged_lockfree
(6375); watch.rs writes_with (1427), nothing_new_single (1533).

Every candidate had already been done by upstream, each with a measurement in its comment:
- no-op refreshes sifted before any thread is woken (host.rs:12615), ~0.4 us each;
- writes() early-outs ordered ahead-journal -> owned -> published bits -> Asking hold ->
  kernel GetWriteWatch (watch.rs:1427-1480), so most of the 1,100 real copies never
  reach the OS;
- refreshes deduplicated per (buffer, address, len) within a list (host.rs:10908): the
  ~7,300 steps a frame are distinct ranges, the duplication is across lists, by design;
- ranged is a fixed 2-slot array (shadow.rs:54).

The submitting thread's ~50 ms is ~7,300 operations of a few us each plus 8 ms of card
copies and 4 ms of write-watch asking. Nothing is hot enough to be worth a patch that
diverges from upstream; a per-copy generation counter would return ~1 fps at best.
The honest lever for the GPU's idle half is not in this path. Not pursued.

One real finding from the frame-generation runs: with VICTORY_TEXTURE_ROOM_PERCENT=80
(what `victory play` sets for frame gen, play.rs:477) draws fell 6,800 -> 3,500
(run 152844). The reserve costs visible detail on a 10 GB card; see the launcher notes.
## 2026-11-30 - Profiles scaled to the card; launcher frame generation audited

### Repos
vnv: main is identical to our pin 41adb551. foxhound: v0.8.2 landed (12 commits past our
pin); its VICTORY_CARD_BATCH is a port FROM vnv (330d1c27), which we already have; its
launcher tiers by card memory agree with our Series S finding for a 10 GB card. Nothing to port.

### lib\Profiles.ps1: three values were pinned for someone else's machine
The profile layer wins over Get-AutoTuning (Set-ProfileEnvironment: auto, then profile,
then -Set), so a literal in a profile overrides the scaling on every card.
- VICTORY_CARD_BUFFERS_MB: the measured 3072 was pinned in 'vn'. Now a curve in
  Get-AutoTuning (CardBuffersMb = min(3072, vram/3 rounded to 128)): 4096 MiB -> 1408,
  6144 -> 2048, 8192 -> 2688, 10240 and up -> 3072. Points measured today on the 3080:
  1808 = 8 fps, 3072 = 17, 4096 = 16 with a third of the draws gone.
- VICTORY_TEXTURE_ROOM_PERCENT: auto-tuning set a flat 94, which REPLACES vnv's own curve
  (resource.rs line_for: the budget less 768 MiB or a twentieth, never under 90%; its
  comment cites a 10,600 MB budget run). 'vn' no longer sets it. balanced and handheld
  still pin theirs (deliberate small-card fallbacks), untouched.
- VICTORY_PIPELINE_WORKERS: 'vn' pinned 12 (the 9800X3D's) and auto-tuning pinned 8 on
  every machine. Neither now; vnv's rule (make.rs worker_count: two thirds of the logical
  processors, 2 to 16) gives 10 on the 5800X.

### launcher\ezbg-launcher.ps1: frame generation, six bugs
Found by reading the fold (Show-Settings / Read-UiSettings) against play.rs, then proven
by scripts\test-launcher.ps1 (251 checks: the pure functions for every upscaler x
multiplier x type x card, the state fold both ways, and the whole path launcher -> -Set ->
profile vn -> the environment vnv reads).
1. 3x-6x never turned frame generation on: Get-RunSwitches tested framegen -eq 'fsr3',
   and the fold turns every other multiplier into itself ('3'...'6'). Now it reads fgx.
2. The multiplier never reached the game (VICTORY_FRAMEGEN_X was not set).
3. The same test made Update-Notes treat 3x-6x as OFF, so the guard that stops a run
   with the game's own upscaler was skipped: play.rs 481-489, FSR 3 never runs without
   DLSS upscaling and the title stopped during the boot screens (#331, #459).
4. The 80 % texture reserve was set for DLSS frame generation with no look at the card.
   vnv caps the texture line only while a reserved generator is NOT available
   (resource.rs room_line_for); on the 3080 that cost a third of the draws (run
   20261130-152844: 6,800 -> 3,500). Now only when Test-DlssFrameGen (RTX 40/50 by name).
5. 'auto' is highlighted on a 20/30 series although it comes to FSR 3 there; the notes
   said "needs an RTX 50" for 3x. The notes now follow the generator that will run.
6. -Probe and -Shot ran Update-Notes (which saves the F1 settings file) and the closing
   handler (which saves launcher.json), so a test with a changed state left both changed.
   Both are skipped under -Probe / -Shot ($Test); proven by file hashes.
Also: the fold on load now takes fgx when it holds a multiplier (1-6) and reads the old
framegen only otherwise, so a file with both can no longer reset a 3x to off.

The harness is the regression test for the launcher: pwsh -File scripts\test-launcher.ps1
(exit 1 on any failure). It lifts the fold lines verbatim from the launcher, so a change
to them is tested, not trusted.
### 2026-11-30 - FSR 3 frame generation, measured (run 20261130-163216-vn)
The switches the fixed launcher produces for DLSS Quality + 2x Auto on a 3080:
VICTORY_DLSS=1 MODE=quality, VICTORY_FSR_FRAMEGEN=1, VICTORY_FRAMEGEN_X=2, the AMD and
NVIDIA dirs; no texture reserve on this card.
  13-14 fps real, 28 shown (vnv's own caption: "14 fps (frame gen 28 fps)"), 75 ms/frame,
  7,900 draws/frame (the full count: the 3,500 of run 152844 was the misplaced 80 %
  reserve, bug 4 of the launcher audit, not FSR 3). GPU 61 %, VRAM 7.1 GB.
  vnv: "FSR 3 frame generation: presents with it on, 0 prepare dispatches failed" on every
  report. The run's one ERROR is Streamline's "presentCommon() was not observed": vnv
  drives FSR 3 through its own path, not Streamline's present hook. Informational.
Cost: about 3 fps of real rate (17 -> 14) for a doubled display rate. The real rate is
what input answers at; the shown rate is what the eye gets. The user's choice, not a default.
## 2026-11-30 - Bench runs can no longer strand the game (dead-man switch)
Twice today a `play -Seconds` run outlived its tool: a message mid-run aborted the
monitor, its pwsh tree was torn down, and Wait-Bench's Kill() (Evidence.ps1:249) never
ran. The game ran on for 8 minutes, 20 GB of RAM and 7.9 GB of VRAM, and the next
launch was refused by the commit gate. Line 266 of the old code even said so: "Ctrl+C
here stops waiting, the game keeps going".

Fix (lib\Evidence.ps1): a hands-free run puts the game in a job object with
JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE. The job's handle lives in a static field of the
launcher's own process; when that process dies for any reason the kernel closes the
handle and ends the game, with no code of ours running. Interactive runs (no -Seconds)
are unchanged: closing the console still leaves the game, on purpose.

Three P/Invoke bugs on the way, each found by measurement, each worth remembering:
- IO_COUNTERS has SIX ULONGLONGs (winnt.h); with five the struct is 128 bytes and
  SetInformationJobObject fails ERROR_BAD_LENGTH (24). The managed size must be 144.
- JobObjectExtendedLimitInformation is info class 9. (Reading the SDK enum wrongly
  "corrected" it to 4; a probe over class x size showed 9 succeeds, 4 is error 24.)
- AssignProcessToJobObject needs PROCESS_SET_QUOTA | PROCESS_TERMINATE (0x0100|0x0001);
  with QUERY_INFORMATION instead it is ACCESS_DENIED (5).
Also: the type guard tested a name that was not the class's (Ezbg.Job vs EzbgJob), so
Add-Type re-ran on every call; and arming no longer depends on Write-Log existing.

Proof without the game: scripts\test-deadman.ps1. A launcher pwsh starts a stand-in
child and arms the switch; it is killed from outside. The armed child ends by itself in
2 s; an identical child in no job survives (the control). Exit 0. Run after any change
to Invoke-Run or Add-DeadManSwitch. The probe that settled the class and size:
JProbe.cs pattern (SetInformationJobObject by ref and by raw pointer, every class and
size) is kept in the test's comments in spirit; the test exercises the real function.
## 2026-11-30 (evening) - vnv v2026.11.30.01: release, re-pin decided
Release tag v2026.11.30.01 = commit c71899d9e862e1f3b1383f78b7f5cc42a2c2a9cf = main's
head at 14:12 UTC. 15+ commits past our pin 41adb551; 41 PRs since the 11-29 merge list
plus the 153 of that list, which was never released on its own. foxhound: v0.8.2
(7281175, 08:02), already reviewed, nothing to port.

Upstream's own numbers (one PC: RTX 5070, Series X, native 1440p): 15.7 -> 17.5-18.4 fps,
lowest dips 13-16 instead of 9. Card 11.5-12 GB, commit 32-35 GB. DXR on: 9-10 fps.

Relevant to EZBG's own work today:
- The new default set is in apps/victory/src/play.rs SETTINGS (c71899d9), i.e. the file
  `victory play` reads. EZBG runs `victory run`, which does NOT apply it. The set must go
  into the vn profile by hand, and it overlaps what vn already pins:
      VICTORY_CARD_ALL=1, UAV_FOLD=1, WAIT_SHARE=1, QUIET_WAITS=1, COMPILE_MEMORY=0,
      TEXTURE_SOFT_MB=3000, LAZY_COMPARE_MB=64, LAZY_NARROW=1, TABLE_SAME=1,
      CARD_CPU_FILE=1, UNIFIED_BACK="wc,coherent,cpu-only,unknown", WC_PIECES=2,
      WC_NO_BACK_PC=1, WC_NO_BACK_MIN_BYTES=1024
  vn has WC_NO_BACK=1 and WIDE_BACK=1: to be read against UNIFIED_BACK before adding.
- #3838 copy-back by memory class: the precise form of what CARD_BUFFERS_MB did crudely.
  The scaling stays; the numbers must be measured again on the new pin.
- #3762 fused refresh sifting, #2504 pre-snapshotted ahead list (~7900 journal lock
  acquisitions a frame -> ~48): the refresh path profiled today and closed as "already
  optimal" was improved upstream. The profile's numbers stand for 41adb551 only.
- #3896, #3871: the particle light-atlas shaders (rooms at 4-8 fps) now run on NVIDIA.
- #3874: no grid of white dots in shade.
- Hardware ray tracing, DXR 1.1 (#3706), VICTORY_HW_RT=1, off by default. With it on
  every shader write is copied back (UNIFIED_BACK not used). Check against
  patches\vnv\0002-bvh-feed-skip, which skips the BVH feed passes.
- SEND_BAR auto-on cost 7-8 % on 16 GB PCs (#3965): off unless set.
- VICTORY_WINDOWS_BAR_MB=4096 when unset, on 16 GB cards too (#2313).
- The release notes print two different SHA-256 values for victory.exe (7781... at the
  top, 0653... at the bottom). EZBG builds from source, so nothing depends on it.
### foxhound v0.8.2 (c4fc943, 2026-11-30 08:00): one thing vnv does not have
Read against the vnv release commit c71899d9 by fetching each touched file raw: zero
mentions of VICTORY_HOST_FLOAT / host_float in any of them. Not in vnv.

foxhound 03ab739 "Shaders on NVIDIA: max/min/med3 and the legacy product in exact host
forms (VICTORY_HOST_FLOAT)", by its release notes: on NVIDIA the translator wrote
v_max/v_min/v_med3 (-0 ordered below +0) and v_mul_legacy/v_mac_legacy/v_mad_legacy
(0 times anything is 0) as four to seven host operations each; now the host's FMax/FMin,
a min of a max, and a product with one compare. Replays of a night city frame: 8-10 ms
less GPU work when the card is near its memory limit (as 8 and 12 GB cards are):
volumetric light 5.0 -> 1.2 ms, tiled lighting 4.1 -> 0.2 ms. On by default; off with
VICTORY_HOST_FLOAT=0. Changes the translator, so shaders translate once more.

  apps/victory/src/replay.rs 7, victory-gpu/src/host.rs 5, indirect.rs 8,
  victory-shader/src/emit/lower.rs 39, mod.rs 46, valu_tests.rs 75 lines

Why it matters for EZBG: vnv at 17 fps leaves the card ~50% idle and the CPU submit
thread is the wall (profiled today, closed as not worth patching). This is GPU time,
the half of the budget nothing has touched. It is a shader translator change, the
highest-risk kind: port it only on top of a benched re-pin, as its own patch
(patches\vnv\0006), with the shaders re-translated and a frame comparison.

Rest of foxhound v0.8.2: water tiles lit, terrain page table reaches the card, GPU
particle emitters translate, card compare batched (a port FROM vnv), less CPU waiting
(DIRECT submission overlap, PR #80), DLSS Balanced + steady 30 fps as launcher
defaults (their "Recommended" tiers: 6-8 GB Series S, 10-12 GB Series X 1440p).
Known: black patches on some ground and walls, 8 GB cards short of memory, no ray
tracing. Nothing else to port: vnv has the v0.8 line.
### 2026-11-30 - What foxhound v0.8.2 has that vnv c71899d9 does not (verified in the trees)
scripts\feature-check.ps1 searches a tree by switch and phrase; every "no" below was
then read in foxhound's commit and checked in vnv by symbol and by shader digest.

IN vnv already (by substance, whatever the name): card compare batched
(VICTORY_CARD_BATCH), the bitset join of card pieces, FSR 3 with SDK 2.3.0's DLLs,
every water tile lit, the terrain page table, and every item of vnv's own release.

NOT in vnv:
1. 03ab739 VICTORY_HOST_FLOAT. The translator's max/min/med3 and legacy product in the
   host's own forms. foxhound: 8-10 ms less GPU work a frame near the memory limit
   (volumetric light 5.0 -> 1.2 ms, tiled lighting 4.1 -> 0.2 ms). 180 lines in 6 files
   (emit/lower.rs 39, emit/mod.rs 46, valu_tests.rs 75, host.rs 5, indirect.rs 8,
   replay.rs 7). Changes the translator: shaders translate once more. The one GPU-time
   fix; EZBG is CPU-bound with the card at ~50 %, so it raises the ceiling, not today's fps.
2. 4ec928a, one of four GPU particle emitters. foxhound widens GpuParticleEmit
   CS_Emit_Dynamic_Model_Skinned (ae0deeafe219c15c), _AttachMesh_Skinned (5e3dd99e0f067aee),
   _EdgeHashGrid (57f1b81de55c2842) and _AttachMesh (407eca669212d400). vnv has the first
   three (crates/victory-shader/src/emit/mod.rs) and not the fourth: one program still
   refused on a 32-lane host and its dispatches dropped every frame. ~10 lines in mod.rs.
3. dd8c48a watch::guard_ahead: a submission guards the view memory its refreshes touch
   in one go (was one guard per refresh: ~156 guards, 20 ms guarding + 5 ms publishing a
   frame on their RTX 4070 / 5600X, all threads summed). foxhound says it was ported FROM
   vnN a6567e07, but that commit is not on vnv's GitHub (422), and guard_ahead is in no
   vnv file: it lives in foxhound only. 154 lines in watch.rs (130), host.rs (19),
   shadow.rs (5). A submitting-thread fix, the thread that is EZBG's wall: worth a bench.
4. e659ba8: wide_threads() asks Windows (available_parallelism) on every call when
   VICTORY_WIDE_THREADS is unset (shadow.rs:2696 in vnv): 0.6 % of the submitting thread
   in foxhound's measurement. ~18 lines, the env read is already cached in vnv; the
   parallelism read is not. Trivial and safe.

Not foxhound's and not needed: its launcher tiers (our profile scales by card), its
"steady 30 fps" default (a choice), DLSS Balanced default (ours is the game's FSR).

Order if ported: 4 and 2 are small and safe. 3 is the one to measure. 1 is the prize
and the risk, on its own, with the shaders re-translated and a frame comparison.
### 2026-11-30 - Re-pin built: vnv c71899d9 (v2026.11.30.01), patches 0001-0005
state\builds\vnv-c71899d9-release.exe, SHA-256
9F25B1F9E30CC34BF12615E84D8E75EE42A2FEA62AE1CD44E06CD5D500002C62, 15.9 MB,
built 19:51 in 6.8 min (fat LTO, one codegen unit, rustc 1.98.1 MSVC via the shim).
abi-check.ps1 on the release tree: device 45/45, queue 10/10, list 57/65 with the same
8 slots at the known newer-title shift. 41 PRs and DXR moved no vtable.
This exe is the 5-patch baseline: the build read the tree before 0006 and 0007 were
written. The shipped exe is the next build, with all seven.
Two lessons: a build tied to the conversation died silently in the final LTO link
(no error, no exe, its cargo children gone, the shell orphaned): build detached
(Start-Process, own log). And `ezbg build` applies patches with a plain `git apply`,
so a patch that only goes on with --3way (0003 did, after the release moved fn execute
417 lines) must be regenerated, not left to the fuzz.
### 2026-11-30 - The shipped build: vnv c71899d9 with all seven patches
state\builds\vnv-c71899d9-release.exe, SHA-256
7FD36451C4E2A4BEC900E9C7E968F101642097FE2358D8698C658B8B88204518, 15.9 MB, built 19:58
in 5.8 min. The log shows all seven applied (0001-0005 refit, 0006 the fourth particle
emitter, 0007 wide_threads once). This replaces the 5-patch baseline (9F25B1F9...,
kept in the record above for the comparison if a bench ever needs it).
### 2026-11-30 - prepare on the new pin
`ezbg prepare vnv` at 20:03:58: 25,789 shaders in the cache, 132 s. 196 do not translate:
195 are a container without a vertex, pixel, compute or mesh program, one is a lane mask
holding lanes elsewhere read as data. Whether the old pin had the same 196 was not checked.
Pipelines are made on first use; `ezbg warm` builds the used ones after a run. No run of
this build yet: its first bench against the 17 fps baseline (run 20261130-070849-vn)
waits for the user.
## 2026-11-30 - First run of the re-pin: 11-13 fps, memory spilling (run 20261130-201310-vn, no verdict)
vnv c71899d9 with patches 0001-0007, vn profile with the release default set. The run
reached the room but never held 60 s: the compiler went busy twice and the bench restarted
its warm-up. Closed by the user at ~9 min. No summary.json, so no measured median.
HUD at the time: 13 fps, 75 ms, "CPU-bound: runtime prep", OUT OF MEMORY.
Last frame lines: 10.3-10.9 fps, 92-100 ms/frame, preparing 38-50 ms (copies 20-26 ms,
57-70 MB), copying back 8.7-9.5 ms for 0.2 MB, 6,200-7,400 draws/frame, ~570 missing.

The old pin's baseline is 17 fps (run 20261130-070849-vn). Upstream claims 15.7 -> 17.5-18.4
on a 5070 (Series X, native 1440p, 12 GB). On this 10 GB card the new default set is slower.

Memory, from vnv's own lines:
  memory now: committed 28.4 GB, the card's own 5808 MB of a 9285 MB budget,
              the PC's shared with the card 4477 MB in use
  residency: host memory pressure: physical_free_mib=3036, available_commit_mib=62260,
              buffer_mirror_span_mib=1809, game_filled_gpu_texture_mib=1366
  card buffer limits: max 3072 MB (ours, in force); host copies in the card's memory:
              3555 copies, 1801 MB
So commit was plentiful (62 GB); physical RAM was short (3 GB free). The card is half
empty (5.8 of 9.3 GB) while 4.5 GB sits in shared memory.

Cause (initially suspected, later DISPROVED by run 2):
VICTORY_CARD_ALL=1 was suspected of driving the shared-memory spill. Run 2
(20261130-232148-vn, VICTORY_CARD_ALL=0) ran 10-12 fps, 83-98 ms/frame,
preparing ~42 ms, copying back ~10 ms, shared 4700-4768 MB, card own 5828 MB
of 9285 MB, 7,331-7,578 draws/frame, dropped 291-309.

Diff against old-pin baseline 20261130-070849-vn (17 fps):
- Old pin actually had MORE shared memory (7,268 MB vs 4,700 MB) and nearly
  identical card VRAM (5,783 MB vs 5,828 MB) and runtime prep (44 ms vs 42 ms).
- What changed: 070849-vn dropped 1,776 draws/frame (4,376 drawn); 232148-vn
  drops only 291-309 draws/frame (7,578 drawn) and commits 26.5 GB vs 21.3 GB
  (physical_free_mib=3036). The extra ~30 ms/frame is title/submit work over
  nearly 2x the draws plus host RAM pressure.

Upstream vnv v2026.11.30.02 (84bd61e2) and v2026.11.30.03 (e1251c31) explain
the new character banded/cone artifact and shader-cache churn:
- Commit 075750a4 (.02) reverted #3838 copy-back classes (VICTORY_UNIFIED_BACK,
  WC_NO_BACK_PC, WC_PIECES, WC_NO_BACK_MIN_BYTES) and COMPILE_MEMORY=0: shader
  writes left on the card in WC memory pulled faces/hair into cones/bands.
- .02 also fixed slot eviction (#3750), 512 MB texture reserve (#4005), #3272,
  #3994, #4003 packed-word shader fix; .03 fixed #4231 (preload cache wipe) and
  #4176 (preload with FG off).

Bugs fixed in EZBG (2026-12-01):
- hud/hud.ps1:612: caption regex missed parentheses in "(frame gen N fps)"
  (patches/vnv/0001-window-caption.patch:24), stalling HUD/bench during FG
  (confirmed in 20261130-163216-vn hud.csv: 0 rows with draws >= 100); fixed
  F8* dim color check at line 599 and high-shared-RAM detection at line 578.
- launcher/ezbg-launcher.ps1: wired Speed switches (swEarlyDepth, swNoBack,
  swSoftViews, swTexNoWait, swThin), Lighting Fog Cap (VICTORY_AMBIENT_AIR),
  Picture/Lighting overrides (dlssModel, bvh, ambient, shadowLift) into
  Get-RunSwitches (victory run does not read victory-settings.txt), swMouse for
  vnv (VICTORY_MOUSE_CAPTURE/WARP=0), swUseMenu via Get-EffectiveState,
  btnClearShaders source arg, 74% texture room for >2x DLSS FG, and stopped the
  5s timer from overwriting victory-settings.txt.
- lib/Profiles.ps1: removed reverted .01 defaults from vn and wired
  VICTORY_ADVISOR_FIRST=0 + VICTORY_ADVISOR=0.
- lib/Hardware.ps1, ezbg.ps1: removed dead $unsigned pipeline, guarded dxc
  [version] folder filter, and derived minutes on rebuilt missing summaries.
## 2026-11-30 - The audit (docs\AUDIT-2026-11-30.md) and what was done with it
Read in full; every high and medium finding checked against the code before fixing.
Note on the history: commit 3b176d1 carries the subject of the commit before it
("Fixes from the 2026-11-30 audit: H1, H2, M1, M3, M5a"). Its content is the doc-drift
fixes (M4, M5b/c) for README.md and docs\OPTIONS.md. Not amended: that needs a
force-push.

Fixed and pushed:
  H1  Runs page threw on every run (frames.FpsMedian -> frames.Fps.Median). One
      summary here (the run that crashed at start) has frames present and null, so
      each level is read by name; a run without numbers shows a dash.
  H2  HUD's LIMIT block: the CPU branch passed a Color as a brush ($C.Cpu -> $B.Cpu),
      an exception on every paint in the state a normal run sits in.
  M1  clean -All deleted state\pins (tracked). Kept now; the warning says so.
  M3  Narrow HUD 20 px short for the LIMIT block. 316 -> 336. Also "compiling" is the
      verdict only from 20 being made (the HUD's amber threshold).
  M5a TDR delay under the threshold is 'bad', was 'warn'. This machine: 60 s, ok.
  M4, M5b/c  README and OPTIONS corrected (pin verifier, preflight, default_source,
      VRAM a warning, TDR a stop, max and mf pins, auto tuning's order and numbers).

Found while doing M4: every generic profile pins VICTORY_CARD_BUFFERS_MB=512 (safe,
balanced, max, rt, diag), the mf family 1024, handheld 256. The card-scaled value
from this afternoon therefore reaches only vn. Left as is (never measured on this
card for those sources) and documented in OPTIONS.md with the -Set to try it.

## 2026-12-01 - Built vnv e1251c31 (v2026.11.30.03) with patches 0001-0007
`state\builds\vnv-e1251c31-release.exe`: 16,764,928 bytes, built 2026-12-01 06:42:08,
SHA-256 `F8654DF0AFF69F459FD6689857083D65741666343F5354F3EF088496BD7AE793`.
All 7 patches in `patches\vnv` applied plainly (`git apply`). Unbenched at time of
writing; `ezbg prepare vnv` + `ezbg warm vnv` + 60 s bench pending VRAM clearance.

## 2026-12-02 - Repository audit: ProjectLeonida/mandy (ce08fea0) and tshadofr/Leila (9f22c1ab)

Decision: stay on `vnv` (`trustno1-coder/VIctory-NVIDIA` `e1251c31`) + our 7 patches.
Do not switch to `Leila` (its `vnv` base `93008750` is 2,242 commits behind our pin,
with ~21 of its 32 patches already upstreamed into `e1251c31`) and do not switch to
`mandy` (all 675 env vars renamed `LEONIDA_*`, diverged crate tree, tuned around 16 GB
Series X cards; top perf deltas are 20-90 lines each and can be written cleanly on `vnv`
after `e1251c31` is benched). Reconsider an A/B against `mandy` only if `e1251c31` fails
to recover our 17 fps baseline after switch isolation.

### ProjectLeonida/mandy (GPL-3.0, d3d12/ runtime @ ce08fea0 / 1abef08d)
Verified missing in `D:\ABDM\GTA6\Work\src\vnv` (`e1251c31`):
- Confirmed bugs present in our `e1251c31`:
  - PR #2836 (`76746d35`, +23/-0): `crates/victory-hle/src/modules/xmem.rs:2035-2045`
    `arrange()` never removes `have` from `owner` when moving a page to an unowned slice,
    allowing a later page in the same call to swap it back.
  - PR #2852 (`2705632c`, +97/-25): `crates/victory-gpu/src/descriptor/host.rs:1020-1026`
    single global `PAGE_WRITTEN` / `BAKE_PAGE_WRITTEN` lists drained by the first view
    heap, starving other bound view heaps of DirectStorage physical-page updates.
  - `2cb6bdd4` (+20/-1): `crates/victory-gpu/src/list.rs` depth UAV barrier does not wait
    for `resource::twin_plane_resource` (present in `resource.rs:490`, unused in `list.rs`).
- High-ROI performance deltas (all author-measured on RTX 4060 Ti 16 GB / RX 6800,
  unverified on our RTX 3080 10 GB):
  - `955e7d9c` + `19d3484d` (`LEONIDA_BATCH_HEAP_READS`, `draw.rs` +45/-13): indirect
    batches stay open past programs that only read heap-picked views (clamp passes
    928 -> 175-186/frame, GPU -3.67 ms, frame median -2.11 ms, run d310).
  - `51fbf718` + `f85d1790a` (`LEONIDA_WC_SUBRANGE_NO_BACK`, `shadow.rs` +19/-3) and
    `LEONIDA_GPU_READ_ONLY_NO_BACK`: excludes the 47 MB write-combined (`0x2404`) and
    GPU-RO subranges of the mixed 147-174 MB 32-bit graphics heap copy (-0.99 ms GPU and
    -0.99 ms submit thread, run d317; whole-copy `VICTORY_WC_NO_BACK` misses it).
  - `d367675c7` (`LEONIDA_INDEX_HEAP_SPANS`): incrementally updates per-copy heap buffer
    spans (-1.61..-1.64 ms median on 4060 Ti, -4.8 ms walking on RX 6800).
  - `LEONIDA_TAKE_BLOCKS`: compares dirty card-copy pages in 4 KiB blocks before upload
    (27-28 -> 10 MB/frame, -1.69 ms median / -1.84 ms GPU / -1.87 ms submit, run d271).
  - `LEONIDA_SECTION_MB=16`: 16 MiB physical-page sections (walking median 105.1 -> 91.7 ms,
    p90 139.3 -> 113.9 ms).
  - AVX2 / CPU PRs: #2699 (`653f60d3`, `merge_piece_avx2`), #2689 (`da56079c`, 32-byte
    descriptor `changed_records`), #2695 (`0259473b`, `Layout::detile`/`tile`), #2690
    (`3ee508b4`, BCPack AVX2 lanes), `357c7102` (reuse CB fills), `6fe30fb9` (inline first
    CB slot), `b4d32890` (send prepared lists in order), `LEONIDA_TEXTURE_HASH_BACKOFF`
    (-0.76..-1.67 ms median) + AES-NI `digest_aes`, `VIctory-lap` cuts (`LIST_FRONTS`,
    `FRONTS_LEAN`, `SEND_TAKE_BESIDE`, `CLOSED_AHEAD`, `KEEP_BY_LIST`, `ENTRY_ONCE`).
  - Shader translator batch (re-translates cache): `d905b003` (`HOST_FLOAT`, from foxhound
    `9b11fac5`), #2687 (`bf964448`, hoist uniform `createHandleFromHeap`), #2862 (`bc332322`,
    cache immediate sampler handles in entry block), `paired.rs` (water `CS_TransmissionVolumetrics`
    at <0.3 ms + 33 approximate compute shaders + multi-wave `CS_DefragHeap`), #2750 (`fxhash`
    -10..15% translate wall), #2788 (compact BDD unique table -3% wall).
  - Visual/stability: `LEONIDA_REFLECT_MOST=0.5` (glowing eyes / oily indoor floors),
    `LEONIDA_AMBIENT_ALPHA=4` (white indoor specks), #2904 (`AMBIENT_GREEN`/`BLUE`),
    `LEONIDA_FG_RESET_STALE` (frame gen reset across pause/map), `LEONIDA_CROSS_COPY`,
    #2826 (`REAPER_LIMIT`), `LEONIDA_CVT_SATURATE` / `LSHL_ADD_SCC`, `65f372c0` (first
    masked draw coverage).
- Note: PR #2865 (`feat/rtx3090-vram-perf-and-translator`) targets `mandy`'s legacy Vulkan
  `runtime/` + `rdna2spirv`, not `d3d12/`.
- Already present in our `vnv e1251c31` (do not re-port): `XTaskQueueTerminate` composite
  fix (`xasync.rs:794`), unlocked pool growth (`pool.rs:2014`), `bcpack.rs` BC7 dictionary
  fix, `static-samplers.txt` priming (`pipeline/samplers.rs`), `VICTORY_LDS_BOUNDS` + 25
  face exemptions (`facewatch.rs`), `MINMAX_NONZERO`/`MED3_CLAMP`, `UPLOAD_GUARD`,
  `PICKED_WRITES`, `CARD_ROOM_FOR_TARGETS_SETTLE_MS`, `SKIP_BINK`, `VICTORY_CONTROLS`,
  `VICTORY_D3D12_DRED=faults` (`host.rs:3111`), `VICTORY_WARM_SHARED=1` (`warm.rs:324`),
  `texback.rs` thread-local `TILED` scratch reuse.
- Measured and rejected by `mandy` (negative evidence): `COPYBACK_ELIDE` (+400 ms),
  `CARD_WINDOWS_MB=1024 + CARD_RESERVE_BUDGETS` (57 -> 66 ms), `MESH_AMPLIFY` (+4.4 ms),
  `MESH_COUNTS` (+1.7 ms GPU), `SEND_CHANGED` (+0.8 ms median / +5.1 ms submit),
  `MERGE_CARD_COPIES=0` (+53 ms), `RELAY_EACH` / `SUBMIT_FRAMES=3`, `D3D12_BACKGROUND=0`
  (80 -> 118.6 ms), `PORT_CONSTANTS=1` (290 ms), `WRITE_SITES` (~0 ms).
- Tooling notes: `play-nvidia.ps1` checks `NVIDIA\DXCache\*.nvph` against the 4 GB cap and
  detects emptied caches via `driver-cache-files.txt`; `D3D12_DRED=faults` saved ~6% GPU
  busy vs `light`.

### tshadofr/Leila (GPL-3.0, v1.0.0 @ 9f22c1ab)
- Same `VIctory-NVIDIA` patch-series model (`engine/BASE` = `93008750` + 32 patches) plus
  portable Tauri/WebView2 launcher (`launcher/src-tauri/`).
- 21 of 32 patches are already upstream in our `vnv e1251c31` (including `mirror.rs`,
  `samplers.rs`, `sky_miss_left_out`, `tabled_out`, `DESCRIPTORS_VOLATILE`, ambient NaN/Inf
  clear, `outside_sorted_into`, `Blocks::all`, refresh pre-filter before `ask_ahead`,
  `TITLE_WATCHDOG`, `MEMORY_NEAR`, `COMMIT_GROWTH`, `HDR_CLAMP`, `early-pipelines.txt`,
  `WM_SETICON` / `VICTORY_ICON`, and the 4 LDS hashes).
- Real deltas not in `vnv e1251c31`:
  - Patch `0010` (`VICTORY_PLACED_TITLE` + `VICTORY_PLACED_UNDECLARED`, +80 lines in
    `host.rs` / `host/place.rs`): `vnv e1251c31` already has `VICTORY_FILL_TITLE`
    (`host.rs:5916`, currently unset in our `vn` profile) but lacks `PLACED_TITLE`;
    measured 88.5 -> 73.9 ms median when upload fills stall behind flights.
  - Patch `0012` (`VICTORY_TRIM_BELOW_MB=8192`, `VICTORY_TRIM_GENTLE=1`, `residency.rs`
    +164 lines): paced 16 MiB working-set trimmer with 2 ms pauses (avoids harsh
    `K32EmptyWorkingSet` spikes under RAM pressure).
  - Patch `0004` (`VICTORY_POOL_GATE` + `VICTORY_WATER_TILE_SLOTS`): hard-gates 64 MiB
    texture pool growth against real VRAM + reserves.
  - Patch `0008` (`paired.rs`, prefer `mandy`'s newer version), `0015-0016` (`SAVE_CAPTURE`
    JSON story saves), `0017-0019` (native F4 mod menu hooking the game's deferred cheat
    queue + model streaming wait for vehicle spawns), `0032` (`run.rs` writes default
    `bindings.ini` + trims F1 menu under external launcher).
- Launcher ideas to borrow: `engine/translator-key.ps1` (hashes translator sources so
  GPU-only patches skip full shader re-translation), `game_settings.rs` (`settings.xml`
  UI-resolution / graphics patching with `.original` backup).

### EZBG Phase 1 fixes (2026-12-02)
- `lib/Evidence.ps1`: added `Test-BenchCompilerIdle` and relaxed `Wait-Bench` from strict
  `compiling -eq '0'` to `0..2` (recording `compiling_max` in `bench.json`) so 1-2 stuck
  `slow-pipelines.txt` shaders cannot stall the 60 s bench window (seen in run `232148`).
- Verified `ezbg.ps1:311,317` `Get-SourceDir $Name` already resolves to
  `D:\ABDM\GTA6\Work\src\vnv\bindings.ini` (present on disk).

## 2026-12-02 - Benching vnv e1251c31 before and after patches 0008 + 0009

### Run `20261202-045428-vn` (unpatched `e1251c31`, 0001..0007): 12.0 fps median (ROOT CAUSE FOUND)
- 60 s steady kitchen (`draws_median = 7,157`): **12.0 fps median** (`86.1 ms`), 10% low
  **9.0**, 1% low **1.0**, mean **11.08 fps** (vs `41adb551` `070849`: 17.0 fps / 59.6 ms).
- **Root cause of the 17 -> 12 fps regression:** 6-9 compute shaders (`b3e7781d53ff8326`,
  `f7c4f227a2a4c4b2`, `ae83305f523f4b1b`, `77a7af30c430cd16`, `5b6eed17c131f881`,
  `21d27f785da6d2b1`, `8080af82aaac33df`, `098fc28e44347a00`, `9aa4a785e0800cda`) that
  compiled in 0-2 ms on `41adb551` crash `nvgpucomp64.dll` (`0xc0000005` -> `E_OUTOFMEMORY`)
  on `e1251c31` even with 11.9 GB free RAM. `pipeline/make.rs` retried them every 1,000 ms
  forever (285 crashes in 2.8 min), leaking ~18 MB/attempt (`unnamed` RAM grew 2,970 ->
  7,594 MB = **+4.62 GB in 94 s**), dropping free physical RAM to 305 MB and paging 6.8 GB
  to disk (`game ms` 14.2 -> 28-38 ms, present wait 10-13 -> 36-74 ms).
- Shared GPU memory ("IN RAM") was 5.36 GB (lower than 17 fps baseline's 7.27 GB) — NOT
  the cause of the fps drop.
- Also found `ezbg prepare` was pinning `VICTORY_VIEW_LIMIT=999999` vs RTX 3080's probed
  `1000000`, missing the shader cache on launch.
- Upstream notice: `trustno1-coder/VIctory-NVIDIA` received a DMCA takedown on 2026-12-01
  (HTTP 451). Local `Work\src\vnv` (`e1251c31`) and `state\builds\` EXEs are intact.

### Run `20261202-052314-vn` (`e1251c31` + patches 0008 & 0009, SHA-256 `7C9535B8AEF6AFB0...`): **18.0 fps median (+6.0 fps)**
- Build: `state\builds\vnv-e1251c31-release.exe` (16,783,360 bytes, 2026-12-02 05:22:27,
  SHA-256 `7C9535B8AEF6AFB09B605D17AB4454F7D1680124CD0CB808C6C0A49B126ACC1A`).
- Patch `0008`: capped `driver_oom` retries at 2 in `pipeline/make.rs`; ported `mandy`
  `#2836` (`xmem.rs` `arrange` stale owner), `#2852` (per-heap `PAGE_WRITTEN`), and
  `2cb6bdd4` (depth-plane twin UAV barrier).
- Patch `0009` + `vn` profile: `VICTORY_TAKE_BLOCKS=1` (`mandy 6d0ba44f`),
  `VICTORY_WC_SUBRANGE_NO_BACK=1` (`mandy 51fbf718`), `VICTORY_FILL_TITLE=1` +
  `VICTORY_PLACED_TITLE=1` (`Leila 0010`), `VICTORY_AMBIENT_ALPHA=4` (`mandy 915f7654`),
  `VICTORY_D3D12_DRED=faults`.
- Results (60 s steady kitchen, `draws_median = 7,267`):
  - **18.0 fps median** (`55.4 ms`, peak **20.5 fps** / `48.9 ms`), **10% low 16.0 fps**
    (up from 9.0), **1% low 6.0 fps** (up from 1.0), **mean 17.67 fps** (up from 11.08).
  - Beats both `045428` (**+6.0 fps / -30.7 ms**) and our old `41adb551` 7k-draw kitchen
    baseline `070849` (**17.0 -> 18.0 fps**, 10% low **15.0 -> 16.0**, mean **16.15 -> 17.67**).
  - `nvgpucomp64.dll` crashes cut **285 -> 25** (capped at 3 tries per shader); private RAM
    held flat at **21.4-21.8 GB** instead of leaking to 24.1+ GB; `game ms` dropped **28-38 ->
    8-9 ms**; title present wait dropped **36-74 -> 5-8 ms**; `TAKE_BLOCKS` cut card uploads
    **35 MB -> 9.9 MB/frame**; `compiling` dropped to **0**; white indoor specks cleaned by
    `AMBIENT_ALPHA=4`.
- Remaining issues to fix next:
  1. Horizontal dark lines/webbing around Jason's neck/shoulders remain on `e1251c31` (clean
     on `41adb551`), alongside 8-9 compute shaders failing `CreateComputePipelineState` with
     `E_OUTOFMEMORY` (which also still trips EZBG's `OUT OF MEMORY` HUD badge on stderr match).
  2. Still CPU-runtime-prep bound (`prep 42-45 ms`, GPU 62-74% / `wait GPU 0 ms`): next
     high-ROI targets are `BATCH_HEAP_READS` (`mandy 955e7d9c`), `INDEX_HEAP_SPANS`
     (`mandy d367675c7`), `SECTION_MB=16`, and AVX2 shadow/descriptor scans.