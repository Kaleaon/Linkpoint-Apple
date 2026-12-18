# Mirror cycle 746 — iOS leg

Target: Android `33059635..4d898205` (2 commits).

## 16c53341 — HTTP deadline counts IO queueing, eager TLS factory

Android `UrlConnectionHttp` computed its deadline inside
the IO dispatch, so pool queueing extended the budget,
and first-use TLS factory init ran unbounded inside the
request. Deadline now starts before dispatch; the TLS
factory is resolved at construction.

iOS translation (own parameters, not a copy):

- `HttpDeadlinePolicy.remainingInterval` (in
  `HttpResponseCapPolicy.swift`): nil/non-positive
  interval = no deadline (Android `timeoutMs <= 0`);
  elapsed pre-dispatch time is subtracted from the
  budget, clamped at zero so a backwards clock sample
  never extends it; a budget spent at dispatch throws
  `URLError.timedOut` before any network leg.
- `CachingHttp.get`/`post`/other-verbs capture
  `ProcessInfo.processInfo.systemUptime` at entry, so
  endpoint validation, cache lookup and request
  building count against the budget; `applyDeadline`
  shrinks `URLRequest.timeoutInterval` to the
  remaining interval at dispatch. Cache hits return
  before dispatch and are not deadline-gated.
- Honest limit: `URLRequest.timeoutInterval` is an
  idle-gap timeout owned by URLSession, not a total
  transfer deadline; this makes queueing count toward
  that budget, it does not create a total deadline.
- Eager factory half is verified-already on iOS:
  `CachingHttp` builds its `URLSession` and redirect
  delegate in `init`, never per request; there is no
  per-request TLS factory resolution to hoist.

## 4d898205 — deterministic waits (test-only on Android)

- UI sounds: Android's concurrent test coupled 11
  effects into 7 shared cooldown buckets. The iOS
  `UiSoundEffectGate` is per-effect by construction;
  added `testEffectGateEveryEffectIsolatedAtSameInstant`
  pinning all 11 effects accepted at one instant and
  each cooled down only against itself.
- Gesture picker idle: no iOS gesture-picker surface
  (cycle 741 audit stands); nothing to mirror.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
Python replica only.
