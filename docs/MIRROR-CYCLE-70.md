# Mirror cycle 70 — U-32 voice media engine: iOS leg

> LANDED by the cycle-70 iOS leg (2026-12-02 ~10:50 CST). The
> session-407 execution-risk flag is CLEARED (Joe's go-ahead Dec 2,
> 10:43 CST) — this leg LANDS, it does not stage. U-32 piece only:
> the remaining 17 staged pieces are unblocked but are the Apple
> loop's to land in order.

## Target

U-32 voice media engine (design §6), LANDED on Linkpoint-Android
remote main `aee881cb` (sessions 272/273, COMPLETE ~10:45 CST;
local `c01934f`, tree `a2f0e987`). Base has NO APM plan / no engine
half (base remote `f251ca87`); the trunk is the pin source.

## What landed

- `Linkpoint/VoiceApmConfig.swift` — the pure-Swift APM-plan
  resolver mirroring `VoiceApmConfig.kt` (settings → native APM
  config values, from `VoiceProcessingSettingsValue`; no WebRTC
  type referenced in the resolver itself).
- `Linkpoint/VoiceEngine.swift` — the engine-boundary contract
  for the iOS WebRTC SDK: adapter protocols mirroring the trunk's
  `VoiceEngine` interface + `VoiceEngineContract` (factory/ADM/APM
  construction shape, framework defaults pinned from the iOS
  framework itself, TODO(first-engine-build) pins where the SDK
  is not verifiable here).
- `docs/U32-VOICE-ENGINE-IOS.md` — parity spec + landing notes.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the two new
  files (ids `...6012B`–`...6012E`; live max re-verified before
  claiming: `...600EC`).
- `docs/MIRROR-CYCLE-70.md` (this file).

## Verification

- `python3 hidden_files/cycle70-ios-u32-vectors.py --landed` —
  see the script header for the counts.
- Remote tree verified FIRST (the flag-clearing guardrail):
  Apple remote head `f795623c7` (tree `02560428`), re-read fresh
  via the authenticated GitHub API route before writing anything;
  no U-32 surface existed on the remote (no `VoiceApmConfig`,
  no `VoiceEngine`, no U-32 doc) — staged != unlanded, and this
  piece was genuinely unlanded.
- Trunk pins re-read fresh from committed remote `aee881cb`
  (every blob SHA verified against the remote tree listing).
- Both new Swift files brace/paren/bracket-balanced by the
  proper scanner (strings with interpolation + comments handled).
- OpenSim liveness probe: HTTP 404 on `http://127.0.0.1:9000/`
  (grid listening). No login attempted.
- Disk 50 GB — BELOW the 55 GB floor; no downloads, source-only.

## What landed (shas)

- Code commit: remote `3c090a9880d013234072973722412d5fbdd9cff3`
  (local `0cc0bc9c02862495e838b1f87135e9046d6fffc4`;
  parent = remote head `f795623c7ca95a1234d24c5eb25a6798cd514141`,
  re-read fresh immediately before pushing; remote head tree
  `0256042827aad444b9183f3f920cd01b7c6c430d` == local parent tree).
  Post-push independent `gh_commit.py` readback: parent
  `f795623c`, tree `fb11c7e0b52b05bbd45bb412b6ee0689e5ad0693`
  == local tree, exactly the 4 files.
- Record commit: this file's own commit (cycle-70 iOS leg;
  Apple STATE.md entry + tracking entry on goal_a00b6e7ea298).

## iOS parameters honoured

Touch input (no voice UI in this chunk); single-window
phone/tablet form factor; safe areas/notch — nothing rendered;
strict app lifecycle and background limits — the engine must not
assume background audio (UNDECIDED, Joe's call at first engine
build); iOS entitlements/sandbox — no new entitlement (no engine
binary yet). No macOS code — iOS only.

## Pending — Apple proof

No Xcode compile here: the framework module name, the generated
constructor labels for the core's `VoiceEngine` interface, the
`...Adapter` collision pin, the `RTCConfiguration` re-pin against
the vendored SDK version, the factory/ADM/APM TODO pins, the
background-audio entitlement decision (Joe's call), the XCFramework
not built, no Simulator/device run. Adapter follow-up: the iOS
WebRTC adapter once the framework lands (first engine build).
The cycle-69 staged voice piece (its own landing, its own ids
`...6011F`–`...6012A`) is unaffected by this leg.
