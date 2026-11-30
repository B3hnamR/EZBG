# VIctory fork triage sweep - 2026-11-27

Scope: commit logs since 2026-11-23 (`git log --all --since=2026-11-23 -40`) for the 24 repos in the sweep list.
Clones live in `D:\ABDM\GTA6\Work\latest\`. Only subjects were read; diffs were checked (stat only) for a few
commits. Subjects below are quoted from the logs (cut with "..." where long).

Problem tags:
1. Blocky/flat lighting, haze/fog, poor lighting with ray tracing off
2. VRAM pressure on 10 GB cards
3. GPU-bound cost (target 25 fps)
4. Blocky/half-updated textures, TEXTURE_NO_WAIT, rainbow skin
5. DLSS / upscaler on NVIDIA
6. Mouse camera / input
7. Crashes, watchdog, device removal, stalls

Not verified: whether each listed commit is already in our base 79f36b3. Check before porting.

## Clone status

| Repo | Result |
|---|---|
| VIctory-loud (louddifference) | clone failed (private/404) |
| ztrx (Zettrox) | clone failed (private/404) |
| retailayer (caughtwitlean) | clone failed (private/404) |
| VIctory (DexNom) and VIctory-Marvisak (Marvisak) | first pass put both in `VIctory`, so the Marvisak log was not captured separately. Fixed: Marvisak cloned to `VIctory-Marvisak`. The `VIctory` log below is DexNom's history, which includes Marvis PR merges. |

Other dirs in `Work\latest` that are not in the list (WASDeKeys `victory-low-end-pc`, `i95`, `klbf-lab`, `p1nkman-VI`, `Vice-Tay`, `VIctory-upstream`) were not swept. `victory-low-end-pc` has VRAM-relevant commits (see Notes).

## Per repo

### PAG6Port (amirshaker000) - many commits 2026-11-27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 5865fb7 | "DLSS Super Resolution through the title FidelityFX dispatch (VICTORY_DLSS), port of foxhound 89dca0a59" | 5 | VICTORY_DLSS |
| b997637 | "RTX 3070 8 GB launcher: Unified 8 GB set with VRAM sized for desktop apps, ... DLSS when Streamline DLLs are present" | 2, 5 | launcher |
| 65c38e0 | "Memory switches: idle times for staging and windows, and the most a read buffer keeps" | 2 | VICTORY_STAGING_IDLE_MS, VICTORY_WINDOW_IDLE_MS, VICTORY_READ_KEEP_MB |
| 0ddc02e | "Give up the render-target reserve once targets settle" | 2 | VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS |
| 57c4b91 | "Mouse stick in device mode; host preludes recycled and capped ... staging idle retention capped" | 2, 6 | VICTORY_MAX_PRELUDES, VICTORY_STAGING_KEPT |
| b79d441 | "GameInput mouse device (port of trustno1 12b1d16), fed by our pinned cursor" | 6 | - |
| 4a20a15 | "Mouse: faster default camera (600 counts a second for full stick, was 1800)" | 6 | VICTORY_MOUSE_SPEED |
| cb04b61 | "Mouse: no cursor over the game window while it has the focus" | 6 | - |
| d8c1a18 | "Volumetric light on 32-lane hosts: its two tiled programs widened" | 1, 3 | - |
| 88b06d2 | "Depth planes given their twin before the draw that uses them" | 1 | VICTORY_PLANE_NOW=1 |
| 95d4719 | "Write-combined title memory: no write-back of shader writes" | 3 | VICTORY_WC_NO_BACK, VICTORY_WC_NO_BACK_MIN_KB, VICTORY_WC_BAR |
| 424c4c8 | "GPU: pin the texture a placed view aliases while the copy uses it" | 4 | - |
| acf47ad | "Support the aligned water height texture readback for boat missions" | 4 | - |
| d77e810 | "Finish failed NVIDIA pipeline jobs after a Rust panic" | 7 | - |
| 22bd90d | "RTX 3070 launcher: THIN off (whiteout/blur), BVH_MISS, PLANE_NOW ..." | config | - |

### readmet3xt-lab / foxhound - 2026-11-27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 41b4a05 (merged ac7a591) | "Pixel programs keep the console's early depth test" (diff: 5 files, +249) | 3, 1 | VICTORY_EARLY_DEPTH=1 |
| 2db59d4 (merged ff18de2) | "A stand-in for reflections without rays" | 1 | VICTORY_AMBIENT_SPECULAR=<share>[,<sky>] |
| 9f6fb77 | "Reflections stand-in: opaque surfaces only; the alpha layer with VICTORY_AMBIENT_SPECULAR_ALPHA=1" | 1 | VICTORY_AMBIENT_SPECULAR_ALPHA=1 |
| 9b91d27 | "Reflections stand-in: the depth is the picture's, twice the rays' image each way" | 1 | - |
| 175d62f (merge agent/dlss) | "DLSS Frame Generation on Series X with the colour without the interface" (+732/-16) | 5, 3 | VICTORY_FRAMEGEN |
| 8a93538 | "Frame generation: where a frame's time goes in Streamline's calls" | 5, 3 | - |
| b8aadfa | "FidelityFX: said when the title's own upscaler is not made" | 5 | - |
| 2ff3e4a (merge texqueue-ports) | "texture queue lock work (marks, batched tells, split lines; on), VICTORY_TABLED_REREAD and VICTORY_QUEUE_HOST_TEXTURES (off)" | 4, 3 | VICTORY_TABLED_REREAD, VICTORY_QUEUE_HOST_TEXTURES, VICTORY_POOL_SMALL, VICTORY_SHOW_NEW_LATER, VICTORY_PRELUDE_UPLOADS |
| 91df493 | "VICTORY_PRELUDE_UPLOADS=1: title textures uploaded on the list's prelude" | 4 | VICTORY_PRELUDE_UPLOADS=1 |
| 13dca45 | "Texture pass: a slot shown after its upload or flipped uses the view read at its turn's start" | 4 | - |
| ee3fb52 | "VICTORY_SHOW_NEW_LATER=1: slots show a texture made while earlier lists run only once those ran" | 4 | VICTORY_SHOW_NEW_LATER=1 |
| 185bc4c | "VICTORY_POOL_SMALL=0: pooled textures at 64 KiB multiples" | 2, 4 | VICTORY_POOL_SMALL=0 |
| f1edd66 / 8c1fa5d | "Merge agent/submit ... Spread work wakes only as many kept threads as there are jobs" | 3 | VICTORY_HEAP_SYNC_FIRST, VICTORY_SYNC_IN_PLACE, VICTORY_SPANS_QUICK, VICTORY_SYNC_FINE, VICTORY_HEAP_SYNC_AT_SUBMIT |
| bacb402 / 45f6250 | "Frame rate switch: VICTORY_FRAME_INTERVAL_MS" | (base has 60 fps) | - |

### victory-nvidia-megafork (rorodev6) - base repo, 2026-11-26
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 77137b9 | "Stand-in for the indirect light with ray tracing too, in a band" | 1 (RT on) | VICTORY_AMBIENT_RT=<least>,<most>[,<level>] |
| 5d6bd84 | "Upload title textures in submission prelude to fix frame-order & flickering" | 4 | - |
| 2d1dc38 | "Texture read-backs: written by a thread of their own; landing timing split" | 4 | - |
| cd8dfc0 | "PC FidelityFX FSR 4.1.2 to 4K (-Fsr4K), ported from DexNom/VIctory ab34a8b2" | 5 (FSR, not DLSS) | -Fsr4K |
| cda4987 | "fix(scripts): windows in card memory the CPU maps, for 16 GB PCs" | 2 | - |
| 1b0fd75 | "fix(scripts): make the NVIDIA BAR window cap opt-in" | 2 | - |
| 12b1d16 | "HLE: a mouse device, so the camera follows the mouse" (merge #9) | 6 | - |

### VIctory-Belobug-AMD (Belobug) - AMD focus, 2026-11-26/27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 0e006f0 | "Masked patch and mesh launch on by default ... run 362 waiting for the card 21 -> 2 ms and the usual frame -10 to -15 ms" | 3, 7 | VICTORY_MASKED_PATCH, VICTORY_MESH_LAUNCH=0 |
| 3221ac4 | "VICTORY_MASKED_PATCH (off, alt; fps47): a page with more changed runs than the merge cap is patched on the card" | 3 | VICTORY_MASKED_PATCH |
| f9e0371 | "VICTORY_DENY_PIPELINES_FILE: hashes from a file too ... for the 1,000 CS_RaytracingResolve programs, built 30-80 ms before card losses" | 7 | VICTORY_DENY_PIPELINES_FILE |
| a42b627 (Exopus) | "Pipelines: a dispatch waits for its compute pipeline until it is made" | 7 | VICTORY_PIPELINE_COMPUTE_WAIT=0 |
| 0a40a00 | "... card hashing a group a piece and 512 MB of small tiles on a full card by default" | 2, 3 | VICTORY_SHADER_OPT bit 128 (off) |
| 30c1466 | "Scratch spare chunks stay capped at 128 MiB by default here" | 2 | VICTORY_SCRATCH_SPARE_MB |
| 62a8d51 | "Second outside list: ... texture refresh ahead 8 ways, heap worker lists 128 MiB" | 2, 4, 3 | VICTORY_SEGMENTS_ACROSS |
| 3461f52 (in victory-fork) | "VICTORY_GPU_DETILE (0/1/alt, off): staging buffers hold the title's tiled bytes" | 3, 4 | VICTORY_GPU_DETILE |
| bcc5421 (in victory-fork) | "VICTORY_INPLACE_CONSTANTS=1 (off): the title's 174 MB constants heap is opened for the card" | 2, 3 | VICTORY_INPLACE_CONSTANTS=1 |
| 9a9091d / 4966cd6 | "Ray tracing runs: the structure builder no longer stalls the title" / "The ray-tracing structure builder runs by default" | 1 (RT; we run RT off) | VICTORY_BVH_BUILDER=0 |
| 4eb6cfd | "Merge PR #324: ... AMD's compiler crashes on 29 compute pipelines on RDNA4" | 7 (AMD) | - |

### VIctory-7900XTX (avatarmanz) - 2026-11-26 only (no 11-27 commits)
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 9576c45 | "Light stand-in settles by time by default ... rooms stop being too bright/dark for seconds" | 1 | VICTORY_AMBIENT_SETTLE |
| 0dec5dc | "Merge port/gpupass: renderer port 5, translated shaders read constant buffers in place as raw bytes ... ~22,000 fills a frame -> 0" | 3 | VICTORY_PORT_CBV=1 |
| 84917c3 | "Renderer port RT (VICTORY_PORT_RT=1, off by default), part 1" | 3 (RT) | VICTORY_PORT_RT=1 |
| 50f7202 / 9386b82 | "texture store of sharp levels on disk" / "a store of larger levels by the bytes of the smaller ones" | 2, 4 | VICTORY_TEXTURE_STORE=<folder>, VICTORY_TEXTURE_LOOK_MS |
| 5a2f8c6 | "Pipeline workers: opt-in low-memory mode keeps the slow-build limit at first use (#56)" | 2, 7 | - |
| 0ce46d5 | "Two-plane compose on by default (VICTORY_PLANES=0 turns it off)" | Series S planes (not a listed problem) | VICTORY_PLANES=0 |

### VIctory (DexNom) - 2026-11-25/26 (includes Marvis PR merges)
| Hash | Subject (quoted) | Tags |
|---|---|---|
| 5f4c3df | "Improve City texture streaming and recover Radeon shadow pipelines" | 4 |
| ab34a8b | "Publish the FSR Quality baseline as DexNom RayTime" | 5 (FSR) |
| 4118f33 | "Merge pull request #928 from BastienRodz/gpu/device-removed-reason" | 7 |
| 13d1237 | "Merge pull request #1626 from AwsAli05/gpu/throttle-swap-chain-retries" | 7 |

### VIctory-Marvisak (Marvisak) - 2026-11-25/26 (captured separately)
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| e04c078 | "Shaders: a program's constant table starts after its instructions (GBs of NVIDIA video memory) (#2143)" | 2, 3 | - |
| 9a12a45 | "GPU: depth twins share their scratch buffers (#2162)" | 2 | - |
| 4106550 | "Gaussian GPU: Speed up shadow buffer writeback merging (#2054)" | 3 | - |
| 842b0cb | "r4. GPU: the depth bounds test reaches the host (#158)" | 3 | - |
| 5319366 | "GPU: marked UAV refreshes cover whole 64 KiB pages (#2172)" | 4 | - |
| 136e39d | "GPU: a page whose alias cannot be guarded stays changed (#2455)" | 4 | - |
| b04964c | "GPU diagnostics: keep pipeline drop reasons until they are reported (#2110)" | 7 | - |

### VIctory-S (evil-stuff-from-the-sky) - Marvis commits 2026-11-25
| Hash | Subject (quoted) | Tags |
|---|---|---|
| 69d1e8e | "GPU: host textures fed from title memory are given up when unused, and past the card's budget" | 2 |
| fdf34ab | "GPU: texture staging buffers come from a small shared pool, not one per texture" | 2 |
| 8a3d975 | "GPU: textures' staging space is carved from large upload buffers" | 2 |
| 4959d34 | "GPU: textures the heaps view are brought up to date only when shaders read them lately" | 4, 3 |
| 8f2a6f1 | "GPU: a texture refresh reads title memory into its thread's own buffer" | 4 |
| cc5f961 | "GPU: a texture re-detiles only the subresources whose pages changed" | 3, 4 |

### victory-fork (fxceless) - 2026-11-26/27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 0e006f0 | (see VIctory-Belobug-AMD table) | 3, 7 | VICTORY_MASKED_PATCH |
| 83a5593 (#1392) | "GPU/texture: fall back to copy_mapped for never-filled partly mapped textures under no_wait (#923, #1284)" | 4 | none (no_wait path) |
| 86d446b | "GPU: re-register invalidated texture readback tickets (#1376)" | 4 | - |
| b3694a2 | "texback: keep read-back buffers and use them again (issue #1340)" | 4 | - |
| f9e0371 / a42b627 | (see Belobug table) | 7 | - |
| 52ac4ec | "GPU: dynamic descriptor slots go back only to the heap that took them (#1324)" | 7 | - |
| d036cea | "GPU: reject failed host fence completion in background workers (#1366)" | 7 | - |
| b3b65aa | "clzero on a guarded line faults into the guard instead of ending the run (#1380)" | 7 | - |
| a7ee5df | "Spread dispatches: VICTORY_SPREAD_LEAN runs the records within 65,535 groups through the plain signature (#1352)" | 3 | VICTORY_SPREAD_LEAN |
| 5a83e5a | "GPU: a list's small first scratch chunk may be a kept 4 MiB one; 512 MiB of spare chunks (#1367)" | 2 | - |

### victory-scarlett (Op-lite) - 2026-11-26/27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 183ac80 | "Picture fixes on by default: no violet vegetation with ray tracing off (VICTORY_PROBE_RAYS), material-class plane current for tiling (VICTORY_PLANE_NOW)" | 1 | VICTORY_PROBE_RAYS, VICTORY_PLANE_NOW |
| 7c8f019 | "State of run-128: ... staging/window/send-buffer memory trims" | 2 | - |
| f748fb5 | "Scarlett work up to 2026-11-26: memory emulation, streaming, submit path" | 2, 3 | - |
| 50bd954 | "launcher waits for bakes and pipelines ... crash fix in a meter thread" | 7 | - |
| bc264a4 | "Freeze fix (VICTORY_SOFT_VIEWS=copies ...), static-sampler pipelines kept out of the pipeline library" | 7, 3 | VICTORY_SOFT_VIEWS=copies |

### POLSKAGUROM (polackangry) - 2026-11-26/27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 0e5aa2b (zhu1025960209) | "Input: add opt-in GTA V PC-style keyboard and mouse mapping (VICTORY_KBM_GTA)" | 6 | VICTORY_KBM_GTA |
| 4e09cc6 | "Adapt Belobug time-based ambient settling without probe instrumentation" | 1 | - |
| def9ed0 | "Allow non-RT probes to shade with empty acceleration structures" | 1 | - |
| fd79aa8 | "Add Scarlett partial mip and array-slice upload deltas" | 4 | - |
| 5e6e8ef | "Expose Scarlett staging retirement delay without changing texture retirement" | 2 | - |
| 45422b4 | "Limit idle command list releases per frame" | 2, 3 | - |
| 0af71d0 | "Memoize preparation of direct read-only descriptors per command list" | 3 | - |
| 6ec877a | "Add an isolated DLSS performance and graphics benchmark profile" | 5 | - |
| 5fe2670 | "Capture present frametimes and report gameplay hitches" | 3, 7 | - |

### cool_fox (DoubleGhosty) - 2026-11-27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 6369541 | "shader: catch panics in offline batch translator; probe bindless root signature flags ... Fixes #51, #55, #61" | 7 | - |
| 1bd5e1a | "shader/gpu: fix void-value fallback in bitcode and enable air clamp in constant ambient mode (from NoLogicAlan #56)" | 1 | - |
| 583108b | "launchers/readme: enable PORT_GUARD and PORT_JOURNAL by default; add AMD performance profile" | 3 (AMD) | - |
| 963f719 | "gpu/shader: default relay off on AMD (#62); remove wave32 lowering for transmission volumetrics (#50)" | config | - |
| 9a4aa8d | "Shaders: lower Wave64 non-EXEC s_cbranch_scc0/1 on scc_some via wave_wide (#66)" | 7 | - |
| 2511e6f | "gpu: retain immutable march UAV views with each host texture" | 1 | - |
| 27b76de (Dathinel) | "gpu: the ray-marched in-scatter is held to the light of the room (VICTORY_AMBIENT_MARCH)" | 1 (haze/fog) | VICTORY_AMBIENT_MARCH |
| ff2dff3 (Dathinel) | "gpu: the ring of views for the march clamp is 4,096 long, not 64" | 1 | - |
| 53f23cf (Dathinel) | "the stand-in's slow mean can settle by the clock (VICTORY_AMBIENT_SETTLE, off by default)" | 1 | VICTORY_AMBIENT_SETTLE |
| fae8484 (Dathinel) | "NaN and infinite froxels are zeroed in the air clamp; the resolve's leftover cap is VICTORY_AMBIENT_MOST" | 1 | VICTORY_AMBIENT_MOST |
| 2a1965f (Exopus, #1312) | "Pipelines: a dispatch waits for its compute pipeline until it is made" (same change as a42b627 in victory-fork) | 7 | VICTORY_PIPELINE_COMPUTE_WAIT=0 |

### victory-nvidia-8gb (soldsawn) - 2026-11-25/26
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| e94e414 (m335671) | "GPU: a least amount of indirect light while rays do not run (VICTORY_AMBIENT=<level>, off by default)" (+441, 4 files) | 1 | VICTORY_AMBIENT=<level> |
| 69a8a3e (Lkxex) | "gpu: enable levels-on-demand textures by default on capable adapters" | 2, 4 | - |
| a360025 (Dathinel) | "GPU: the floor of texture copies is a third of the card's budget at most" | 2 | - |
| 79cfdd9 | "A frame capture built into the layer (VICTORY_SHOT), windows outside buffers in the card's memory ... (VICTORY_WINDOW_UPLOAD)" | 2 | VICTORY_WINDOW_UPLOAD |
| f5c03f3 (PR #999) | "textures shaders write that the title reads on the CPU are copied back into title memory (VICTORY_TEXTURE_BACK=1; off by default)" | 4 | VICTORY_TEXTURE_BACK=1 |
| 3c85889 (Azemed) | "GPU: zero-copy section-heap windows, lock-free HostHeap::mirror, VIEWS RwLock & Thin LTO" | 3 | - |
| 7611535 | "xmem: page remaps skip the kernel calls that change nothing (VICTORY_REMAP_LEAN=1)" | 3 | VICTORY_REMAP_LEAN=1 |

### xcl (xcl-dev) - 2026-11-26/27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| bf7c82e | "D3D12.X: report in-flight waits and GPU work at device loss" | 7 | - |
| 81c0414 | "D3D12.X: gate big pipeline compiles on free commit" | 7, 2 | - |
| 97d83b5 | "Memory: commit sparse title pages on first CPU access" | 2 | - |
| 3f39671 | "D3D12.X: tiles asked for at a submit are filled within 256 MB, not 16" | 2 | - |
| d24b425 | "D3D12.X: XCL_SPARSE_LAZY=1 gives a committed sparse-window tile video memory at its first use" | 2 | XCL_SPARSE_LAZY=1 |
| f2248f0 | "D3D12.X: coherent UMA windows in a driver heap at the title's address on NVIDIA" | 2 | - |
| 196a562 | "xcl run: retry failed shader preparation batches" | 7 | - |
| eff3bca / 3eca291 | "Merge pull request #2893 ... contrib/nv-indirect-whole-off-thread" / "#2894 ... nv-late-build-half-headroom" | 3 / 2, 7 | - |

### victory-nvidia-megafork / VIctory-NVIDIA (trustno1-coder) - 2026-11-26/27
| Hash | Subject (quoted) | Tags | Switch |
|---|---|---|---|
| 4a0c8ea (superboynick) | "Window and input: fullscreen, English input method, and a mouse capture that leaves the pointer alone" | 6 | - |
| 22c6be2 | "F1 settings menu, frame generation 2x-6x live, no frame rate cap, FPS line" | 5, 3 | - |
| ad76e50 (Blitzball996) | "Local: extreme Series X mode (6), frame generation 4x on RTX 50 (GTA6_FRAMEGEN_X overrides)" | 5 (RTX 50 only) | GTA6_FRAMEGEN_X |
| 025abd3 | "Input: PS5 pads (DualSense, DualSense Edge) read from HID" | 6 (pads) | - |

### Other repos (short)
- **PAG6Port**: see table above.
- **BRVIctory-ka1qux**: 05e4d50 "GPU tests: the depth bounds check also skips Microsoft's Basic Render Driver" - tests only.
- **Neptune-GDeflate** (dudegio): GDeflate asset-conversion tooling only, no relevant commits.
- **kelvaroq** (Stellarr): e062a82 "README: new memory management system fully functional ... next priority is performance on lower-end hardware" (tag 2, low detail); 0a3c30d hardware detection launcher.
- **VItoriaBr** (uiliannn): 1361e19 "docs: record the current render and PortWatch evidence fields" - none.
- **flamingo** (realblastex): 89e131c "Docs: runs 237-238, every buffer copy on the card turns the scene black" - warning for buffer-copy switches.
- **victory-nvidia-8gb** (soldsawn): see table.
- **VIctory-S** (Marvis): see table.
- **POLSKAGUROM**: see table.
- **VIctory-loud, ztrx, retailayer**: clone failed.

## Notes

- Name collision: DexNom/VIctory and Marvisak/VIctory both map to the folder `VIctory`. Marvisak is now `VIctory-Marvisak`.
- Commits quoted in the Belobug/victory-fork rows (e.g. 0e006f0) appear in both repos. The same hash is shown under each.
- Problem 1 (flat haze/fog, screen-grid lighting with RT off) has the most candidates, but most are off-by-default switches from different forks. None were tested here.
- WASDeKeys `victory-low-end-pc` (not in the list, but local): 494e574 "Lower Windows defaults to fix 0x8007000E commit-memory OOM", bc37f3a "Cap staging pool idle retention at STAGING_KEPT, gate on commit headroom" (VRAM/commit memory, tag 2).

## Top 10 leads

1. PAG6Port 5865fb7 - "DLSS Super Resolution through the title FidelityFX dispatch (VICTORY_DLSS)". Problem 5. Switch VICTORY_DLSS. Needs Streamline DLLs.
2. victory-fork 0e006f0 (also VIctory-Belobug-AMD) - "Masked patch and mesh launch on by default". Problem 3 (and 7). Switches VICTORY_MASKED_PATCH, VICTORY_MESH_LAUNCH=0. Author's numbers are AMD runs; default-on, so check the base.
3. VIctory-Marvisak e04c078 - "Shaders: a program's constant table starts after its instructions (GBs of NVIDIA video memory)". Problems 2, 3. No switch.
4. readmet3xt-lab/foxhound 41b4a05 (merged ac7a591) - "Pixel programs keep the console's early depth test". Problem 3 (and 1). Switch VICTORY_EARLY_DEPTH=1.
5. victory-fork 83a5593 (#1392) - "GPU/texture: fall back to copy_mapped for never-filled partly mapped textures under no_wait". Problem 4. No switch.
6. readmet3xt-lab/foxhound 2db59d4 (+9f6fb77) - "A stand-in for reflections without rays". Problem 1. Switches VICTORY_AMBIENT_SPECULAR=<share>[,<sky>], VICTORY_AMBIENT_SPECULAR_ALPHA=1.
7. cool_fox 27b76de (Dathinel) and 1bd5e1a - "the ray-marched in-scatter is held to the light of the room"; "enable air clamp in constant ambient mode". Problem 1 (haze). Switch VICTORY_AMBIENT_MARCH.
8. victory-nvidia-8gb e94e414 (m335671) - "a least amount of indirect light while rays do not run". Problem 1. Switch VICTORY_AMBIENT=<level>, off by default.
9. victory-scarlett 183ac80 - "no violet vegetation with ray tracing off". Problem 1. Switches VICTORY_PROBE_RAYS, VICTORY_PLANE_NOW.
10. PAG6Port b79d441 and 4a20a15 - "GameInput mouse device (port of trustno1 12b1d16)"; "faster default camera (600 counts a second ...)". Problem 6. Switch VICTORY_MOUSE_SPEED.

## Cross-repo audit, afternoon 2026-11-27 (against baseline foxhound 454ffea)

27 clones under `Work\latest`; 26 fetched, `p1nkman-VI` origin is gone from Codeberg
(local objects only). Reviewed at named revisions, read-only. Four parallel reviewers
covered: foxhound, victory-fork, victory-nvidia-megafork, victory-scarlett,
VIctory-Marvisak = VIctory-upstream (same commit), DexNom VIctory; cool_fox, flamingo,
i95, kelvaroq, klbf-lab, VIctory-NVIDIA, victory-nvidia-8gb; VIctory-7900XTX,
VIctory-Belobug-AMD, victory-low-end-pc, Neptune-GDeflate, xcl, p1nkman-VI. The
community-platform group (PAG6Port, VIctory-S, POLSKAGUROM, BRVIctory, VI-BR-PORT,
Vice-Tay, VItoriaBr) did not finish; its leads remain the ones already in the sweep
above.

Lineage: Marvisak 63bcca4 -> DexNom 8114ff7 is the fresh upstream and has no
`ambient.rs`. foxhound, megafork, scarlett and victory-fork all carry fork-built
ambient/reflection code; ours is the richest of those.

### Claims checked against our base and REFUTED (do not chase)

1. "Zero-byte constant buffer view rounds to 256 bytes, floor flickered"
   (victory-fork 9a9091d, `descriptor/host.rs` `constant_view_size`).
   Ours: `constant_bytes(size) = size.min(64K).next_multiple_of(256)`, and
   `0u32.next_multiple_of(256) == 0`. Our base already leaves a zero-byte view at
   zero bytes; the fork's comment describes its own earlier form (`max(1)`). No bug,
   no fix. The fork's only real delta is an early return above 64 KiB that logs.
2. "Wave32 dead-lane guard lost when pruning dead join edges" (VIctory-NVIDIA 959dcaf,
   `victory-shader/src/resource.rs`). Already in our base: same fix plus its test
   `a_guarded_access_excludes_dead_lane_edges_at_a_join` at `resource.rs:4112`.
3. "Detached descriptor tables stay pinned until bury_lag" (same repo).
   Already in our base: `detached.release_tables()` on GPU completion at
   `host.rs:5090` and `host.rs:5570`, with `settle_for_fence()` at `host.rs:3397`.
4. "Glass alpha reflection gate inverted" (VIctory-NVIDIA, vn8gb, cool_fox).
   Ours is the good side: `VICTORY_AMBIENT_SPECULAR_ALPHA` is on unless set to 0
   (`draw.rs:3797`). Those forks regressed it to opt-in. Nothing to port.

### Genuine gaps in our base, ranked by expected value

1. `VICTORY_PORT_CBV` (VIctory-7900XTX 014d52d `port_cbv.rs`, victory-fork,
   Belobug). Constant buffers are re-copied into 256-byte-aligned upload memory for
   every table, every submission: the author measures ~23,000 copies, ~9 MB and
   -4.7 ms of submitting thread per frame in the city. The port translates shaders to
   read constants as raw bytes so a table's buffer in title memory is used in place.
   Not present in our base (no `PORT_CBV`, no `constants_raw`). This is the same
   "argument translation and resource binding" area we measured as our largest
   remaining CPU cost, and it is the only fork change with a published millisecond
   figure on the submit thread. Needs our own implementation, not a copy.
2. `VICTORY_PLANE_NOW` (scarlett bc264a4, `draw.rs:2220-2264` + `host.rs:1433-1444`):
   record the pass that fills a depth plane's twin at once instead of after the
   title's use. Ours has no `plane_now`. Opt-in, untested by us.
3. Empty-BVH node short-circuit (scarlett `victory-shader/src/emit/intersect.rs`):
   with the structure builder off, ray node programs still test unbuilt structures.
   Ours skips only `CS_RaytracingResolve`. Candidate for the remaining bright
   artifacts, but our specular stand-in already covers reflections, so this needs
   an A/B, not a default.
4. Mip drop (victory-low-end-pc patch 0002, from ztrx PR 84 / Marvisak #2146):
   host copies start N levels down, minimum 2 levels kept, size floor 1024. Cheap,
   no tiled-resource dependency. Our card sits at 8.2 of 10 GB, so the payoff is
   smaller than on 8 GB cards, but it is the only lever here that frees VRAM
   without a translator change.
5. Placement into pre-made heaps (Neptune `placement.rs`, Marvisak 11e9a544):
   300 textures / 430 MB cost 255 ms committed vs 32 + 3 ms placed. Our `pool.rs`
   already cuts textures from 64 MiB blocks, so most of this is covered.
6. GPU detile and constants-heap in-place (victory-fork `gpudetile.rs`,
   `inplace.rs`). Both off by default, WARP-tested only, no in-title numbers.
7. Weighted round-robin storage scheduling (Neptune `dstorage.rs`): priority-weighted,
   byte-counted, in-order completion. Design worth borrowing if streaming stalls.

### What no repo has

No fork fixes bright speckle on indoor floors or blocky aquarium glass. The terms do
not appear anywhere; flamingo documents its own open "dark blocks on the water"
(transmission volumetrics) and has not fixed it. Our frame-3250 capture already shows
the speckle inside a 16-bit HDR target with no pipelines compiling, so it is a
translation or resource-content fault, not a final-present bug, and it is still
unexplained by every tree reviewed.

### Caveats

Most numbers are one machine and few runs, and several are the authors' claims with no
log (cool_fox per-switch savings, vn8gb fps). Only flamingo and VIctory-NVIDIA publish
per-run evidence. Belobug's `getDimensions` reuse exclusion is RDNA4-specific and must
not be ported. The hardcoded `descriptor_sites` offsets are for title build 1.0.2.1
only and would have to be re-derived.

## VIctory-NVIDIA re-check, evening 2026-11-27 (trustno1-coder, 959dcaf -> ca9c75c)

Four new commits. Two matter to us; both were checked against our own tree, not taken on
trust.

### 1. Thread ticket for 2-D compute groups (854f57f, merge 2dc3df1)

Port of Vice-Tay c125c0c / fxceless #1243, by regiumlepidi. NVIDIA fills a 2-D compute
group from 16 x 2 tiles, so `flattenedThreadIdInGroup` is not a wave-aligned run of ids.
Rounding a host wave's first flat id down to the wave size therefore gives two waves of a
32 x 2 group the same base, and both compute the same console thread index. The fix makes
programs whose console lanes span several host waves take their threads from an LDS
counter (`wave_base`), as wave64-in-halves already did, and places lanes by their rank
among the active lanes. `VICTORY_THREAD_TICKET=0` restores the old rounding; it is part of
the shader cache key.

OUR BASE HAS THE BUG. `victory-shader/src/emit/lower.rs:4443` `console_thread()` falls
through to `flattenedThreadIdInGroup` masked to the wave size plus the host lane; our
`wave_base()` (`:4403`) is only reached when `halves` is set, i.e. wave64 programs split
into 32-lane halves. Any compute program with a group larger than one host wave is
exposed on our 32-lane card. This is a wrong-thread-index fault, so it writes the wrong
pixels in tile-shaped patterns - the same class as the artifacts we are chasing.

### 2. The water's tiled transmission light, left out (35c1560)

`water_shading:CS_TransmissionVolumetrics_Tiled` and `_Tiled_LocalLights` are one 64-lane
wave per group, which a 32-lane host only gets in the wave-wide form. In that form they
leave whole tiles of open water dark (around boats, along shores, under bridges) and take
about 15 ms of the card a frame on an RTX 5070: 25 fps with them, 30 without, blocks gone,
water darker and bluer. `VICTORY_WATER_LIGHT=1` runs them again.

BOTH PROGRAMS ARE IN OUR CACHE AND THEREFORE RUNNING:
`5dc3b25986622949` = `CS_TransmissionVolumetrics_Tiled_ff333313_Wrapped` and
`6f225b641c5b0708` = `CS_TransmissionVolumetrics_Tiled_LocalLights_ff333313_Wrapped`.
Our card is 32-lane. Our fish-tank defect is blocky pixels in a transmissive surface,
which is this pass family's failure mode. Neither hash is in our `VICTORY_LEAVE_OUT`
(`02384a60fda6f2d0,731a39171b568298`).

### 3. FSR 3 frame generation for RTX 20/30 (29d8dbf)

Our 3080 is in this class: DLSS frame generation needs RTX 40 or later, FSR 3 gives 2x at
most and still uses DLSS upscaling with the Series X profile. It needs AMD's FidelityFX
DLLs (`amd_fidelityfx_loader_dx12.dll`, `amd_fidelityfx_framegeneration_dx12.dll`) placed
in a `fidelityfx` folder beside the executable or named by `VICTORY_FIDELITYFX_DIR`; they
are AMD's and cannot ship in a repository. It renders the picture without the HUD so the
HUD is not doubled, and only generates frames while the game window has focus. Our base
has no `streamline/fsr.rs` at all. This raises displayed frames, not simulated ones, so it
is a smoothness lever, not a way to reach 25 rendered fps.

### 4. Reporting and menus (ca9c75c, 29d8dbf)

README now asks for both logs (`%LOCALAPPDATA%\victory\logs\victory-nvidia-play-*.log`
and `data\7952987A\crashes.log`). The F1 menu gained FRAME GEN TYPE and PRELOAD SHADERS;
`victory preload` / `--preload` warms against the program's own path. Launcher switch list
matches ours plus `VICTORY_WATER_LIGHT`, `VICTORY_THREAD_TICKET`, `VICTORY_FSR_FRAMEGEN`,
`VICTORY_FIDELITYFX_DIR`, `VICTORY_MENU_*`.

### Claims in the README worth testing, not yet verified here

"Memory compares moved to the card: 11 to about 22 fps" is foxhound's card-compare work we
already run. "15-17 to 26-30 fps at a higher resolution" is one RTX 5070 12 GB / 9800X3D
machine, Series X at 2560x1440 with DLSS Quality - not comparable to our 3080 10 GB at the
Series S profile. Their RT is still off with a broken picture, as ours is.

## VIctory-NVIDIA second re-check, 2026-11-28 (ca9c75c -> 63b902f, 72 commits)

Method: each commit's code diff (crates/, apps/) tried against our build tree
(D:\ABDM\GTA6\Work\src\foxhound = foxhound 454ffea + EZBG patches 0001-0005):
`git apply --check` = we lack it and it applies; `--reverse --check` = we have it.

Correction to the evening re-check: VIctory-NVIDIA turned the water's tiled light
back ON (64d4931: "the water's tiled light no longer leaves dark blocks. It runs by
default now (VICTORY_WATER_LIGHT=0 leaves it out)"), because 64-lane water compute
now keeps each wave together through loops and sets up shared memory from the first
thread. Those two are VICTORY_LOOPS_WAVE and VICTORY_LDS_FIRST_INIT, already on in
our foxhound 454ffea. Leaving the water light out is no longer the move; the
aquarium blocks need their own diagnosis. 8fc2254 adds the fallback for programs
with no wave32 lowering under LOOPS_WAVE (water shader 926c46bab3b86bd6, black
water underwater).

Missing from ours, relevant to our open problems (code read):
- 144aca0 / PR #58 "placed views ignore padding words (views leak, confetti on
  faces)": the title leaves the view union's unused words unwritten, so one view
  became a new shape each time (word 3: 131,392 values, word 9: 36,413 in a million
  shapes). Zeroing the words each D3D12 dimension does not use stops the leak.
  Relevant to our descriptor exhaustion and possibly the speckle. Does not apply
  cleanly (our descriptor.rs diverged): needs our own code.
- 1d3b414 "a split submission's lists give their descriptor tables' slots back"
  (fxceless af23c65 / #1320): `submit_split` never returned fresh tables' dynamic
  slots; one call, `list::tables_done(&lists[..cut])`. Applies clean. Matches our
  "dynamic descriptor slots exhausted".
- 854f57f thread ticket (see the evening re-check): our `console_thread`
  (lower.rs:4443) still rounds the flat id; confirmed. Applies clean.
- 8fc2254 tearing present (VICTORY_TEARING): a focused window no longer waits for
  each refresh, "about 2 fps more".
- Shader correctness, apply clean: c1d8179 (mask lane bit by console lane in halves
  mode), 0745a5d (scalar bounds with vector loads), feb90ad (zero operands in
  division fixup), a12e0ae (scalar code past the registers).
- GPU robustness, apply clean: 74d6f24 (pin a placed view's aliased texture during
  the copy), d8b258a (tiled view keeps its minimum level), 2cffd2d (timestamp slot
  fence), 4f5ae57 (panicking pipeline build refused), e205498 (fence wait errors),
  78e99b9 (parallel compare first cut), 8e9f11d (up-copy check frees gone copies),
  108a897 (XMem page numbers reused under 21 bits), 5b6955c (reject MSAA BC
  layouts), 0dd34bd (formats 189-191).
- 5986a64: THIN loses heads on an RTX 5080 too (they expose THIN in F1). We already
  run THIN=1 with VICTORY_WRITE_SKIP=0, which fixed faces on the 3080.
## ScarlettPort (ZigZagBoi1), 2026-11-28 (e47f23f, 180 commits, release 0.5.7)

Cloned to `Work/src/ref/ScarlettPort` and read commit by commit for the items below.

**What it is.** A separate lineage: VIctory -> fxceless fork `4e17478`, plus VIcky (Xeltax),
myokex's AMD fork and many community PRs, all switches renamed `SCARLETT_*`. It ships its own
Rust launcher and bundles the XCL runtime (GPL-2.0) as a second engine. GPL-3.0. Its world fps
is lower than ours: 12-14 fps on an RTX 3060 after 0.5.6, against our ~15.6 on foxhound.
It already ported the VIctory-NVIDIA thread ticket and descriptor-slot fixes (#304).

**Taken (our own code, patch 0007): ray-tracing feed skip.** ScarlettPort #399 (1cb880b) found
41 compute programs, by container hash, that only skin and unpack geometry for the ray-tracing
structure builder. Foxhound already drops the builder's own stages while it is off
(`draw.rs` dispatch, `is_builder && !builder_runs`), but **still runs these 41 feeders**:
none of the hashes appears anywhere in foxhound, cool_fox or the megafork. ScarlettPort measured
45-90 such dispatches a frame and 7.4-8.1 -> 12.2-13.6 fps with the same picture. We are CPU-bound
in `bind`/`execute_indirect`, so every dropped dispatch is translation work saved.
- Shader hashes use the same format in both trees (first 16 hex of BLAKE3 of the container,
  `pipeline.rs` `shader()`), so the list carries over as is.
- Our version: `Pipeline.feeds` is set once at pipeline creation (`feeds_builder`, binary search of
  the sorted list), checked at direct **and** indirect dispatch (ScarlettPort only covers direct).
- Switch `VICTORY_BVH_FEED_SKIP` (on; `0` turns it off). Never active with `VICTORY_BVH_BUILDER=1`.
  Logs a running count of dropped dispatches at powers of two.

**Worth taking later (visual):** #222 (207b634) clears the translucent back-light image after
`CS_FinalGather_*` when rays are off: without RT, light from behind reaches paper, posters and lamp
shades through walls and they glow violet indoors. Same symptom as VIctory-NVIDIA 826ba150.

**Not relevant to us:** #377 insertq/extrq SSE4a stubs (Intel only; our 5800X runs them natively),
#292 high-performance adapter (desktop, one GPU), #370 memory shrink near the commit limit
(our pagefile fix covers it; watch for long-session OOM), launcher, precompiled pipeline cache
decoder (pipeline-cache command; interesting for first-run stutter, not fps).

**Patch 0007 result (2026-11-29, hands-free 60 s, test room).** The skip fires: 8 of the 41
programs run in our session, about 90 dispatches a frame dropped, mostly on the indirect path
(ScarlettPort's direct-only version would have caught few of them). Mean fps 14.19 and 15.0 with it
on, 14.56 with it off: **no measurable gain on foxhound**; its dispatch translation is already far
cheaper than ScarlettPort's. Kept on (no harm, less GPU work). All runs ended after about 2 min with
`descriptor-exhausted`, which points at the slot fixes (VIctory-NVIDIA 1d3b414 / 144aca0) as the next work.

## klbf-lab (PastiiJay), 2026-11-29 (release v26.11.9 at 72d557f, 980 commits on the release branch)

Cloned to `Work/src/ref/klbf-lab`. `main` holds only docs and bench tools; the code is on the `v26.11.x` branches.

**What it is.** A separate lineage: Op-lite's victory-scarlett (no longer public), from Marvisak/VIctory, plus AMD
work. It has a large PowerShell WinForms launcher (`launcher-menu.ps1`, ~3,000 lines: Play / Saves / Options /
Controls / Experimental / Report a bug tabs, presets, upscaler and frame-generation pickers), a bench with
result cards, and DLSS / FSR / XeSS frame generation. The "40 FPS" headline is **with frame generation x2 on an
RX 9070 XT + 9800X3D**: about 20 real frames, a much faster PC than ours.

**Most of its picture and stability work is ported from trees we already have or have read:**
- foxhound's anti-flicker trio (`TABLED_REREAD`, `SHOW_NEW_LATER`, `PRELUDE_UPLOADS`): already on in our fh profile;
  `VICTORY_QUEUE_MARKS`, which `TABLED_REREAD` needs, is on by default in foxhound.
- VIctory-NVIDIA tearing, `LOOPS_WAVE`, the memory stack (allocator trim, slot evict, budget pack).
- Op-lite's BC7 rotation, shadow compare and refresh-once fixes.

**Taken (our own code, patch 0009): DirectStorage decode cache** (kroeeee-eeee, klbf ca67a9d). Turning the
camera, the title repeats 99.7 % of decompressing requests, and decoding them again kept the DirectStorage workers
at about 1.9 cores. We are CPU-bound, so this is the item most likely to give fps. Foxhound has no such cache.
Ours keys by a per-file id (never by object address, which Windows can reuse), adds the intermediate size to the
key, uses 16 locked shards instead of one global lock, and keeps only results of the exact full size. Tests pass.

**Worth taking later:** `KLBF_ALLOC_RETRY` (an allocation refused for want of memory is retried for 4 s, not
fatal); the memory stack's slot eviction (objects vanishing when video memory is full); tearing present
(VIctory-NVIDIA 8fc2254, +2 fps there). A GUI launcher like theirs for EZBG (our menu is console only).

## Sweep of 2026-11-29 (53 local clones fetched; commits since 2026-11-28 12:00, main branches)

**foxhound (our base) released v0.8 (4349ab5) and v0.8.1 (6c67166).** 58 files, +11,088/-1,331 against our pin
454ffea (history squashed again, so our patches cannot 3-way merge). For us:
- v0.8.1 PR #36 (Dilim0n): less work per frame on the submitting and refresh threads, median frame 36.8 -> 33.5 ms
  in the opening. This is our bottleneck.
- v0.8: cutscene stutter (write-fault handler no longer asks Windows, `VICTORY_FAULT_ASK=1` as before; plane uploads
  lock-free first, `VICTORY_PLANE_PIN=1` as before): handler time 29-30 -> 7 ms a frame in a cutscene.
- v0.8: TV, phone and radio sound (DSP convolutions, `VICTORY_DSP_CONVOLVE`), `VICTORY_ROOM_REAL` (no new textures
  within 256 MB of the VRAM budget: fewer crashes on full VRAM), a per-second frame-time line, fat LTO + x86-64-v3.
- 0.2.0-pre.5: DLSS + Frame Generation on Series S, 8 GB cards (textures in PC memory instead of black),
  `VICTORY_THIN_BAKE=2`, `VICTORY_FIRST_HOLD`, card-step copies 6,300 -> 1,781 a frame.
- Already in v0.8.1 from our stack: wide threads (0004), and 108a897 / 4f5ae57 / 0dd34bd from 0010.

**VIctory-NVIDIA main (55d06914)** merged 485 pull requests in "waves" (669 non-merge commits) and ported FoxHound
v0.8 (FAULT_ASK, PLANE_PIN/SAME, ROOM_REAL, DSP). It now has VICTORY_PORT_CBV, VICTORY_THREAD_TICKET, tearing
present, FSR 3 frame generation, the split-submission slot return, mouse. It reports 26-30 fps in the opening rooms
(Series X, 1440p, DLSS Quality, RTX 5070 + Ryzen 7 9800X3D; 15-17 before its foxhound base on that PC).
Not in it (EZBG-only): window caption (0002), BVH feed skip (0007), DirectStorage decode cache (0009), allocation
retry (0012); placed-view word clearing (0008) not found by our function name (unverified whether present
under another name).

**Others worth a look:** ScarlettPort #681 (a reflection miss bounded by the light around when there are no rays:
a candidate for the floor frost), #713 (retired objects released on their own thread), #710 (write watch asked once
per reservation per submission), #612 (a host list allocation retried once when D3D12 is out of memory);
cool_fox (a small allocation failure no longer ends the title; exact float max/min/median rewrites; one program's
translation 25 s -> 2.6 s); flamingo c1a2328 (filler words no longer tell views apart: same idea as our 0008);
VI-BR-PORT (Series X + DLSS as the night's stable set; ambient near-air bound); klbf-lab v26.11.15/16 (README and
Linux/Proton docs mostly). Vice-Tay, Belobug: nothing new.

**Recommendation:** move EZBG's base from foxhound 454ffea to VIctory-NVIDIA main, and carry only the EZBG-only
patches (0002, 0007, 0009, 0012, and 0008 if still missing) plus the launcher and HUD. Most of our 0010/0011/0013
work and foxhound v0.8.1 come with it. Then A/B against today's 14.9-15.7 fps.
