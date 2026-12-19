# Session 1590 — next Swift compile layer

CI on 40952fec: Lint workflows and guardrails green, Swift Lint
pre-existing format debt, visionOS unknown-platform infra,
simulator still running at audit. macOS and device both failed
on the same five diagnostics:

- `SessionBridge.swift:3117` — the avatar-distance target
  closure inferred a non-optional `SimObject` return from its
  local-id branch, so the snapshot `first` branch's optional
  could not convert. The closure result is now annotated
  `linkpoint_base.SimObject?`, matching the `guard let` below.
- `SessionBridge.swift:8347/8349` — the KotlinBoolean unwrap
  sat on the wrong field: base `GroupInfo.acceptNotices` is a
  plain `Boolean` (Models.kt) while `listInProfile` is
  `Boolean?`. Swapped: `acceptNotices` passes through,
  `listInProfile?.boolValue ?? false` (unknown = not listed).
- `LoginView.swift:2413` — diagnostic failure on
  `RetainedChatSheetView.body`; split the scroll content into
  a `chatScroll` builder, same pattern as the s1589
  share-picker split.

iOS/macOS shell only; nothing to mirror. UNVERIFIED-ON-APPLE —
proof is the next CI run.
