# Tuning profiles for this exact machine (RTX 3080 10 GB, 32 GB, 5800X).
# Every switch below is read by the runtime; the comment says why it is here.
# Values are ASCII and start with VICTORY_ so they pass straight through.
#
# Rules baked in:
#  - NVIDIA stays off the asynchronous submission paths (list calls stay on the
#    title's threads): with them the head skin of people in play is not drawn
#    and the opening video repeats frames (Play-VIctory.cmd, measured).
#  - 10 GB leaves the runtime's own 90 % texture line too high: 94 % gives the
#    card copies of title buffers their room back (resource.rs room_percent).
#  - 3440x1440 panel, 16:9 title modes: 2560x1440 output, 2/3 render scale,
#    which is the Series X internal size for 4K and the cheapest sane picture.
#  - No ray tracing by default; it is a separate profile.

function Get-BaseSwitches {
    return [ordered]@{
        # warnings everywhere, plus the frame report the HUD and receipts read
        VICTORY_LOG                     = 'warn,victory_gpu::host=info'
        VICTORY_SKIP_PIPELINES          = 'none'
        # measured on the reference runs: relay lands shader writes beside the
        # frame instead of on the submitting thread
        VICTORY_RELAY                   = '2'
        VICTORY_RELAY_COPY              = '1'
        VICTORY_JOIN_COPIES             = '1'
        VICTORY_INDIRECT_WINDOW         = '1'
        VICTORY_INDIRECT_BATCH          = '2'
        VICTORY_CARD_STEPS              = '2'
        VICTORY_MAP_THREADS             = '1'
        VICTORY_CARD_AWAKE              = '1'
        VICTORY_SHOW_AFTER              = '1'
        VICTORY_TEXTURE_NO_WAIT         = '1'
        VICTORY_CARD_REHASH_RUNS        = '1'
        VICTORY_KEEP_FREED              = '1'
        # NVIDIA: async submission paths off
        VICTORY_THIN                    = '0'
        VICTORY_JOIN_PARTS              = '0'
        # VRAM: budget-derived, then tightened for 10 GB
        VICTORY_TEXTURE_ROOM_PERCENT    = '94'
        VICTORY_CARD_BUFFERS_MB         = '512'
        VICTORY_CARD_BUFFERS_MIN_KB     = '64'
        VICTORY_MEMORY_CARD_MB          = '2048'
        VICTORY_CARD_ROOM_FOR_TARGETS_MB = '3072'
        VICTORY_KEEP_SNAPSHOTS_MB       = '256'
        # picture: title modes only, 2/3 scale like the console's 4K path
        VICTORY_OUTPUT                  = '2560x1440'
        VICTORY_RENDER_SCALE            = '0.667'
        VICTORY_WINDOW_MAX              = '2560x1440'
        # light stand-in: constant is cheaper than the estimate and does not
        # wash out when walking into a bright doorway
        VICTORY_AMBIENT                 = 'constant:0.8'
        # limiter pinned to 30/s so the clock does not drift on slow frames
        VICTORY_FRAME_INTERVAL_MS       = '33.333'
        VICTORY_D3D12_DRED              = 'light'
        VICTORY_D3D12_BACKGROUND        = '0'
    }
}

function Get-ProfileSwitches([string]$Profile) {
    $s = Get-BaseSwitches
    switch ($Profile) {
        'safe' {
            $s.VICTORY_LOG = 'info'
            $s.VICTORY_RELAY = '1'
            $s.VICTORY_CARD_STEPS = '0'
            $s.VICTORY_UPLOAD_AHEAD = '0'
            $s.VICTORY_PORT_CBV = '0'
            $s.VICTORY_PORT_CONSTANTS = '0'
            $s.VICTORY_TEXTURE_NO_WAIT = '0'
            $s.VICTORY_TEXTURE_ROOM_PERCENT = '90'
            $s.VICTORY_AMBIENT = '0'
            $s.VICTORY_OUTPUT = '1920x1080'
            $s.VICTORY_WINDOW_MAX = '1920x1080'
            $s.Remove('VICTORY_D3D12_BACKGROUND')
            $s.VICTORY_D3D12_DRED = 'full'
        }
        'balanced' {
            $s.VICTORY_PORT_CONSTANTS = '1'
            $s.VICTORY_PORT_CBV = '1'
            $s.VICTORY_UPLOAD_AHEAD = '1'
            $s.VICTORY_LEVELS_ON_DEMAND = '1'
            $s.VICTORY_AMBIENT_AIR = '1.2'
        }
        'max' {
            $s.VICTORY_PORT_CONSTANTS = '1'
            $s.VICTORY_PORT_CBV = '1'
            $s.VICTORY_UPLOAD_AHEAD = '1'
            $s.VICTORY_LEVELS_ON_DEMAND = '1'
            $s.VICTORY_RENDER_SCALE = '0.8'
            $s.VICTORY_FRAME_INTERVAL_MS = '16.667'
            $s.VICTORY_CARD_WINDOWS_MB = '768'
            $s.VICTORY_WINDOWS_BAR_MB = '256'
            $s.VICTORY_TEXTURE_STAGE_MB = '192'
            $s.VICTORY_PIPELINE_WORKERS = '8'
            $s.VICTORY_AMBIENT_AIR = '1.2'
        }
        'rt' {
            $s.VICTORY_PORT_CONSTANTS = '1'
            $s.VICTORY_UPLOAD_AHEAD = '1'
            $s.VICTORY_LEVELS_ON_DEMAND = '1'
            $s.VICTORY_BVH_BUILDER = '1'
            $s.VICTORY_OUTPUT = '1920x1080'
            $s.VICTORY_WINDOW_MAX = '1920x1080'
            $s.VICTORY_RENDER_SCALE = '0.5'
            $s.VICTORY_CARD_ROOM_FOR_TARGETS_MB = '2048'
            $s.VICTORY_AMBIENT = '0'
            $s.Remove('VICTORY_AMBIENT_AIR')
        }
        'diag' {
            $s.VICTORY_LOG = 'info'
            $s.VICTORY_PORT_CONSTANTS = '1'
            $s.VICTORY_PORT_CBV = '1'
            $s.VICTORY_UPLOAD_AHEAD = '1'
            $s.VICTORY_LEVELS_ON_DEMAND = '1'
            $s.VICTORY_D3D12_DRED = 'full'
            $s.VICTORY_PANEL = '0'
        }
        'mf' {
            # victory-nvidia-megafork scripts/play-nvidia.ps1 at 79f36b3 (18-22 fps
            # on an RTX 5070): Series S, half scale, title's own upscaler,
            # interface plane composed, rays end at the root, memory compares
            # on the card. THIN=0 since 79f36b3: deferred list recording washed
            # the whole 3D scene white on NVIDIA (7900XTX fork issues 112, 62).
            # The megafork has no VICTORY_OUTPUT or frame limiter: Series S
            # always outputs 1080p, sharpness is VICTORY_RENDER_SCALE.
            $s.VICTORY_LOG = 'info'
            $s.VICTORY_THIN = '0'
            $s.VICTORY_JOIN_PARTS = '8'
            $s.VICTORY_UPLOAD_AHEAD = '1'
            $s.VICTORY_WIDE_BACK = '1'
            $s.VICTORY_TITLE_PRIORITIES = '0'
            $s.VICTORY_AMBIENT = '0.8'
            $s.VICTORY_AMBIENT_AIR = '1.5'
            # the title's probe result is kept up to MOST x the stand-in's
            # estimate; at 2 the probes' stale tiles showed as hard-edged lit
            # squares on a grid (jacket, hair). 1 holds every tile to the
            # estimate (run 20261127-124957-mf: squares gone, room still lit).
            $s.VICTORY_AMBIENT_MOST = '1'
            $s.VICTORY_NAN_SCRUB = '1'
            $s.VICTORY_PIPELINE_WAIT_MS = '10000'
            # write down every pipeline the title creates (known-pipelines.bin),
            # so ezbg warm can build them before the next run
            $s.VICTORY_PIPELINE_BOOK = '1'
            # the title ends itself (write to address 0 at +0x23cf683) when its
            # main loop has not ticked for ~30 s; on a PC a slow load or a
            # paging stall is not a hang (run 20261127-025247: frames of 8 s)
            $s.VICTORY_NO_WATCHDOG = '1'
            $s.VICTORY_DYNAMIC_SLOTS = '524288'
            $s.VICTORY_OWN_UPSCALER = '1'
            $s.VICTORY_BVH_MISS = '1'
            $s.VICTORY_CARD_BUFFERS_MIN_MB = '1'
            # memory compares on the card (upstream 1536 on 12 GB). 512 on the 3080
            # moved compares back to the CPU (prep 40 -> 64-77 ms, median fps
            # 11 -> 4) and freed no VRAM (run 20261127-124339-mf): keep 1024.
            $s.VICTORY_CARD_BUFFERS_MB = '1024'
            $s.VICTORY_COMPOSE = '1'
            $s.VICTORY_RELAY = '2'
            $s.VICTORY_CARD_STEPS = '2'
            $s.VICTORY_TEXTURE_NO_WAIT = '1'
            $s.VICTORY_LEVELS_ON_DEMAND = '1'
            $s.VICTORY_RENDER_SCALE = '0.5'
            $s.Remove('VICTORY_OUTPUT')
            $s.Remove('VICTORY_WINDOW_MAX')
            # 60 fps cap by default: needs patch 0003 (the title's own rate setting
            # read as 60; run 20261127-023752-mf: menus at 60.0). -Fps changes it.
            $s.VICTORY_FRAME_INTERVAL_MS = '16.667'
        }
        'mffast' {
            # mf with deferred list recording back on (the pre-79f36b3 speed set):
            # A/B only. If the 3D scene turns white with the HUD/minimap visible,
            # this is why; go back to mf.
            $s = Get-ProfileSwitches 'mf'
            $s.VICTORY_THIN = '1'
        }
        'mfq' {
            # the megafork's -Quality: no card steps, stage-1 relay, refreshes
            # wait; about a third slower, no stretched bodies, no rainbow skin.
            $s = Get-ProfileSwitches 'mf'
            $s.VICTORY_RELAY = '1'
            $s.VICTORY_CARD_STEPS = '0'
            $s.VICTORY_TEXTURE_NO_WAIT = '0'
        }
        'mfrt' {
            # the megafork with its ray-tracing passes kept (skip list off).
            $s = Get-ProfileSwitches 'mf'
            $s.VICTORY_SKIP_PIPELINES = 'none'
            $s.VICTORY_RENDER_SCALE = '0.5'
        }
        'fh' {
            # foxhound scripts/play-foxhound.ps1 at 454ffea, -SeriesS -Dlss off
            # (tested by its author on an RTX 4070 SUPER). Its own set as-is, not
            # mixed with the base above: its lineage records lists deferred
            # Series S renders 1280x720 inside and outputs 1080p.
            # THIN=1 (deferred list recording, the author's value): the title's
            # list calls only write down their arguments; threads of ours
            # translate them. With it the head skin was missing (run
            # 20261127-134421-fh: eyes and teeth only): the skinning passes'
            # results were refreshed over from title memory because the write
            # skip left their writes undeclared across the deferred lists.
            # WRITE_SKIP=0 declares them: faces drawn, median 15.0 fps
            # settled (run 20261127-142947), was 12-14 with THIN=0.
            $s = [ordered]@{
                VICTORY_LOG = 'info'
                VICTORY_WRITE_SKIP = '0'
                # write faults on guarded title memory open the block without the
                # one global guards lock (author: 252 of 281 ms in the handler were
                # waits for it). Run 20261127-144218: p10 8 -> 13 fps, median same.
                VICTORY_FAULT_UNLOCKED = '1'
                VICTORY_THIN = '1'; VICTORY_JOIN_PARTS = '8'; VICTORY_RELAY = '2'; VICTORY_RELAY_COPY = '1'; VICTORY_WIDE_BACK = '1'
                VICTORY_CARD_REHASH_RUNS = '1'; VICTORY_JOIN_COPIES = '1'; VICTORY_CARD_STEPS = '2'; VICTORY_CARD_AWAKE = '1'
                VICTORY_CARD_BUFFERS_MIN_KB = '64'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_INDIRECT_BATCH = '2'
                VICTORY_UPLOAD_AHEAD = '1'; VICTORY_SHOW_AFTER = '1'; VICTORY_MAP_THREADS = '1'
                # shader writes into big write-combined copies stay on the card (-5 ms a frame)
                VICTORY_WC_NO_BACK = '1'; VICTORY_WC_NO_BACK_MIN_KB = '1024'
                # page-mapping copies kept without Windows views (no cutscene freezes)
                VICTORY_SOFT_VIEWS = 'copies'
                VICTORY_TEXTURE_POOL = '1'; VICTORY_RIPE_BLOCKS = '0'; VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_TEXTURE_CATCHUP = '0'
                VICTORY_TEXTURE_STAGE_MS = '16'; VICTORY_LEVELS_ON_DEMAND = '0'
                VICTORY_PRELUDE_UPLOADS = '1'; VICTORY_SHOW_NEW_LATER = '1'; VICTORY_POOL_SMALL = '0'; VICTORY_TABLED_REREAD = '1'
                VICTORY_QUEUE_HOST_TEXTURES = '0'
                VICTORY_HEAP_SYNC_FIRST = '1'; VICTORY_SYNC_IN_PLACE = '1'; VICTORY_SPANS_QUICK = '1'; VICTORY_SYNC_FINE = '1'
                VICTORY_HEAP_SYNC_AT_SUBMIT = '1'
                # the layer's own threads a frame waits for run above normal
                # (author: cutscene worst second 74.8 -> 63.8 ms)
                VICTORY_HELPER_PRIORITY = '1'
                # light without ray tracing: indirect-light and reflections estimates
                VICTORY_AMBIENT = '0.8'; VICTORY_AMBIENT_AIR = '1.5'; VICTORY_AMBIENT_SPECULAR = '1'
                # pixel programs keep the console's early depth test
                VICTORY_EARLY_DEPTH = '1'
                # decal heap defrag (5.6 ms GPU a frame) and heat-haze pass left out
                VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'
                VICTORY_PIPELINE_BOOK = '1'
                # 60 fps cap (foxhound's frame_rate.rs, same code as our megafork
                # patch 0003); the launcher's own default is the title's 30
                VICTORY_FRAME_INTERVAL_MS = '16.667'
                # mouse = camera (right stick), left button = RT, right = LT,
                # cursor hidden and held in the window while the game has focus
                # (patch 0001, from PAG6Port). Speed: counts a second for a full
                # stick, lower = faster (-Set @{VICTORY_MOUSE_SPEED='400'}).
                VICTORY_MOUSE = '1'
                VICTORY_MOUSE_SPEED = '300'
            }
        }
            'vn' {
                # trustno1-coder/VIctory-NVIDIA main: its own tested set from
                # scripts/play-foxhound.ps1 (Series S, DLSS off), plus EZBG's measured extras.
                # Differences from fh, as VIctory-NVIDIA measured: no VICTORY_RELAY (as fast
                # off on an RTX 5070 Ti, fewer frames over 50 ms; skin missing with it on an
                # RTX 5070 Laptop), no CARD_AWAKE (held a menu back), texture levels on
                # demand ('auto'), small pool on, the memory stack (unused texture slots
                # given back, old allocators made anew, small buffers packed).
                $s = [ordered]@{
                    VICTORY_LOG = 'info'
                    # EZBG: the set VIctory-NVIDIA's `victory play` applies by default since
                    # its release v2026.11.30.01 (apps/victory/src/play.rs SETTINGS). `victory
                    # run`, which EZBG uses, does not read that file, so it is carried here.
                    # v2026.11.30.02 (075750a4) removed COMPILE_MEMORY=0 (start failure on old
                    # caches) and the #3838 copy-back classes (UNIFIED_BACK, WC_NO_BACK_PC,
                    # WC_PIECES, WC_NO_BACK_MIN_BYTES: broken heads and cone/banded character
                    # meshes); kept off here to match .02/.03.
                    VICTORY_CARD_ALL = '1'; VICTORY_UAV_FOLD = '1'; VICTORY_WAIT_SHARE = '1'; VICTORY_QUIET_WAITS = '1'
                    VICTORY_TEXTURE_SOFT_MB = '3000'
                    VICTORY_LAZY_COMPARE_MB = '64'; VICTORY_LAZY_NARROW = '1'; VICTORY_TABLE_SAME = '1'; VICTORY_CARD_CPU_FILE = '1'
                    # EZBG, measured on foxhound: faces drawn with deferred lists, fewer lock waits
                    VICTORY_WRITE_SKIP = '0'; VICTORY_FAULT_UNLOCKED = '1'
                    VICTORY_THIN = '1'; VICTORY_JOIN_PARTS = '8'; VICTORY_RELAY_COPY = '1'; VICTORY_WIDE_BACK = '1'
                    VICTORY_CARD_REHASH_RUNS = '1'; VICTORY_JOIN_COPIES = '1'; VICTORY_CARD_STEPS = '2'
                    # EZBG: the cap on the card's copies of title buffers comes from Get-AutoTuning
                    # below, scaled to the card (measured on the RTX 3080 10 GB: runs 065847, 070559,
                    # 071802); see CardBuffersMb there. Pinned here it would override that scaling.
                    VICTORY_CARD_BUFFERS_MIN_KB = '64'
                    VICTORY_INDIRECT_WINDOW = '1'; VICTORY_INDIRECT_BATCH = '2'
                    VICTORY_UPLOAD_AHEAD = '1'; VICTORY_SHOW_AFTER = '1'; VICTORY_MAP_THREADS = '1'
                    VICTORY_WC_NO_BACK = '1'; VICTORY_WC_NO_BACK_MIN_KB = '1024'
                    # EZBG patch 0009 + vnv built-ins: 4 KiB block uploads, WC subrange copy-back
                    # skip (mixed 147 MB heap), small placed/fill title fast-path, lighter DRED.
                    VICTORY_TAKE_BLOCKS = '1'; VICTORY_WC_SUBRANGE_NO_BACK = '1'
                    VICTORY_FILL_TITLE = '1'; VICTORY_PLACED_TITLE = '1'
                    VICTORY_D3D12_DRED = 'faults'
                VICTORY_SOFT_VIEWS = 'copies'
                VICTORY_TEXTURE_POOL = '1'; VICTORY_RIPE_BLOCKS = '0'; VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_TEXTURE_CATCHUP = '0'
                VICTORY_TEXTURE_STAGE_MS = '32'; VICTORY_LEVELS_ON_DEMAND = 'auto'
                VICTORY_PRELUDE_UPLOADS = '1'; VICTORY_SHOW_NEW_LATER = '1'; VICTORY_POOL_SMALL = '1'; VICTORY_TABLED_REREAD = '1'
                VICTORY_QUEUE_HOST_TEXTURES = '0'
                VICTORY_HEAP_SYNC_FIRST = '1'; VICTORY_SYNC_IN_PLACE = '1'; VICTORY_SPANS_QUICK = '1'; VICTORY_SYNC_FINE = '1'
                VICTORY_HEAP_SYNC_AT_SUBMIT = '1'
                VICTORY_TEXSPK_PASS_MS = '8'; VICTORY_PASSES_HOT = '1'; VICTORY_HELPER_PRIORITY = '1'
                VICTORY_AMBIENT = '0.8'; VICTORY_AMBIENT_AIR = '1.5'; VICTORY_AMBIENT_ALPHA = '4'; VICTORY_AMBIENT_SPECULAR = '1'
                VICTORY_EARLY_DEPTH = '1'
                VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'
                VICTORY_PIPELINE_BOOK = '1'
                # EZBG: VICTORY_PIPELINE_WORKERS is not pinned. vnv's own rule (make.rs
                # worker_count: two thirds of the logical processors, 2 to 16) scales with
                # the CPU; the 12 here was the 9800X3D's.
                VICTORY_PIPELINE_LOWEST = '0'; VICTORY_PIPELINE_SLOW = '0'
                VICTORY_SLOT_EVICT = '1'; VICTORY_ALLOCATOR_TRIM = '1'; VICTORY_BUDGET_PACK = '1'
                VICTORY_FRAME_INTERVAL_MS = '16.667'
                # EZBG HUD already shows the LIMIT verdict; suppress vnv's own F2 explainer
                VICTORY_ADVISOR_FIRST = '0'; VICTORY_ADVISOR = '0'
                # mouse look + PC keyboard button prompts (VIctory-NVIDIA's own)
                VICTORY_CONTROLS = 'keyboard'
                VICTORY_MOUSE_CAPTURE = '1'; VICTORY_MOUSE_WARP = '1'
            }
        }
        'fhsafe' {
            # fh with direct list recording (THIN=0): the title's threads
            # translate their own calls. Slower (12-14), the fallback if a
            # deferred-recording bug shows.
            $s = Get-ProfileSwitches 'fh'
            $s.VICTORY_THIN = '0'
            $s.Remove('VICTORY_WRITE_SKIP')
        }
        'handheld' {
            # Series S path for a 4-8 GB card: 720p upscaled, textures reduced
            $s.VICTORY_OUTPUT = '1280x720'
            $s.VICTORY_WINDOW_MAX = '1280x720'
            $s.VICTORY_RENDER_SCALE = '1'
            $s.VICTORY_CARD_BUFFERS_MB = '256'
            $s.VICTORY_TEXTURE_ROOM_PERCENT = '92'
            $s.VICTORY_AMBIENT = 'constant:0.8'
        }
        default { throw ("unknown profile '{0}' (known: {1})" -f $Profile, ((Get-ProfileList).Keys -join ', ')) }
    }
    return $s
}

# Scales the profile to the card actually installed. The reviewed defaults are
# for the 3080 10 GB; a smaller card tightens, a bigger one relaxes. Values are
# still overridable per run with -Set.
function Get-AutoTuning {
    $gpu = Get-Gpu
    $vram = if ($gpu) { $gpu.TotalMiB } else { 10240 }
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 0)
    return [pscustomobject]@{
        VramMiB = $vram
        Class = if ($vram -le 6144) { 'tiny' } elseif ($vram -le 9216) { 'small' } elseif ($vram -le 12288) { 'target' } elseif ($vram -le 16384) { 'large' } else { 'huge' }
        RamGiB = $ram
        # The card's copies of title buffers that it searches for shader writes, in MB.
        # Full, the CPU compares the rest (243 MB a frame on the 3080: 8 fps). The old
        # values here (256-1536) predate the measurement and never filled the card's side.
        # Measured on the RTX 3080 10 GB (runs 20261130-065847 / 070559 / 071802-vn):
        # 1808 (vnv's own 18% default) 8 fps; 3072 17 fps, 1% low 6-10; 4096 16 fps with
        # the draw count down a third (textures and targets lose the room). So about a
        # third of the card's memory, and never more than the 3072 that was measured.
        CardBuffersMb = [math]::Min(3072, [math]::Round($vram / 3 / 128) * 128)
        # RoomPercent: not set. vnv's own curve (resource.rs line_for: the budget less
        # 768 MiB or a twentieth, never under 90%) is tuned for exactly this class of card
        # and scales with it; a flat percent from here would replace it with a constant.
        RoomPercent = $null
        SnapshotMb = if ($ram -le 16) { 128 } else { 256 }
        TargetRoomMb = if ($vram -le 9216) { 2048 } else { 3072 }
        Workers = if ($ram -le 16) { 6 } else { 8 }
        TextureStageMb = if ($vram -le 9216) { 128 } else { 192 }
    }
}

function Get-ProfileList {
    return [ordered]@{
        safe     = 'first thing to try when something is wrong; slow, older paths, 1080p'
        balanced = 'default: NVIDIA-safe, 1440p at 2/3 scale, VRAM pinned for 10 GB'
        max      = 'more effect, 1440p at 0.8 scale, 60/s clock, extra buffers'
        rt       = 'the title ray tracing on; 1080p at half scale, slower by a third'
        diag     = 'diagnostics build switches, DRED full, F3 panel'
        mf       = 'megafork measured set: Series S 1080p at half scale, rays end at the root'
        mffast   = 'mf with deferred list recording (THIN=1): faster, may wash the scene white'
        mfq      = 'megafork quality: slower, no stretched bodies, no rainbow skin'
        mfrt     = 'megafork with its ray-tracing passes kept'
        fh       = 'foxhound measured set: deferred list recording with writes declared (faces OK), 60 fps cap, mouse'
        fhsafe   = 'fh with direct list recording (THIN=0): slower fallback'
        vn       = 'VIctory-NVIDIA main + EZBG patches: its tested set (memory stack, no relay), 60 fps cap, mouse'
        handheld = 'Series S path, 720p, for a small card'
    }
}

function Set-ProfileEnvironment([string]$Profile, [hashtable]$Overrides, [string]$GameDir, [string]$CacheDir, [string]$DataDir, [string]$RunId) {
    # drop stale switches so a leftover shell cannot skew a run
    Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue | ForEach-Object { Remove-Item "Env:$($_.Name)" }
    # Card-derived values first, then the profile (which may pin some), then
    # the run's own overrides.
    # foxhound profiles run the author's set alone, so A/B against mf is fair.
    $s = [ordered]@{}
    if ($Profile -notlike 'fh*') {
        $auto = Get-AutoTuning
        $s = [ordered]@{
            VICTORY_CARD_BUFFERS_MB          = [string]$auto.CardBuffersMb
            VICTORY_KEEP_SNAPSHOTS_MB        = [string]$auto.SnapshotMb
            VICTORY_CARD_ROOM_FOR_TARGETS_MB = [string]$auto.TargetRoomMb
            VICTORY_TEXTURE_STAGE_MB         = [string]$auto.TextureStageMb
        }
        # (No VICTORY_TEXTURE_ROOM_PERCENT unless a profile pins one: see Get-AutoTuning.)
        if ($null -ne $auto.RoomPercent) { $s['VICTORY_TEXTURE_ROOM_PERCENT'] = [string]$auto.RoomPercent }
    }
    $prof = Get-ProfileSwitches $Profile
    foreach ($k in $prof.Keys) { $s[$k] = $prof[$k] }
    foreach ($k in $Overrides.Keys) { $s[$k] = [string]$Overrides[$k] }
    $s['VICTORY_GAME_DIR'] = $GameDir
    $s['VICTORY_CACHE_DIR'] = $CacheDir
    $s['VICTORY_DATA_DIR'] = $DataDir
    $s['VICTORY_CAPTION'] = ('{0} | {1}' -f $script:Ezbg.Name, $script:Ezbg.Edition)
    $s['EZBG_PROFILE'] = $Profile
    $s['EZBG_RUN_ID'] = $RunId
    $applied = [ordered]@{}
    foreach ($k in $s.Keys) {
        $val = [string]$s[$k]
        if ($val -eq '' -and $k -like 'VICTORY_*') {
            Remove-Item "Env:$k" -ErrorAction SilentlyContinue
            continue
        }
        Set-Item "Env:$k" $val
        $applied[$k] = $val
    }
    return $applied
}
