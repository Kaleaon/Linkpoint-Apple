# Accessible form controls + live regions — iOS parity spec

Mirror cycle 90. Target: Linkpoint-Android merge `6f17fea9`
("feat(a11y): add accessible form controls and live-region
semantics across Compose UI", PR #12, merged 2026-12-03T03:27:03Z;
19 files, +1815/−651, 8 commits). WCAG 2.2 SC 4.1.2, 1.3.1, 3.3.2
+ SC 4.1.3, 3.3.1, 1.4.1, 1.4.3, 1.4.11.

The trunk's contract, translated (never copied — Compose APIs
do not exist on iOS):

| Trunk (AccessibleControls.kt, 651 lines) | iOS (`Linkpoint/AccessibleControls.swift`) |
|---|---|
| `ThemedSwitchRow` / `ThemedCheckboxRow` / `ThemedRadioRow` — one merged Role.Switch/Checkbox/RadioButton TalkBack stop, ≥48.dp | `AccessibleSwitchRow` (native Toggle) / `AccessibleCheckboxRow` (Button + `.isToggle` — iOS has no checkbox; ToggleStyle .checkbox is macOS-only) / `AccessibleRadioRow` (Button + `.isSelected`) — one combined VoiceOver stop, ≥44pt (D90.1) |
| `ThemedLabeledSlider` + `SliderValueUnit` — contentDescription = label, domain-formatted stateDescription | `AccessibleLabeledSlider` — `.accessibilityLabel` + `.accessibilityValue(formatted)`; same formats (D90.3) |
| `Modifier.linkpointPoliteStatus` / `linkpointAssertiveAlert` (LiveRegionMode) | `.linkpointPoliteStatus(_:)` / `.linkpointAssertiveAlert(_:)` View modifiers — post a VoiceOver `.announcement` when the string appears/changes (D90.2; iOS has no LiveRegionMode) |
| `Modifier.worldTextInputFocus` (WASD/Space/E/C cleanup) | No analogue — iOS has no keyboard-driven 3D movement; focus-clear on submit is the translation (D90.8) |
| `ChatAnnouncementCoalescer` (suppress scrollback on mount; ignore outgoing + muted; "You"/"Incoming" prefixes; 1500 ms coalescing) | `ChatAnnouncementCoalescer` — pure model, transliterated verbatim; wiring is O90.1 (no transcript host yet) |
| `LinkpointLoadingState` (ProgressBarRangeInfo.Indeterminate + Polite) | `.linkpointLoadingStatus(_:)` — combined element, "Loading" value, `.updatesFrequently` trait, polite announcement |
| Teleport determinate progress + milestone states + 240-combo contrast | `TeleportProgressView`: progress label + percent value; 4 milestone rows with `resolveTeleportMilestoneState` + `resolveTeleportMilestoneColors`; contrast RE-MEASURED on iOS schemes in vectors.py R18 (D90.6) |
| `AccessibleControlsTest.kt` (9 tests incl. the 240-combo contrast sweep) | vectors.py R18 — Python transliterations of the same vectors, run against the iOS code + iOS schemes |

## Decisions (D90.1–D90.10)

- **D90.1 — 44pt floor, not 48dp.** The iOS touch-target floor
  is the HIG minimum (44pt). The trunk's 48dp is recorded as a
  translation, never carried.
- **D90.2 — Live regions are a call-site convention.** iOS has
  no LiveRegionMode: both priorities post a VoiceOver
  `.announcement`. Assertive posts immediately on the state
  change; polite posts through the same path. The distinction is
  preserved in the call sites + the coalescer, not in an API the
  OS exposes. TODO(first-VoiceOver-leg): verify VoiceOver speaks
  the assertive-first ordering on a real device.
- **D90.3 — Slider formats mirror the trunk exactly.** "75%",
  "15°", "256 MB", "64.0 mm", "4.5 m", "1.25x", integer — same
  rounding, same en-US formatting. PERCENT takes a normalized
  0...1 value, like the trunk; the other units take domain values.
- **D90.4 — The coalescer is a pure model over
  AccessibleChatEntry.** No transcript host exists on iOS (no
  CHAT · 2010 screen; ChatComposerView is a send bar only) — the
  wiring is O90.1, spec-only. The entry type is the coalescer's
  own minimal struct, not a session model.
- **D90.5 — Milestone thresholds [15, 40, 65, 90] + labels
  Resolve / Contact / Prepare / Arrive are the trunk's
  TELEPORT_MILESTONES, verbatim.** The resolver is transliterated
  verbatim, including the active-index rule (highest threshold
  reached, or 0 while initiating).
- **D90.6 — Milestone colours are re-measured on iOS, not
  carried.** The resolver reuses the iOS ColorContrast (already a
  bit-for-bit transliteration of Android's ColorContrast.kt); the
  240-combination sweep runs against the iOS scheme builder
  (all 30 palettes × 8 packs) in vectors.py R18. The trunk's
  240-combination claim is never asserted for iOS.
- **D90.7 — No "zero raw control calls" ban on iOS.** Native
  Toggle / Slider / Stepper ARE the accessible controls on iOS.
  The iOS rule: every control in a settings surface goes through
  the Accessible* rows or carries an explicit label + the 44pt
  floor.
- **D90.8 — No worldTextInputFocus analogue.** iOS has no
  keyboard-driven 3D movement. Focus-clear on submit is the
  translation (LoginView.attemptLogin already nils focusedField;
  ChatComposerView clears on send).
- **D90.9 — No "Save password" checkbox on iOS.** iOS stores no
  password (LoginView.applyJoinPrefill); only Remember-name maps
  from the trunk's login checkboxes. The "Clear saved" button
  likewise has no iOS host.
- **D90.10 — No alpha in LinkpointRGB.** The trunk's
  `surfaceVariant.copy(alpha = 0.5f)` item background is the
  opaque composite: itemBackground == effectiveBackground when
  reached (alpha 0.5 of surfaceVariant over surface IS that
  blend), surface when not. The contrast math the trunk runs
  against effectiveBg is unchanged.

## Screen mapping (trunk's 17 migrated screens → iOS)

| Trunk screen | iOS host | Status |
|---|---|---|
| LoginScreen (checkboxes; Polite NeedsMfa/grid probing; Assertive Failed/grid errors) | `LoginView.swift` | LANDED — Remember toggle (44pt + label + value), MFA polite, failure assertive, custom-start validation polite, working-state loading status. Save-password checkbox: no host (D90.9). Grid-probing status: no host (iOS has no grid-probing step). |
| TeleportModalSheet (determinate progress, milestones, contrast, polite status, assertive error) | `TeleportProgressView.swift` | LANDED — progress label + percent value, 4 milestone rows, status polite, error assertive. Crystal hero: no iOS host (no hero animation). |
| ChatScreen ("Shout" switch; merged transcript rows; Composer label + focus cleanup; coalescer) | — (no transcript host) | SPEC-ONLY (O90.1) — coalescer + formatters landed as pure model; "Shout" switch has no host (composer has no channel selector — the D65 gap); transcript rows wait on the CHAT · 2010 screen. Composer label already exists in ChatComposerView; focus cleanup is D90.8. |
| SocialAndRlvaUi (Assertive ScriptPermissionBanner; "Grant/Deny … for … owned by …") | — (no RLVa banner) | SPEC-ONLY (O90.3) — iOS ScriptDialogView is llDialog/llTextBox, not the RLVa permission banner. The banner's assertive announcement maps onto the banner when it lands. |
| MoreScreens + AppearancePicker (7 switches, radios, 4 sliders, FilterChips, ListItem Role.Button, validation errors Polite) | `AppearanceViews.swift` | SPEC-ONLY (O90.2) — the iOS appearance picker carries no Toggle/Slider/Picker calls today (LayoutPackTile grid); the Accessible* rows are the migration target when its settings surface lands. |
| SoundScreen | — | SPEC-ONLY — no iOS sound screen exists. |
| VoiceUi | `VoiceModerationView.swift` | LANDED (part) — Echo cancellation + Automatic gain control migrated to AccessibleSwitchRow. The noise-suppression Stepper stays native (no trunk slider analogue mapped yet — O90.4). |
| BugReportUi | `DiagnosticsViews.swift` | LANDED (part) — Automatic-sending toggle migrated to AccessibleSwitchRow. The queued-reports list + endpoint field keep their existing labels. |
| ParcelAdminScreen | — | SPEC-ONLY — no iOS parcel admin screen exists. |
| AreaSearchPanel | — | SPEC-ONLY — no iOS area search exists. |
| GridSearchScreen | — | SPEC-ONLY — no iOS grid search exists. |
| InfoScreens | — | SPEC-ONLY — no iOS info screens exist as a surface (script dialogs live in ScriptDialogView). |
| OutfitsAppearanceScreen | `AppearanceViews.swift` | SPEC-ONLY (O90.2) — same as AppearancePicker. |
| PhototoolsDrawer | `PhotoToolsView.swift` | SPEC-ONLY — the file is staged/untracked (cycle-53 PhotoTools/Poser), NOT leg output; the drawer migration waits on that landing. |
| WorldActionSheet | `TextModeView.swift` (World section) | COVERED — Sit / Stand / Teleport home are native Buttons with labels; no change needed (D90.7). |
| LinkpointLoadingState | `AccessibleControls.swift` | LANDED — `.linkpointLoadingStatus(_:)`; applied to the LoginView working state. Other loading surfaces adopt it as they are touched. |

## Findings (F90)

- **F90.1 — Contrast re-measured, not carried.** R18 runs the
  trunk test's 240-combination sweep (text ≥ 4.45, icon/border ≥
  2.95, the trunk's own tolerances) against the iOS scheme
  builder + the Swift resolver transliteration: 30 palettes × 8
  packs × 3 states (720 combos) — ALL PASS. Worst cases: text
  6.42 (emerald × polished, unreached); icon 3.00 (parchment ×
  lcars, reached); border vs surface 3.00 and border vs inner
  3.00 (obsidian_copper × polished, unreached). The icon/border
  floors sit at 3.00 because ensureMinContrast converges onto
  the threshold — the same behaviour the trunk's sweep pins.
- **F90.2 — `reached` is percent-based on both shells.**
  `reached = percent >= stage.minPercent` (trunk
  TeleportModalSheet.kt:232); the iOS rows use the same rule, so
  a milestone can read "In progress" while unreached only at 0%
  (stage 0: threshold 15, active-index 0 → "In progress" at 0%
  with reached=false — the trunk's own edge, preserved).
- **F90.3 — The trunk's milestone test uses thresholds
  [10, 45, 75, 100], not the sheet's [15, 40, 65, 90].** R18
  pins the resolver against BOTH threshold sets (the test's and
  the sheet's), so the transliteration is verified independent
  of which thresholds a caller passes.
- **F90.4 — Disk 53 GB free (BELOW the 55 GB floor; source-only,
  no downloads; already reported once — do not re-report).**
- **F90.5 — s287 honoured:** PR #6 merge `9d206282` NOT
  fetched/checked out/mirrored (Joe's go-ahead still pending);
  only the `6f17fea9` delta was read via API.
- **F90.6 — No base-seed touch.** U-67 is in flight there; the
  a11y contract has no base half claimed this cycle (the
  coalescer/formatters are shell-side pure models).

## Open (O90)

- **O90.1** — Chat coalescer wiring to a live transcript (needs
  the CHAT · 2010 screen) + "Shout" switch + merged transcript
  rows.
- **O90.2** — AppearancePicker / Outfits migration to the
  Accessible* rows when the iOS settings surface lands.
- **O90.3** — RLVa ScriptPermissionBanner (assertive) when the
  banner lands on iOS.
- **O90.4** — Noise-suppression Stepper → AccessibleLabeledSlider
  mapping (unit + range pin).
- **O90.5** — First VoiceOver leg on a real device (D90.2
  assertive-first ordering; the combined-row single-stop claim;
  the 44pt floor under Dynamic Type).
- **O90.6** — First Xcode build (all Swift in this leg is
  UNVERIFIED-ON-APPLE until then).
