# Mirror cycle 590 (iOS) - ScriptAnswerYes / ScriptControlChange wire IDs

Target (explicit): Android PR #800 (65dcc304), the
wire-ID correction against the official
`message_template.msg`:

| Message | Was | Correct | Trust / encoding | Wire ID |
|---|---|---|---|---|
| ScriptAnswerYes | Low 189 | **Low 132** | NotTrusted, Unencoded | `0xFFFF0084` |
| ScriptControlChange | Low 193 | **Low 189** | Trusted, Unencoded | `0xFFFF00BD` |
| RevokePermissions | - | Low 193 | NotTrusted, Unencoded | `0xFFFF00C1` |

The old Android table answered permission prompts with
the ScriptControlChange ID and listened for control
changes on the RevokePermissions ID.

## iOS audit (at 701c712d)

Code search in Kaleaon/Linkpoint-Apple:
`ScriptAnswerYes` = 0 hits, `ScriptControlChange` = 0
hits. The iOS shell carries no Msg/message-ID table, so
the defect is **absent**, not present-to-fix.
`NotificationCenterPolicy` owns the script-permission
prompt surface (labels, grant = full requested bitmask,
deny = 0, caution copy) but no wire IDs; credited, not
duplicated.

## Landed

- `Linkpoint/ScriptWireIdPolicy.swift` - pins the two
  corrected IDs plus neighbours (ScriptQuestion Low
  188, ForceScriptControlRelease Low 192,
  RevokePermissions Low 193), wire bytes, classification,
  legacy-wrong-ID rejection in context, body layouts
  (answer 68 bytes / Questions at offset 64; control
  entry 6 bytes behind a variable-block count byte),
  and iOS routing decisions.
- `LinkpointTests/ScriptWireIdPolicyTests.swift` - 12
  XCTest vectors (dual-import header per s1273).
- pbxproj C590 registration + reachability allowlist.

## iOS parameters

Touch-first permission sheet, 44pt Grant/Deny targets
inside safe areas, single window. A ScriptQuestion
arriving while the scene is not active is held and
presented on activation - never auto-granted; dismiss
denies. Script-captured controls route touch locomotion
by PassToAgent. Capture state survives backgrounding
locally, re-applied on foreground; nothing sends from
the background. No entitlement claimed. Same vectors
for iosArm64 / iosSimulatorArm64.

## Verification / catch-up

swift_balance + python replica in heads.py; no Xcode
here - **UNVERIFIED-ON-APPLE**.
Catch-up G-590-1: live wiring - base session bridge
consumes these IDs for the ScriptQuestion prompt and
ScriptControlChange capture state; G-590-2:
Xcode/Appetize verdict.
