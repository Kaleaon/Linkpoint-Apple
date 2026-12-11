# HTTP response byte caps — iOS (mirror cycle 455, STAGED)

Target: Android PR #113 merge
39c53bfdc4fd095ef1aaadcd881a10877b1933d0, 31 files
+884/-115 (brief said +883/-114 from PR stats; merge-commit
stats read exact via PAT), HEAD form verified at Android
052ce1a2 (Http.kt/CachingHttp.kt/SoundFetcher.kt contents
at that ref, STATUS 200; main since moved to c92c46c3 CI
fix, caps unchanged in files read). Survey: s1062
cycle455-pr113-apple-survey.md.

## Exact contract
- `maxResponseBytes` on Http get/post/put/delete/request,
  default 16 MiB, negative rejected.
- Error status >= 400: effective cap min(caller, 64 KiB).
- Bounded read: declared > cap rejected upfront; initial
  buffer min(declared,64 KiB) / min(cap,8 KiB); 8 KiB
  chunks; streamed total > cap throws IOException, early
  abort (<= cap+8 KiB read); exact cap OK, cap+1 fails.
- Header cap 64 KiB; chunked parser rejects
  negative/signed/overflow hex (URLSession owns framing
  on iOS — no raw-socket parser to mirror).
- CachingHttp forwards cap, cached hit > cap throws.
- OkHttp + UrlConnectionHttp bounded; Http test fakes
  carry maxResponseBytes.
- Domain: capability/login/grid/voice/material 1 MiB,
  sound 4 MiB, texture/mesh/sculpt 32 MiB.

## iOS credit / gaps
Credited: CachingHttp.swift 32 MiB maxCacheableEntryBytes
(store gate only, NOT a download cap); LocalRegion
16 KiB/1 MiB server-side caps (different surface).
Gaps (all whole-body `data(for:)` today, unbounded):
CachingHttp.swift:79/:98, AppUpdateChecker.swift:57,
Diagnostics.swift:600, SessionBridge.swift:4576.
Core seam is base-owned (commonMain Http.kt no cap;
appleMain HttpNSURLSession unbounded) — base claim via
WORK-QUEUE (U-67) is coordinator's, not duplicated here.

## Staged
HttpResponseCapPolicy.swift (pure policy + domain caps +
throwing decisions), HttpResponseCapPolicyTests.swift
(7 XCTest), HttpResponseCapVectors.py. Honestly unwired:
no call site consumes it until landing. UNVERIFIED-ON-APPLE.
