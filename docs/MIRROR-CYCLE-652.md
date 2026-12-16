# Mirror cycle 652 (iOS): Appetize verdict fixes on bce6d88b

Appetize run 49730240285 on bce6d88b (first shell compile against
base pin 4fa5741c) completed **failure**. Swift Lint & Format
49730240330 and Lint workflows 49730240326 both succeeded. The
failing layers, and what this cycle fixes:

1. **XCFramework Kotlin syntax error** (iphoneos job): pinned base
   `ViewerSession.kt` nests the `ReplyTaskInventory` /
   `UpdateCreateInventoryItem` / `BulkUpdateInventory` handlers
   inside the `ObjectPropertiesFamily` branch — its closing brace
   sits after `BulkUpdateInventory` instead of before
   `ReplyTaskInventory`, so `compileKotlinIosSimulatorArm64` fails
   with "Expecting an element" at each handler. This is an upstream
   base defect at the pin, not a staged-patch artifact (the
   inventory-verbs patch is guard-skipped because `giveInventoryItem`
   landed upstream). Fix here, in this repo only:
   `docs/linkpoint-base-inventory-handler-brace.patch` moves the
   brace, and `scripts/build-linkpoint-base-xcframework.sh` applies
   it when its marker is absent and it applies cleanly (an upstream
   brace fix makes the check fail and the build proceeds unpatched).
   Verified locally: patch applies to pristine pin `ViewerSession.kt`,
   then the wearables / live-verbs / movement patches still apply
   (ViewerSession hunks, script order).
2. **Localization lint, 8 errors** (simulator job): the c646 banner
   used bare `String(localized:)` eight times. The seven
   `session.recovery.*` keys already exist in the catalog
   (en/fr/ja); they now have typed `L10n.Session.recovery*`
   constants and the banner resolves via `.localized(in: locale)` /
   `Text(....key)`. The real `lint_localization.py` run against the
   staged banner + `LocalizedStrings.swift` + catalog reports no
   banner errors.
3. **macOS SwiftPM tests, 5 failures / 3296**:
   - `AccessibleLoadingAuditTests`: banner raw `ProgressView()` —
     now `.accessibilityHidden(true)` (decorative; status announces
     via the existing `.linkpointPoliteStatus`).
   - `AppLocalizationTests` hardcoded-Text ratchet (2): the Retry /
     Dismiss `Text("session.recovery.…")` literals — now typed keys.
   - `UiFontScaleTests`: banner `.font(.subheadline)` — now
     `.linkpointFont(.subheadline)`.
   - `BuildManifestIntegrityPolicyTests` ×2: the c645–c648 recovery
     files' pbxproj object IDs were 18 hex chars
     (`A1B2C3D4E5F6F64600`…), invisible to the audit's 16/24-char
     phase parser, so 4 app + 3 test files read as missing from
     their Sources phases. IDs renamed to free 16-char
     `A1B2C3D4E5F66500`–`…650D`; phase-parser replica now finds all
     seven files, no duplicate IDs.
4. **visionOS job**: `linkReleaseFrameworkXrosSimulatorArm64` not
   found — the known generic layer (stock Kotlin/Native has no xros
   target), non-blocking per the workflow comment. Unchanged.

UNVERIFIED-ON-APPLE locally (no Xcode on this VM); proof is the next
Appetize run on this commit. Connect-result retention (mac c651)
remains queued for iOS after this verdict fix.
