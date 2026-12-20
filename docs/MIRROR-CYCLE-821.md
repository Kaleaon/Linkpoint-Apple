# Mirror cycle 821 — iOS leg (landed c820 Traveller stage)

Origin audit: Apple `aaed2adf..8bc0c57e` is one commit, s1645
`fix(visionos): use xros/xrsimulator vtool platform names` —
`scripts/build-linkpoint-base-xcframework.sh` passed
`visionos`/`visionossimulator` to `vtool -set-build-version`,
which takes the SDK names `xros`/`xrsimulator` (visionOS CI died
`error: unknown platform: visionossimulator` after a successful
Kotlin/Native build). Genuine but Apple-only; the mirrorable
contract for other legs is: any XCFramework/vtool script must use
SDK platform names (`xros`/`xrsimulator`, likewise `iphoneos`/
`iphonesimulator`, `macosx`), never marketing names.

Landed here: the cycle-820 staged Traveller fallback name
(Android `ae0ffcbd` half; web-link half landed cycle 815).
Blank local-world display name resolves localized "Traveller"
(`shell.world.traveller_fallback_name`, 11 locales verbatim
Android); non-blank trimmed verbatim; blank/raw-key catalog
degrades to English, never shows a key. Policy appended to
`Linkpoint/AccessibleControls.swift` (Foundation-only,
Package core-included; `WorldAccessibility.swift` is
Package-excluded), typed `L10n.Shell.World.travellerFallbackName`
+ `World.allKeys`, catalog +1 key (others asserted unchanged),
XCTest vectors appended to `LocalizedStringsTests.swift`.

iOS parameters: resolve once at the local-world entry tap in the
single-window touch entry sheet (safe areas honoured, VoiceOver
reads the resolved name); never cache across locale change or
scene-phase cycle; no entitlement — presentation only, not
identity. No iOS local-world entry seam exists yet, so no fake
call site; wire when it lands.

UNVERIFIED-ON-APPLE (no Xcode here).
