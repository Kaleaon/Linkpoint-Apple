# Session 1647 — planet viewport VoiceOver labels (mirror cycle 822)

CI on `cf76c499` (s1646) at audit: simulator/macOS/visionOS/
device builds in progress; guardrails/lint/strict/ShellCheck
FAILURE (known outfit-copy 3 + lint debt). `680167ff` final:
macOS + device SUCCESS, simulator/visionOS FAILURE (the two
failures s1646 addressed), guardrails/lint/strict/ShellCheck
FAILURE.

Android delta since `c2bf41dc`: head `a3d4437f`, 3 commits —
`19487cf3` expanded/collapsed TalkBack state defaults i18n
(next mirror candidate), `09535053` GLES trimTier scope
(Android-internal), `a3d4437f` cockpit pill test markers
(test-only).

Landed the staged mirror-cycle-822 slice (Android `c2bf41dc`
planet viewport TalkBack description, 2 keys x11 locales):

- `PlanetViewportDescriptionLabels` in AccessibleControls
  (Foundation-only, core-included): trimmed non-blank name
  selects the named template, blank selects unnamed; exactly
  one placeholder required, legacy `%1$s` accepted,
  blank/raw-key/double-specifier/stray-`%`/control-char
  templates degrade to English keeping the name; literal
  placeholder replacement so a `%` in the name is never a
  specifier.
- Typed `L10n.Shell.World.planetViewportContentDescription{,Named}`
  + `allKeys`; catalog `shell.world.planet_viewport_content_description{,_named}`
  +2x11 verbatim Android (`%1$s`->`%1$@`), 4769->4771 keys,
  pre-existing entries asserted unchanged, textual insertion
  only.
- 8 XCTest vectors in LocalizedStringsTests.

No iOS planet viewport surface exists yet — no fake
`accessibilityLabel` call site; wiring lands with the
surface. UNVERIFIED-ON-APPLE (no Xcode here; CI is the
proof).
