# Mirror cycle 90 — iOS leg — PR #12 accessible form controls + live regions

Target: Linkpoint-Android merge `6f17fea9`
("feat(a11y): add accessible form controls and live-region
semantics across Compose UI", PR #12, merged 2026-12-03T03:27:03Z;
19 files, +1815/−651). WCAG 2.2 SC 4.1.2, 1.3.1, 3.3.2 + SC 4.1.3,
3.3.1, 1.4.1, 1.4.3, 1.4.11.

## Push

- Parent (cycle-89 follow-up): `34f80b59`
- Code: `730d3e785fc6b6ac44869427065c2fa932190511` (local `a633339a29ea11cdf9014b836e240835fced23ef`, tree `11c91f493fa3da6845c50a5de14665d013616ece`)
- Record: `c96ebe1de56b0a94e773bde9b694278b38d3ed83` (local `57f519bfe496a5bab6b99f8a0693f20ee4fff548`, tree `477b3333186427f22510c6221eccea95dc98ba97`)
- Follow-up: `bb430951b33b358077daed4ac37e35b857b6f348` (local `d1e7c08d8df09ee4291a942bc9443450cb3752c2`, tree `e308ac1270682b11a0eb003abb179376849e9a69`)

## Landed

- NEW `Linkpoint/AccessibleControls.swift` — the trunk's
  AccessibleControls.kt in iOS parameters: `SliderValueUnit` +
  domain formatters (75% / 15° / 256 MB / 64.0 mm / 4.5 m / 1.25x /
  integer), `AccessibleSwitchRow` / `AccessibleCheckboxRow` /
  `AccessibleRadioRow` / `AccessibleLabeledSlider` (one combined
  VoiceOver stop, 44pt floor — D90.1), `ChatAnnouncementCoalescer`
  (pure model; 1500 ms window), `TeleportMilestones` (Resolve /
  Contact / Prepare / Arrive, thresholds 15 / 40 / 65 / 90),
  `resolveTeleportMilestoneState` + `resolveTeleportMilestoneColors`,
  `.linkpointPoliteStatus` / `.linkpointAssertiveAlert` /
  `.linkpointLoadingStatus` (D90.2).
- `Linkpoint/LoginView.swift` — Remember toggle (44pt + label +
  value), MFA message polite, failure assertive, custom-start
  validation error polite, working-state loading status.
- `Linkpoint/TeleportProgressView.swift` — determinate progress
  label + percent value, 4 milestone rows with state descriptions
  + contrast-verified colours, status polite, error assertive.
- `Linkpoint/VoiceModerationView.swift` — Echo cancellation +
  Automatic gain control migrated to AccessibleSwitchRow.
- `Linkpoint/DiagnosticsViews.swift` — Automatic-sending toggle
  migrated to AccessibleSwitchRow.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — +2 ids
  (...60167 build / ...60168 ref) for AccessibleControls.swift.
- `docs/A11Y-FORM-CONTROLS-IOS.md` — parity spec: decisions
  D90.1–D90.10, per-screen table (17 trunk screens → iOS host or
  spec-only), findings F90, open O90.

## Spec-only (never faked as landed)

- Chat coalescer wiring to a live transcript (O90.1 — no CHAT ·
  2010 screen yet), "Shout" switch, merged transcript rows.
- RLVa ScriptPermissionBanner assertive (O90.3 — no banner on iOS).
- AppearancePicker / Outfits migration (O90.2), noise-suppression
  Stepper → slider mapping (O90.4), Sound / ParcelAdmin /
  AreaSearch / GridSearch / InfoScreens (no iOS surfaces exist).
- PhotoTools drawer migration (staged/untracked PhotoTools/Poser
  files — NOT leg output, untouched).

## Verification

- Cycle-90 iOS vectors tree-mode: **726 passed, 0 failed, 1
  pending** (1 pending = superseded R7 pin; new baseline;
  cycle-89's 675/0/1 survives in history). --landed: TBD
- R18 covers the Android target merge (parents, tree, 19-file
  list with full blob SHAs), SHA-verified trunk blobs, the trunk
  test's slider/milestone/coalescer vectors transliterated, the
  240-combination milestone-contrast sweep RE-MEASURED on iOS
  schemes (all 30 palettes × 8 packs — worst text 6.42, icon
  3.00, border 3.00; all pass — see F90.1), source pins, pbxproj
  wiring, balance scan.
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending. No live VoiceOver leg.

## Findings

- F90.1 — Contrast re-measurement: 30 palettes × 8 packs × 3
  states (720 combos), ALL PASS against the trunk's tolerances
  (text ≥ 4.45, icon/border ≥ 2.95). Worst text 6.42
  (emerald × polished, unreached); worst icon 3.00 (parchment ×
  lcars, reached); worst border vs surface 3.00 and border vs
  inner 3.00 (obsidian_copper × polished, unreached).
- F90.2 — `reached` is percent-based on both shells
  (`percent >= stage.minPercent`).
- F90.3 — The trunk's milestone test uses thresholds
  [10, 45, 75, 100], not the sheet's [15, 40, 65, 90]; R18 pins
  the resolver against both.
- F90.4 — Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).
- F90.5 — s287 honoured: PR #6 merge `9d206282` NOT fetched /
  checked out / mirrored (Joe's go-ahead still pending).
- F90.6 — No base-seed touch (U-67 in flight; no base half
  claimed this cycle).
