# Mirror cycle 634 — iOS leg

Origin: Android `ae14ae9f..7cfb4851` = 1 commit, `fix(build): stop
minifying the release app (Joe's directive)` (2 files: `app/build.gradle.kts`
R8 `isMinifyEnabled`/`isShrinkResources` off, `publish.yml` mapping-note
fallback). Contract: the shipped app must not have startup components
stripped by a minifier. iOS has no minifier/obfuscator in this pipeline
(no strip/obfuscation settings in the Apple shell; Swift release
optimization does not rename or remove reflectively-instantiated
components), so there is nothing to mirror — verified-already by
construction, no defect copied.

Fallback (queued Appetize audit, G-633-1): Appetize 49630145716 on
1559f7ef — navigation wait-until held (no nav annotation), macOS sole
test failure was the octree wall-clock ratio (fixed by 55e5220e),
simulator tests passed; simulator/iphoneos/visionOS jobs then failed
at the linkpoint_base XCFramework Gradle step. Job logs (fetched via
redirect) root-cause it: `scripts/build-linkpoint-base-xcframework.sh`
applied `docs/linkpoint-base-visionos-targets.patch` unconditionally,
and the pinned Kotlin 2.4.21 does not resolve
`xrosArm64()`/`xrosSimulatorArm64()` in base's `build.gradle.kts`
(4 unresolved-reference script-compilation errors; `macosX64()`
deprecation also listed). Every XCFramework job broke, not just
visionOS. Fix: apply the visionOS patch only when an xros/visionOS
slice is in `LINKPOINT_BASE_SLICES`. The visionOS job itself still
needs a Kotlin target name/version that resolves — tracked as a gap,
not masked.

Also fixed the Swift Lint & Format job's sole violation (run
49632726757, 1 serious in 745 files — SwiftLint, not SwiftFormat):
`closure_parameter_position` at HttpResponseCapPolicy.swift:949,
continuation parameter moved onto the opening-brace line.

UNVERIFIED-ON-APPLE (no Xcode here); Appetize + Swift Lint reruns owed
on the successor commit.
