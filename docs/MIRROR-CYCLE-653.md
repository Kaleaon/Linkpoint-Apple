# Mirror cycle 653 — iOS leg: connect-result retention

Date: 2026-12-16. Parent: fd0bf366 (cycle 652 Appetize
fix). Disk 50 GB free, below the 55 GB floor — no
downloads, source-only. UNVERIFIED-ON-APPLE (no Xcode
on the VM; CI/Appetize is the proof).

## Appetize verdict on fd0bf366

Run 49737644190 (Appetize package, fd0bf366): at last
check still in progress, but three of its jobs had
already completed failure — Build and test native
macOS (arm64), Build simulator .app / run tests / zip
for Appetize, and Build native visionOS Simulator
(arm64) — with Build unsigned iphoneos Release still
running and the publish job skipped. The run's
conclusion is therefore failure regardless of the
iphoneos job; root-causing its logs is the next leg's
first chunk (G-653-1). Swift Lint & Format
49737644308 and Lint workflows 49737644045 on
fd0bf366 both completed success.

## Chunk: connect-result retention (iOS parameters)

Contract origin: mac c651 retention, Linux c652
ConnectResultRetentionPolicy, Windows c652 spec —
attempt-token, supersede-at-dispatch, MFA
single-owner, initial failure is not recovery.
Translated to iOS parameters (single-window touch:
the one login surface across sheet re-presentation
and scene background/foreground), not copied.

Gap at fd0bf366: SessionBridge.login had a phase
guard but no attempt identity, so a late/duplicate
LoginClient callback could overwrite a newer
attempt, an MFA resubmit, or a logout in flight.

Landed:

- `Linkpoint/ConnectResultRetention653.swift` — pure
  policy: monotonic attempt token, begin() supersedes
  at dispatch, complete()/completeSuccess()/cancel()
  apply only to the exact current token (stale
  terminals dropped, no state write), MFA-pending
  retained as pending and single-owner (resubmit is
  a new attempt), initial failure carries no recovery
  banner/Retry eligibility, success clears retention
  into the session, logout clear advances the
  watermark, exactly-once delivery watermark for a
  re-presented login surface, only a sanitised
  machine code retained (never message/password/MFA
  material/session ids), never persisted.
- `SessionBridge` wiring: token minted at dispatch
  in login(), validation rejection completes as
  failed/login_rejected, the LoginClient callback
  lands only on an applied verdict (success /
  MFA-pending / failed with the base failure code),
  logout() and clearLiveSessionState() clear
  retention. Reconnect/recovery paths untouched —
  initial connect only, by design.
- `LinkpointTests/ConnectResultRetention653Tests.swift`
  — 9 vectors pinning the rules above.
- pbxproj registration (16-char IDs
  A1B2C3D4E5F66530–6533); SwiftPM auto-includes the
  pure policy and tests, no Package.swift change.

## Gaps

- G-653-1: Appetize 49737644190 failure root cause
  (macOS/simulator/visionOS jobs) — logs not yet
  pulled; fix is next leg's first chunk.
- G-653-2: reconnectSession has no attempt token of
  its own; recovery-episode retention is a separate
  chunk, deliberately not folded in here.
- G-653-3: G-638-1 remainder, on-device proof.
