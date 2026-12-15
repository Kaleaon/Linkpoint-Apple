# Mirror cycle 635 (iOS)

Origin: Android `7cfb4851..8003e9d5` — two CI-only commits
(GMD `testedAbi = "x86_64"`; stop caching the GMD system
image). No iOS contract: no managed-device ABI, no GMD
image cache in the Apple pipeline. Nothing to mirror, no
defect copied.

Fallback: Appetize G-634-1 audit. Run 49635637348 on
`5043b372` completed/failure. Swift Lint & Format and Lint
succeeded. The conditional visionOS base patch worked:
simulator, macOS and iphoneos jobs all got past the
`linkpoint_base` XCFramework step, and the simulator job
ran its tests. All three then failed compiling
`Localizable.xcstrings`:

    Cannot infer format specifier for string group because
    no numerical specifiers were found
    (inventory.bulk.share_title,
     inventory.bulk.move_to_trash_confirm)

Both keys are plural variations whose en/fr/ja values used
`{count}`. Xcode plural string groups require a numerical
printf specifier, and `AppLocalization.plural` formats
`%lld` through the compiled stringsdict table — the other
35 plural values in the catalog already use `%lld`.
`{placeholder}` substitution belongs to `stringUnit`
templates resolved by `AppLocalization.string`.

Fix: `{count}` becomes `%lld` in all ten values (en/fr
one+other, ja other, both keys); wording and plural forms
unchanged. `AppLocalizationTests` gains both keys in the
daily-driver plural list plus a catalog-wide guard: every
plural variant in every locale must contain `%lld`, so a
future `{count}` plural fails unit tests instead of the
Xcode catalog compile on three CI jobs.

Remaining layer: the visionOS job still fails at the
XCFramework step because stock Kotlin/Native has no
visionOS/xros target (G-634-2, root-caused session 1331);
the CI gate requires it, so Appetize stays red on that job
alone once this catalog fix lands. Making visionOS
non-blocking is a policy call, not bundled here.

iOS parameters: touch, single-window, safe areas,
lifecycle and entitlements unchanged — catalog and test
only. UNVERIFIED-ON-APPLE (no Xcode on this VM); proof is
the next Appetize run.
