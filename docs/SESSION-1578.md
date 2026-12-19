# Session 1578 — guardrails regression + SpatialAudio test traps

Date: 2026-12-19 (CST). Parent: d193a3d4 (mirror cycle 781).
UNVERIFIED-ON-APPLE (no Xcode in sandbox; CI is the proof).

## CI verdicts audited

- 738b0e97 (s1577): Lint workflows SUCCESS, static guardrails
  SUCCESS (s1577 scraping/reachability fixes held), Swift Lint
  FAILURE (pre-existing), Appetize FAILURE — simulator 4638
  tests, 10 failures (teleport sync-wait passed this run).
- d193a3d4 (c781 PiP chip): static guardrails FAILURE and Lint
  workflows FAILURE, same root — unwired policy symbol
  `PictureInPictureWorldToolsPolicy.defaultEnabled`, 1875 > 1874
  ceiling. Swift Lint FAILURE (pre-existing). Simulator still
  running at audit.

## Fixes

1. Wire `defaultEnabled` genuinely: the host's persisted PiP
   setting now reads its key and default through the World Tools
   placement policy that owns the chip
   (`@AppStorage(PictureInPictureWorldToolsPolicy.settingKey)`,
   default `PictureInPictureWorldToolsPolicy.defaultEnabled`).
   Key (`picture_in_picture_enabled`) and default (`false`) are
   unchanged — both constants forward to `PictureInPicturePolicy`.
2. `SpatialAudioAndBackgroundSuspendTests` line 62: Optional
   `.none` trap. `mediaUpdates.last?.1` is
   `AudioSuspensionReason?`, so `.none` resolved to `nil` instead
   of `AudioSuspensionReason.none`. Now `.some(.none)`.
3. Same file line 315: substring trap. `pbxproj.contains(
   "WorldSoundEngine.swift in Sources")` matched inside
   `InWorldSoundEngine.swift in Sources` (2 occurrences, both the
   InWorld file). Now anchored to the pbxproj comment form
   `/* WorldSoundEngine.swift in Sources` (0 occurrences), which
   is the exact-file check the audit intends.

## Verification (sandbox)

- pbxproj at d193a3d4: `WorldSoundEngine.swift in Sources` x2,
  `/* WorldSoundEngine.swift in Sources` x0,
  `/* InWorldSoundEngine.swift in Sources` x2.
- swift_balance and trailing-whitespace checks in the land script.
- Expected CI movement: guardrails + Lint workflows green again;
  simulator failures 10 -> 8 (AccessibleTextField, Filament
  refraction, Filament PBR x2, sound x2, Sculpt, MCP sheet remain).
