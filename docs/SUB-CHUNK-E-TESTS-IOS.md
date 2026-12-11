# Sub-chunk E tests — iOS (mirror cycle 449, STAGED)

Android 5959400e1f409846bf418f3b11eb1c38b9743f84, tests only,
11 files +1076/-0. Assertions extracted from pinned patches in
android-5959400e-commit.txt (PAT STATUS 200, carried from
447/448). A=445, B=446, C=447, D=448 credited — not re-mirrored.

- OutfitWearablesAndAttachmentTest +606: AgentWearablesUpdate
  (Shape0/Skin1/Undershirt10, serial 4) -> worn size 3;
  wear-outfit replace detaches only COF attachment unwrapped
  target, no detach for wearables; rez ring target + 0x80;
  AgentIsNowWearing {Shape,Skin,Tattoo14}; bodypart takeoff
  blocked, tattoo takeoff -> {Shape,Skin}; save-outfit unwraps
  links. Mesh: corrupt tri (99) dropped, (0,1,2) kept, U16
  normals unit-normalized, broken alt_inverse_bind (3 elems)
  keeps skin, alt nil. HUD zero-scale + malformed indices ->
  hit localId 2. SceneStore KillObject root cleans multi-hop
  animesh grandchild, spatial 3->0. WorldPicker posed hat
  (101) picks, ignore-own (100) nil, rigged shirt (102,
  scale 0.01) picks. FakeSim socket harness excluded; decisions
  pinned purely.
- McpServerAndPolicyTest +155: residual only — 445 already
  translated all three tests. G-449-1 (test/code redaction
  spelling mismatch) harmonized by Android ffc5db73 / cycle
  451: both forms are canonical `password=[REDACTED]`.
- McpInternetAndBridgeTest +117: legacy mcp_lan_enabled=true
  -> LAN; INTERNET_RELAY clears legacy flag, REMOTE_PUBLIC
  sets it; endpoint URLs trimmed (cap 512 from Prefs patch);
  McpCatalog 13 tools + 3 resources (446 credited, re-pinned).
- FilamentAtmosphereMaterialsTest +52: vertex stage bans 8
  fragment-only helpers; both stages ban 47 GLSL ES reserved
  keywords (comments stripped); weather_precip flipUV=false,
  vertex reads material.uv0/uv1, dropActive both stages.
  Applies on iOS: Filament .mat compiles for Metal.
- InventoryActionLogicTest +49 / TeleportCrystalHeroTest +47 /
  TeleportSessionLifecycleTest +25 / MobileDailyDriverTest +17
  / DeclutterUiContractTest +1: exact cases pinned in vectors;
  policies credited to 447.
- SessionTest +2 + SocialTest +5: real-socket EXCLUDED,
  pending only (recentLocations/teleportToHistoryEntry;
  packet capture). No live sockets run.

Gaps: G-449-1 CLOSED by ffc5db73/cycle 451 (above). G-449-2 socket tests
pending a non-socket seam/OpenSim run at landing. G-449-3 no
wired iOS outfit/session/HUD-pick surface — policy unwired.
G-449-4 .mat scan needs iOS bundle material inventory at
landing. Apple proof pending (no Xcode), UNVERIFIED-ON-APPLE.
Vectors 72/72 PASS; swift_balance ([],0) x2.
