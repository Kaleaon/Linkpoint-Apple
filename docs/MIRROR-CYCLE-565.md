# Mirror cycle 565 — iOS leg

Origin: Android PR #573, merge `16c066df`
"test(app): add layered Robolectric Compose UI tests and
GMD instrumentation suite" (17 files, +4040/-295; the bulk
is Gradle verification metadata). Read from the primary
source (commit + per-file patches via the PAT API).

## Contract mirrored (iOS parameters)

- **Three test layers** with distinct runtimes:
  host-process XCTest (native graphics stubbed),
  simulator XCUITest (scene lifecycle, `onOpenURL`,
  notification authorization, login identifiers in the
  single window), device/Appetize native smoke (Filament
  on Metal + linkpoint-base XCFramework). Only the device
  layer may require native graphics.
- **Preflight gating**: simulator/device layers skip when
  no app/core/material inputs changed; the host layer
  always runs. Each layer has a distinct required
  status-check context; the device-native check is the
  newly required one (Android ruleset addition).
- **Startup seam**: production order bug reporter →
  blocking pending-report flush → native graphics → host
  construction (capture synchronously, then rethrow) →
  image loader (capture, continue) → locale snapshot.
  A test host stubs ONLY native graphics; bug reporter,
  host, and image loader stay wired, so host tests
  exercise real wiring (Android `TestLinkpointApp`).
- **Deep-link pins**: `secondlife://Ahern/128/64/25` and
  `https://maps.secondlife.com/secondlife/Morris/200/150/30`
  become pending login start locations
  `uri:Ahern&128&64&25` / `uri:Morris&200&150&30`; widget
  People → People/Friends; voice action → World; granted
  notification permission never prompts.
- **Login identifiers**: grid selector, name, password,
  password-visibility, TOS checkbox, and the
  `login_header_<pack>` pattern across a live layout
  switch.
- **Native smoke shape**: mip chain 16×16 → 5 levels,
  halving clamped at 1 per axis; ASTC is the iOS format.
- **Declaration checks**: claimed URL schemes
  (`secondlife`, `sl`, `hop`); internal components never
  exported (manifest → Info.plist/entitlements).

## Translation notes

Robolectric → host XCTest with the seam stubbed; Gradle
Managed Device → simulator + device/Appetize layers;
JNI `.so` smoke → Filament/Metal + XCFramework entry
points; ETC2/EAC is excluded on iOS (not a Metal-on-iOS
format) rather than substituted. Touch, single-window,
safe-area, and scene-lifecycle parameters govern the
simulator layer; no Android or macOS shell code copied.

## Origin defects NOT copied

- Voice-APM availability asserted as a tautology
  (`assertTrue(available || !available)`). Here a probe
  result is a real expectation; probe failure fails.
- The instrumentation job's preflight skip still reports
  a passing required check. Here `skipped` is distinct
  from `passed`; a runtime-unavailable skip does not
  satisfy the gate.
- The test Application seam leaves the initialized flag
  silently false. Here the stub records its reason and
  the still-wired step list, and validity is checked.
- Deep-link tests assert only the persisted start
  location. Here malformed SLURLs (missing/short/non-
  numeric/out-of-range coordinates, `&` in region) are
  pinned to `ignored`, leaving prior state untouched.

## Verification

`swift_balance` ([], 0) on both Swift files via the fixed
`vectors.py` import; python replica of the routing /
gating / mip-chain logic PASS. No Xcode on this VM —
**UNVERIFIED-ON-APPLE**.

## Catch-ups

- G-565-1 live wiring: host test target adopts the seam
  (native-graphics stub in the app delegate/scene setup),
  simulator XCUITest target + login identifiers in
  SwiftUI, `onOpenURL` / widget / notification routing
  consume this policy, CI required checks added.
- G-565-2 Xcode/Appetize: compile + run host/simulator
  layers, device native smoke verdict.
