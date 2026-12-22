# Session 1772 — studio-plan appearance sections

CI: 73441847 Lint/Swift Lint completed/failure, Appetize in_progress; 8013eed6 all completed/failure (standing class). Android cf4a328b..f11679c4 ahead9 merge/test-fix/extraction only, no iOS contract.

Landed the c923-owed light / lightImage / flexible / textures decode in `StudioPlanPrimBodyCodec` (LocalizedStrings.swift), replacing `undecodedSections`: Android `parsePrim` sections kt:238-268 + `parseTextureEntry`/`parseFaceAppearance` kt:306-349 + `parseUuid` kt:375-379 read live @f11679c4; constants BLANK_ID 5748decc-f629-461c-9a36-a35a221fe21f, TEX_GEN_DEFAULT 0, LightImageParams.DEFAULT.fov pi/2 verified in LightParams.kt/TextureEntry.kt. Absent section = nil; per-field defaults verbatim; nil UUID represented as Swift nil (lightImage texture, face materialId) so isSpotlight matches Android; colour needs >=4 components or white; negative/non-integer face keys skipped. Flagged tightenings: non-object default/faces/face or non-array colour/force fail closed `.invalidJson` where Android throws uncaught; Swift UUID parsing stricter on component widths than Kotlin `UUID.fromString`.

3 XCTest updated/added (defaults nil sections, empty sections decode to defaults, appearance values + face filtering + fail-closed shapes). Wizard sheet/.pfs picker and rez application of these sections still owed, disclosed.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance + python replica only; XCTest added for CI.
