# Mirror cycle 506 — iOS leg: login HTTP reply size limit (Android PR #376)

Android origin, read exactly via the PAT API: PR #376
"Fix new-user login failure on large HTTP XML-RPC
replies", merge `3b4a2710b35d61ae411377778a2ab1db1a2e4e68`,
feature `7ccdf21ecce693a9d8294434ca257495488ca3cf`, base
`28352ca33f9d7920df752dbf8eb8920a63d156ed`, 7 files;
Android head at cycle start
`b90f15c10a6986251f0fd641bec52b21e57d8d7f`. Only PR #376
is this leg's bounded chunk. Credited: cycle 455
(PR #113 per-request caps, `HttpResponseCapPolicy`) and
cycle 503 (login 16 MiB / seed 8 MiB / event-queue
8 MiB / grid-info 1 MiB).

## Semantics derived from the diff (not the PR body)

The PR body claims login/capability caps rose
1 MiB -> 4 MiB; the diff changes **no cap constant**.
Login was already 16 MiB and seed/event-queue already
8 MiB (cycle 503); grid-info and small capabilities
stay 1 MiB. What PR #376 actually adds:

- Typed `HttpResponseTooLargeException(maxBytes,
  declaredLength = -1)` (IOException subclass) thrown
  by `readBoundedBytes` (declared-length upfront and
  streaming overflow), `UrlConnectionHttp` fixed-length
  and chunked reads, and `CachingHttp` cached hits,
  each with its own message shape.
- `LoginClient.login(maxResponseBytes = 16 MiB)`,
  negative rejected; the typed error from the login
  POST maps to `LoginFailure(reason = code =
  "response_too_large", mfaRequired = false, message =
  "The login server's response exceeded the maximum
  supported size (<formatted limit>).")` — fixed-length
  and chunked over-cap replies both surface this,
  never a crash. `formatByteLimit`: exact MiB/KiB
  bare, non-exact MiB one decimal, else raw bytes.
- `Caps.fetchWithFeatures` / `Caps.fetch` /
  `EventQueue` gain `maxResponseBytes` parameters
  defaulting to the 8 MiB seed / event-queue caps.
- Tests: >1.5 MiB new-user login replies
  (inventory-skeleton + inventory-skel-lib) succeed by
  default; over-cap fixed/chunked replies return the
  structured failure; >1 MiB LLSD seed replies succeed.

## iOS translation

Extended the cycle-455/503 `HttpResponseCapPolicy`
(already in the Xcode project — no pbxproj change) and
its XCTest file; no new files besides this doc.

- `HttpResponseTooLarge` (kind declaredLength /
  streaming / chunked / cached, `maxBytes`,
  `declaredLength` -1 unknown, Android message shapes)
  plus `HttpResponseCapError.tooLarge` mapping;
  cap-validation errors map to nil.
- `resolvedCap(domain:override:)` / `loginCap` /
  `seedCap` / `eventQueueCap` parameterised caps with
  cycle-503 defaults.
- `checkChunk(chunkSize:total:limit:)` chunked guard.
- `LoginResponseTooLargeFailure` + `loginFailure(for:)`
  structured mapping; `formatByteLimit` formatting.
- 6 new XCTest (parameterised caps, new-user >1.5 MiB,
  typed mapping/messages, chunked guard, login
  failure fixed+chunked, formatting).

iOS parameters: no UI surface (touch / single-window /
safe areas untouched) — the failure surfaces as a
normal login-window error, never an MFA prompt; caps
are a memory bound under iOS strict lifecycle/jetsam,
rejection throws, never truncates. URLSession owns
framing, so the chunked guard pins the decision for
non-URLSession transports. The live login/seed fetch
is base-owned (U-67 in flight) — this shell policy is
honestly unwired until the base Http cap seam lands;
no macOS code or settings copied.

Defects not copied: PR-body 4 MiB claim (diff keeps
8 MiB), unvalidated Caps/EventQueue overrides (all
overrides validated), `formatByteLimit` raw-bytes
fallback for non-exact KiB (1536 -> "1.5 KiB"), and
constructing the typed error for caller-bug negative
caps.

## Verification / catch-up

- swift_balance ([], 0) on both Swift files via
  vectors.py import; python mirror of cap/format
  vectors PASS; PATCH + tree/content readback.
- No Xcode here — UNVERIFIED-ON-APPLE, Appetize owed.
- Catch-up: base Http cap seam + live login/seed/EQ
  wiring (U-67); login window presenting
  `LoginResponseTooLargeFailure` once base surfaces it.
