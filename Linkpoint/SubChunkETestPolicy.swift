// SubChunkETestPolicy.swift — STAGED mirror cycle 449 (iOS leg).
// Android 5959400e1f409846bf418f3b11eb1c38b9743f84 sub-chunk E,
// tests only (+1076/-0, 11 files). Exact assertions extracted from
// the pinned commit patches (android-5959400e-commit.txt, PAT
// STATUS 200 carried from 447/448 fetch of same commit).
// Credited, NOT re-mirrored: A=445 (McpServerAndPolicyTest +155
// already translated to pure policy pins in staged-cycle445),
// B=446 (McpCatalog surface), C=447 (RecentTeleportCodec,
// TeleportHistoryFilter, banner, inventory-link labels, world
// teleport-history tags), D=448 (HUD/mesh/SceneStore/WorldPicker
// policy). This file pins the E scenarios against those policies
// plus the genuinely new E surfaces: outfit/wearables session
// decisions, Prefs legacy migration, Filament .mat scans.
// SessionTest +2 / SocialTest +5 are real-socket: EXCLUDED,
// pending only (see doc). OutfitWearables' FakeSim socket harness
// likewise excluded; its decisions are pinned purely below.
// iOS translation: touch tap (no hover), single-window, safe
// areas, strict lifecycle, Filament on Metal (.mat source scans
// still apply — Filament compiles .mat for Metal), UserDefaults
// instead of SharedPreferences. Honestly UNWIRED where no iOS
// surface exists yet. Apple proof pending, UNVERIFIED-ON-APPLE.

import Foundation

// MARK: - OutfitWearablesAndAttachmentTest (+606) decisions

public enum OutfitWearablesE449 {
    /// WearableType codes pinned by the test: Shape 0, Skin 1,
    /// Undershirt 10, Tattoo 14.
    public static let shapeCode = 0
    public static let skinCode = 1
    public static let undershirtCode = 10
    public static let tattooCode = 14
    /// RezSingleAttachmentFromInv add-to-point bit.
    public static let addToPointBit = 0x80

    /// AgentWearablesUpdate (serial 4: Shape/Skin/Undershirt)
    /// populates wornWearables keyed by type — size 3.
    public static func wornByType(
        _ entries: [(item: UUID, asset: UUID, code: Int)]
    ) -> [Int: UUID] {
        var out: [Int: UUID] = [:]
        for e in entries { out[e.code] = e.item }
        return out
    }

    /// Wear-outfit replace: detach ONLY existing COF attachment
    /// links, by unwrapped target UUID (never the link's own ID);
    /// NO DetachAttachmentIntoInv for COF wearables.
    public static func detachTargets(
        cofAttachments: [(link: UUID, target: UUID)],
        cofWearableLinkIds: [UUID]
    ) -> [UUID] {
        _ = cofWearableLinkIds
        return cofAttachments.map { $0.target }
    }

    /// Outfit attachment link attaches via unwrapped target UUID
    /// with the 0x80 add bit (test: [(newRingTarget, 0x80)]).
    public static func rezAttachment(
        linkTarget: UUID
    ) -> (item: UUID, attachPoint: Int) {
        (linkTarget, addToPointBit)
    }

    /// AgentIsNowWearing on replace: mandatory bodyparts (Shape,
    /// Skin) preserved, replaced clothing (Undershirt) dropped,
    /// outfit Tattoo worn. Result map code -> item.
    public static func wearingAfterReplace(
        current: [Int: UUID], outfit: [Int: UUID]
    ) -> [Int: UUID] {
        var out: [Int: UUID] = [:]
        for code in [shapeCode, skinCode] {
            if let item = current[code] { out[code] = item }
        }
        for (code, item) in outfit { out[code] = item }
        return out
    }

    /// Taking off a linked bodypart is blocked (false); taking
    /// off linked Tattoo routes via AgentIsNowWearing (true),
    /// leaving exactly {Shape, Skin}.
    public static func canTakeOff(code: Int) -> Bool {
        code != shapeCode && code != skinCode
    }

    public static func wearingAfterTakeOff(
        current: [Int: UUID], code: Int
    ) -> [Int: UUID] {
        var out = current
        if canTakeOff(code: code) { out.removeValue(forKey: code) }
        return out
    }

    /// Save-outfit unwraps AT_LINKs: LinkInventoryItem targets
    /// are target IDs, never COF link IDs (no link-to-link).
    public static func saveOutfitLinkTargets(
        cof: [(link: UUID, target: UUID)]
    ) -> [UUID] {
        cof.map { $0.target }
    }

    // Mesh decoder: corrupt triangle (vertex 99) dropped alone,
    // intact (0,1,2) kept unshifted (448 whole-triangle rule).
    public static func validTriangles(
        indices: [Int], vertexCount: Int
    ) -> [Int] {
        var out: [Int] = []
        var i = 0
        while i + 2 < indices.count {
            let t = [indices[i], indices[i + 1], indices[i + 2]]
            if t.allSatisfy({ $0 >= 0 && $0 < vertexCount }) {
                out += t
            }
            i += 3
        }
        return out
    }

    /// U16 normal decode /65535*2-1 then unit-normalize
    /// (test: ~(0.2,0.2,0.8) -> length 1 within 1e-3).
    public static func decodeNormal(
        _ u: (Int, Int, Int)
    ) -> (Float, Float, Float) {
        let raw = (Float(u.0) / 65535 * 2 - 1,
                   Float(u.1) / 65535 * 2 - 1,
                   Float(u.2) / 65535 * 2 - 1)
        let len = sqrt(raw.0 * raw.0 + raw.1 * raw.1 + raw.2 * raw.2)
        if len <= 1e-6 { return (0, 0, 1) }
        return (raw.0 / len, raw.1 / len, raw.2 / len)
    }

    /// Malformed alt_inverse_bind_matrix (3 elements, not 16)
    /// must NOT discard core MeshSkin; altInverseBind is nil.
    public static func skinRetained(
        altElementCounts: [Int]
    ) -> (skin: Bool, alt: Bool) {
        (true, !altElementCounts.isEmpty
            && altElementCounts.allSatisfy { $0 == 16 })
    }

    // HUD pick scenario: zero-scale prim (localId 1) skipped via
    // signed 1e-4 clamp (448), malformed indices (99) and short
    // UVs in the valid prim (localId 2) do not crash; hit is 2.
    public static let hudScenarioHitLocalId: Int64 = 2

    // SceneStore: KillObject root (10) cleans multi-hop
    // descendants (11, animesh grandchild 12): animesh list
    // empty of 12, spatial index 3 -> 0.
    public static func descendants(
        root: Int64, parentOf: [Int64: Int64]
    ) -> Set<Int64> {
        var out: Set<Int64> = [root]
        var grew = true
        while grew {
            grew = false
            for (child, parent) in parentOf
                where out.contains(parent) && !out.contains(child) {
                out.insert(child)
                grew = true
            }
        }
        return out
    }

    // WorldPicker: posed bone-anchored attachment (101, Skull,
    // at z 27.5 above avatar OBB) picks via transformProvider;
    // ignoreLocalId == avatar (100, mouselook) skips own
    // attachments (nil); rigged shirt (102, Chest, raw scale
    // 0.01) picks via posed rigged geometry, scale ignored.
    public static func attachmentPick(
        attachment: Int64, avatar: Int64, ignore: Int64?,
        hasTransform: Bool
    ) -> Int64? {
        if ignore == avatar { return nil }
        return hasTransform ? attachment : nil
    }

    public static let riggedPickIgnoresRawScale = true
}

// MARK: - McpInternetAndBridgeTest (+117): Prefs migration + catalog

public enum McpPrefsE449 {
    public static let legacyLanKey = "mcp_lan_enabled"
    public static let scopeKey = "mcp_access_scope"
    public static let publicUrlKey = "mcp_public_endpoint_url"
    public static let relayUrlKey = "mcp_relay_url"
    public static let urlCap = 512

    /// Legacy mcp_lan_enabled=true with no saved scope -> LAN;
    /// false/absent -> LOOPBACK. A saved valid scope wins;
    /// an unparsable saved scope falls back to the legacy flag.
    public static func migratedScope(
        saved: String?, legacyLan: Bool
    ) -> String {
        let valid = ["LOOPBACK", "LAN", "INTERNET_RELAY",
                     "REMOTE_PUBLIC"]
        if let saved = saved, valid.contains(saved) { return saved }
        return legacyLan ? "LAN" : "LOOPBACK"
    }

    /// Setting scope rewrites the legacy flag: LAN and
    /// REMOTE_PUBLIC -> true; INTERNET_RELAY -> false (test).
    public static func legacyLanFlag(scope: String) -> Bool {
        scope == "LAN" || scope == "REMOTE_PUBLIC"
    }

    /// Endpoint URLs stored trimmed, capped at 512 chars;
    /// read back trimmed (test: padded https/wss URLs).
    public static func storedUrl(_ raw: String) -> String {
        String(raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).prefix(urlCap))
    }

    /// McpCatalog surface pinned by the test (446 credited;
    /// exact names/URIs re-pinned as E assertions).
    public static let requiredTools = [
        "get_app_state", "get_app_diagnostics",
        "list_saved_accounts", "navigate_app", "manage_session",
        "configure_viewer_settings", "capture_viewport_and_scene",
        "run_app_test_suite", "assert_app_state",
        "control_movement", "teleport_history_action",
        "send_social_message", "wear_or_detach_inventory",
    ]
    public static let requiredResources = [
        "linkpoint://app/state", "linkpoint://app/diagnostics",
        "linkpoint://app/render-stats",
    ]
}

// MARK: - McpServerAndPolicyTest (+155) residual

public enum McpServerResidualE449 {
    /// No new policy: 445 already translated all three tests
    /// (allowlisted host 200 / unlisted 403 / 5x401 -> 429 ->
    /// 200 after 65 s; relay/public URL validation + ping/
    /// envelope routing; FULL_APP_TEST floor ASK + audit
    /// redaction + image content block). Residual finding
    /// G-449-1 (test/code redaction-spelling mismatch) was
    /// harmonized by Android ffc5db73 / mirror cycle 451:
    /// emitted and asserted forms are both the canonical
    /// house spelling below. Secret must not leak.
    public static let auditRedactionEmitted = "password=[REDACTED]"
    public static let auditRedactionAssertedByAndroidTest =
        "password=[REDACTED]"
    public static let statusSequence = [200, 403, 401, 401, 401,
                                        401, 401, 429, 200]
    public static let lockoutAdvanceMs = 65_000
}

// MARK: - FilamentAtmosphereMaterialsTest (+52) .mat scans

public enum MatScanE449 {
    /// Fragment-only Filament helpers banned in vertex stage.
    public static let fragmentOnlyHelpers = [
        "getUV0", "getUV1", "getColor", "getWorldPosition",
        "getWorldTangentFrame", "getWorldViewVector",
        "getWorldNormalVector", "getNormalizedViewportCoord",
    ]
    /// GLSL ES reserved keywords banned in both stages
    /// (exact Android regex alternation).
    public static let reservedKeywords = [
        "active", "input", "output", "filter", "common",
        "partition", "resource", "superp", "sample",
        "subroutine", "patch", "fixed", "half", "sizeof",
        "cast", "namespace", "using", "asm", "class", "union",
        "enum", "typedef", "template", "this", "packed",
        "inline", "noinline", "public", "static", "extern",
        "external", "interface", "long", "short", "double",
        "unsigned", "goto", "volatile", "hvec2", "hvec3",
        "hvec4", "dvec2", "dvec3", "dvec4", "fvec2", "fvec3",
        "fvec4",
    ]
    /// Comments stripped before scanning; word-boundary match.
    public static func firstViolation(
        code: String, banned: [String]
    ) -> String? {
        var stripped = ""
        var rest = Substring(code)
        while let start = rest.range(of: "/*") {
            stripped += rest[..<start.lowerBound]
            if let end = rest.range(
                of: "*/", range: start.upperBound ..< rest.endIndex
            ) {
                rest = rest[end.upperBound...]
            } else {
                rest = ""
            }
        }
        stripped += rest
        let lines = stripped.split(separator: "\n").map { line in
            line.range(of: "//").map {
                String(line[..<$0.lowerBound])
            } ?? String(line)
        }
        let body = lines.joined(separator: "\n")
        for word in banned {
            let pattern = "\\b" + word + "\\b"
            if body.range(of: pattern,
                          options: .regularExpression) != nil {
                return word
            }
        }
        return nil
    }

    // weather_precip.mat pins from the same test file delta:
    public static let weatherPrecipFlipUV = false
    public static let weatherPrecipVertexReadsUv0Uv1 = true
    public static let weatherPrecipUsesDropActive = true
}

// MARK: - Remaining E pins (447-credited policy, exact cases)

public enum RemainingPinsE449 {
    // InventoryActionLogicTest (+49): ASSET_LINK 24,
    // ASSET_LINK_FOLDER 25, ASSET_MATERIAL 57; labels "Link" /
    // "Folder link" / "Material" / "Notecard link" (loaded) /
    // "Clothing link" (unloaded, invType 18, flags 14);
    // wearable: clothing link true, notecard link false;
    // primary tap: notecard link -> OPEN_NOTECARD_READER,
    // unloaded texture link -> OPEN_ACTION_SHEET.
    public static let assetLink = 24
    public static let assetLinkFolder = 25
    public static let assetMaterial = 57
    public static let linkLabels = ["Link", "Folder link",
                                    "Material", "Notecard link",
                                    "Clothing link"]
    // TeleportCrystalHeroTest (+47): banner hidden for null and
    // SILENT_LOCAL/INITIATING, shown for FAILED and
    // BANNER_REMOTE; reduced-motion enter/exit = None, else
    // not None; source tags below (447 credited).
    public static let bannerTags = [
        "AnimatedVisibility", "slideInVertically", "fadeOut",
        "LinkpointLogo", "teleport_banner_pyramid_logo",
        "SearchableTeleportHistoryDropdown",
        "teleport_banner_history_toggle",
        "teleport_banner_history_search",
    ]
    // DeclutterUiContractTest (+1): world tools drawer exposes
    // searchable recent teleport history (447 credited tags).
    public static let declutterTags = [
        "world_tools_teleport_history_trigger",
        "world_tools_teleport_history_search",
    ]
    // MobileDailyDriverTest (+17) RecentTeleportCodec case:
    // "Ahern | Hub" (101, 128,128,30, 1000) + nearby dup
    // (128.4,128.2, 2000) + "Sandbox \\ Plaza" (202, 64,192,24,
    // 5000) -> decoded size 2, newest first, Ahern ts 2000.
    // TeleportSessionLifecycleTest (+25) filter case:
    // merge -> [Da Boom, Ahern sky 450, Ahern nearby dup];
    // blank query identity; "ahern" -> 2; "ahern 450" -> sky;
    // "64/96/25" -> Da Boom; "nonexistent" -> empty.
    // Both policies credited to 447; cases pinned in vectors.
    public static let codecDecodedSize = 2
    public static let filterMergedSize = 3
    // SessionTest +2 / SocialTest +5: real-socket, EXCLUDED.
    public static let socketTestsPending = [
        "SessionTest: recentLocations non-empty + "
            + "teleportToHistoryEntry(recent) true",
        "SocialTest: packets CopyOnWriteArrayList capture",
    ]
}
