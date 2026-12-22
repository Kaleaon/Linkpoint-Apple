# Session 1759 (iOS) - SLua targets + server limits

Apple a9464fcf unchanged at start (CI Lint
completed/failure standing, Swift Lint queued,
Appetize pending; 9cee2750 Lint+Swift Lint failure,
Appetize queued). Android bc8a8986..fa03eb6d ahead71
is Stitch merge/compile churn plus an InventoryModals
extraction at the head; no bounded iOS contract
taken, none faked.

Producer wiring for the c913 seed/extras/features
feed was checked first and is NOT honestly landable
from the shell: SessionBridge only receives the base
session.capabilities [String: String] flow; no seed
URL or SimulatorFeatures producer is exposed to iOS
(seedCapabilityUrl exists only in the profile and
its tests). Inventing a base API surface was refused;
that producer stays owed on linkpoint-base exposure.

Landed instead the queued SLua/server-limits half of
Android GridCapabilities.kt (read live @fa03eb6d,
with ScriptTarget in Models.kt): GridScriptTarget
(mono/lsl2/luau wire values, fromWireValue with the
lso alias and mono default, fromMonoFlag, SLua wire
override), profile supportsSlua (Boolean/number/
string truthy flags SLuaEnabled/LuauEnabled/
SluaEnabled, advertised ScriptTargets/
SupportedScriptTargets/ScriptLanguages lists),
sluaTargetWireValue precedence (explicit
SLuaTarget/ScriptTargetSLua, advertised luau before
slua, enabled flags, luau default),
supportedScriptTargets, and GridServerLimits
(maxAgentGroups with login fallback,
maxInventoryItemsTransfer, say/shout/whisper ranges
with OpenSimExtras say-range etc. taking precedence
over feature values, meshUploadEnabled with the
MeshRezEnabled fallback). Typed feature inputs
(strings/numbers/lists) join the profile and the
c913 store feed as partial-apply fields, cleared on
logout; a feature value belongs in exactly one typed
dictionary, mirroring Android's single Any? value.
Number-to-int truncates like Kotlin, guarded against
non-finite/out-of-range traps. 6 XCTest.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode;
swift_balance + replica only.
