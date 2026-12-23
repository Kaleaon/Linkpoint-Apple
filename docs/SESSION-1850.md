# Session 1850 (iOS): swipe/backdrop sheet close cue

Landed the c982 staged
`SheetSwipeBackdropCloseAttribution` (982 suffix
dropped), appended to `UiInteractionCuePolicy.swift`
(no pbxproj change), wired into
`SheetChromeModifier`:

- `@State` attribution + generation beside the
  existing `ModalTransitionCloseAudioPolicy`.
- `onAppear`: only a true modal sheet
  (`isChromeActive`) begins a generation;
  docked/embedded/preview hosts stay at generation 0
  and can never attribute a swipe.
- Header dismiss marks `.explicitHeaderClose`
  before its existing emit + dismiss, so it never
  double-sounds.
- `onDisappear`: unmarked disappearance of the
  current generation sounds `.drawerClose` once
  through the same optional `VoiceStore`
  environment (absent = silent), under enabled +
  canDismiss gates; refusals do not consume the
  slot; stale generations are inert.
- 4 XCTest appended to
  `UiInteractionCuePolicyTests.swift`.

Known limits, owed: nested-close and
programmatic-clear sites do not mark yet (verified
2026-12-23: no `nestedCloseButton` emitter exists
outside the policy/tests, so no double-sound today;
a programmatic binding clear sounds once, same
indistinguishability limit accepted for popovers
in s1848), and guarded hosts
(`interactiveDismissDisabled`) do not feed
`canDismiss` into the modifier yet. Menu
(non-popover) close hosts remain owed separately.

CI at fc665b84: Swift Lint + Lint completed/
failure (standing), Appetize in progress. Android
delta since f96e41e5 (ahead 5: Places/People icon
migration, PR-triage tooling) carries no iOS
contract. UNVERIFIED-ON-APPLE (no Xcode here).

Mirror out: macOS swipe/backdrop (window-close)
attribution owed at the mac gate, in macOS
parameters (no touch swipe/safe-area).
