# Session 1465 — spend guardrail config JSON hardening

`LindenSpendGuardrailConfig.fromJson` read persisted limits via
`NSNumber.intValue`:

- A JSON boolean bridges to `NSNumber`, so `true` read as a 1 L$
  daily cap / single-payment threshold and a 1 s duplicate window
  instead of the documented fallbacks (0 = disabled, 60 s).
- An out-of-range magnitude (e.g. `1e30`) truncated through
  `intValue`, which can wrap negative; `clamped()` then floored it
  to 0, silently disabling the guardrail the user configured.

Fix: boolean values are treated as absent (CF type identity, the
same pattern as `DirectorPersistence` / Destination Guide), NaN
keeps the fallback, and magnitudes saturate at `Int.max`/`Int.min`
before `clamped()` applies the documented maxima
(10,000,000 L$, 3,600 s). In-range values, genuine 0/1, and
fractional truncation toward zero are unchanged.

One XCTest covers boolean rejection, huge-value saturation, and
genuine-value preservation. iOS shell parser hardening; nothing to
mirror. UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
