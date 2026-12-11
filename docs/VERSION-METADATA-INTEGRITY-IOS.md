# Version / release-metadata integrity — iOS (mirror cycle 452, STAGED)

2026-12-11. Read-only audit of `~/workspace/linkpoint-apple`
(Kaleaon/Linkpoint-Apple, head 22510a82 per coordinator; no
push — s896 landing block, Joe-gated, not re-asked).
iOS only: Swift+SwiftUI, Filament Metal,
iosArm64/iosSimulatorArm64, touch/single-window/safe areas.
No macOS repo/settings touched. Apple/Xcode proof pending,
UNVERIFIED-ON-APPLE; policy honestly unwired until landing.

## Surfaces audited

| Surface | Value today | Verdict |
|---|---|---|
| README.md:3 | dynamic latest-release badge | OK |
| README.md:13 | "Current release: No release published yet" | OK — no hard version claim |
| Info.plist:21-22 CFBundleShortVersionString | literal `2.0.0` | DEFECT: not `$(MARKETING_VERSION)` |
| Info.plist:19-20 CFBundleVersion | literal `2.0.0` | DEFECT: not `$(CURRENT_PROJECT_VERSION)`; build is dotted, disagrees with declared build 1 |
| project.pbxproj MARKETING_VERSION | `2.0.0` ×6 configs (917, 954, 1003, 1047, 1080, 1115) | consistent, but inert for app bundle |
| project.pbxproj CURRENT_PROJECT_VERSION | `1` ×6 configs (909, 946, 982, 1033, 1064, 1099) | consistent, but inert for app bundle |
| project.yml / project.yaml | absent | OK — pbxproj is the only project source |
| App target GENERATE_INFOPLIST_FILE | NO (913, 950), INFOPLIST_FILE=Info.plist | plist literals ship verbatim |
| Test target GENERATE_INFOPLIST_FILE | YES (1073, 1108) | tests bundle 2.0.0/1 ≠ app 2.0.0/2.0.0 |
| AppUpdateInfo.swift:14-16 | claims plist from MARKETING_VERSION | false today; true after patch |
| AppUpdateInfo.swift:165 / Diagnostics.swift:434 | fallbacks `1` / `2.0.0` | match canonical build/marketing |
| DiagnosticsAndShellTests.swift:755 | pins shipped short `2.0.0` | stays true after patch |
| CFBundleIdentifier vs PRODUCT_BUNDLE_IDENTIFIER | both `app.linkpoint.viewer` | consistent duplicate; leave (secondary, same class — could become `$(PRODUCT_BUNDLE_IDENTIFIER)` in same landing, optional) |
| Package.swift | swift-tools 5.9, no app version | OK |
| .github/workflows, scripts/verify-appetize-zip.sh | no version stamping; zip check only requires keys present | OK |

## Canonical rule

pbxproj is the single source: `MARKETING_VERSION` =
marketing version (dotted numeric, today 2.0.0),
`CURRENT_PROJECT_VERSION` = build number (positive integer,
today 1). Info.plist references both; literals forbidden.
README keeps the dynamic badge + no-release line until a
release actually publishes — never hand-write a version
there. Code fallbacks stay fallback-only.

## Gaps

- G-452-1: plist literals (above) — bounded patch in
  LANDING-NOTE.md, apply at landing.
- G-452-2: AppUpdateInfo.swift:14-16 comment becomes true
  only after G-452-1; no edit needed if patch lands.
- G-452-3: first published release must flip README:13 in
  the same change that cuts it; badge then resolves.

Verification: vectors 30/30 PASS (policy mirror + read-only
evidence); swift_balance ([],0) ×2 via fixed vectors.py
import. Disk 67 GB. Base untouched (U-67). No live sockets.
