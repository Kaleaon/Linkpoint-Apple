import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(Observation)
    import Observation
#endif
#if canImport(UIKit)
    import UIKit
#endif
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DiagnosticsAndShellTests: XCTestCase {
    // MARK: - ReportRedactor (docs/BUG-REPORTING-IOS.md T9 vectors)

    func testReportRedactorScrubsCredentialsAndHeaders() {
        let dirty = """
        login password=superSecret123&session-id=abc-123
        secure-session-id = 99887766
        config api_key "k-1-secret"
        Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig
        Authorization: Basic dXNlcjpwYXNz
        GET https://grid.example/cap?session_id=deadbeef-0001 HTTP/1.1
        frame #1 token: tok_live_987654
        """
        let clean = ReportRedactor.redact(dirty)
        XCTAssertFalse(clean.contains("superSecret123"))
        XCTAssertFalse(clean.contains("abc-123"))
        XCTAssertFalse(clean.contains("99887766"))
        XCTAssertFalse(clean.contains("k-1-secret"))
        XCTAssertFalse(clean.contains("eyJhbGciOiJIUzI1NiJ9"))
        XCTAssertFalse(clean.contains("dXNlcjpwYXNz"))
        XCTAssertFalse(clean.contains("deadbeef-0001"))
        XCTAssertFalse(clean.contains("tok_live_987654"))
        XCTAssertTrue(clean.contains("REDACTED"))

        let redactedContext = ReportRedactor.redactMap([
            "grid": "agni",
            "avatar": "Test Resident",
            "sessionId": "sensitive-session-uuid",
            "note": "password=myPass123",
        ])
        XCTAssertEqual(redactedContext["grid"], "agni")
        XCTAssertEqual(redactedContext["avatar"], "Test Resident")
        XCTAssertEqual(redactedContext["sessionId"], "REDACTED")
        XCTAssertEqual(redactedContext["note"], "password=REDACTED")
    }

    func testReportRedactorScrubsCapabilityUrlsMfaCookiesCircuitBearerUrlCredsIpsAndQuotedSecrets() {
        let dirty = """
        cap=https://sim.example.invalid:12043/cap/00000000-0000-0000-0000-000000000001?notecard_id=1
        bare /cap/abcdef01-2345-6789-abcd-ef0123456789
        mfa_hash=inert_marker_123 mfa-token: inert_mfa_tok_456
        circuit_code=987654321 circuit code: 11223344
        Cookie: sid=inert_cookie_val; theme=dark
        Set-Cookie: session_id=inert_set_cookie; Path=/; HttpOnly
        token header: Bearer inert_bare_bearer_789
        connect https://inert_user:inert_pass@sim.example.invalid:12043/login
        peer=203.0.113.42 relay=198.51.100.7
        {"password": "inert_first inert_second_leaked", "avatar": "Test Resident"}
        {'secret': 'inert_single_one inert_single_two'}
        config api_key "inert_spaced_one inert_spaced_two"
        fallback password="inert_unclosed_secret
        """
        let clean = ReportRedactor.redact(dirty)

        XCTAssertFalse(clean.contains("00000000-0000-0000-0000-000000000001"))
        XCTAssertFalse(clean.contains("abcdef01-2345-6789-abcd-ef0123456789"))
        XCTAssertTrue(clean.contains("https://sim.example.invalid:12043/cap/REDACTED?notecard_id=1"))
        XCTAssertTrue(clean.contains("bare /cap/REDACTED"))

        XCTAssertFalse(clean.contains("inert_marker_123"))
        XCTAssertFalse(clean.contains("inert_mfa_tok_456"))
        XCTAssertFalse(clean.contains("987654321"))
        XCTAssertFalse(clean.contains("11223344"))
        XCTAssertFalse(clean.contains("inert_cookie_val"))
        XCTAssertFalse(clean.contains("inert_set_cookie"))
        XCTAssertFalse(clean.contains("inert_bare_bearer_789"))
        XCTAssertFalse(clean.contains("inert_user"))
        XCTAssertFalse(clean.contains("inert_pass"))
        XCTAssertTrue(clean.contains("https://REDACTED@sim.example.invalid:12043/login"))
        XCTAssertFalse(clean.contains("203.0.113.42"))
        XCTAssertFalse(clean.contains("198.51.100.7"))

        XCTAssertFalse(clean.contains("inert_first"))
        XCTAssertFalse(clean.contains("inert_second_leaked"))
        XCTAssertTrue(clean.contains(#"{"password": "REDACTED", "avatar": "Test Resident"}"#))
        XCTAssertFalse(clean.contains("inert_single_one"))
        XCTAssertFalse(clean.contains("inert_single_two"))
        XCTAssertTrue(clean.contains("{'secret': 'REDACTED'}"))
        XCTAssertFalse(clean.contains("inert_spaced_one"))
        XCTAssertFalse(clean.contains("inert_spaced_two"))
        XCTAssertTrue(clean.contains(#"config api_key "REDACTED""#))
        XCTAssertFalse(clean.contains("inert_unclosed_secret"))

        // Idempotent double-redaction.
        XCTAssertEqual(ReportRedactor.redact(clean), clean)
    }

    func testReportRedactorPreservesNonSecretsAndRedactsExpandedMapKeys() {
        let safe = """
        grid=agni avatar=Test Resident
        local=127.0.0.1:8080 bind=0.0.0.0
        status=https://sim.example.invalid:12043/status
        version=1.0.0 dotted=1.2.3.4.5
        """
        let clean = ReportRedactor.redact(safe)
        XCTAssertEqual(clean, safe)

        let redactedMap = ReportRedactor.redactMap([
            "grid": "agni",
            "avatar": "Test Resident",
            "region": "Sandbox Cordova",
            "mfaHash": "inert_mfa_hash",
            "sessionCookie": "inert_cookie",
            "circuitCode": "123456",
            "bearerAuth": "inert_bearer",
            "viewerAssetCap": "https://sim.example.invalid:12043/cap/00000000-0000-0000-0000-000000000001",
            "userNotes": "connected to 203.0.113.42 with Bearer inert_tok",
        ])
        XCTAssertEqual(redactedMap["grid"], "agni")
        XCTAssertEqual(redactedMap["avatar"], "Test Resident")
        XCTAssertEqual(redactedMap["region"], "Sandbox Cordova")
        XCTAssertEqual(redactedMap["mfaHash"], "REDACTED")
        XCTAssertEqual(redactedMap["sessionCookie"], "REDACTED")
        XCTAssertEqual(redactedMap["circuitCode"], "REDACTED")
        XCTAssertEqual(redactedMap["bearerAuth"], "REDACTED")
        XCTAssertEqual(redactedMap["viewerAssetCap"], "REDACTED")
        XCTAssertEqual(redactedMap["userNotes"], "connected to REDACTED with Bearer REDACTED")
    }

    // MARK: - MacroScriptStore.sanitize (mirror cycle 151, Android b5d51ec9)

    func testSanitizeCollapsesUnderscoreRuns() {
        // The Android sanitizeFileToken rule: runs of "_" collapse
        // to one, so "a  b" files as "a_b", never "a__b".
        XCTAssertEqual(MacroScriptStore.sanitize("a  b"), "a_b")
        XCTAssertEqual(MacroScriptStore.sanitize("a___b"), "a_b")
        XCTAssertEqual(MacroScriptStore.sanitize("a/b\\c"), "a_b_c")
        XCTAssertEqual(MacroScriptStore.sanitize("a  b  c"), "a_b_c")
        // Survivors unchanged: letters, digits, "-", "_", ".".
        XCTAssertEqual(MacroScriptStore.sanitize("Ab-3_x.y"), "Ab-3_x.y")
        // A leading run collapses to one underscore, not zero.
        XCTAssertEqual(MacroScriptStore.sanitize("  lead"), "_lead")
        // The bug-report file-token path: a report id never gains
        // a doubled underscore from its title.
        XCTAssertEqual(MacroScriptStore.sanitize("crash  report"), "crash_report")
    }

    /// Design D219 (mirror cycle 152): layout display names follow
    /// the canonical JSON short forms — Metro, Pip-Boy, Terminal,
    /// LCARS — and the D186 leftover "Rule & Rail" is "Art Deco".
    /// Keys are stable identifiers and must NOT change; only the
    /// user-facing display names follow the design repo (Android
    /// 8a5f81cc, ThemeAndLayoutTest.layoutDisplayNamesFollowDesignD219CanonicalNames).
    /// "Pip-Boy" is the design repo's 10th layout pack (key pipboy,
    /// "Pip-Boy Wrist Terminal", D159) — it is in NEITHER the Android
    /// nor the iOS 8-pack table, so there is no iOS Pip-Boy rename;
    /// it stays a parity gap, not a silent omission.
    func testLayoutDisplayNamesFollowDesignD219CanonicalNames() {
        XCTAssertEqual(LayoutPacks.lcars.name, "LCARS")
        XCTAssertEqual(LayoutPacks.lcars.key, "lcars")
        XCTAssertEqual(LayoutPacks.ruleRail.name, "Art Deco")
        XCTAssertEqual(LayoutPacks.ruleRail.key, "rule_rail")
        XCTAssertEqual(LayoutPacks.terminal.name, "Terminal")
        XCTAssertEqual(LayoutPacks.metro.name, "Metro")
        // The other four of the original eight packs keep their names; keys unchanged.
        XCTAssertEqual(LayoutPacks.polished.name, "Polished / Glass")
        XCTAssertEqual(LayoutPacks.press.name, "Press")
        XCTAssertEqual(LayoutPacks.orbital.name, "Orbital HUD")
        XCTAssertEqual(LayoutPacks.compact.name, "Compact Dock")
        // No old display name survives anywhere in the table.
        XCTAssertFalse(LayoutPacks.all.map(\.name).contains("Sweep Console"))
        XCTAssertFalse(LayoutPacks.all.map(\.name).contains("Rule & Rail"))
    }

    /// Design D206 (mirror cycle 157): warn/sec2/info lifted together
    /// on 7 palettes so raw warn-on-surf2 reaches >= 4.55:1, and the
    /// D127 aero/solarpunk pri escapes folded in (pri darkened,
    /// onpri white). Values copied programmatically from Android
    /// Palettes.kt @ d8dc1da7 (ThemeAndLayoutTest
    /// .d206WarnOnSurf2LiftAndPriEscapes), never retyped — keys and
    /// palette ids unchanged, values only. onwarn is not expressible
    /// here either: no palette carries an onwarn token (same gap as
    /// Android — PaletteDef has no onwarn token), so the bar is the
    /// raw warn token against surf2, as on Android.
    func testD206WarnOnSurf2LiftAndPriEscapes() {
        let expected: [String: [String: UInt32]] = [
            "aero": ["pri": 0xFF12729F, "onpri": 0xFFFFFFFF],
            "nouveau": ["sec2": 0xFF8C502F, "info": 0xFF8C502F, "warn": 0xFF8C502F],
            "calm": ["sec2": 0xFF506E87, "info": 0xFF506E87, "warn": 0xFF506E87],
            "forest": ["sec2": 0xFFA4B99D, "info": 0xFFA4B99D, "warn": 0xFFA4B99D],
            "rose": ["sec2": 0xFFCDB0B0, "info": 0xFFCDB0B0, "warn": 0xFFCDB0B0],
            "slatec": ["sec2": 0xFF92BCCB, "info": 0xFF92BCCB, "warn": 0xFF92BCCB],
            "slateg": ["sec2": 0xFFACB7C1, "info": 0xFFACB7C1, "warn": 0xFFACB7C1],
            "solarpunk": ["pri": 0xFF1D7B43, "onpri": 0xFFFFFFFF, "sec2": 0xFF90630D, "info": 0xFF90630D, "warn": 0xFF90630D],
        ]
        for (key, tokens) in expected {
            let palette = Palettes.byKey(key)
            XCTAssertEqual(palette.key, key)
            for (token, value) in tokens {
                XCTAssertEqual(palette.tokens[token], value, "D206: \(key) \(token)")
            }
        }

        // D206's own bar: the 7 lifted palettes reach warn-on-surf2 >= 4.55:1.
        for key in ["nouveau", "calm", "forest", "rose", "slatec", "slateg", "solarpunk"] {
            let palette = Palettes.byKey(key)
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(
                    palette.color("warn"), palette.color("surf2")
                ),
                4.55, "D206: \(key) warn vs surf2"
            )
        }

        // D127 pri escapes folded into D206: pri readable on bg, onpri white (pinned above).
        for key in ["aero", "solarpunk"] {
            let palette = Palettes.byKey(key)
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(
                    palette.color("pri"), palette.color("bg")
                ),
                ColorContrast.wcagAAText, "D206: \(key) pri vs bg"
            )
        }
    }

    /// Design D220 (mirror cycle 234, session 746, Android 9e8e10e9):
    /// the 11 D220 palettes land on iOS with token values verbatim
    /// from design palettes.js mkPal (verified token-for-token
    /// against the landed Android Palettes.kt). The two M3 baselines
    /// keep their exact M3 seed primaries DELIBERATELY
    /// (material_design pri 0xFF6750A4, material_design_dark pri
    /// 0xFFD0BCFF) — iOS has no M3-purple leak assert, so no
    /// carve-out is needed here; the values are pinned so a future
    /// clamp change cannot silently move them. Family counts follow
    /// the design FAMILIES table (s500 correction), as extended by
    /// mirror cycle 337: Terminal 16 / Console 12 / Metal 12 /
    /// Daylight 11 (the 10 new packs are pinned by
    /// testCycle337TenNewPalettesAndFourNewPacks).
    func testD220ElevenPalettePresets() {
        let d220: [String: (name: String, light: Bool, pri: UInt32, bg: UInt32)] = [
            "cobalt": ("Linkpoint Cobalt", false, 0xFF38BDF8, 0xFF030712),
            "gold": ("Linkpoint Gold", false, 0xFFD4AF37, 0xFF0A0D14),
            "lcars_tng": ("LCARS — TNG", false, 0xFFFF9900, 0xFF000000),
            "metro_cyan": ("Metro Cyan", false, 0xFF00AEEF, 0xFF000000),
            "metro_zune": ("Metro Zune Orange", false, 0xFFF09609, 0xFF000000),
            "stargate_atlantis": ("Stargate Atlantis", false, 0xFFC7A56A, 0xFF0B1B2E),
            "stargate_sg1": ("Stargate SG-1", false, 0xFFFFC15A, 0xFF04141C),
            "material_design": ("Material Design 3", true, 0xFF6750A4, 0xFFFEF7FF),
            "material_design_dark": ("Material Design 3 Dark", false, 0xFFD0BCFF, 0xFF141218),
            "liquid_glass": ("Liquid Glass", true, 0xFF0E64F3, 0xFFFFFFFF),
            "liquid_glass_dark": ("Liquid Glass Dark", false, 0xFF0091FF, 0xFF000000),
        ]
        XCTAssertEqual(Palettes.all.count, 56)
        for (key, want) in d220 {
            let palette = Palettes.byKey(key)
            XCTAssertEqual(palette.key, key, "D220: \(key) missing")
            XCTAssertEqual(palette.name, want.name, "D220: \(key) name")
            XCTAssertEqual(palette.light, want.light, "D220: \(key) light")
            XCTAssertEqual(palette.tokens.count, 23, "D220: \(key) token count")
            XCTAssertEqual(palette.tokens["pri"], want.pri, "D220: \(key) pri")
            XCTAssertEqual(palette.tokens["bg"], want.bg, "D220: \(key) bg")
        }

        // The metro rename: the old "Metro Cyan" is now Windows Phone
        // Metro, so the newcomer is the only entry with that name.
        XCTAssertEqual(Palettes.byKey("metro").name, "Windows Phone Metro")
        let names = Palettes.all.map(\.name)
        XCTAssertEqual(names.count, Set(names).count, "D220: duplicate display names")

        // Family partition per the design FAMILIES table (s500),
        // as extended by mirror cycle 337 (+10) and cycle 370 (+5).
        var counts: [PaletteFamily: Int] = [:]
        for palette in Palettes.all {
            counts[palette.family, default: 0] += 1
        }
        XCTAssertEqual(counts[.terminalNeon], 17, "D220: Terminal & Neon")
        XCTAssertEqual(counts[.consoleAmber], 13, "D220: Console & Amber")
        XCTAssertEqual(counts[.metalJewel], 13, "D220: Metal & Jewel")
        XCTAssertEqual(counts[.daylight], 13, "D220: Daylight")
        XCTAssertEqual(Palettes.byKey("metro_cyan").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("metro_zune").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("material_design_dark").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("liquid_glass_dark").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("lcars_tng").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("stargate_atlantis").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("stargate_sg1").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("forest").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("royalb").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("slateg").family, .metalJewel)
        XCTAssertEqual(Palettes.byKey("cobalt").family, .metalJewel)
        XCTAssertEqual(Palettes.byKey("gold").family, .metalJewel)

        // Daylight ⟺ light still holds both ways with the 11 in.
        XCTAssertTrue(Palettes.all.filter { $0.family == .daylight }.allSatisfy(\.light))
        XCTAssertTrue(Palettes.all.filter { $0.family != .daylight }.allSatisfy { !$0.light })
    }

    /// Mirror cycle 337 (Android a60b1d1c, release v2.0.0.106):
    /// the 10 new palettes + 4 new layout packs land on iOS with
    /// values verbatim from Palettes.kt / LayoutPacks.kt @ a60b1d1c
    /// (Palettes.swift is generator output, never retyped; the pack
    /// geometry is translated to iOS parameters — Font.Design for
    /// FontFamily, headlineWeight per Android's `typographyFor`).
    /// Combos go 41 × 8 = 328 → 51 × 12 = 612.
    func testCycle337TenNewPalettesAndFourNewPacks() {
        let newPalettes: [String: (name: String, light: Bool, pri: UInt32, bg: UInt32)] = [
            "pipboy_green": ("Pip-Boy 3000 Green", false, 0xFF20FF6B, 0xFF040D06),
            "pipboy_amber": ("Pip-Boy Mojave Amber", false, 0xFFFFB642, 0xFF100A03),
            "pipboy_blue": ("Pip-Boy Vault Blue", false, 0xFF4CE0FF, 0xFF040C14),
            "pipboy_white": ("Pip-Boy Monochrome", false, 0xFFE6F2EB, 0xFF060807),
            "synthwave": ("Synthwave Arcade", false, 0xFFFF4FD8, 0xFF0B0618),
            "cyber_ice": ("Cyber Ice", false, 0xFF5CEEFF, 0xFF050D12),
            "lcars_picard": ("LCARS — Picard", false, 0xFFFF9C59, 0xFF000000),
            "stargate_destiny": ("Stargate Destiny", false, 0xFFE0B46C, 0xFF0A0E14),
            "pipboy_manual": ("Pip-Boy Field Manual", true, 0xFF166B3B, 0xFFF5F2E6),
            "liquid_sky": ("Liquid Sky Daylight", true, 0xFF0E66D4, 0xFFF2F7FC),
        ]
        XCTAssertEqual(Palettes.all.count, 56)
        XCTAssertEqual(LayoutPacks.all.count, 17)
        XCTAssertEqual(Palettes.all.count * LayoutPacks.all.count, 952)
        for (key, want) in newPalettes {
            let palette = Palettes.byKey(key)
            XCTAssertEqual(palette.key, key, "cycle 337: \(key) missing")
            XCTAssertEqual(palette.name, want.name, "cycle 337: \(key) name")
            XCTAssertEqual(palette.light, want.light, "cycle 337: \(key) light")
            XCTAssertEqual(palette.tokens.count, 23, "cycle 337: \(key) token count")
            XCTAssertEqual(palette.tokens["pri"], want.pri, "cycle 337: \(key) pri")
            XCTAssertEqual(palette.tokens["bg"], want.bg, "cycle 337: \(key) bg")
        }
        let keys = Palettes.all.map(\.key)
        XCTAssertEqual(keys.count, Set(keys).count, "cycle 337: duplicate palette keys")
        let names = Palettes.all.map(\.name)
        XCTAssertEqual(names.count, Set(names).count, "cycle 337: duplicate palette names")

        // New palettes land in the right families (Android's
        // PaletteDef.family() @ a60b1d1c: Terminal 16 / Console 12 /
        // Metal 12 / Daylight 11).
        XCTAssertEqual(Palettes.byKey("pipboy_green").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("pipboy_blue").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("pipboy_white").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("synthwave").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("cyber_ice").family, .terminalNeon)
        XCTAssertEqual(Palettes.byKey("pipboy_amber").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("lcars_picard").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("stargate_destiny").family, .consoleAmber)
        XCTAssertEqual(Palettes.byKey("pipboy_manual").family, .daylight)
        XCTAssertEqual(Palettes.byKey("liquid_sky").family, .daylight)

        // The 4 new packs: key / name / chrome / geometry verbatim
        // from LayoutPacks.kt @ a60b1d1c (corners, border, spacing,
        // letter spacing in points; headlineWeight per typographyFor).
        let packs: [(LayoutPack, String, String, NavChrome, CGFloat, CGFloat, CGFloat, CGFloat, Bool, Bool, Font.Design, Font.Design, CGFloat, CGFloat, Font.Weight)] = [
            (LayoutPacks.pipBoy, "pipboy", "Pip-Boy", .pipBoy, 2, 3, 4, 1.5, false, true, .monospaced, .monospaced, 8, 1.3, .bold),
            (LayoutPacks.stargate, "stargate", "Stargate Command", .stargateCommand, 4, 6, 10, 1.25, false, true, .default, .default, 10, 1.4, .bold),
            (LayoutPacks.liquidGlass, "liquid_glass", "Liquid Glass", .liquidGlass, 16, 22, 28, 1, false, false, .default, .default, 12, 0.15, .semibold),
            (LayoutPacks.m3Expressive, "m3_expressive", "Material 3 Expressive", .m3Expressive, 12, 20, 28, 1, false, false, .default, .default, 12, 0.1, .bold),
        ]
        for (pack, key, name, chrome, cs, cm, cl, border, void, upper, display, body, spacing, tracking, weight) in packs {
            XCTAssertEqual(pack.key, key, "cycle 337: \(key) key")
            XCTAssertEqual(pack.name, name, "cycle 337: \(key) name")
            XCTAssertEqual(pack.navChrome, chrome, "cycle 337: \(key) chrome")
            XCTAssertEqual(pack.cornerSmall, cs, "cycle 337: \(key) cornerSmall")
            XCTAssertEqual(pack.cornerMedium, cm, "cycle 337: \(key) cornerMedium")
            XCTAssertEqual(pack.cornerLarge, cl, "cycle 337: \(key) cornerLarge")
            XCTAssertEqual(pack.borderWidth, border, "cycle 337: \(key) borderWidth")
            XCTAssertEqual(pack.useVoidBackground, void, "cycle 337: \(key) void")
            XCTAssertEqual(pack.uppercaseHeaders, upper, "cycle 337: \(key) uppercase")
            XCTAssertEqual(pack.displayDesign, display, "cycle 337: \(key) displayDesign")
            XCTAssertEqual(pack.bodyDesign, body, "cycle 337: \(key) bodyDesign")
            XCTAssertEqual(pack.spacingUnit, spacing, "cycle 337: \(key) spacingUnit")
            XCTAssertEqual(pack.headerLetterSpacing, tracking, accuracy: 0.001, "cycle 337: \(key) tracking")
            XCTAssertEqual(pack.headlineWeight, weight, "cycle 337: \(key) headlineWeight")
            XCTAssertEqual(LayoutPacks.byKey(key).key, key, "cycle 337: \(key) byKey")
        }
        let packKeys = LayoutPacks.all.map(\.key)
        XCTAssertEqual(packKeys.count, Set(packKeys).count, "cycle 337: duplicate pack keys")
        XCTAssertEqual(LayoutPacks.default.key, "polished", "cycle 337: default pack unchanged")
        XCTAssertEqual(Palettes.default.key, "ink", "cycle 337: default palette unchanged")
    }

    // MARK: - DiagnosticsLogBuffer, AutoBugReporter & SHA-256 Fingerprints

    func testDiagnosticsLogBufferRingAndBugReportSchemaV1() throws {
        let buffer = DiagnosticsLogBuffer()
        for i in 1 ... 350 {
            buffer.add("I/test: line \(i)")
        }
        XCTAssertEqual(buffer.size, 300)
        let tail = buffer.tail(200)
        XCTAssertEqual(tail.count, 200)
        XCTAssertEqual(tail.first, "I/test: line 151")
        XCTAssertEqual(tail.last, "I/test: line 350")

        let report = BugReport(
            id: "r-1",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .manual,
            title: "Test report",
            detail: "Details",
            logTail: ["I/app: started"],
            context: ["grid": "agni"]
        )
        let encoded = try JSONEncoder().encode(report)
        let decoded = try JSONDecoder().decode(BugReport.self, from: encoded)
        XCTAssertEqual(decoded.schema, 1)
        XCTAssertEqual(decoded.id, "r-1")
        XCTAssertEqual(decoded.platform, "ios")
        XCTAssertEqual(decoded.kind, .manual)
    }

    func testAutoBugReporterEndpointValidationFingerprintsAndBreadcrumbs() {
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("https://linkpoint-reports.vercel.app/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("HTTPS://linkpoint-reports.vercel.app/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("http://127.0.0.1:8787/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("http://localhost:8787/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("HTTP://LOCALHOST:8787/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("http://[::1]:8787/report"))
        XCTAssertNotNil(DiagnosticsSettings.validatedEndpointURL(from: "https://linkpoint-reports.vercel.app/report"))
        XCTAssertNotNil(DiagnosticsSettings.validatedEndpointURL(from: "http://127.0.0.1:8787/report"))
        XCTAssertNotNil(DiagnosticsSettings.validatedEndpointURL(from: "http://localhost:8787/report"))
        XCTAssertNotNil(DiagnosticsSettings.validatedEndpointURL(from: "http://[::1]:8787/report"))

        let invalidEndpoints = [
            "http://example.com/report",
            "",
            "   ",
            "http://localhost.example.invalid/report",
            "http://127.0.0.1.example.invalid/report",
            "http://localhost@192.168.1.1/report",
            "https://user:pass@linkpoint-reports.vercel.app/report",
            "http://192.168.1.1/report",
            "file:///tmp/report",
            "https:///report",
        ]
        for invalid in invalidEndpoints {
            XCTAssertFalse(AutoBugReporter.isValidEndpoint(invalid), "Expected invalid endpoint to be rejected: \(invalid)")
            XCTAssertNil(DiagnosticsSettings.validatedEndpointURL(from: invalid), "Expected validatedEndpointURL to reject: \(invalid)")
        }

        // Verify SHA-256 first-12-bytes (24 hex chars) matches reference SHA-256("ERROR|NSError|Socket closed").
        let fp = AutoBugReporter.fingerprint(
            kind: .error,
            exceptionClass: "NSError",
            title: "Socket closed",
            detail: "Connection reset by peer"
        )
        XCTAssertEqual(fp.count, 24)
        XCTAssertEqual(fp, "b7364ed65e4af485fe1fe28e")

        // Cycle 176 (Android 98b61e9e): keep synthetic test crashes
        // local — belt-and-braces beside the shouldAutoUpload gate:
        // auto-send OFF while this test constructs the reporter,
        // restored on exit. With the gate landed the init flush
        // cannot fire under the harness; with auto-send off it
        // cannot fire even if the detector regresses.
        let savedAutoSend = DiagnosticsSettings.autoSend
        DiagnosticsSettings.autoSend = false
        defer { DiagnosticsSettings.autoSend = savedAutoSend }
        let reporter = AutoBugReporter(reporter: .shared)
        for i in 1 ... 65 {
            reporter.recordBreadcrumb(category: "test", message: "crumb \(i) token=secret\(i)")
        }
        let crumbs = reporter.breadcrumbs
        XCTAssertEqual(crumbs.count, 60)
        XCTAssertEqual(crumbs.first?.message, "crumb 6 token=REDACTED")
        XCTAssertEqual(crumbs.last?.message, "crumb 65 token=REDACTED")

        // Verify CrashDetectedDialog upload/dismiss entry points accept a non-queued report id cleanly.
        reporter.uploadReportNow(reportId: "non-existent-report-id")
        reporter.dismissCrashPrompt("non-existent-report-id")
        XCTAssertTrue(reporter.reviewedReportIds.contains("non-existent-report-id"))
    }

    func testDiagnosticsReporterFlushRejectsInvalidEndpoints() async {
        let savedOverride = DiagnosticsSettings.endpointOverride
        defer { DiagnosticsSettings.endpointOverride = savedOverride }

        let reportId = DiagnosticsReporter.shared.capture(
            kind: .manual,
            title: "Invalid endpoint flush test",
            detail: "Report must remain queued when endpoint validation fails"
        )
        defer { _ = DiagnosticsStore.delete(id: reportId) }

        let invalidEndpoints = [
            "http://localhost.example.invalid/report",
            "http://127.0.0.1.example.invalid/report",
            "http://localhost@192.168.1.1/report",
            "http://192.168.1.1/report",
            "file:///tmp/report",
            "https:///report",
        ]
        for invalid in invalidEndpoints {
            DiagnosticsSettings.endpointOverride = invalid
            let sent = await DiagnosticsReporter.shared.flush()
            XCTAssertEqual(sent, 0, "Expected flush to send 0 reports for invalid endpoint: \(invalid)")
            XCTAssertTrue(
                DiagnosticsReporter.shared.lastFlushDescription.localizedCaseInsensitiveContains("invalid endpoint"),
                "Expected rejection message in lastFlushDescription for \(invalid), got: \(DiagnosticsReporter.shared.lastFlushDescription)"
            )
            XCTAssertTrue(
                DiagnosticsReporter.shared.pendingReports().contains { $0.id == reportId },
                "Expected report to stay queued for invalid endpoint: \(invalid)"
            )
        }
    }

    func testNoAppContextNeverAutoUploads() {
        // Mirror of Android noAndroidContextNeverAutoUploads
        // (98b61e9e): this test runs under XCTest, so the harness
        // detector must fire and the automatic gate must be closed
        // — with auto-send at its default ON. No live socket: iOS
        // mirror tests never open sockets and no ephemeral port is
        // ever used; the predicate IS the assertion (D176.4).
        // Explicit flush (flushBugReports / uploadPendingReports)
        // is not gated by shouldAutoUpload — that is structural,
        // see vectors R59i.
        XCTAssertTrue(AutoBugReporter.isTestHarness)
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload())
    }

    func testReportRedactorExpandedPatternsAndLoopbackExemption() {
        let dirty = """
        Bare Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig
        Contact alice.resident+test@example.com for account issues
        Login https://alice:hunter2@grid.example.com/login
        Cap https://sim10234.agni.lindenlab.com:12043/cap/a1b2c3d4-e5f6-7890-abcd-ef1234567890
        LocalCap http://127.0.0.1:9000/CAPS/deadbeef-1234-5678-90ab-cdef01234567/
        PublicIP 198.51.100.42 and 203.0.113.10:13000 and 10.0.0.5
        Loopback http://127.0.0.1:9000/login and 127.12.34.56
        Release v2.0.0.106
        mfa_hash=hash_998877 mfa_token=654321 bearer=tok_inline_42 cookie=sid_xyz987 circuit_code=424242
        """
        let clean = ReportRedactor.redact(dirty)

        // Secrets must be stripped.
        XCTAssertFalse(clean.contains("eyJhbGciOiJIUzI1NiJ9"))
        XCTAssertFalse(clean.contains("alice.resident+test@example.com"))
        XCTAssertFalse(clean.contains("alice:hunter2"))
        XCTAssertFalse(clean.contains("a1b2c3d4-e5f6-7890-abcd-ef1234567890"))
        XCTAssertFalse(clean.contains("deadbeef-1234-5678-90ab-cdef01234567"))
        XCTAssertFalse(clean.contains("198.51.100.42"))
        XCTAssertFalse(clean.contains("203.0.113.10"))
        XCTAssertFalse(clean.contains("10.0.0.5"))
        XCTAssertFalse(clean.contains("hash_998877"))
        XCTAssertFalse(clean.contains("654321"))
        XCTAssertFalse(clean.contains("tok_inline_42"))
        XCTAssertFalse(clean.contains("sid_xyz987"))
        XCTAssertFalse(clean.contains("424242"))

        // Structure and loopback addresses must be preserved.
        XCTAssertTrue(clean.contains("Bare Bearer REDACTED"))
        XCTAssertTrue(clean.contains("https://REDACTED@grid.example.com/login"))
        XCTAssertTrue(clean.contains("https://sim10234.agni.lindenlab.com:12043/cap/REDACTED"))
        XCTAssertTrue(clean.contains("http://127.0.0.1:9000/CAPS/REDACTED"))
        XCTAssertTrue(clean.contains("http://127.0.0.1:9000/login"))
        XCTAssertTrue(clean.contains("127.12.34.56"))
        XCTAssertTrue(clean.contains("v2.0.0.106"))
        XCTAssertTrue(clean.contains("mfa_hash=REDACTED"))
        XCTAssertTrue(clean.contains("mfa_token=REDACTED"))
        XCTAssertTrue(clean.contains("bearer=REDACTED"))
        XCTAssertTrue(clean.contains("cookie=REDACTED"))
        XCTAssertTrue(clean.contains("circuit_code=REDACTED"))

        // Re-redacting already-redacted output must be idempotent.
        XCTAssertEqual(ReportRedactor.redact(clean), clean)

        // Context map key redaction for all new secret key classes.
        let redactedMap = ReportRedactor.redactMap([
            "grid": "agni",
            "mfa_hash": "secret-mfa-hash",
            "mfaToken": "123456",
            "bearer": "bare-secret",
            "cookie": "session=abc",
            "circuit_code": "999888",
            "circuitCode": "777666",
        ])
        XCTAssertEqual(redactedMap["grid"], "agni")
        XCTAssertEqual(redactedMap["mfa_hash"], "REDACTED")
        XCTAssertEqual(redactedMap["mfaToken"], "REDACTED")
        XCTAssertEqual(redactedMap["bearer"], "REDACTED")
        XCTAssertEqual(redactedMap["cookie"], "REDACTED")
        XCTAssertEqual(redactedMap["circuit_code"], "REDACTED")
        XCTAssertEqual(redactedMap["circuitCode"], "REDACTED")
    }

    func testDiagnosticsStorePruneEnforcesCapOldestFirstAndPreservesCrashIdFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-prune-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let total = AutoBugReporter.maxStoredReports + 5
        for i in 1 ... total {
            let fileURL = tempDir.appendingPathComponent("1700000000000-ios-\(i)-abc.json")
            try "{\"id\":\"\(i)\"}".write(to: fileURL, atomically: true, encoding: .utf8)
        }
        let crashIdURL = tempDir.appendingPathComponent(DiagnosticsStore.unacknowledgedCrashIdFileName)
        try "1700000000000-ios-\(total)-abc".write(to: crashIdURL, atomically: true, encoding: .utf8)

        let deleted = DiagnosticsStore.prune(maxCount: AutoBugReporter.maxStoredReports, in: tempDir)
        XCTAssertEqual(deleted, 5)

        let remaining = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        let remainingJson = remaining
            .filter { $0.hasSuffix(".json") }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        XCTAssertEqual(remainingJson.count, AutoBugReporter.maxStoredReports)
        XCTAssertEqual(remainingJson.first, "1700000000000-ios-6-abc.json")
        XCTAssertEqual(remainingJson.last, "1700000000000-ios-\(total)-abc.json")
        XCTAssertTrue(remaining.contains(DiagnosticsStore.unacknowledgedCrashIdFileName))
        XCTAssertEqual(
            try String(contentsOf: crashIdURL, encoding: .utf8),
            "1700000000000-ios-\(total)-abc"
        )
    }

    func testShouldAutoUploadRequiresValidEndpointAndAuthKey() {
        let validEndpoint = "https://linkpoint-reports.example.workers.dev/report"
        let validKey = "lp_test_collector_key"

        // All requirements satisfied -> allowed.
        XCTAssertTrue(AutoBugReporter.shouldAutoUpload(
            isTestHarness: false, autoUploadEnabled: true,
            endpoint: validEndpoint, authKey: validKey
        ))
        XCTAssertTrue(DiagnosticsSettings.isCollectorConfigured(
            endpoint: validEndpoint, authKey: validKey
        ))

        // Missing or whitespace-only auth key -> blocked.
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload(
            isTestHarness: false, autoUploadEnabled: true,
            endpoint: validEndpoint, authKey: ""
        ))
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload(
            isTestHarness: false, autoUploadEnabled: true,
            endpoint: validEndpoint, authKey: "   "
        ))
        XCTAssertFalse(DiagnosticsSettings.isCollectorConfigured(
            endpoint: validEndpoint, authKey: ""
        ))

        // Missing or invalid endpoint -> blocked.
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload(
            isTestHarness: false, autoUploadEnabled: true,
            endpoint: "", authKey: validKey
        ))
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload(
            isTestHarness: false, autoUploadEnabled: true,
            endpoint: "http://example.com/report", authKey: validKey
        ))
        XCTAssertFalse(DiagnosticsSettings.isCollectorConfigured(
            endpoint: "", authKey: validKey
        ))

        // Auto-send disabled or test harness -> blocked even when endpoint + key exist.
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload(
            isTestHarness: false, autoUploadEnabled: false,
            endpoint: validEndpoint, authKey: validKey
        ))
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload(
            isTestHarness: true, autoUploadEnabled: true,
            endpoint: validEndpoint, authKey: validKey
        ))
    }

    func testValidatedEndpointURLRejectsPrivateHttpsLiteralsAndReleaseLoopback() {
        let privateHttpsEndpoints = [
            "https://192.168.1.1/ingest",
            "https://169.254.169.254/ingest",
            "https://10.0.0.1/ingest",
            "https://172.16.0.1/ingest",
            "https://100.64.0.1/ingest",
            "https://[fd00::1]/ingest",
            "https://[fe80::1]/ingest",
            "https://[::ffff:192.168.1.1]/ingest",
            "https://127.0.0.2/ingest",
        ]
        for endpoint in privateHttpsEndpoints {
            XCTAssertNil(
                DiagnosticsSettings.validatedEndpointURL(from: endpoint),
                "Expected validatedEndpointURL to reject non-public HTTPS literal: \(endpoint)"
            )
            XCTAssertFalse(
                AutoBugReporter.isValidEndpoint(endpoint),
                "Expected isValidEndpoint to reject non-public HTTPS literal: \(endpoint)"
            )
        }

        // Loopback targets are allowed only when allowLoopback is enabled (DEBUG builds).
        let loopbackEndpoints = [
            "http://127.0.0.1:8787/report",
            "http://localhost:8787/report",
            "http://[::1]:8787/report",
            "https://127.0.0.1:8787/report",
        ]
        for endpoint in loopbackEndpoints {
            XCTAssertNotNil(
                DiagnosticsSettings.validatedEndpointURL(from: endpoint, allowLoopback: true),
                "Expected loopback endpoint to be accepted when allowLoopback is true: \(endpoint)"
            )
            XCTAssertNil(
                DiagnosticsSettings.validatedEndpointURL(from: endpoint, allowLoopback: false),
                "Expected loopback endpoint to be rejected when allowLoopback is false: \(endpoint)"
            )
        }

        // Public HTTPS collector remains accepted under release-strict validation.
        XCTAssertNotNil(
            DiagnosticsSettings.validatedEndpointURL(
                from: "https://linkpoint-reports.vercel.app/report",
                allowLoopback: false
            )
        )
    }

    func testUploadRequestScopesBearerAuthToDefaultCollectorOrigin() throws {
        let defaultEndpoint = "https://collector.example.com/ingest"
        let authKey = "lp_secret_collector_key"
        let body = Data("{\"id\":\"r-1\"}".utf8)

        // Exact origin match (including case normalization and explicit default HTTPS port 443) attaches Bearer auth.
        let matchingURL = try XCTUnwrap(URL(string: "https://COLLECTOR.EXAMPLE.COM:443/v2/ingest"))
        XCTAssertTrue(
            DiagnosticsSettings.matchesDefaultCollectorOrigin(matchingURL, defaultEndpoint: defaultEndpoint)
        )
        let matchingRequest = DiagnosticsReporter.makeUploadRequest(
            url: matchingURL,
            body: body,
            defaultEndpoint: defaultEndpoint,
            authKey: authKey
        )
        XCTAssertEqual(matchingRequest.value(forHTTPHeaderField: "Authorization"), "Bearer \(authKey)")
        XCTAssertEqual(matchingRequest.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(matchingRequest.httpMethod, "POST")

        // Different host, different port, loopback override, or empty defaultEndpoint must omit Authorization.
        let mismatchedTargets = [
            "https://attacker.example.com/ingest",
            "https://collector.example.com:8443/ingest",
            "http://127.0.0.1:8787/ingest",
            "http://localhost:8787/ingest",
        ]
        for rawTarget in mismatchedTargets {
            let targetURL = try XCTUnwrap(URL(string: rawTarget))
            XCTAssertFalse(
                DiagnosticsSettings.matchesDefaultCollectorOrigin(targetURL, defaultEndpoint: defaultEndpoint),
                "Expected origin mismatch for \(rawTarget)"
            )
            let request = DiagnosticsReporter.makeUploadRequest(
                url: targetURL,
                body: body,
                defaultEndpoint: defaultEndpoint,
                authKey: authKey
            )
            XCTAssertNil(
                request.value(forHTTPHeaderField: "Authorization"),
                "Expected Authorization header to be omitted for non-default origin: \(rawTarget)"
            )
        }

        // Empty defaultEndpoint must never attach Authorization.
        XCTAssertFalse(
            DiagnosticsSettings.matchesDefaultCollectorOrigin(matchingURL, defaultEndpoint: "")
        )
        let emptyDefaultRequest = DiagnosticsReporter.makeUploadRequest(
            url: matchingURL,
            body: body,
            defaultEndpoint: "",
            authKey: authKey
        )
        XCTAssertNil(emptyDefaultRequest.value(forHTTPHeaderField: "Authorization"))
    }

    func testDiagnosticsRedirectBlockingDelegateBlocksRedirects() throws {
        let delegate = DiagnosticsRedirectBlockingDelegate()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let originURL = try XCTUnwrap(URL(string: "https://collector.example.com/ingest"))
        let redirectURL = try XCTUnwrap(URL(string: "https://attacker.example.com/steal"))
        var redirectedRequest = URLRequest(url: redirectURL)
        redirectedRequest.httpMethod = "POST"
        redirectedRequest.setValue("Bearer lp_secret_collector_key", forHTTPHeaderField: "Authorization")

        let task = session.dataTask(with: originURL)
        defer { task.cancel() }

        for statusCode in [301, 302, 303, 307, 308] {
            let response = try XCTUnwrap(HTTPURLResponse(
                url: originURL,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": redirectURL.absoluteString]
            ))
            var resolvedRequest: URLRequest? = redirectedRequest
            var callbackInvoked = false
            delegate.urlSession(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: redirectedRequest
            ) { nextRequest in
                callbackInvoked = true
                resolvedRequest = nextRequest
            }
            XCTAssertTrue(callbackInvoked, "Expected redirect callback to be invoked for HTTP \(statusCode)")
            XCTAssertNil(resolvedRequest, "Expected HTTP \(statusCode) redirect to be blocked")
        }
    }

    // MARK: - TeleportSession & AccessibilityRemap

    func testTeleportSessionEpochGuardAndDisconnectedRetry() {
        let store = TeleportSessionStore()
        let first = store.startTeleportSession(destination: "Ahern (128, 128, 30)")
        XCTAssertEqual(first.attemptId, 1)
        XCTAssertEqual(first.phase, .initiating)

        let second = store.startTeleportSession(destination: "Welcome Hub (100, 200, 35)")
        XCTAssertEqual(second.attemptId, 2)

        // Stale failure from attempt 1 must not clobber attempt 2.
        store.failTeleportSession(reason: "Stale timeout", attemptId: first.attemptId)
        XCTAssertEqual(store.session?.phase, .initiating)
        XCTAssertEqual(store.session?.attemptId, second.attemptId)

        // Matching attempt failure transitions to .failed; disconnected retry fails synchronously.
        store.failTeleportSession(reason: "Region offline", attemptId: second.attemptId)
        XCTAssertEqual(store.session?.phase, .failed)

        var launched = false
        store.retryTeleport(isConnected: false) { _, _ in launched = true }
        XCTAssertFalse(launched)
        XCTAssertEqual(store.session?.phase, .failed)
    }

    func testTeleportSessionTypedTargetsRetryAndCoreSync() {
        let store = TeleportSessionStore()

        // 1. Landmark target is preserved across progress, core sync, failure, and retry.
        let landmarkTarget = TeleportTarget.landmark(
            id: "11111111-2222-3333-4444-555555555555",
            name: "Sandbox Plaza"
        )
        let started = store.startTeleportSession(target: landmarkTarget)
        XCTAssertEqual(started.destination, "Sandbox Plaza")
        XCTAssertEqual(started.target, landmarkTarget)

        // Core refresh with no target retains the stored landmark UUID.
        let coreFailure = TeleportSessionState(
            active: true,
            destination: "Sandbox Plaza",
            regionName: "Sandbox",
            phase: .failed,
            stepPercent: 40,
            statusText: "Teleport failed: Region busy",
            error: "Region busy",
            attemptId: 0
        )
        let synced = store.syncFromCore(coreFailure)
        XCTAssertEqual(synced?.phase, .failed)
        XCTAssertEqual(synced?.error, "Region busy")
        XCTAssertEqual(synced?.regionName, "Sandbox")
        XCTAssertEqual(synced?.target, landmarkTarget)

        // Disconnected retry fails synchronously with deterministic message and keeps target.
        var disconnectedLaunched = false
        store.retryTeleport(isConnected: false) { _, _ in disconnectedLaunched = true }
        XCTAssertFalse(disconnectedLaunched)
        XCTAssertEqual(store.session?.phase, .failed)
        XCTAssertEqual(store.session?.error, "Not connected to Second Life")
        XCTAssertEqual(store.session?.target, landmarkTarget)

        // Connected retry dispatches the exact landmark target with a fresh attempt id.
        var retriedTarget: TeleportTarget?
        var retriedAttempt: Int64 = 0
        store.retryTeleport(isConnected: true) { target, attempt in
            retriedTarget = target
            retriedAttempt = attempt
        }
        XCTAssertEqual(retriedTarget, landmarkTarget)
        XCTAssertGreaterThan(retriedAttempt, started.attemptId)
        XCTAssertEqual(store.session?.phase, .initiating)
        XCTAssertEqual(store.session?.target, landmarkTarget)

        // 2. SLurl target dispatches region and coordinates on retry.
        let slurl = SlurlDestination(region: "Ahern", x: 128, y: 64, z: 30)
        let slurlTarget = TeleportTarget.slurl(slurl)
        _ = store.startTeleportSession(target: slurlTarget)
        store.failTeleportSession(reason: "Timeout")
        retriedTarget = nil
        store.retryTeleport(isConnected: true) { target, _ in retriedTarget = target }
        XCTAssertEqual(retriedTarget, slurlTarget)
        XCTAssertEqual(store.session?.destination, "Ahern (128, 64, 30)")

        // 3. Home target dispatches .home on retry and clears on nil core sync.
        _ = store.startTeleportSession(target: .home)
        store.failTeleportSession(reason: "Offline")
        retriedTarget = nil
        store.retryTeleport(isConnected: true) { target, _ in retriedTarget = target }
        XCTAssertEqual(retriedTarget, .home)
        XCTAssertNil(store.syncFromCore(nil))
        XCTAssertNil(store.session)
    }

    func testAccessibilityRemapConflictDetection() {
        let forward = AccessibilityRemapAction.avatarActions[0]
        let backward = AccessibilityRemapAction.avatarActions[1]
        let table = AccessibilityRemapTable.default
            .withKey("KeyW", for: forward)
            .withKey("KeyW", for: backward)
        XCTAssertTrue(table.hasConflict)
        XCTAssertEqual(table.conflicts().first?.key, "KeyW")
    }

    // MARK: - WorldInputConfig & WorldInputController (Mirror Cycle 78)

    func testWorldInputConfigRoundTripConflictAndTraversalGuard() {
        let base = WorldInputConfig.default
        XCTAssertEqual(WorldInputConfig.parse(base.serialize()), base)
        XCTAssertEqual(WorldInputConfig.parse(nil), base)

        // Shift+Tab is the traversal chord and must never be bindable (trap T13).
        let shiftTab = WorldKeyChord(key: .tab, shift: true)
        XCTAssertTrue(shiftTab.isTraversalChord)
        let refused = base.withKeyBinding(action: .openQuickMenu, chord: shiftTab)
        XCTAssertEqual(refused, base)

        // Bare Tab CAN be bound deliberately; conflict replacement removes prior owner.
        let bareTab = WorldKeyChord(key: .tab)
        let tabBound = base.withKeyBinding(action: .openQuickMenu, chord: bareTab)
        XCTAssertEqual(tabBound.keyBindings[.openQuickMenu]?.first, bareTab)
        XCTAssertEqual(WorldInputConfig.parse(tabBound.serialize()), tabBound)

        let wChord = WorldKeyChord(key: .w)
        XCTAssertEqual(base.findKeyConflict(action: .jumpFlyUp, chord: wChord), .moveForward)
        let replaced = base.withKeyBinding(action: .jumpFlyUp, chord: wChord, replaceConflict: true)
        XCTAssertFalse(replaced.keyBindings[.moveForward]?.contains(wChord) ?? true)
        XCTAssertEqual(replaced.keyBindings[.jumpFlyUp]?.first, wChord)

        // Deadzone + quadratic smoothing.
        XCTAssertEqual(WorldInputConfig.shapeAxis(0.10, deadzone: 0.15), 0)
        XCTAssertEqual(WorldInputConfig.shapeAxis(-0.15, deadzone: 0.15), 0)
        XCTAssertEqual(WorldInputConfig.shapeAxis(1.0, deadzone: 0.15), 1.0, accuracy: 0.0001)
        XCTAssertEqual(WorldInputConfig.shapeAxis(-1.0, deadzone: 0.15), -1.0, accuracy: 0.0001)
        let mid = WorldInputConfig.shapeAxis(0.575, deadzone: 0.15) // normalized 0.5 -> 0.25
        XCTAssertEqual(mid, 0.25, accuracy: 0.001)
    }

    func testWorldInputControllerFocusGatesExactChordsAndCapture() {
        let controller = WorldInputController()
        // iOS defaults viewportFocused to false (D78.7 / trap T7).
        XCTAssertFalse(controller.viewportFocused)

        controller.worldActive = true
        // Without viewportFocused, keyboard is NOT consumed, but gamepad bypasses viewportFocused (trap T8).
        XCTAssertFalse(controller.dispatchKeyDirect(.w, down: true))
        XCTAssertEqual(controller.axes.moveForward, 0)

        var firedActions: [WorldAction] = []
        controller.onAction = { firedActions.append($0) }
        XCTAssertTrue(controller.dispatchGamepadButton(.buttonY, down: true))
        XCTAssertTrue(controller.dispatchGamepadButton(.buttonY, down: false))
        XCTAssertEqual(firedActions, [.toggleFly])

        // Gaining viewport focus unlocks exact-chord keyboard input.
        controller.viewportFocused = true
        XCTAssertTrue(controller.dispatchKeyDirect(.a, down: true))
        XCTAssertEqual(controller.axes.turnYaw, 1)
        XCTAssertEqual(controller.axes.moveStrafe, 0)
        XCTAssertTrue(controller.dispatchKeyDirect(.a, down: false))

        XCTAssertTrue(controller.dispatchKeyDirect(.a, down: true, shift: true))
        XCTAssertEqual(controller.axes.moveStrafe, 1)
        XCTAssertEqual(controller.axes.turnYaw, 0)

        // Opening an overlay or focusing text input clears held axes immediately (D78.5).
        controller.overlayOpen = true
        XCTAssertEqual(controller.axes.moveStrafe, 0)
        controller.overlayOpen = false

        // Even when bare Tab is bound, Shift+Tab passes through unconsumed so focus can leave the viewport.
        controller.updateConfig(
            controller.config.withKeyBinding(action: .openQuickMenu, chord: WorldKeyChord(key: .tab))
        )
        XCTAssertFalse(controller.dispatchKeyDirect(.tab, down: true, shift: true))
        XCTAssertTrue(controller.dispatchKeyDirect(.tab, down: true))
        XCTAssertEqual(firedActions.last, .openQuickMenu)

        // Rebind capture: Escape cancels capture, non-exempt chord is captured.
        var cancelled = false
        var captured: WorldCapturedInput?
        controller.captureListener = { captured = $0 }
        controller.captureCancelListener = { cancelled = true }
        XCTAssertTrue(controller.dispatchKeyDirect(.escape, down: true))
        XCTAssertTrue(cancelled)
        XCTAssertNil(captured)

        controller.captureListener = { captured = $0 }
        XCTAssertTrue(controller.dispatchKeyDirect(.g, down: true, ctrl: true))
        XCTAssertEqual(captured, .keyboard(WorldKeyChord(key: .g, ctrl: true)))
    }

    func testWorldInputConfigHoldToggleRoundTripAndLegacyMigration() {
        let base = WorldInputConfig.default
        XCTAssertEqual(base.holdToggleMode(for: .moveForward), .hold)
        XCTAssertTrue(WorldAction.moveForward.supportsHoldToggle)
        XCTAssertTrue(WorldAction.moveBackward.supportsHoldToggle)
        XCTAssertTrue(WorldAction.jumpFlyUp.supportsHoldToggle)
        XCTAssertTrue(WorldAction.crouchFlyDown.supportsHoldToggle)
        XCTAssertFalse(WorldAction.turnLeft.supportsHoldToggle)

        // Setting toggle on a toggleable action stores only diffs; non-toggleable actions stay .hold.
        let toggled = base
            .withHoldToggle(.toggle, for: .moveForward)
            .withHoldToggle(.toggle, for: .jumpFlyUp)
            .withHoldToggle(.toggle, for: .turnLeft)
        XCTAssertEqual(toggled.holdToggleMode(for: .moveForward), .toggle)
        XCTAssertEqual(toggled.holdToggleMode(for: .jumpFlyUp), .toggle)
        XCTAssertEqual(toggled.holdToggleMode(for: .turnLeft), .hold)
        XCTAssertEqual(toggled.holdToggleModes.count, 2)

        // Setting back to .hold removes the diff entry.
        let reverted = toggled.withHoldToggle(.hold, for: .jumpFlyUp)
        XCTAssertEqual(reverted.holdToggleMode(for: .jumpFlyUp), .hold)
        XCTAssertEqual(reverted.holdToggleModes, [.moveForward: .toggle])

        // Serialize + parse round-trip preserves v=1 format and hold/toggle diffs.
        let serialized = toggled.serialize()
        XCTAssertTrue(serialized.hasPrefix("v=1\n"))
        XCTAssertTrue(serialized.contains("ht.MOVE_FORWARD=toggle"))
        XCTAssertTrue(serialized.contains("ht.JUMP_FLY_UP=toggle"))
        let reparsed = WorldInputConfig.parse(serialized)
        XCTAssertEqual(reparsed, toggled)

        // Fail-safe parse ignores invalid actions, non-toggleable actions, and unknown values.
        let noisy = serialized + "\nht.TURN_LEFT=toggle\nht.UNKNOWN_ACTION=toggle\nht.MOVE_BACKWARD=bogus\n"
        let parsedNoisy = WorldInputConfig.parse(noisy)
        XCTAssertEqual(parsedNoisy.holdToggleModes, toggled.holdToggleModes)

        // Legacy AccessibilityRemapTable migration maps Avatar-mode labels and preserves existing entries.
        let legacy = AccessibilityRemapTable(
            keyboard: ["Advance forward": "KeyI"],
            holdToggle: [
                "Advance forward": "toggle",
                "Advance back": "toggle",
                "Fly up": "toggle",
                "Fly down": "hold",
                "Unknown verb": "toggle",
            ]
        )
        let migrated = base.mergingLegacyHoldToggle(legacy)
        XCTAssertEqual(migrated.holdToggleMode(for: .moveForward), .toggle)
        XCTAssertEqual(migrated.holdToggleMode(for: .moveBackward), .toggle)
        XCTAssertEqual(migrated.holdToggleMode(for: .jumpFlyUp), .toggle)
        XCTAssertEqual(migrated.holdToggleMode(for: .crouchFlyDown), .hold)
    }

    func testWorldInputControllerHoldToggleLatchingKeyboardAndGamepad() {
        let toggleConfig = WorldInputConfig.default
            .withHoldToggle(.toggle, for: .moveForward)
            .withHoldToggle(.toggle, for: .jumpFlyUp)
        let controller = WorldInputController(initialConfig: toggleConfig)
        controller.worldActive = true
        controller.viewportFocused = true

        // First press latches forward movement; key repeats and key-up keep it latched.
        XCTAssertTrue(controller.dispatchKeyDirect(.w, down: true))
        XCTAssertEqual(controller.axes.moveForward, 1)
        XCTAssertTrue(controller.isActionLatched(.moveForward))

        XCTAssertTrue(
            controller.handleKeyEvent(
                key: .w,
                action: .down,
                repeatCount: 1,
                shift: false,
                ctrl: false,
                alt: false,
                isGamepad: false
            )
        )
        XCTAssertEqual(controller.axes.moveForward, 1)
        XCTAssertTrue(controller.isActionLatched(.moveForward))

        XCTAssertTrue(controller.dispatchKeyDirect(.w, down: false))
        XCTAssertEqual(controller.axes.moveForward, 1)
        XCTAssertTrue(controller.isActionLatched(.moveForward))

        // Second press unlatches forward movement.
        XCTAssertTrue(controller.dispatchKeyDirect(.w, down: true))
        XCTAssertEqual(controller.axes.moveForward, 0)
        XCTAssertFalse(controller.isActionLatched(.moveForward))
        XCTAssertTrue(controller.dispatchKeyDirect(.w, down: false))

        // Gamepad button (.dpadUp -> .moveForward) also latches and unlatches.
        XCTAssertTrue(controller.dispatchGamepadButton(.dpadUp, down: true))
        XCTAssertTrue(controller.dispatchGamepadButton(.dpadUp, down: false))
        XCTAssertEqual(controller.axes.moveForward, 1)
        XCTAssertTrue(controller.isActionLatched(.moveForward))

        // Opening an overlay clears the latch immediately.
        controller.overlayOpen = true
        XCTAssertEqual(controller.axes.moveForward, 0)
        XCTAssertFalse(controller.isActionLatched(.moveForward))
        controller.overlayOpen = false

        // Losing viewport focus also clears a keyboard latch immediately.
        XCTAssertTrue(controller.dispatchKeyDirect(.e, down: true))
        XCTAssertTrue(controller.dispatchKeyDirect(.e, down: false))
        XCTAssertEqual(controller.axes.moveUp, 1)
        XCTAssertTrue(controller.isActionLatched(.jumpFlyUp))

        controller.viewportFocused = false
        XCTAssertEqual(controller.axes.moveUp, 0)
        XCTAssertFalse(controller.isActionLatched(.jumpFlyUp))
    }

    // MARK: - GroupChat, PendingOffers & GroupIcs (Mirror Cycle 82)

    func testGroupChatMergeOffersAndIcsGeneration() {
        let g1 = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let g2 = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let nId = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!

        let notice = GroupNoticeRow(
            id: nId,
            groupId: g2,
            groupName: "Builders Guild",
            fromName: "Alice Resident",
            subject: "Live DJ Party 2026-12-15 20:30 SLT",
            body: "Join us at secondlife://Welcome%20Hub/128/128/25 for a very long description line that exceeds seventy-five octets to exercise RFC 5545 folding!",
            timestampMs: 1_700_000_000_000,
            hasAttachment: true,
            attachmentAssetType: 3,
            attachmentName: "Party Landmark",
            attachmentState: .available
        )

        let merged = mergeGroupConversations(
            memberships: [GroupMembership(id: g1, name: "Alpha Group", acceptNotices: true)],
            activeSessionIds: [],
            chatSessionIds: [],
            notices: [notice]
        )
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0], GroupConversationRow(id: g1, name: "Alpha Group", isMember: true))
        XCTAssertEqual(merged[1], GroupConversationRow(id: g2, name: "Builders Guild", isMember: false))

        let paidInvite = PendingOfferRow.groupInvite(
            id: nId, fromId: g1, fromName: "Bob", text: "Join!", fee: 50,
            roleId: g2, transactionId: nil, offline: false
        )
        XCTAssertEqual(paidInvite.acceptLabel, "Pay L$50 & Join")
        XCTAssertNil(paidInvite.blockableSenderId)

        XCTAssertTrue(GroupIcs.looksLikeEventNotice(subject: notice.subject, body: notice.body))
        let event = GroupIcs.event(for: notice, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(event.location, "secondlife://Welcome%20Hub/128/128/25")
        let ics = GroupIcs.build(event)
        XCTAssertNotNil(ics)
        XCTAssertTrue(ics?.contains("BEGIN:VCALENDAR\r\n") == true)
        XCTAssertTrue(ics?.contains("TRIGGER:-PT15M\r\n") == true)
        for line in (ics ?? "").components(separatedBy: "\r\n") where !line.isEmpty {
            XCTAssertLessThanOrEqual(line.utf8.count, 75)
        }
        XCTAssertEqual(GroupIcs.fileName(summary: "Live DJ Party!"), "Live-DJ-Party.ics")
    }

    // MARK: - Inventory Mutations & NotecardParser (Mirror Cycle 83)

    func testInventorySnapshotActionCapabilitiesAndNotecardParser() {
        let rootId = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let trashId = UUID(uuidString: "00000000-0000-0000-0000-000000000014")!
        let userFolderId = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
        let subFolderId = UUID(uuidString: "00000000-0000-0000-0000-000000000021")!
        let trashedFolderId = UUID(uuidString: "00000000-0000-0000-0000-000000000022")!
        let cardId = UUID(uuidString: "00000000-0000-0000-0000-000000000030")!
        let trashedItemId = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!

        let rootFolder = InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1)
        let trashFolder = InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1)
        let userFolder = InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "Projects", typeDefault: -1, version: 1)
        let subFolder = InventoryFolderInfo(id: subFolderId, parentId: userFolderId, name: "Docs", typeDefault: -1, version: 1)
        let trashedFolder = InventoryFolderInfo(id: trashedFolderId, parentId: trashId, name: "Old", typeDefault: -1, version: 1)

        let cardItem = InventoryItemInfo(
            id: cardId, parentId: subFolderId, name: "Readme", assetType: InventoryActionLogic.assetNotecard,
            description: "Welcome instructions", assetId: rootId
        )
        let trashedItem = InventoryItemInfo(
            id: trashedItemId, parentId: trashId, name: "Discarded", assetType: InventoryActionLogic.assetObject,
            description: "", assetId: nil
        )

        let snap = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: rootFolder,
                trashId: trashFolder,
                userFolderId: userFolder,
                subFolderId: subFolder,
                trashedFolderId: trashedFolder,
            ],
            items: [subFolderId: [cardItem], trashId: [trashedItem]],
            loaded: [rootId, userFolderId, subFolderId, trashId]
        )

        XCTAssertEqual(snap.trashFolderId(), trashId)
        XCTAssertTrue(snap.isProtectedFolder(rootId))
        XCTAssertTrue(snap.isProtectedFolder(trashId))
        XCTAssertFalse(snap.isProtectedFolder(userFolderId))
        XCTAssertEqual(snap.folderBreadcrumb(subFolderId), "My Inventory / Projects / Docs")
        XCTAssertEqual(snap.navigationPathTo(subFolderId), [userFolderId, subFolderId])

        // Move targets exclude Trash subtree AND the moving folder's own subtree (cycle guard).
        let targetsForUser = snap.eligibleMoveTargets(movingFolderId: userFolderId).map(\.id)
        XCTAssertEqual(targetsForUser, [rootId])

        // Capabilities: protected system folders cannot rename/move/delete; user items trash first, delete permanently once in Trash.
        let trashCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .folder(trashFolder))
        XCTAssertFalse(trashCaps.canRename)
        XCTAssertFalse(trashCaps.canMove)
        XCTAssertTrue(trashCaps.canEmptyTrashWithConfirm)

        let liveItemCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(cardItem))
        XCTAssertTrue(liveItemCaps.canMoveToTrash)
        XCTAssertFalse(liveItemCaps.canDeletePermanentlyWithConfirm)

        let trashedItemCaps = InventoryActionLogic.capabilitiesFor(state: snap, target: .item(trashedItem))
        XCTAssertFalse(trashedItemCaps.canMoveToTrash)
        XCTAssertTrue(trashedItemCaps.canDeletePermanentlyWithConfirm)
        XCTAssertEqual(InventoryActionLogic.primaryTapDecision(cardItem), .openNotecardReader)

        // NotecardParser: multi-byte UTF-8 body round-trip + embedded SLurl extraction.
        let body = "Hello 日本語 🎉\nVisit secondlife://Ahern/128/128/30, or (hop://osgrid.org/Plaza/64/64/22)."
        let encoded = NotecardParser.encodeLindenNotecard(body)
        XCTAssertEqual(NotecardParser.extractBodyText(encoded), body)
        let slurls = NotecardParser.extractSlurls(body)
        XCTAssertEqual(slurls.count, 2)
        XCTAssertEqual(slurls[0].region, "Ahern")
        XCTAssertEqual(slurls[1].gridHost, "osgrid.org")
    }

    // MARK: - CrashReportPopup & GitHubBugReportBuilder (Mirror Cycle 84)

    func testGitHubBugReportBuilderTruncationRedactionAndCrashPromptLogic() {
        let longStack = (1 ... 250).map { "frame #\($0) at App.crash(token=secret\($0)) + 0x100" }.joined(separator: "\n")
        let report = BugReport(
            id: "1700000000000-ios-1-abc",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .crash,
            title: "SIGSEGV password=topSecret",
            detail: longStack,
            logTail: [],
            context: ["grid": "agni", "session_id": "secret-session"]
        )
        let crumbs = [AutoBugBreadcrumb(timestampMs: 1_700_000_000_000, category: "nav", message: "opened world")]
        let payload = GitHubBugReportBuilder.build(
            report: report,
            fingerprint: "deadbeef0011223344556677",
            occurrenceCount: 2,
            breadcrumbs: crumbs,
            additionalNotes: "Happened right after login api_key=myKey123",
            fullMarkdown: "# Full Markdown password=topSecret",
            maxEncodedURLLength: 2_200
        )

        XCTAssertTrue(payload.issueUrl.hasPrefix("https://github.com/Kaleaon/Linkpoint-Apple/issues/new?title="))
        XCTAssertLessThanOrEqual(payload.issueUrl.count, 2_200)
        XCTAssertTrue(payload.isTruncated)
        XCTAssertFalse(payload.issueUrl.contains("topSecret"))
        XCTAssertFalse(payload.issueUrl.contains("myKey123"))
        XCTAssertFalse(payload.issueUrl.contains("secret-session"))
        XCTAssertFalse(payload.fullMarkdown.contains("topSecret"))

        XCTAssertTrue(LoginCrashPromptLogic.shouldShowPostCrashPopup(
            pendingCrash: report, isLoginWorking: false, isOverlayOpen: false, isUnacknowledged: true
        ))
        XCTAssertFalse(LoginCrashPromptLogic.shouldShowPostCrashPopup(
            pendingCrash: report, isLoginWorking: true, isOverlayOpen: false, isUnacknowledged: true
        ))
        XCTAssertFalse(LoginCrashPromptLogic.shouldShowPostCrashPopup(
            pendingCrash: report, isLoginWorking: false, isOverlayOpen: true, isUnacknowledged: true
        ))
        XCTAssertFalse(LoginCrashPromptLogic.shouldShowPostCrashPopup(
            pendingCrash: report, isLoginWorking: false, isOverlayOpen: false, isUnacknowledged: false
        ))
        XCTAssertFalse(LoginCrashPromptLogic.shouldShowPostCrashPopup(pendingCrash: nil))
    }

    // MARK: - AccessibleControlsDefaults, TeleportMilestones & ChatAnnouncementCoalescer (Mirror Cycle 90)

    func testAccessibleControlsFormattingMilestonesAndChatCoalescer() {
        XCTAssertEqual(AccessibleControlsDefaults.minControlRowHeight, 44)
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(0.754, unit: .percent), "75%")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(-28.2, unit: .degrees), "-28°")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(256.4, unit: .megabytes), "256 MB")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(64.0, unit: .millimeters), "64.0 mm")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(4.5, unit: .meters), "4.5 m")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(1.25, unit: .multiplier), "1.25x")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(120_000, unit: .integer), "120000")
        XCTAssertEqual(AccessibleControlsDefaults.formatSliderValue(1.5, unit: .seconds), "1.5 s")
        XCTAssertEqual(AccessibleControlsDefaults.formatSeconds(0.0), "0.0 s")
        XCTAssertEqual(AccessibleControlsDefaults.formatSeconds(1.26), "1.3 s")
        XCTAssertEqual(AccessibleControlsDefaults.formatSeconds(2.7), "2.7 s")
        XCTAssertEqual(AccessibleControlsDefaults.formatDecimal(0.5, places: 3), "0.500")
        XCTAssertEqual(AccessibleControlsDefaults.formatDecimal(1.2346, places: 3), "1.235")
        XCTAssertEqual(AccessibleControlsDefaults.formatDegreesDecimal(60.0), "60.0°")
        XCTAssertEqual(AccessibleControlsDefaults.formatDegreesDecimal(45.3), "45.3°")
        XCTAssertEqual(AccessibleControlsDefaults.formatWholeMeters(128.4), "128 m")
        XCTAssertEqual(AccessibleControlsDefaults.formatWholeMeters(128.6), "129 m")
        XCTAssertEqual(AccessibleControlsDefaults.formatPercent(.nan), "0%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDegrees(.infinity), "\(Int.max)°")
        XCTAssertEqual(AccessibleControlsDefaults.formatMegabytes(-.infinity), "\(Int.min) MB")
        XCTAssertEqual(AccessibleControlsDefaults.formatInteger(1e30), "\(Int.max)")
        XCTAssertEqual(AccessibleControlsDefaults.formatWholeMeters(.nan), "0 m")
        XCTAssertEqual(AccessibleControlsDefaults.formatDecimal(0.5, places: 100), "0.500000000")
        let enUS = Locale(identifier: "en_US")
        let deDE = Locale(identifier: "de_DE")
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(0.0, locale: enUS), "+0.00 m"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(0.25, locale: enUS), "+0.25 m"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(-0.15, locale: enUS), "-0.15 m"
        )
        // s2036 (Android 9de17795): hover readouts follow the
        // active UI locale's decimal separator.
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(0.25, locale: deDE), "+0,25 m"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(-0.15, locale: deDE), "-0,15 m"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(.nan, locale: enUS), "+0.00 m"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatSignedMeters(.infinity, locale: deDE), "+0,00 m"
        )
        XCTAssertEqual(
            QuickPrefsMath.hoverLabel(0.25, locale: enUS), "Hover Height \u{00B7} +0.25 m"
        )
        XCTAssertEqual(
            QuickPrefsMath.hoverLabel(0.25, locale: deDE), "Hover Height \u{00B7} +0,25 m"
        )
        XCTAssertEqual(AccessibleControlsDefaults.combineRowLabel(title: "Reduce motion", summary: nil), "Reduce motion")
        XCTAssertEqual(AccessibleControlsDefaults.combineRowLabel(title: "Reduce motion", summary: ""), "Reduce motion")
        XCTAssertEqual(
            AccessibleControlsDefaults.combineRowLabel(title: "Reduce motion", summary: "Crossfades only"),
            "Reduce motion, Crossfades only"
        )
        XCTAssertEqual(AccessibleControlsDefaults.copyButtonLabel(subject: "login URL"), "Copy login URL")
        XCTAssertEqual(AccessibleControlsDefaults.copyButtonAnnouncement(subject: "login URL"), "Copied login URL")
        XCTAssertEqual(AccessibleControlsDefaults.errorBannerText("Network unavailable"), "Error: Network unavailable")
        XCTAssertEqual(AccessibleControlsDefaults.errorBannerText("Error: Already prefixed"), "Error: Already prefixed")
        XCTAssertEqual(AccessibleControlsDefaults.determinateProgressFraction(percent: 150), 1.0, accuracy: 1e-6)
        XCTAssertEqual(AccessibleControlsDefaults.determinateProgressFraction(percent: -10), 0.0, accuracy: 1e-6)

        // TeleportMilestones [15, 40, 65, 90]: Resolve / Contact / Prepare / Arrive.
        let thresholds = TeleportMilestones.thresholds
        XCTAssertEqual(thresholds, [15, 40, 65, 90])
        XCTAssertEqual(
            AccessibleControlsDefaults.resolveTeleportMilestoneState(
                milestoneIndex: 0, thresholds: thresholds, percent: 0, isFailed: false
            ),
            .inProgress
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.resolveTeleportMilestoneState(
                milestoneIndex: 1, thresholds: thresholds, percent: 50, isFailed: false
            ),
            .inProgress
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.resolveTeleportMilestoneState(
                milestoneIndex: 0, thresholds: thresholds, percent: 50, isFailed: false
            ),
            .completed
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.resolveTeleportMilestoneState(
                milestoneIndex: 1, thresholds: thresholds, percent: 50, isFailed: true
            ),
            .failed
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.resolveTeleportMilestoneState(
                milestoneIndex: 3, thresholds: thresholds, percent: 100, isFailed: false
            ),
            .completed
        )

        // ChatAnnouncementCoalescer suppresses initial scrollback, filters outgoing & muted, and coalesces bursts.
        let mutedSender = UUID(uuidString: "00000000-0000-0000-0000-000000000090")!
        let liveSender = UUID(uuidString: "00000000-0000-0000-0000-000000000091")!
        let coalescer = ChatAnnouncementCoalescer(throttleMs: 1_500)
        let scrollback = [
            AccessibleChatEntry(id: 1, kind: .local, fromName: "Old", fromId: liveSender, text: "Hello", outgoing: false, chatType: 1),
        ]
        XCTAssertFalse(coalescer.ingest(scrollback, mutedIds: [mutedSender]))
        XCTAssertNil(coalescer.flush(nowMs: 1_000, force: true))

        let burst = scrollback + [
            AccessibleChatEntry(id: 2, kind: .local, fromName: "Me", fromId: nil, text: "Outgoing ignored", outgoing: true, chatType: 1),
            AccessibleChatEntry(id: 3, kind: .local, fromName: "Muted", fromId: mutedSender, text: "Muted ignored", outgoing: false, chatType: 1),
            AccessibleChatEntry(id: 4, kind: .local, fromName: "Alice", fromId: liveSender, text: "psst", outgoing: false, chatType: 0),
            AccessibleChatEntry(id: 5, kind: .im, fromName: "Bob", fromId: liveSender, text: "Hey there", outgoing: false, chatType: 1),
        ]
        XCTAssertTrue(coalescer.ingest(burst, mutedIds: [mutedSender]))
        XCTAssertEqual(coalescer.flush(nowMs: 2_000), "2 new messages. Latest from Bob: Hey there")
        // Next arrival within 1500 ms window waits until window elapses.
        let nextMsg = burst + [
            AccessibleChatEntry(id: 6, kind: .local, fromName: "Alice", fromId: liveSender, text: "watch out", outgoing: false, chatType: 2),
        ]
        XCTAssertTrue(coalescer.ingest(nextMsg, mutedIds: [mutedSender]))
        XCTAssertNil(coalescer.flush(nowMs: 2_500))
        XCTAssertEqual(coalescer.remainingDelayMs(nowMs: 2_500), 1_000)
        XCTAssertEqual(coalescer.flush(nowMs: 3_500), "Incoming from Alice: (shouts) watch out")
    }

    func testAccessibilityAnnouncementPriorityPayloadAndDeduplication() {
        // Trimming and blank suppression (blank/whitespace strings never post).
        XCTAssertNil(AccessibleControlsDefaults.announcementPayload(nil, priority: .polite))
        XCTAssertNil(AccessibleControlsDefaults.announcementPayload("", priority: .assertive))
        XCTAssertNil(AccessibleControlsDefaults.announcementPayload("   \n\t  ", priority: .polite))

        // Priority mapping: .polite queues behind speech (true), .assertive interrupts (false).
        let polite = AccessibleControlsDefaults.announcementPayload("  Settings saved. \n", priority: .polite)
        XCTAssertEqual(
            polite,
            AccessibilityAnnouncementPayload(
                text: "Settings saved.",
                priority: .polite,
                queueBehindSpeech: true
            )
        )

        let assertive = AccessibleControlsDefaults.announcementPayload("  Key conflict detected  ", priority: .assertive)
        XCTAssertEqual(
            assertive,
            AccessibilityAnnouncementPayload(
                text: "Key conflict detected",
                priority: .assertive,
                queueBehindSpeech: false
            )
        )

        // Live-region deduplication suppresses consecutive identical strings on SwiftUI re-render.
        let first = AccessibleControlsDefaults.resolveLiveRegionAnnouncement(
            "Loading pay prices…",
            priority: .polite,
            lastAnnounced: nil
        )
        XCTAssertEqual(first.payload?.text, "Loading pay prices…")
        XCTAssertEqual(first.payload?.queueBehindSpeech, true)
        XCTAssertEqual(first.nextLastAnnounced, "Loading pay prices…")

        // Same status (even with surrounding whitespace) does not speak twice.
        let duplicate = AccessibleControlsDefaults.resolveLiveRegionAnnouncement(
            "  Loading pay prices…  ",
            priority: .polite,
            lastAnnounced: first.nextLastAnnounced
        )
        XCTAssertNil(duplicate.payload)
        XCTAssertEqual(duplicate.nextLastAnnounced, "Loading pay prices…")

        // Transitioning to a different message speaks immediately with its priority.
        let errorStep = AccessibleControlsDefaults.resolveLiveRegionAnnouncement(
            "Payment failed",
            priority: .assertive,
            lastAnnounced: duplicate.nextLastAnnounced
        )
        XCTAssertEqual(errorStep.payload?.text, "Payment failed")
        XCTAssertEqual(errorStep.payload?.queueBehindSpeech, false)
        XCTAssertEqual(errorStep.nextLastAnnounced, "Payment failed")

        // Clearing to nil/blank resets lastAnnounced so a later recurrence speaks again.
        let cleared = AccessibleControlsDefaults.resolveLiveRegionAnnouncement(
            "   ",
            priority: .assertive,
            lastAnnounced: errorStep.nextLastAnnounced
        )
        XCTAssertNil(cleared.payload)
        XCTAssertNil(cleared.nextLastAnnounced)

        let recurred = AccessibleControlsDefaults.resolveLiveRegionAnnouncement(
            "Payment failed",
            priority: .assertive,
            lastAnnounced: cleared.nextLastAnnounced
        )
        XCTAssertEqual(recurred.payload?.text, "Payment failed")
        XCTAssertEqual(recurred.payload?.queueBehindSpeech, false)
        XCTAssertEqual(recurred.nextLastAnnounced, "Payment failed")
    }

    func testAccessibilityAnnouncementSpeechLanguageTagAcrossAllElevenLocales() {
        for entry in LocalePackCatalogPolicy.all {
            let polite = AccessibleControlsDefaults.announcementPayload(
                entry.nativeName,
                priority: .polite,
                speechLanguageTag: entry.bundleLocalization
            )
            XCTAssertEqual(polite?.text, entry.nativeName)
            XCTAssertEqual(polite?.queueBehindSpeech, true)
            XCTAssertEqual(polite?.speechLanguageTag, entry.tag)

            let assertive = AccessibleControlsDefaults.announcementPayload(
                entry.nativeName,
                priority: .assertive,
                speechLanguageTag: entry.tag
            )
            XCTAssertEqual(assertive?.queueBehindSpeech, false)
            XCTAssertEqual(assertive?.speechLanguageTag, entry.tag)

            XCTAssertEqual(
                RenderingSettingsStore.resolvedSpeechLanguageTag(forCanonicalTag: entry.bundleLocalization),
                entry.tag
            )

            #if canImport(SwiftUI)
                if let polite {
                    #if canImport(UIKit)
                        let attributed = LinkpointAccessibilityAnnouncer.attributedAnnouncement(for: polite)
                        XCTAssertEqual(attributed.string, entry.nativeName)
                        XCTAssertEqual(
                            attributed.attribute(.accessibilitySpeechQueueAnnouncement, at: 0, effectiveRange: nil) as? Bool,
                            true
                        )
                        XCTAssertEqual(
                            attributed.attribute(.accessibilitySpeechLanguage, at: 0, effectiveRange: nil) as? String,
                            entry.tag
                        )
                    #else
                        let attributed = LinkpointAccessibilityAnnouncer.attributedAnnouncement(for: polite)
                        XCTAssertEqual(String(attributed.characters), entry.nativeName)
                        XCTAssertEqual(attributed.languageIdentifier, entry.tag)
                    #endif
                }
                if let assertive {
                    #if canImport(UIKit)
                        let attributed = LinkpointAccessibilityAnnouncer.attributedAnnouncement(for: assertive)
                        XCTAssertEqual(
                            attributed.attribute(.accessibilitySpeechQueueAnnouncement, at: 0, effectiveRange: nil) as? Bool,
                            false
                        )
                        XCTAssertEqual(
                            attributed.attribute(.accessibilitySpeechLanguage, at: 0, effectiveRange: nil) as? String,
                            entry.tag
                        )
                    #else
                        let attributed = LinkpointAccessibilityAnnouncer.attributedAnnouncement(for: assertive)
                        XCTAssertEqual(attributed.languageIdentifier, entry.tag)
                        XCTAssertEqual(attributed.accessibilitySpeechAnnouncementPriority, .high)
                    #endif
                }

                let spoken = LinkpointSpokenText.attributedString(
                    entry.nativeName,
                    speechLanguageTag: entry.bundleLocalization
                )
                XCTAssertEqual(String(spoken.characters), entry.nativeName)
                XCTAssertEqual(spoken.languageIdentifier, entry.tag)
            #endif
        }

        #if canImport(SwiftUI)
            let previousTag = LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag
            defer { LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag = previousTag }
            LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag = "zh-Hans"
            XCTAssertEqual(LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag, "zh-CN")
            LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag = "pt"
            XCTAssertEqual(LinkpointAccessibilityAnnouncer.activeSpeechLanguageTag, "pt-BR")
        #endif
    }

    func testAccessibleRowActionNormalizationAndMinimapZoomClamp() {
        var invoked: [String] = []
        let normalized = AccessibleControlsDefaults.normalizedRowActions([
            AccessibleRowAction(name: "  Touch  ") { invoked.append("touch") },
            AccessibleRowAction(name: "   ") { invoked.append("blank") },
            AccessibleRowAction(id: "item-actions", name: "Item actions") { invoked.append("actions") },
        ])
        XCTAssertEqual(normalized.map(\.name), ["Touch", "Item actions"])
        XCTAssertEqual(normalized.map(\.id), ["Touch", "item-actions"])
        normalized.forEach { $0.handler() }
        XCTAssertEqual(invoked, ["touch", "actions"])

        // Zoom-aware edge-clamping: a marker 50 m away clamps at 64 m span
        // (radius 32 m) and stays inside at 128 m span (radius 64 m).
        XCTAssertTrue(
            MinimapGeometry.clampedPoint(
                offsetDx: 50, offsetDy: 0, spanMetres: 64, canvasSize: 200
            ).clamped
        )
        XCTAssertFalse(
            MinimapGeometry.clampedPoint(
                offsetDx: 50, offsetDy: 0, spanMetres: 128, canvasSize: 200
            ).clamped
        )
    }

    // MARK: - Simulator App-Host Integration Tests (Xcode Linkpoint.app Host)

    #if !canImport(LinkpointCore) && canImport(UIKit)
        @MainActor
        func testAppBundleMetadataAndSessionBridgeInitialization() {
            let info = Bundle.main.infoDictionary ?? [:]
            XCTAssertEqual(info["CFBundleIdentifier"] as? String, "app.linkpoint.viewer")
            XCTAssertEqual(info["CFBundleExecutable"] as? String, "Linkpoint")
            XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "2.0.0")
            XCTAssertNotNil(info["UILaunchScreen"])

            // Mirror Cycle 80/337/370 layout pack and palette catalog parity + Cycle 90 milestone WCAG contrast.
            XCTAssertEqual(LayoutPacks.all.count, 17)
            XCTAssertEqual(Palettes.all.count, 56)
            let sampleTheme = LinkpointTheme.resolve(paletteKey: "emerald", layoutKey: "polished")
            for reached in [false, true] {
                let colors = AccessibleControlsDefaults.resolveTeleportMilestoneColors(
                    reached: reached,
                    isFailed: false,
                    surface: sampleTheme.scheme.surface,
                    surfaceVariant: sampleTheme.scheme.surfaceVariant,
                    onSurface: sampleTheme.scheme.onSurface,
                    onSurfaceVariant: sampleTheme.scheme.onSurfaceVariant,
                    primary: sampleTheme.scheme.primary,
                    error: sampleTheme.scheme.error,
                    outlineVariant: sampleTheme.scheme.outlineVariant
                )
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(colors.textTint, colors.effectiveBackground), 4.45
                )
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(colors.iconTint, colors.effectiveBackground), 2.95
                )
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(colors.borderColor, colors.effectiveBackground), 2.95
                )
            }

            // Priority-aware NSAttributedString queuing & speech language attribute verification.
            if let politePayload = AccessibleControlsDefaults.announcementPayload(
                "Saved",
                priority: .polite,
                speechLanguageTag: "ja"
            ) {
                let attributed = LinkpointAccessibilityAnnouncer.attributedAnnouncement(for: politePayload)
                XCTAssertEqual(attributed.string, "Saved")
                XCTAssertEqual(
                    attributed.attribute(.accessibilitySpeechQueueAnnouncement, at: 0, effectiveRange: nil) as? Bool,
                    true
                )
                XCTAssertEqual(
                    attributed.attribute(.accessibilitySpeechLanguage, at: 0, effectiveRange: nil) as? String,
                    "ja"
                )
            } else {
                XCTFail("Expected non-nil polite announcement payload")
            }
            if let assertivePayload = AccessibleControlsDefaults.announcementPayload(
                "Conflict",
                priority: .assertive,
                speechLanguageTag: "zh-Hans"
            ) {
                let attributed = LinkpointAccessibilityAnnouncer.attributedAnnouncement(for: assertivePayload)
                XCTAssertEqual(attributed.string, "Conflict")
                XCTAssertEqual(
                    attributed.attribute(.accessibilitySpeechQueueAnnouncement, at: 0, effectiveRange: nil) as? Bool,
                    false
                )
                XCTAssertEqual(
                    attributed.attribute(.accessibilitySpeechLanguage, at: 0, effectiveRange: nil) as? String,
                    "zh-CN"
                )
            } else {
                XCTFail("Expected non-nil assertive announcement payload")
            }

            // Mirror Cycle 81 map grid, radar compass, and logo scaling parity.
            let tiles = MapGridAccessibility.tilesAround(gridX: 1000, gridY: 1000)
            XCTAssertEqual(tiles.count, 25)
            XCTAssertEqual(tiles.filter(\.center).count, 1)
            XCTAssertEqual(RadarAccessibility.compassBearing(dx: 0, dy: 10), "North")
            XCTAssertEqual(RadarAccessibility.compassBearing(dx: 10, dy: 0), "East")
            XCTAssertEqual(LinkpointLogoSpec.scaledTextSize(20, dynamicTypeScale: 2.0), 40)

            let bridge = SessionBridge()
            XCTAssertEqual(bridge.state, .idle)
            XCTAssertFalse(SessionBridge.grids.isEmpty)
            XCTAssertFalse(bridge.worldInputController.viewportFocused)

            // External SLurl while idle populates pendingLoginDestination and startLocation.
            let handled = bridge.handleExternalSlurl("secondlife://Welcome%20Hub/100/200/35")
            XCTAssertTrue(handled)
            XCTAssertEqual(
                bridge.pendingLoginDestination,
                SlurlDestination(region: "Welcome Hub", x: 100, y: 200, z: 35, gridHost: nil)
            )
            XCTAssertEqual(bridge.startLocation, "uri:Welcome Hub&100&200&35")
            bridge.consumePendingLoginDestination()
            XCTAssertNil(bridge.pendingLoginDestination)

            // Non-SLurl links are ignored cleanly.
            XCTAssertFalse(bridge.handleExternalSlurl("https://example.com/not-a-slurl"))
        }

        @MainActor
        func testSessionBridgeObservableGranularityAndCachedTheme() {
            final class Counter: @unchecked Sendable {
                var value = 0
            }

            let bridge = SessionBridge()

            // Reading appearanceTheme must NOT invalidate during hot-path
            // lighting, minimap, or idle director calls.
            let themeInvalidations = Counter()
            withObservationTracking {
                _ = bridge.appearanceTheme
            } onChange: {
                themeInvalidations.value += 1
            }
            _ = bridge.syncFilamentLights(
                cameraPosition: [128, 128, 25],
                frameInterval: 1.0 / 60.0
            )
            bridge.refreshMinimap()
            bridge.directorTick()
            XCTAssertEqual(themeInvalidations.value, 0)

            // Renderer-only per-frame bindings are @ObservationIgnored:
            // flipping waterUnderwater via syncFilamentLights must not
            // notify SwiftUI observers.
            let ignoredInvalidations = Counter()
            withObservationTracking {
                _ = bridge.filamentLightCount
                _ = bridge.waterUnderwater
                _ = bridge.waterFogBinding
                _ = bridge.projectorMaterialBinding
            } onChange: {
                ignoredInvalidations.value += 1
            }
            _ = bridge.syncFilamentLights(
                cameraPosition: [128, 128, 5],
                frameInterval: 1.0 / 60.0
            )
            XCTAssertTrue(bridge.waterUnderwater)
            XCTAssertEqual(ignoredInvalidations.value, 0)

            // Switching palette updates appearanceTheme once and notifies
            // observers of appearanceTheme.
            let initialPaletteKey = bridge.appearancePaletteKey
            let targetPaletteKey = initialPaletteKey == "lcars" ? "ink" : "lcars"
            let paletteChangeInvalidations = Counter()
            withObservationTracking {
                _ = bridge.appearanceTheme
            } onChange: {
                paletteChangeInvalidations.value += 1
            }
            bridge.setPalette(targetPaletteKey)
            XCTAssertEqual(paletteChangeInvalidations.value, 1)
            XCTAssertEqual(bridge.appearanceTheme.palette.key, targetPaletteKey)

            // Re-applying the same palette key is a cache hit with zero
            // invalidations.
            let repeatPaletteInvalidations = Counter()
            withObservationTracking {
                _ = bridge.appearanceTheme
            } onChange: {
                repeatPaletteInvalidations.value += 1
            }
            bridge.setPalette(targetPaletteKey)
            XCTAssertEqual(repeatPaletteInvalidations.value, 0)

            // Restore original palette key.
            bridge.setPalette(initialPaletteKey)
        }

        @MainActor
        func testAccessibleActionRowContainerAndCustomActions() {
            var triggered: [String] = []
            let row = AccessibleActionRow(
                customActions: [
                    AccessibleRowAction(name: "Touch") { triggered.append("touch") },
                    AccessibleRowAction(name: "   ") { triggered.append("ignored") },
                    AccessibleRowAction(name: "Folder actions") { triggered.append("folder") },
                ],
                minHeight: 20
            ) {
                HStack {
                    Text("Object 42")
                    Button("Touch") { triggered.append("button") }
                }
            }
            XCTAssertEqual(row.minHeight, AccessibleControlsDefaults.minControlRowHeight)
            XCTAssertEqual(row.customActions.map(\.name), ["Touch", "Folder actions"])
            row.customActions.forEach { $0.handler() }
            XCTAssertEqual(triggered, ["touch", "folder"])
            _ = row.body

            let plainRow = AccessibleActionRow {
                Text("Plain action row")
            }
            XCTAssertTrue(plainRow.customActions.isEmpty)
            XCTAssertEqual(plainRow.minHeight, AccessibleControlsDefaults.minControlRowHeight)
            _ = plainRow.body
        }

        @MainActor
        func testSessionBridgeNotecardSessionUsesEphemeralNoCacheConfiguration() {
            let bridge = SessionBridge()
            let config = bridge.notecardSessionConfiguration
            XCTAssertNil(config.urlCache)
            XCTAssertNil(config.httpCookieStorage)
            XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalCacheData)
        }
    #endif

    // MARK: - Ephemeral URLSession for Notecard Fetches

    func testNotecardFetchSessionUsesEphemeralNoCacheConfiguration() throws {
        let session = NotecardFetchSession.makeSession()
        defer { session.invalidateAndCancel() }

        let config = session.configuration
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertEqual(config.requestCachePolicy, .reloadIgnoringLocalCacheData)

        let url = try XCTUnwrap(URL(string: "https://sim.example.com/cap/viewer-asset?notecard_id=11111111-2222-3333-4444-555555555555"))
        let request = NotecardFetchSession.makeRequest(url: url)
        XCTAssertEqual(request.url, url)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
    }

    // MARK: - TPV 3-gap fix, shell side (mirror cycle 110, Android 41e8d244)

    func testTpvTosAcceptanceIsPerGridPersistedAndBlankKeySafe() {
        let suiteName = "linkpoint.test.tpv.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        // Nothing accepted anywhere to start.
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: "agni", defaults: defaults))
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: "aditi", defaults: defaults))
        // Accepting Agni accepts Agni only — Aditi stays blocked.
        TosAcceptance.setAccepted(true, gridKey: "agni", defaults: defaults)
        XCTAssertTrue(TosAcceptance.isAccepted(gridKey: "agni", defaults: defaults))
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: "aditi", defaults: defaults))
        // Un-accepting restores the block.
        TosAcceptance.setAccepted(false, gridKey: "agni", defaults: defaults)
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: "agni", defaults: defaults))
        // A blank grid key accepts nothing and stores nothing.
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: "", defaults: defaults))
        TosAcceptance.setAccepted(true, gridKey: "", defaults: defaults)
        XCTAssertFalse(TosAcceptance.isAccepted(gridKey: "", defaults: defaults))
    }

    func testTpvGridTermsUrls() {
        // Agni + Aditi share Linden Lab's Second Life terms
        // (Android 41e8d244, Login.kt Grid termsUrl).
        XCTAssertEqual(
            GridTerms.termsUrl(forGridKey: "agni")?.absoluteString,
            "https://lindenlab.com/legal/second-life-terms-and-conditions"
        )
        XCTAssertEqual(
            GridTerms.termsUrl(forGridKey: "aditi")?.absoluteString,
            "https://lindenlab.com/legal/second-life-terms-and-conditions"
        )
        // Every other grid has no known terms URL — the login
        // screen falls back to telling the user to read the terms
        // published by that grid on its own website.
        XCTAssertNil(GridTerms.termsUrl(forGridKey: "osgrid"))
        XCTAssertNil(GridTerms.termsUrl(forGridKey: "kitely"))
        XCTAssertNil(GridTerms.termsUrl(forGridKey: "opensim-local"))
        XCTAssertNil(GridTerms.termsUrl(forGridKey: "custom-grid"))
    }

    func testTpvDisclosureNamesNoAffiliation() {
        XCTAssertTrue(TpvDisclosure.text.contains("not made by, affiliated with, or endorsed by Linden Lab"))
        XCTAssertTrue(TpvDisclosure.text.contains("Second Life is a trademark of Linden Lab"))
        XCTAssertTrue(TpvDisclosure.text.hasPrefix("Linkpoint is an open-source third-party viewer."))
    }

    // MARK: - Shared control primitives & navigation-scoped login state

    func testTimedCopyStateResetsOnlyForCurrentGeneration() {
        XCTAssertEqual(TimedCopyDefaults.resetDelaySeconds, 2.0, accuracy: 1e-6)
        XCTAssertEqual(TimedCopyDefaults.resetDelayNanoseconds, 2_000_000_000)

        var state = TimedCopyState()
        XCTAssertFalse(state.isCopied)
        XCTAssertEqual(state.label(), "Copy")

        let firstGen = state.markCopied()
        XCTAssertTrue(state.isCopied)
        XCTAssertEqual(state.label(), "Copied")

        // A second tap supersedes the first timer generation.
        let secondGen = state.markCopied()
        XCTAssertNotEqual(firstGen, secondGen)
        XCTAssertFalse(state.resetIfCurrent(generation: firstGen))
        XCTAssertTrue(state.isCopied)

        // Firing the current generation resets back to "Copy".
        XCTAssertTrue(state.resetIfCurrent(generation: secondGen))
        XCTAssertFalse(state.isCopied)
        XCTAssertEqual(state.label(), "Copy")

        // Immediate reset invalidates any pending generation.
        let thirdGen = state.markCopied()
        state.resetImmediately()
        XCTAssertFalse(state.isCopied)
        XCTAssertFalse(state.resetIfCurrent(generation: thirdGen))
    }

    func testLoginGatingPolicyMessagesAndAnnouncements() {
        // Missing everything.
        XCTAssertFalse(LoginGatingPolicy.canSubmit(working: false, name: "", password: "", tosAccepted: false))
        XCTAssertEqual(
            LoginGatingPolicy.disabledReason(working: false, name: "  ", password: "", tosAccepted: false),
            "Enter your avatar name and password, and accept the Terms of Service to log in."
        )

        // Missing only Terms of Service.
        XCTAssertFalse(LoginGatingPolicy.canSubmit(working: false, name: "Ada Resident", password: "secret", tosAccepted: false))
        XCTAssertEqual(
            LoginGatingPolicy.disabledReason(working: false, name: "Ada Resident", password: "secret", tosAccepted: false),
            "Accept the Terms of Service above to enable Log in."
        )

        // Missing only password or only name.
        XCTAssertEqual(
            LoginGatingPolicy.disabledReason(working: false, name: "Ada Resident", password: "", tosAccepted: true),
            "Enter your password to log in."
        )
        XCTAssertEqual(
            LoginGatingPolicy.disabledReason(working: false, name: "   ", password: "secret", tosAccepted: true),
            "Enter your avatar name to log in."
        )

        // Ready to submit.
        XCTAssertTrue(LoginGatingPolicy.canSubmit(working: false, name: "Ada Resident", password: "secret", tosAccepted: true))
        XCTAssertNil(LoginGatingPolicy.disabledReason(working: false, name: "Ada Resident", password: "secret", tosAccepted: true))

        // In-flight login hides gating hint and disables button.
        XCTAssertFalse(LoginGatingPolicy.canSubmit(working: true, name: "Ada Resident", password: "secret", tosAccepted: true))
        XCTAssertNil(LoginGatingPolicy.disabledReason(working: true, name: "", password: "", tosAccepted: false))

        // VoiceOver polite announcements for ToS toggle changes.
        XCTAssertTrue(LoginGatingPolicy.tosAnnouncement(accepted: true, gridLabel: "Second Life").contains("accepted"))
        XCTAssertTrue(LoginGatingPolicy.tosAnnouncement(accepted: false, gridLabel: "Second Life").contains("disabled"))

        // Invalid custom start URL disables login and returns plain-language guidance.
        let invalidCustomStartInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Ada Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "not://valid/slurl",
            selectedDestination: nil
        )
        XCTAssertFalse(LoginGatingPolicy.canSubmit(invalidCustomStartInput))
        let customStartReason = LoginGatingPolicy.disabledReason(for: invalidCustomStartInput)
        XCTAssertNotNil(customStartReason)
        XCTAssertTrue(customStartReason?.localizedCaseInsensitiveContains("custom start") == true)

        let validDest = SlurlParser.parse("Ahern/128/128/30")
        let validCustomStartInput = LoginFormValidator.Input(
            isWorking: false,
            avatarName: "Ada Resident",
            password: "secret",
            tosAccepted: true,
            customStartMode: true,
            customStartInput: "Ahern/128/128/30",
            selectedDestination: validDest
        )
        XCTAssertTrue(LoginGatingPolicy.canSubmit(validCustomStartInput))
        XCTAssertNil(LoginGatingPolicy.disabledReason(for: validCustomStartInput))
    }

    func testManagedWebSheetStateTransitionsAndErrorClearing() {
        let initialToken = UUID()
        var state = ManagedWebSheetState(reloadToken: initialToken)
        XCTAssertTrue(state.isLoading)
        XCTAssertFalse(state.loadFailed)
        XCTAssertTrue(state.showsProgressOverlay)
        XCTAssertNil(state.errorLine)

        // Blocked navigation / malformed reply sets errorLine; subsequent load success clears it.
        state.handleErrorMessage("This page tried to leave the account-creation flow.")
        XCTAssertNotNil(state.errorLine)
        state.handleLoadSucceeded()
        XCTAssertFalse(state.isLoading)
        XCTAssertFalse(state.loadFailed)
        XCTAssertFalse(state.showsProgressOverlay)
        XCTAssertNil(state.errorLine)

        // Load failure hides spinner and shows failure view.
        state.handleLoadFailed()
        XCTAssertFalse(state.isLoading)
        XCTAssertTrue(state.loadFailed)
        XCTAssertFalse(state.showsProgressOverlay)

        // Retry resets failure, restores spinner, clears errorLine, and rotates reloadToken.
        state.handleErrorMessage("Stale error")
        let retryToken = UUID()
        state.retry(newToken: retryToken)
        XCTAssertTrue(state.isLoading)
        XCTAssertFalse(state.loadFailed)
        XCTAssertTrue(state.showsProgressOverlay)
        XCTAssertNil(state.errorLine)
        XCTAssertEqual(state.reloadToken, retryToken)
        XCTAssertNotEqual(state.reloadToken, initialToken)
    }

    func testLocalRegionStatusHostingGates() {
        XCTAssertFalse(LocalRegionStatus.stopped.isHosting)
        XCTAssertNil(LocalRegionStatus.stopped.activeLoginURL)
        XCTAssertNil(LocalRegionStatus.stopped.activeInviteCode)

        XCTAssertFalse(LocalRegionStatus.starting.isHosting)
        XCTAssertFalse(LocalRegionStatus.failed(message: "Port in use").isHosting)

        let deviceOnly = LocalRegionStatus.hosting(
            loginURL: "http://127.0.0.1:9000/", shareable: false, inviteCode: "12345678"
        )
        XCTAssertTrue(deviceOnly.isHosting)
        XCTAssertEqual(deviceOnly.activeLoginURL, "http://127.0.0.1:9000/")
        XCTAssertNil(deviceOnly.activeInviteCode)

        let shared = LocalRegionStatus.hosting(
            loginURL: "http://192.168.1.42:9000/", shareable: true, inviteCode: "87654321"
        )
        XCTAssertTrue(shared.isHosting)
        XCTAssertEqual(shared.activeLoginURL, "http://192.168.1.42:9000/")
        XCTAssertEqual(shared.activeInviteCode, "87654321")
    }

    // MARK: - Docked layout model geometry, registry & gating

    func testAllLayoutPacksHaveGeometryAndValidateCleanly() {
        let viewports = [
            LpViewport(widthPx: 390, heightPx: 844),
            LpViewport(widthPx: 1024, heightPx: 768),
        ]
        for pack in LayoutPacks.all {
            XCTAssertNotNil(
                LpLayoutModel.geometry[pack.key],
                "Missing LpPackGeometry for pack \(pack.key)"
            )
            XCTAssertEqual(LpLayoutModel.geometryFor(pack.key).packKey, pack.key)
            for vp in viewports {
                let state = LpLayoutModel.defaultState(pack.key, viewport: vp)
                let errors = LpLayoutModel.validate(state)
                XCTAssertTrue(
                    errors.isEmpty,
                    "Validation errors for pack \(pack.key) at \(vp.width)x\(vp.height): \(errors)"
                )
            }
        }
    }

    func testAssetUploadRegisteredAsFloatingExtraPanel() {
        guard let def = LpLayoutModel.def("asset_upload") else {
            XCTFail("asset_upload must be registered in LpLayoutModel.registry")
            return
        }
        XCTAssertEqual(def.defaultSlot, .floating)
        XCTAssertFalse(def.defaultOpen)
        XCTAssertTrue(def.canFloat)
        XCTAssertTrue(def.bridgeExtra)

        let vp = LpViewport(widthPx: 390, heightPx: 844)
        let state = LpLayoutModel.defaultState("polished", viewport: vp)
        XCTAssertNotNil(state.panels["asset_upload"])
        XCTAssertEqual(state.panels["asset_upload"]?.open, false)

        let opened = LpLayoutModel.openPanel(state, "asset_upload")
        XCTAssertEqual(opened.panels["asset_upload"]?.open, true)
        XCTAssertEqual(opened.panels["asset_upload"]?.slot, .floating)
        XCTAssertNotNil(opened.panels["asset_upload"]?.floatRectDp)
    }

    func testUnwiredPanelsClosedByDefaultAndWiredFloatingPanelsOpenCleanly() {
        let vp = LpViewport(widthPx: 1024, heightPx: 768)
        let state = LpLayoutModel.defaultState("polished", viewport: vp)

        XCTAssertEqual(LpLayoutModel.def("radar")?.defaultOpen, false)
        XCTAssertEqual(LpLayoutModel.def("friends")?.defaultOpen, false)
        XCTAssertEqual(state.panels["radar"]?.open, false)
        XCTAssertEqual(state.panels["friends"]?.open, false)

        for id in ["cache", "diagnostics", "offline_grid", "transactions"] {
            XCTAssertEqual(LpLayoutModel.def(id)?.defaultSlot, .floating, "\(id) should default to floating")
            XCTAssertEqual(state.panels[id]?.open, false, "\(id) should start closed")
            let opened = LpLayoutModel.openPanel(state, id)
            XCTAssertEqual(opened.panels[id]?.open, true, "\(id) should open")
            XCTAssertEqual(opened.panels[id]?.slot, .floating, "\(id) should open in floating slot")
            XCTAssertNotNil(opened.panels[id]?.floatRectDp, "\(id) should have a float rect")
        }
    }

    func testLayoutPersistenceSchemaV1RoundTripWithAssetUpload() {
        let vp = LpViewport(widthPx: 390, heightPx: 844)
        let base = LpLayoutModel.defaultState("pipboy", viewport: vp)
        let opened = LpLayoutModel.openPanel(base, "asset_upload")
        let props = LpLayoutModel.toProperties(opened)

        XCTAssertEqual(props["layout.schemaVersion"], "1")
        XCTAssertEqual(props["layout.packKey"], "pipboy")
        XCTAssertEqual(props["layout.pack.pipboy.panel.asset_upload.open"], "true")
        XCTAssertEqual(props["layout.pack.pipboy.panel.asset_upload.slot"], "FLOATING")

        let restored = LpLayoutModel.fromProperties(props, viewport: vp)
        XCTAssertEqual(restored.packKey, "pipboy")
        XCTAssertEqual(restored.panels["asset_upload"]?.open, true)
        XCTAssertEqual(restored.panels["asset_upload"]?.slot, .floating)
    }

    func testRegistryAvailabilityMetadataAndGridConsoleFloatingDefault() {
        XCTAssertEqual(LpLayoutModel.registry.count, 35)

        let wiredDefs = LpLayoutModel.registry.filter { $0.availability.isWired }
        let unavailableDefs = LpLayoutModel.registry.filter { !$0.availability.isWired }
        XCTAssertEqual(wiredDefs.count, 35)
        XCTAssertEqual(unavailableDefs.count, 0)
        XCTAssertEqual(LpLayoutModel.def("debug_settings")?.defaultSlot, .floating)

        let expectedTier1Wired = [
            "animation_override", "profile", "notices", "teleport", "objects", "parcel",
            "mute_list", "grid_console", "area_search", "blacklist",
            "poser", "photo_tools", "material_editor",
        ]
        for id in expectedTier1Wired {
            let def = LpLayoutModel.def(id)
            XCTAssertNotNil(def, "\(id) must exist in LpLayoutModel.registry")
            XCTAssertEqual(def?.availability, .wired, "\(id) must be marked .wired")
        }

        // grid_console defaults to .floating (matching mute_list) so opening never no-ops.
        XCTAssertEqual(LpLayoutModel.def("grid_console")?.defaultSlot, .floating)
        let vp = LpViewport(widthPx: 1024, heightPx: 768)
        let base = LpLayoutModel.defaultState("polished", viewport: vp)
        let openedConsole = LpLayoutModel.openPanel(base, "grid_console")
        XCTAssertEqual(openedConsole.panels["grid_console"]?.open, true)
        XCTAssertEqual(openedConsole.panels["grid_console"]?.slot, .floating)
        XCTAssertNotNil(openedConsole.panels["grid_console"]?.floatRectDp)

        // All 6 newly wired Tier-1 panels open and close cleanly in the layout model.
        for id in expectedTier1Wired {
            let opened = LpLayoutModel.openPanel(base, id)
            XCTAssertEqual(opened.panels[id]?.open, true, "\(id) should open")
            XCTAssertNotEqual(opened.panels[id]?.slot, .hidden, "\(id) should not stay hidden on open")
            let closed = LpLayoutModel.closePanel(opened, id)
            XCTAssertEqual(closed.panels[id]?.open, false, "\(id) should close")
            XCTAssertEqual(closed.panels[id]?.slot, .hidden, "\(id) should return to hidden on close")
        }
    }

    #if !canImport(LinkpointCore)
        @MainActor
        func testDockedSessionHostPanelBuilderAndMenuParity() {
            let session = ConnectedSession(
                agentId: "00000000-0000-0000-0000-000000000001",
                sessionId: "00000000-0000-0000-0000-000000000002",
                displayName: "Test Resident",
                regionName: "Sandbox"
            )
            let builders = DockedSessionHost.panelBuilders(session: session)

            // Strict parity: every .wired registry entry has a builder; no .unavailable entry does.
            for def in LpLayoutModel.registry {
                if def.availability.isWired {
                    XCTAssertNotNil(
                        builders[def.id],
                        "Wired registry panel \(def.id) is missing a builder in DockedSessionHost.panelBuilders(session:)"
                    )
                } else {
                    XCTAssertNil(
                        builders[def.id],
                        "Unavailable registry panel \(def.id) should not register a builder until marked .wired"
                    )
                }
            }

            let vp = LpViewport(widthPx: 1024, heightPx: 768)
            let window = DockedSessionWindow(
                initialState: LpLayoutModel.defaultState("polished", viewport: vp),
                panelBuilders: builders
            )

            let launcherSet = Set(window.panelLauncherEntries())
            let legacySet = Set(window.legacyStripIds)

            // Zero duplicates between PANELS and MORE · LEGACY, and every registry panel appears in one.
            XCTAssertTrue(
                launcherSet.isDisjoint(with: legacySet),
                "PANELS and MORE · LEGACY must be disjoint: overlap=\(launcherSet.intersection(legacySet))"
            )

            let allVisibleInMenus = launcherSet.union(legacySet)
            for def in LpLayoutModel.registry {
                XCTAssertTrue(
                    allVisibleInMenus.contains(def.id),
                    "Registry panel \(def.id) disappeared from both PANELS and MORE · LEGACY"
                )
            }

            // All 6 Tier-1 panels are wired, in PANELS, and open/close cleanly.
            let tier1Ids = [
                "animation_override", "profile", "notices", "teleport", "objects", "parcel",
            ]
            for id in tier1Ids {
                XCTAssertTrue(launcherSet.contains(id), "\(id) should be offered in PANELS")
                XCTAssertTrue(window.hasBuilder(for: id), "\(id) should have a builder")
                window.raisePanel(id)
                XCTAssertEqual(window.state.panels[id]?.open, true, "\(id) should open via raisePanel")
                window.closePanel(id)
                XCTAssertEqual(window.state.panels[id]?.open, false, "\(id) should close via closePanel")
            }

            // Every unavailable panel appears in MORE · LEGACY without a builder and renders safely if requested.
            for def in LpLayoutModel.registry where !def.availability.isWired {
                XCTAssertTrue(legacySet.contains(def.id), "\(def.id) should appear in MORE · LEGACY")
                XCTAssertFalse(window.hasBuilder(for: def.id), "\(def.id) should not have a builder")
                _ = window.panelView(id: def.id)
            }
        }
    #endif

    // MARK: - Equatable Theme & LinkpointThemeCache

    func testLinkpointThemeAndSupportingTypesEquatable() {
        let rgbA = LinkpointRGB(hex: 0xFF112233)
        let rgbB = LinkpointRGB(hex: 0xFF112233)
        let rgbC = LinkpointRGB(hex: 0xFF445566)
        XCTAssertEqual(rgbA, rgbB)
        XCTAssertNotEqual(rgbA, rgbC)

        XCTAssertEqual(LayoutPacks.polished, LayoutPacks.byKey("polished"))
        XCTAssertNotEqual(LayoutPacks.polished, LayoutPacks.lcars)

        XCTAssertEqual(Palettes.byKey("ink"), Palettes.byKey("ink"))
        XCTAssertNotEqual(Palettes.byKey("ink"), Palettes.byKey("lcars"))

        let theme1 = LinkpointTheme.resolve(paletteKey: "ink", layoutKey: "polished", glassEffectsEnabled: true)
        let theme2 = LinkpointTheme.resolve(paletteKey: "ink", layoutKey: "polished", glassEffectsEnabled: true)
        let themeDifferentPalette = LinkpointTheme.resolve(paletteKey: "lcars", layoutKey: "polished", glassEffectsEnabled: true)
        let themeDifferentLayout = LinkpointTheme.resolve(paletteKey: "ink", layoutKey: "lcars", glassEffectsEnabled: true)
        let themeDifferentGlass = LinkpointTheme.resolve(paletteKey: "ink", layoutKey: "polished", glassEffectsEnabled: false)

        XCTAssertEqual(theme1, theme2)
        XCTAssertEqual(theme1.scheme, theme2.scheme)
        XCTAssertEqual(theme1.extra, theme2.extra)
        XCTAssertNotEqual(theme1, themeDifferentPalette)
        XCTAssertNotEqual(theme1, themeDifferentLayout)
        XCTAssertNotEqual(theme1, themeDifferentGlass)
    }

    func testLinkpointThemeCacheHitAndInvalidation() {
        var cache = LinkpointThemeCache(
            paletteKey: "ink",
            layoutKey: "polished",
            glassEffectsEnabled: true
        )
        XCTAssertEqual(cache.resolveCount, 1)

        // Repeated reads with identical keys must hit the cache.
        let initialTheme = cache.theme
        for _ in 0 ..< 25 {
            let hit = cache.resolve(paletteKey: "ink", layoutKey: "polished", glassEffectsEnabled: true)
            XCTAssertEqual(hit, initialTheme)
        }
        XCTAssertEqual(cache.resolveCount, 1)

        // Changing paletteKey invalidates and resolves once.
        let lcarsTheme = cache.resolve(paletteKey: "lcars", layoutKey: "polished", glassEffectsEnabled: true)
        XCTAssertEqual(cache.resolveCount, 2)
        XCTAssertEqual(lcarsTheme.palette.key, "lcars")
        XCTAssertNotEqual(lcarsTheme, initialTheme)

        // Changing layoutKey invalidates and resolves once.
        let terminalTheme = cache.resolve(paletteKey: "lcars", layoutKey: "terminal", glassEffectsEnabled: true)
        XCTAssertEqual(cache.resolveCount, 3)
        XCTAssertEqual(terminalTheme.layout.key, "terminal")

        // Changing glassEffectsEnabled invalidates and resolves once.
        let noGlassTheme = cache.resolve(paletteKey: "lcars", layoutKey: "terminal", glassEffectsEnabled: false)
        XCTAssertEqual(cache.resolveCount, 4)
        XCTAssertFalse(noGlassTheme.glassEffectsEnabled)

        // Repeated read after mutation hits cache again.
        _ = cache.resolve(paletteKey: "lcars", layoutKey: "terminal", glassEffectsEnabled: false)
        XCTAssertEqual(cache.resolveCount, 4)
    }

    func testLinkpointThemeCacheBenchmark() {
        let iterations = 500
        let paletteKey = "ink"
        let layoutKey = "polished"

        let uncachedStart = CFAbsoluteTimeGetCurrent()
        var lastUncached = LinkpointTheme.default
        for _ in 0 ..< iterations {
            lastUncached = LinkpointTheme.resolve(
                paletteKey: paletteKey,
                layoutKey: layoutKey,
                glassEffectsEnabled: true
            )
        }
        let uncachedElapsed = CFAbsoluteTimeGetCurrent() - uncachedStart

        var cache = LinkpointThemeCache(
            paletteKey: paletteKey,
            layoutKey: layoutKey,
            glassEffectsEnabled: true
        )
        let cachedStart = CFAbsoluteTimeGetCurrent()
        var lastCached = LinkpointTheme.default
        for _ in 0 ..< iterations {
            lastCached = cache.resolve(
                paletteKey: paletteKey,
                layoutKey: layoutKey,
                glassEffectsEnabled: true
            )
        }
        let cachedElapsed = CFAbsoluteTimeGetCurrent() - cachedStart

        XCTAssertEqual(lastCached, lastUncached)
        XCTAssertEqual(cache.resolveCount, 1)
        XCTAssertLessThan(cachedElapsed, uncachedElapsed)
    }

    // MARK: - WCAG 2.2 Level AA Contrast Floors (Theme.swift)

    func testAllPaletteAndLayoutCombinationsMeetWcagAAAccentStatusAndBorderFloors() {
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                let scheme = theme.scheme
                let extra = theme.extra

                let textSurfaces: [(String, LinkpointRGB)] = [
                    ("background", scheme.background),
                    ("surface", scheme.surface),
                    ("surfaceContainerLow", scheme.surfaceContainerLow),
                    ("surfaceContainerHigh", scheme.surfaceContainerHigh),
                ]
                let textTokens: [(String, LinkpointRGB)] = [
                    ("primary", scheme.primary),
                    ("secondary", scheme.secondary),
                    ("tertiary", scheme.tertiary),
                    ("ok", extra.ok),
                    ("warn", extra.warn),
                    ("info", extra.info),
                    ("badge", extra.badge),
                ]
                for (tokenName, tokenColor) in textTokens {
                    for (surfaceName, surfaceColor) in textSurfaces {
                        XCTAssertGreaterThanOrEqual(
                            ColorContrast.contrastRatio(tokenColor, surfaceColor),
                            ColorContrast.wcagAAText,
                            "AA text floor: \(palette.key)/\(layout.key) \(tokenName) on \(surfaceName)"
                        )
                    }
                }

                let borderSurfaces: [(String, LinkpointRGB)] = [
                    ("background", scheme.background),
                    ("surface", scheme.surface),
                    ("surfaceContainerLow", scheme.surfaceContainerLow),
                ]
                for (surfaceName, surfaceColor) in borderSurfaces {
                    XCTAssertGreaterThanOrEqual(
                        ColorContrast.contrastRatio(scheme.outlineVariant, surfaceColor),
                        ColorContrast.wcagAAChrome,
                        "AA chrome floor: \(palette.key)/\(layout.key) outlineVariant on \(surfaceName)"
                    )
                }
            }
        }
    }

    func testAllPaletteAndLayoutCombinationsMeetWcagAATintedCapsuleFloors() {
        let capsuleAlpha = 0.15
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let theme = LinkpointTheme.resolve(paletteKey: palette.key, layoutKey: layout.key)
                let capsuleSurfaces: [(String, LinkpointRGB)] = [
                    ("surfaceContainerLow", theme.scheme.surfaceContainerLow),
                    ("surfaceContainer", theme.scheme.surfaceContainer),
                ]
                var capsuleAccents: [(String, LinkpointRGB)] = [
                    ("primary", theme.scheme.primary),
                ]
                for family in PaletteFamily.presetGroupOrder {
                    capsuleAccents.append(("presetGroupAccent.\(family.tagName)", theme.presetGroupAccent(family)))
                }

                for (accentName, accentColor) in capsuleAccents {
                    for (surfaceName, surfaceColor) in capsuleSurfaces {
                        let compositedBg = ColorContrast.blend(surfaceColor, accentColor, fraction: capsuleAlpha)
                        let fg = theme.tintedCapsuleForeground(accentColor, on: surfaceColor, alpha: capsuleAlpha)
                        XCTAssertGreaterThanOrEqual(
                            ColorContrast.contrastRatio(fg, compositedBg),
                            ColorContrast.wcagAAText,
                            "AA tinted capsule floor: \(palette.key)/\(layout.key) \(accentName) on \(surfaceName)"
                        )
                    }
                }
            }
        }
    }

    // MARK: - Single-report lookup, lazy .ics export & cached formatters

    func testDiagnosticsStoreSingleFileLoadMatchesPendingReports() throws {
        let prefix = "test-load-\(UUID().uuidString)"
        var savedIds: [String] = []
        defer {
            for id in savedIds {
                _ = DiagnosticsStore.delete(id: id)
            }
        }

        let encoder = JSONEncoder()
        var targetReport: BugReport?
        for i in 0 ..< 5 {
            let id = "\(prefix)-\(i)"
            let report = BugReport(
                id: id,
                epochMs: 1_700_000_000_000 + Int64(i * 1000),
                platform: "ios",
                appVersion: "2.0.0",
                kind: .crash,
                title: "Crash #\(i)",
                detail: "frame #0 at App.main() + 0x\(i)",
                logTail: ["I/test: line \(i)"],
                context: ["grid": "agni"]
            )
            let data = try encoder.encode(report)
            let json = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertTrue(DiagnosticsStore.save(id: id, json: json))
            savedIds.append(id)
            if i == 3 {
                targetReport = report
            }
        }

        let expected = try XCTUnwrap(targetReport)
        let rawJson = DiagnosticsStore.load(id: expected.id)
        XCTAssertNotNil(rawJson)
        XCTAssertNil(DiagnosticsStore.load(id: ""))
        XCTAssertNil(DiagnosticsStore.load(id: "\(prefix)-missing"))

        let direct = DiagnosticsReporter.shared.pendingReport(id: expected.id)
        let fromScan = DiagnosticsReporter.shared.pendingReports().first(where: { $0.id == expected.id })
        XCTAssertEqual(direct, expected)
        XCTAssertEqual(direct, fromScan)
        XCTAssertNil(DiagnosticsReporter.shared.pendingReport(id: "\(prefix)-missing"))
    }

    func testGroupIcsDateStringThreadSafetyAndDeterminism() {
        let epochZero = Date(timeIntervalSince1970: 0)
        let knownDate = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(GroupIcs.dateString(epochZero), "19700101T000000Z")
        XCTAssertEqual(GroupIcs.dateString(knownDate), "20231114T221320Z")

        let iterations = 200
        let lock = NSLock()
        var results = Array(repeating: "", count: iterations)
        DispatchQueue.concurrentPerform(iterations: iterations) { idx in
            let date = idx.isMultiple(of: 2) ? knownDate : epochZero
            let formatted = GroupIcs.dateString(date)
            lock.lock()
            results[idx] = formatted
            lock.unlock()
        }
        for idx in 0 ..< iterations {
            XCTAssertEqual(results[idx], idx.isMultiple(of: 2) ? "20231114T221320Z" : "19700101T000000Z")
        }
    }

    #if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
        func testGroupNoticeIcsTransferableProducesByteIdenticalOutput() throws {
            let gId = UUID(uuidString: "00000000-0000-0000-0000-000000000042")!
            let nId = UUID(uuidString: "00000000-0000-0000-0000-000000000043")!
            let notice = GroupNoticeRow(
                id: nId,
                groupId: gId,
                groupName: "Builders Guild",
                fromName: "Alice Resident",
                subject: "Live DJ Party 2026-12-15 20:30 SLT",
                body: "Join us at secondlife://Welcome%20Hub/128/128/25 for a party!",
                timestampMs: 1_700_000_000_000,
                hasAttachment: false,
                attachmentAssetType: nil,
                attachmentName: nil,
                attachmentState: .available
            )
            let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
            let utc = TimeZone(secondsFromGMT: 0)!
            let expectedEvent = GroupIcs.event(for: notice, now: fixedNow, defaultTimeZone: utc)
            let expectedText = try XCTUnwrap(GroupIcs.build(expectedEvent))
            let expectedFileName = GroupIcs.fileName(summary: expectedEvent.summary)

            let transferable = GroupNoticeIcsTransferable(notice: notice)
            XCTAssertTrue(transferable.canExport)
            XCTAssertEqual(transferable.suggestedFileName, expectedFileName)

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-ics-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let exportedURL = try transferable.writeTemporaryIcsFile(
                now: fixedNow,
                defaultTimeZone: utc,
                directory: tempDir
            )
            XCTAssertEqual(exportedURL.lastPathComponent, expectedFileName)
            let exportedText = try String(contentsOf: exportedURL, encoding: .utf8)
            XCTAssertEqual(exportedText, expectedText)
        }
    #endif

    func testGitHubBugReportBuilderCachedFormatterOutputUnchanged() {
        let report = BugReport(
            id: "1700000000000-ios-99-def",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .crash,
            title: "Deterministic crash",
            detail: "frame #0 at App.run() + 0x10",
            logTail: [],
            context: ["grid": "agni", "region": "Ahern"]
        )
        let crumbs = [
            AutoBugBreadcrumb(timestampMs: 1_700_000_000_000, category: "nav", message: "opened world"),
            AutoBugBreadcrumb(timestampMs: 1_700_000_060_000, category: "net", message: "connected"),
        ]
        let payload = GitHubBugReportBuilder.build(
            report: report,
            fingerprint: "0123456789abcdef01234567",
            occurrenceCount: 1,
            breadcrumbs: crumbs,
            additionalNotes: "Typed notes",
            fullMarkdown: "# Full report",
            deviceDescription: "TestDevice (iOS 17.0)"
        )
        XCTAssertFalse(payload.isTruncated)
        XCTAssertTrue(payload.body.contains("- **Timestamp:** 2023-11-14T22:13:20Z\n"))
        XCTAssertTrue(payload.body.contains("- **Device:** TestDevice (iOS 17.0)\n"))
        XCTAssertTrue(payload.body.contains("- `2023-11-14T22:13:20Z` [nav] opened world\n"))
        XCTAssertTrue(payload.body.contains("- `2023-11-14T22:14:20Z` [net] connected\n"))
        XCTAssertTrue(payload.body.contains("## User Notes\nTyped notes\n"))
    }

    func testBenchmarkSingleReportLookupVsLoadAllAcross50Reports() throws {
        let prefix = "bench-report-\(UUID().uuidString)"
        var savedIds: [String] = []
        defer {
            for id in savedIds {
                _ = DiagnosticsStore.delete(id: id)
            }
        }

        let encoder = JSONEncoder()
        let sampleDetail = (0 ..< 40).map { "frame #\($0) at Linkpoint.Renderer.draw() + 0x100" }.joined(separator: "\n")
        for i in 0 ..< 50 {
            let id = "\(prefix)-\(String(format: "%02d", i))"
            let report = BugReport(
                id: id,
                epochMs: 1_700_000_000_000 + Int64(i * 1000),
                platform: "ios",
                appVersion: "2.0.0",
                kind: .crash,
                title: "Benchmark crash #\(i)",
                detail: sampleDetail,
                logTail: ["I/bench: line 1", "I/bench: line 2"],
                context: ["grid": "agni"]
            )
            let data = try encoder.encode(report)
            let json = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertTrue(DiagnosticsStore.save(id: id, json: json))
            savedIds.append(id)
        }

        let targetId = savedIds[25]
        let iterations = 15

        let loadAllStart = ProcessInfo.processInfo.systemUptime
        var scannedReport: BugReport?
        for _ in 0 ..< iterations {
            scannedReport = DiagnosticsReporter.shared.pendingReports().first(where: { $0.id == targetId })
        }
        let loadAllElapsed = ProcessInfo.processInfo.systemUptime - loadAllStart

        let singleStart = ProcessInfo.processInfo.systemUptime
        var singleReport: BugReport?
        for _ in 0 ..< iterations {
            singleReport = DiagnosticsReporter.shared.pendingReport(id: targetId)
        }
        let singleElapsed = ProcessInfo.processInfo.systemUptime - singleStart

        XCTAssertNotNil(singleReport)
        XCTAssertEqual(singleReport, scannedReport)
        XCTAssertLessThan(singleElapsed, loadAllElapsed)
    }

    func testBenchmarkRepeatedGroupIcsBuildCalls() throws {
        let event = GroupNoticeIcsEvent(
            uid: "bench-event@linkpoint",
            summary: "Weekly Builders Meetup",
            start: Date(timeIntervalSince1970: 1_700_003_600),
            end: Date(timeIntervalSince1970: 1_700_007_200),
            description: "Group: Builders Guild\nFrom: Alice\nCome build with us!",
            location: "secondlife://Ahern/128/128/30",
            stamp: Date(timeIntervalSince1970: 1_700_000_000),
            reminders: [15]
        )
        let iterations = 300

        let uncachedStart = ProcessInfo.processInfo.systemUptime
        var uncachedStamp = ""
        for _ in 0 ..< iterations {
            for date in [event.stamp, event.start, event.end] {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
                formatter.timeZone = TimeZone(secondsFromGMT: 0)
                formatter.locale = Locale(identifier: "en_US_POSIX")
                uncachedStamp = formatter.string(from: date)
            }
        }
        let uncachedElapsed = ProcessInfo.processInfo.systemUptime - uncachedStart

        let cachedStart = ProcessInfo.processInfo.systemUptime
        var builtIcs: String?
        for _ in 0 ..< iterations {
            builtIcs = GroupIcs.build(event)
        }
        let cachedElapsed = ProcessInfo.processInfo.systemUptime - cachedStart

        let ics = try XCTUnwrap(builtIcs)
        XCTAssertTrue(ics.contains("DTEND:\(uncachedStamp)\r\n"))
        XCTAssertLessThan(cachedElapsed, uncachedElapsed)
    }

    // MARK: - Login retry eligibility & MFA token gating

    func testLoginRetryEligibilityAndActiveSessionGuard() {
        // Without an active session, initial login, failure retries, and MFA submissions are allowed.
        XCTAssertTrue(canAttemptLogin(phase: .idle, hasActiveSession: false))
        XCTAssertTrue(canAttemptLogin(phase: .failed, hasActiveSession: false))
        XCTAssertTrue(canAttemptLogin(phase: .needsMfa, hasActiveSession: false))

        // In-flight and connected states remain blocked to prevent overlapping login attempts.
        XCTAssertFalse(canAttemptLogin(phase: .working, hasActiveSession: false))
        XCTAssertFalse(canAttemptLogin(phase: .connected, hasActiveSession: false))

        // An active session always blocks new login attempts regardless of phase.
        XCTAssertFalse(canAttemptLogin(phase: .idle, hasActiveSession: true))
        XCTAssertFalse(canAttemptLogin(phase: .failed, hasActiveSession: true))
        XCTAssertFalse(canAttemptLogin(phase: .needsMfa, hasActiveSession: true))
        XCTAssertFalse(canAttemptLogin(phase: .working, hasActiveSession: true))
        XCTAssertFalse(canAttemptLogin(phase: .connected, hasActiveSession: true))
    }

    func testEffectiveLoginMfaTokenSanitizesAndGatesByPhase() {
        XCTAssertEqual(
            effectiveLoginMfaToken(phase: .needsMfa, mfaToken: " 12\u{00A0}34-56\u{2014}78 "),
            "12345678"
        )
        XCTAssertEqual(
            effectiveLoginMfaToken(phase: .idle, mfaToken: "AB12-CD34\u{202F}EF56"),
            "AB12CD34EF56"
        )
        XCTAssertEqual(
            effectiveLoginMfaToken(phase: .failed, mfaToken: " 987 654 "),
            "987654"
        )
        XCTAssertEqual(
            effectiveLoginMfaToken(phase: .idle, mfaToken: String(repeating: "x", count: 40)).count,
            32
        )
        XCTAssertEqual(effectiveLoginMfaToken(phase: .working, mfaToken: "123456"), "")
        XCTAssertEqual(effectiveLoginMfaToken(phase: .connected, mfaToken: "123456"), "")
    }

    // MARK: - Shared accessible pan math & hold-or-toggle state machine (WCAG 2.2 SC 2.5.7 / 4.1.2 / 1.1.1)

    func testAccessibleWorldMapPanViewportDirectionsAndClamping() {
        let start = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5, tileSize: 112)

        let north = AccessibleControlsDefaults.worldMapPanViewport(start, direction: .north)
        XCTAssertEqual(north.centerGridX, 1000.5, accuracy: 1e-4)
        XCTAssertEqual(north.centerGridY, 1001.5, accuracy: 1e-4)
        XCTAssertEqual(north.tileSize, 112, accuracy: 1e-4)

        let south = AccessibleControlsDefaults.worldMapPanViewport(start, direction: .south)
        XCTAssertEqual(south.centerGridX, 1000.5, accuracy: 1e-4)
        XCTAssertEqual(south.centerGridY, 999.5, accuracy: 1e-4)

        let east = AccessibleControlsDefaults.worldMapPanViewport(start, direction: .east)
        XCTAssertEqual(east.centerGridX, 1001.5, accuracy: 1e-4)
        XCTAssertEqual(east.centerGridY, 1000.5, accuracy: 1e-4)

        let west = AccessibleControlsDefaults.worldMapPanViewport(start, direction: .west)
        XCTAssertEqual(west.centerGridX, 999.5, accuracy: 1e-4)
        XCTAssertEqual(west.centerGridY, 1000.5, accuracy: 1e-4)

        // Clamps at grid origin and upper bound.
        let origin = WorldMapViewport(centerGridX: 0, centerGridY: 0)
        XCTAssertEqual(AccessibleControlsDefaults.worldMapPanViewport(origin, direction: .west).centerGridX, 0)
        XCTAssertEqual(AccessibleControlsDefaults.worldMapPanViewport(origin, direction: .south).centerGridY, 0)

        let maxCorner = WorldMapViewport(centerGridX: 65535, centerGridY: 65535)
        XCTAssertEqual(AccessibleControlsDefaults.worldMapPanViewport(maxCorner, direction: .east).centerGridX, 65535)
        XCTAssertEqual(AccessibleControlsDefaults.worldMapPanViewport(maxCorner, direction: .north).centerGridY, 65535)
    }

    func testAccessibleTexturePanOffsetClampingAndZoomReset() {
        let step = AccessibleControlsDefaults.defaultTexturePanStep
        let north = AccessibleControlsDefaults.texturePanOffset(zoom: 2.0, currentPan: .zero, direction: .north)
        XCTAssertEqual(north, CGSize(width: 0, height: step))

        let south = AccessibleControlsDefaults.texturePanOffset(zoom: 2.0, currentPan: .zero, direction: .south)
        XCTAssertEqual(south, CGSize(width: 0, height: -step))

        let east = AccessibleControlsDefaults.texturePanOffset(zoom: 2.0, currentPan: .zero, direction: .east)
        XCTAssertEqual(east, CGSize(width: -step, height: 0))

        let west = AccessibleControlsDefaults.texturePanOffset(zoom: 2.0, currentPan: .zero, direction: .west)
        XCTAssertEqual(west, CGSize(width: step, height: 0))

        // Clamps at TexturePixelConversion's ±360 pt pan boundary.
        let clampedNorth = AccessibleControlsDefaults.texturePanOffset(
            zoom: 4.0,
            currentPan: CGSize(width: 0, height: 340),
            direction: .north
        )
        XCTAssertEqual(clampedNorth, CGSize(width: 0, height: 360))

        // Resets to zero when zoom is <= 1.01.
        let at1x = AccessibleControlsDefaults.texturePanOffset(
            zoom: 1.0,
            currentPan: CGSize(width: 40, height: 40),
            direction: .east
        )
        XCTAssertEqual(at1x, .zero)

        // Descriptive texture preview label (WCAG 2.2 SC 1.1.1 / G94).
        XCTAssertEqual(
            AccessibleControlsDefaults.texturePreviewAccessibilityLabel(
                name: "Brick Wall",
                width: 512,
                height: 512,
                hasAlpha: true,
                zoom: 2.0
            ),
            "Brick Wall texture preview, 512 × 512px · RGBA (alpha), zoom 2.00x"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.texturePreviewAccessibilityLabel(
                name: "   ",
                width: 256,
                height: 128,
                hasAlpha: false,
                zoom: 1.0
            ),
            "Texture texture preview, 256 × 128px · RGB opaque, zoom 1.00x"
        )
    }

    func testAccessibleHoldOrToggleActionStateTransitions() {
        var action = AccessibleHoldOrToggleAction()
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isLatchedByToggle)
        XCTAssertFalse(action.isHolding)

        // 1. Touch press-and-hold (>= 220 ms): active on press, inactive on lift.
        XCTAssertTrue(action.pressBegan(nowMs: 1_000))
        XCTAssertTrue(action.isActive)
        XCTAssertTrue(action.isHolding)
        XCTAssertFalse(action.pressEnded(nowMs: 1_220))
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isLatchedByToggle)
        XCTAssertFalse(action.isHolding)

        // 2. Single quick tap (< 220 ms): latches active on lift; second tap turns off.
        XCTAssertTrue(action.pressBegan(nowMs: 2_000))
        XCTAssertTrue(action.pressEnded(nowMs: 2_080))
        XCTAssertTrue(action.isActive)
        XCTAssertTrue(action.isLatchedByToggle)

        XCTAssertTrue(action.pressBegan(nowMs: 3_000))
        XCTAssertFalse(action.pressEnded(nowMs: 3_060))
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isLatchedByToggle)

        // 3. VoiceOver / Switch Control toggle() flips cleanly on and off.
        XCTAssertTrue(action.toggle())
        XCTAssertTrue(action.isActive)
        XCTAssertTrue(action.isLatchedByToggle)
        XCTAssertFalse(action.toggle())
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isLatchedByToggle)

        // 4. External mute clears a latched state.
        XCTAssertTrue(action.toggle())
        action.syncExternal(isActive: false)
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isLatchedByToggle)
        XCTAssertFalse(action.isHolding)

        // 5. Force-release ends an active hold (e.g. focus loss) and is a no-op when idle.
        XCTAssertFalse(action.forceRelease())
        XCTAssertTrue(action.pressBegan(nowMs: 4_000))
        XCTAssertTrue(action.isHolding)
        XCTAssertTrue(action.forceRelease())
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isHolding)
        XCTAssertFalse(action.isLatchedByToggle)

        // 6. Focus loss preserves a latched toggle, while disablement/backgrounding clears it.
        XCTAssertTrue(action.toggle())
        XCTAssertFalse(action.forceRelease(clearLatched: false))
        XCTAssertTrue(action.isActive)
        XCTAssertTrue(action.isLatchedByToggle)
        XCTAssertTrue(action.forceRelease(clearLatched: true))
        XCTAssertFalse(action.isActive)
        XCTAssertFalse(action.isLatchedByToggle)
    }

    // MARK: - Async Diagnostics Refresh, Coalescing & Durability

    @MainActor
    func testAsyncDiagnosticsRefreshParity() async throws {
        let suiteName = "DiagnosticsAsyncParity.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let savedCrashId = DiagnosticsStore.loadUnacknowledgedCrashId()
        let savedReviewed = UserDefaults.standard.stringArray(forKey: AutoBugReporter.reviewedReportIdsKey)
        let savedSent = UserDefaults.standard.stringArray(forKey: AutoBugReporter.sentReportIdsKey)

        let prefix = "parity-\(UUID().uuidString)"
        let crashId = "\(prefix)-crash"
        let manualId = "\(prefix)-manual"
        let encoder = JSONEncoder()

        defer {
            _ = DiagnosticsStore.delete(id: crashId)
            _ = DiagnosticsStore.delete(id: manualId)
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(savedCrashId)
            UserDefaults.standard.set(savedReviewed, forKey: AutoBugReporter.reviewedReportIdsKey)
            UserDefaults.standard.set(savedSent, forKey: AutoBugReporter.sentReportIdsKey)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let crashReport = BugReport(
            id: crashId,
            epochMs: 1_700_000_010_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .crash,
            title: "Async parity crash",
            detail: "Stack trace",
            logTail: ["I/test: crash"],
            context: ["grid": "agni"]
        )
        let manualReport = BugReport(
            id: manualId,
            epochMs: 1_700_000_020_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .manual,
            title: "Async parity manual",
            detail: "Manual detail",
            logTail: ["I/test: manual"],
            context: ["grid": "agni"]
        )
        XCTAssertTrue(DiagnosticsStore.save(id: crashId, json: try XCTUnwrap(String(data: encoder.encode(crashReport), encoding: .utf8))))
        XCTAssertTrue(DiagnosticsStore.save(id: manualId, json: try XCTUnwrap(String(data: encoder.encode(manualReport), encoding: .utf8))))
        XCTAssertTrue(DiagnosticsStore.saveUnacknowledgedCrashId(crashId))

        let store = SessionLifecycleStore(defaults: defaults)
        store.refreshDiagnosticsState()
        await store.waitForDiagnosticsRefresh()

        XCTAssertTrue(store.diagnosticsPendingReports.contains(where: { $0.id == crashId }))
        XCTAssertTrue(store.diagnosticsPendingReports.contains(where: { $0.id == manualId }))
        XCTAssertEqual(
            store.diagnosticsPendingCount,
            store.diagnosticsPendingReports.count + DiagnosticsReporter.shared.fallbackPendingCount
        )
        XCTAssertEqual(
            store.diagnosticsCrashCount,
            store.diagnosticsPendingReports.filter { $0.kind == .crash }.count
        )
        XCTAssertEqual(store.diagnosticsPendingCrashPrompt?.id, crashId)
        XCTAssertEqual(store.diagnosticsLastFlush, DiagnosticsReporter.shared.lastFlushDescription)
    }

    @MainActor
    func testDiagnosticsRefreshCoalescingAndGenerationGuard() async throws {
        let suiteName = "DiagnosticsCoalescing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let savedCrashId = DiagnosticsStore.loadUnacknowledgedCrashId()
        let savedReviewed = UserDefaults.standard.stringArray(forKey: AutoBugReporter.reviewedReportIdsKey)
        let savedSent = UserDefaults.standard.stringArray(forKey: AutoBugReporter.sentReportIdsKey)

        let crashId = "coalesce-\(UUID().uuidString)-crash"
        let encoder = JSONEncoder()

        defer {
            _ = DiagnosticsStore.delete(id: crashId)
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(savedCrashId)
            UserDefaults.standard.set(savedReviewed, forKey: AutoBugReporter.reviewedReportIdsKey)
            UserDefaults.standard.set(savedSent, forKey: AutoBugReporter.sentReportIdsKey)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let crashReport = BugReport(
            id: crashId,
            epochMs: 1_700_000_030_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .crash,
            title: "Coalesced crash",
            detail: "Trace",
            logTail: [],
            context: [:]
        )
        XCTAssertTrue(DiagnosticsStore.save(id: crashId, json: try XCTUnwrap(String(data: encoder.encode(crashReport), encoding: .utf8))))
        XCTAssertTrue(DiagnosticsStore.saveUnacknowledgedCrashId(crashId))

        let store = SessionLifecycleStore(defaults: defaults)
        for _ in 0 ..< 5 {
            store.refreshDiagnosticsState()
        }
        await store.waitForDiagnosticsRefresh()

        XCTAssertEqual(store.diagnosticsRefreshScanCount, 1)
        XCTAssertEqual(store.diagnosticsPendingCrashPrompt?.id, crashId)

        // Start a refresh and immediately dismiss before the refresh publishes:
        // the generation guard must prevent the stale snapshot from resurrecting the prompt.
        store.refreshDiagnosticsState()
        store.dismissCrashPrompt(reportId: crashId)
        XCTAssertNil(store.diagnosticsPendingCrashPrompt)
        await store.waitForDiagnosticsRefresh()
        await AutoBugReporter.shared.flushBackgroundIO()

        XCTAssertNil(store.diagnosticsPendingCrashPrompt)
        XCTAssertTrue(AutoBugReporter.shared.isReportReviewed(crashId))
    }

    @MainActor
    func testNonBlockingDismissalReopenAndBackgroundSerialization() async throws {
        let suiteName = "DiagnosticsDismissSerialize.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let savedCrashId = DiagnosticsStore.loadUnacknowledgedCrashId()
        let savedReviewed = UserDefaults.standard.stringArray(forKey: AutoBugReporter.reviewedReportIdsKey)
        let savedSent = UserDefaults.standard.stringArray(forKey: AutoBugReporter.sentReportIdsKey)

        let crashId = "serialize-\(UUID().uuidString)-crash"
        let encoder = JSONEncoder()

        defer {
            _ = DiagnosticsStore.delete(id: crashId)
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(savedCrashId)
            UserDefaults.standard.set(savedReviewed, forKey: AutoBugReporter.reviewedReportIdsKey)
            UserDefaults.standard.set(savedSent, forKey: AutoBugReporter.sentReportIdsKey)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let crashReport = BugReport(
            id: crashId,
            epochMs: 1_700_000_040_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .crash,
            title: "Serialization crash",
            detail: "Trace",
            logTail: [],
            context: [:]
        )
        XCTAssertTrue(DiagnosticsStore.save(id: crashId, json: try XCTUnwrap(String(data: encoder.encode(crashReport), encoding: .utf8))))
        XCTAssertTrue(DiagnosticsStore.saveUnacknowledgedCrashId(crashId))

        let store = SessionLifecycleStore(defaults: defaults)
        store.refreshDiagnosticsState()
        await store.waitForDiagnosticsRefresh()
        XCTAssertEqual(store.diagnosticsPendingCrashPrompt?.id, crashId)

        // Dismissal updates in-memory state immediately without blocking MainActor.
        store.dismissCrashPrompt(reportId: crashId)
        XCTAssertNil(store.diagnosticsPendingCrashPrompt)
        XCTAssertNil(AutoBugReporter.shared.pendingCrashPrompt)
        XCTAssertTrue(AutoBugReporter.shared.isReportReviewed(crashId))

        // Rapid dismiss/reopen sequence serializes cleanly on the background I/O queue.
        store.reopenCrashPrompt(reportId: crashId)
        store.dismissCrashPrompt(reportId: crashId)
        store.reopenCrashPrompt(reportId: crashId)
        XCTAssertEqual(store.diagnosticsPendingCrashPrompt?.id, crashId)

        await AutoBugReporter.shared.flushBackgroundIO()
        await store.waitForDiagnosticsRefresh()

        XCTAssertEqual(store.diagnosticsPendingCrashPrompt?.id, crashId)
        XCTAssertEqual(DiagnosticsStore.loadUnacknowledgedCrashId(), crashId)

        store.dismissCrashPrompt(reportId: crashId)
        await AutoBugReporter.shared.flushBackgroundIO()
        await store.waitForDiagnosticsRefresh()

        XCTAssertNil(store.diagnosticsPendingCrashPrompt)
        XCTAssertNil(DiagnosticsStore.loadUnacknowledgedCrashId())
    }

    func testSynchronousCrashCaptureDurabilityAndInitSkipsScan() throws {
        let savedAutoSend = DiagnosticsSettings.autoSend
        let savedAutoCapture = AutoBugReporter.autoCaptureEnabled
        let savedCrashId = DiagnosticsStore.loadUnacknowledgedCrashId()
        DiagnosticsSettings.autoSend = false
        AutoBugReporter.autoCaptureEnabled = true

        var capturedId: String?
        defer {
            if let capturedId {
                _ = DiagnosticsStore.delete(id: capturedId)
            }
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(savedCrashId)
            DiagnosticsSettings.autoSend = savedAutoSend
            AutoBugReporter.autoCaptureEnabled = savedAutoCapture
        }

        // Constructing AutoBugReporter must not perform a synchronous launch scan.
        let reporter = AutoBugReporter(reporter: .shared)
        XCTAssertNil(reporter.pendingCrashPrompt)

        // Dying-process crash capture remains synchronous and durable on disk.
        let id = try XCTUnwrap(
            reporter.captureEvent(
                kind: .crash,
                title: "Synchronous durability crash \(UUID().uuidString)",
                message: "Fatal signal test"
            )
        )
        capturedId = id

        XCTAssertNotNil(DiagnosticsStore.load(id: id))
        XCTAssertEqual(DiagnosticsStore.loadUnacknowledgedCrashId(), id)
        XCTAssertEqual(reporter.pendingCrashPrompt?.id, id)
    }

    @MainActor
    func testBenchmarkAsyncDiagnosticsRefreshMainActorLatencyWith50Reports() async throws {
        let suiteName = "DiagnosticsBench.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let savedCrashId = DiagnosticsStore.loadUnacknowledgedCrashId()
        let prefix = "bench-async-\(UUID().uuidString)"
        var savedIds: [String] = []

        defer {
            for id in savedIds {
                _ = DiagnosticsStore.delete(id: id)
            }
            _ = DiagnosticsStore.saveUnacknowledgedCrashId(savedCrashId)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let encoder = JSONEncoder()
        let sampleDetail = (0 ..< 40).map { "frame #\($0) at Linkpoint.Renderer.draw() + 0x100" }.joined(separator: "\n")
        for i in 0 ..< 50 {
            let id = "\(prefix)-\(String(format: "%02d", i))"
            let report = BugReport(
                id: id,
                epochMs: 1_700_000_000_000 + Int64(i * 1000),
                platform: "ios",
                appVersion: "2.0.0",
                kind: i == 0 ? .crash : .error,
                title: "Async benchmark report #\(i)",
                detail: sampleDetail,
                logTail: ["I/bench: line 1", "I/bench: line 2"],
                context: ["grid": "agni"]
            )
            let data = try encoder.encode(report)
            let json = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertTrue(DiagnosticsStore.save(id: id, json: json))
            savedIds.append(id)
        }

        let iterations = 5
        let syncStart = ProcessInfo.processInfo.systemUptime
        for _ in 0 ..< iterations {
            _ = DiagnosticsReporter.shared.pendingReports()
            _ = DiagnosticsReporter.shared.pendingCount
            AutoBugReporter.shared.refreshPendingCrashPrompt()
        }
        let syncMainActorElapsed = ProcessInfo.processInfo.systemUptime - syncStart

        let store = SessionLifecycleStore(defaults: defaults)
        let asyncStart = ProcessInfo.processInfo.systemUptime
        for _ in 0 ..< iterations {
            store.refreshDiagnosticsState()
        }
        let asyncMainActorElapsed = ProcessInfo.processInfo.systemUptime - asyncStart

        await store.waitForDiagnosticsRefresh()
        await AutoBugReporter.shared.flushBackgroundIO()

        XCTAssertGreaterThanOrEqual(store.diagnosticsPendingReports.count, 50)
        XCTAssertEqual(
            store.diagnosticsPendingCount,
            store.diagnosticsPendingReports.count + DiagnosticsReporter.shared.fallbackPendingCount
        )
        XCTAssertLessThan(asyncMainActorElapsed, syncMainActorElapsed)
    }

    func testDiagnosticsStoreByteCapTotalAndReclaimPreserveNewestAndProtected() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-diagnostics-bytecap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ name: String, _ bytes: Int) throws {
            try Data(repeating: 0x61, count: bytes)
                .write(to: dir.appendingPathComponent(name))
        }
        // Oldest-first ids (epochMs prefix), plus the marker file.
        try write("1000-ios-1-aaaa.json", 400)
        try write("2000-ios-2-bbbb.json", 400)
        try write("3000-ios-3-cccc.json", 400)
        try write(DiagnosticsStore.unacknowledgedCrashIdFileName, 20)
        XCTAssertEqual(DiagnosticsStore.totalBytes(in: dir), 1220)
        XCTAssertEqual(AutoBugReporter.defaultMaxReportsDirBytes, 20 * 1024 * 1024)
        XCTAssertEqual(AutoBugReporter.constrainedMaxReportsDirBytes, 4 * 1024 * 1024)

        // Reclaim only touches reclaimable ids, oldest first, and
        // never the newest report or the protected crash.
        let reclaimed = DiagnosticsStore.reclaimBytes(
            10_000,
            reclaimableIds: ["1000-ios-1-aaaa", "2000-ios-2-bbbb", "3000-ios-3-cccc"],
            protectedId: "2000-ios-2-bbbb",
            in: dir
        )
        XCTAssertEqual(reclaimed.filesRemoved, 1)
        XCTAssertEqual(reclaimed.bytesFreed, 400)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("1000-ios-1-aaaa.json").path
        ))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("2000-ios-2-bbbb.json").path
        ))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("3000-ios-3-cccc.json").path
        ))

        // Byte cap: non-positive disables; a tight cap deletes
        // oldest unprotected reports but keeps newest + marker.
        XCTAssertEqual(
            DiagnosticsStore.prune(maxBytes: 0, protectedId: nil, in: dir), 0
        )
        let deleted = DiagnosticsStore.prune(
            maxBytes: 500, protectedId: "2000-ios-2-bbbb", in: dir
        )
        XCTAssertEqual(deleted, 0)
        XCTAssertEqual(DiagnosticsStore.totalBytes(in: dir), 820)
        let deletedUnprotected = DiagnosticsStore.prune(
            maxBytes: 500, protectedId: nil, in: dir
        )
        XCTAssertEqual(deletedUnprotected, 1)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent("3000-ios-3-cccc.json").path
        ))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(
                DiagnosticsStore.unacknowledgedCrashIdFileName
            ).path
        ))
        XCTAssertEqual(DiagnosticsStore.totalBytes(in: dir), 420)
        // Non-positive reclaim is a no-op.
        XCTAssertEqual(
            DiagnosticsStore.reclaimBytes(
                0, reclaimableIds: ["3000-ios-3-cccc"], in: dir
            ),
            DiagnosticsReclaimResult()
        )
    }

    // Session 1497 (Android 44541f07): frame-less native traces
    // seed the fingerprint on a normalized trace head, not the
    // title alone — same crash groups across devices, different
    // top frame differs, neither collides with the synthetic
    // title-only seed.
    func testNativeCrashFingerprintUsesTraceHeadNotTitleAlone() {
        func tombstone(pc: String, fault: String, topSymbol: String) -> String {
            """
            signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr \(fault)
            backtrace:
                #00 pc \(pc)  /data/app/app.linkpoint.viewer/lib/arm64/libfilament-jni.so (\(topSymbol)+128)
                #01 pc 00000000004a2b3c  /data/app/app.linkpoint.viewer/lib/arm64/libfilament-jni.so (Engine::render+64)
                #02 pc 00000000001c4d5e  /apex/com.android.runtime/lib64/bionic/libc.so (__pthread_start(void*)+264)
            """
        }
        let title = "Native Crash (SIG11) in app.linkpoint.viewer"
        func fingerprint(detail: String) -> String {
            AutoBugReporter.fingerprint(
                kind: .crash,
                exceptionClass: "Native Crash (SIG11)",
                title: title,
                detail: detail
            )
        }
        let first = fingerprint(detail: tombstone(
            pc: "00000000003f1a2b", fault: "0x0000000000000010",
            topSymbol: "FTexture::destroy"
        ))
        // Same crash, different device: different pc/fault
        // pointer, same symbols.
        let sameCrashOtherDevice = fingerprint(detail: tombstone(
            pc: "00000000009e77c0", fault: "0x0000000000000028",
            topSymbol: "FTexture::destroy"
        ))
        XCTAssertEqual(first, sameCrashOtherDevice)
        // Different top frame: different crash.
        let differentTopFrame = fingerprint(detail: tombstone(
            pc: "00000000003f1a2b", fault: "0x0000000000000010",
            topSymbol: "MaterialCompiler::compile"
        ))
        XCTAssertNotEqual(first, differentTopFrame)
        // Synthetic seed shape (title only, no trace) must not
        // collide with a real tombstone.
        XCTAssertNotEqual(first, fingerprint(detail: ""))
        // Naked signal report still seeds on the signal.
        XCTAssertNotEqual(
            fingerprint(detail: "Process received SIGSEGV."),
            fingerprint(detail: "")
        )
        // Apple callStackSymbols frames group the same way:
        // addresses and offsets stripped, _sigtramp skipped.
        func appleStack(address: String, offset: Int, topSymbol: String) -> String {
            """
            *** Terminating app due to uncaught exception
            0   CoreFoundation   \(address) __exceptionPreprocess + 164
            1   libsystem_platform.dylib   0x00000001a2b3c4d5 _sigtramp + 56
            2   Linkpoint   0x0000000102c3d4e5 \(topSymbol) + \(offset)
            """
        }
        let appleFirst = fingerprint(detail: appleStack(
            address: "0x0000000198a7b6c5", offset: 128,
            topSymbol: "$s9Linkpoint6renderyyF"
        ))
        XCTAssertEqual(appleFirst, fingerprint(detail: appleStack(
            address: "0x0000000191112223", offset: 256,
            topSymbol: "$s9Linkpoint6renderyyF"
        )))
        XCTAssertNotEqual(appleFirst, fingerprint(detail: appleStack(
            address: "0x0000000198a7b6c5", offset: 128,
            topSymbol: "$s9Linkpoint7compileyyF"
        )))
        // A detail with no trace head keeps the title seed.
        XCTAssertEqual(
            AutoBugReporter.nativeTraceHead(detail: "Connection reset by peer"),
            ""
        )
    }

    // Session 1498 (Android d9ea7928): persisted breadcrumbs +
    // session context for previous-run crash reports.
    func testPersistedSessionContextRoundTripsRedactsAndGatesByExitTime() throws {
        let exitMs: Int64 = 1_797_600_000_000
        let context = PersistedSessionContext(
            savedAtMs: exitMs - 5_000,
            currentScreen: "WORLD",
            regionName: "Ahern",
            connectionState: "CONNECTED",
            breadcrumbs: [
                AutoBugBreadcrumb(
                    timestampMs: exitMs - 60_000,
                    category: "nav",
                    message: "Screen: WORLD"
                ),
                AutoBugBreadcrumb(
                    timestampMs: exitMs - 30_000,
                    category: "net",
                    message: "token=should_redact_123"
                ),
            ],
            telemetryLines: ["password=hunter2secret"]
        )
        let data = try JSONEncoder().encode(context.sanitized())
        let parsed = try JSONDecoder().decode(
            PersistedSessionContext.self, from: data
        ).sanitized()
        XCTAssertEqual(parsed.currentScreen, "WORLD")
        XCTAssertEqual(parsed.regionName, "Ahern")
        XCTAssertEqual(parsed.breadcrumbs.count, 2)
        XCTAssertFalse(parsed.breadcrumbs[1].message.contains("should_redact_123"))
        XCTAssertFalse(parsed.telemetryLines[0].contains("hunter2secret"))
        // Attaches to the exit it preceded; not to a later
        // unrelated exit, and a context saved after relaunch
        // never attaches backwards.
        XCTAssertNotNil(parsed.forExit(exitTimestampMs: exitMs))
        XCTAssertNil(parsed.forExit(exitTimestampMs: exitMs + 48 * 60 * 60 * 1000))
        var afterRelaunch = context
        afterRelaunch.savedAtMs = exitMs + 10 * 60_000
        XCTAssertNil(afterRelaunch.forExit(exitTimestampMs: exitMs))

        // Enrichment fills absent keys, appends breadcrumbs,
        // never overwrites capture-time values, and is
        // idempotent via the attached marker.
        let crash = BugReport(
            id: "1-ios-1-abc",
            epochMs: exitMs,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .crash,
            title: "Native Crash (SIG11)",
            detail: "signal 11",
            logTail: ["last line"],
            context: ["region": "CaptureRegion"]
        )
        let enriched = try XCTUnwrap(
            AutoBugReporter.enrichedReport(crash, with: parsed)
        )
        XCTAssertEqual(enriched.context["screen"], "WORLD")
        XCTAssertEqual(enriched.context["region"], "CaptureRegion")
        XCTAssertEqual(enriched.context["previousRunContext"], "attached")
        XCTAssertTrue(enriched.logTail.contains("[nav] Screen: WORLD"))
        XCTAssertNil(AutoBugReporter.enrichedReport(enriched, with: parsed))

        // Persist-on-breadcrumb + load round-trip in a temp
        // directory; noteCurrentScreen dedupes and persists.
        let savedAutoSend = DiagnosticsSettings.autoSend
        DiagnosticsSettings.autoSend = false
        defer { DiagnosticsSettings.autoSend = savedAutoSend }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("s1498-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reporter = AutoBugReporter(
            reporter: .shared,
            sessionContextDirectory: directory
        )
        XCTAssertNil(reporter.previousRunContext)
        reporter.noteCurrentScreen("WORLD")
        reporter.noteCurrentScreen("WORLD")
        reporter.noteCurrentScreen("  ")
        XCTAssertEqual(reporter.currentScreen, "WORLD")
        XCTAssertEqual(
            reporter.breadcrumbs.filter { $0.category == "nav" }.count, 1
        )
        let loaded = try XCTUnwrap(
            AutoBugReporter.loadPersistedSessionContext(in: directory)
        )
        XCTAssertEqual(loaded.currentScreen, "WORLD")
        XCTAssertTrue(
            loaded.breadcrumbs.contains { $0.message == "Screen: WORLD" }
        )
        // A fresh reporter over the same directory loads the
        // previous run's context before overwriting it.
        let relaunched = AutoBugReporter(
            reporter: .shared,
            sessionContextDirectory: directory
        )
        XCTAssertEqual(relaunched.previousRunContext?.currentScreen, "WORLD")
    }

    func testHostContextProviderAttachOnceAndSnapshot739() throws {
        // Blank/nil store values become the absent marker;
        // real values are trimmed, never emptied.
        let blank = AutoBugReporter.hostSnapshot(
            gridName: "  ", avatarName: nil, regionName: "",
            connectionState: nil, layoutPack: " classic "
        )
        XCTAssertEqual(blank.gridName, "—")
        XCTAssertEqual(blank.avatarName, "—")
        XCTAssertEqual(blank.regionName, "—")
        XCTAssertEqual(blank.connectionState, "—")
        XCTAssertEqual(blank.layoutPack, "classic")
        let live = AutoBugReporter.hostSnapshot(
            gridName: "agni", avatarName: " Kal ",
            regionName: "Haven", connectionState: "connected",
            layoutPack: nil
        )
        XCTAssertEqual(live.avatarName, "Kal")
        XCTAssertEqual(live.regionName, "Haven")

        // First attach wins; a repeated root onAppear (new
        // scene) neither replaces the provider nor persists
        // again through a swapped closure.
        let savedAutoSend = DiagnosticsSettings.autoSend
        DiagnosticsSettings.autoSend = false
        defer { DiagnosticsSettings.autoSend = savedAutoSend }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("c739-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let reporter = AutoBugReporter(
            reporter: .shared,
            sessionContextDirectory: directory
        )
        XCTAssertTrue(reporter.attachContextProviderIfNeeded { live })
        XCTAssertFalse(reporter.attachContextProviderIfNeeded { blank })
        reporter.noteCurrentScreen("tab:world")
        let loaded = try XCTUnwrap(
            AutoBugReporter.loadPersistedSessionContext(in: directory)
        )
        XCTAssertEqual(loaded.currentScreen, "tab:world")
        XCTAssertEqual(loaded.gridName, "agni")
        XCTAssertEqual(loaded.regionName, "Haven")
        XCTAssertEqual(loaded.connectionState, "connected")
    }

    func testDeferredPreviousContextLoad741() throws {
        // Exactly-once claim; consume blocks any late load.
        var policy = PreviousRunContextLoadPolicy()
        XCTAssertTrue(policy.claimLoad())
        XCTAssertFalse(policy.claimLoad())
        var consumedFirst = PreviousRunContextLoadPolicy()
        consumedFirst.consume()
        XCTAssertFalse(consumedFirst.claimLoad())

        // A reporter over a directory holding a previous
        // run's context returns it on first read even though
        // init deferred the load to the IO queue, and a
        // breadcrumb persist cannot overwrite it unread.
        let savedAutoSend = DiagnosticsSettings.autoSend
        DiagnosticsSettings.autoSend = false
        defer { DiagnosticsSettings.autoSend = savedAutoSend }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("c741-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        let previous = PersistedSessionContext(
            savedAtMs: 1_700_000_000_000,
            currentScreen: "WORLD"
        )
        try JSONEncoder().encode(previous).write(
            to: directory.appendingPathComponent(
                AutoBugReporter.sessionContextFileName
            )
        )
        let reporter = AutoBugReporter(
            reporter: .shared,
            sessionContextDirectory: directory
        )
        reporter.noteCurrentScreen("tab:chat")
        XCTAssertEqual(reporter.previousRunContext?.currentScreen, "WORLD")
        // Second claim is a no-op: still the loaded value,
        // never re-read from this run's overwritten file.
        reporter.loadPreviousRunContextIfNeeded()
        XCTAssertEqual(reporter.previousRunContext?.currentScreen, "WORLD")
    }

    func testGitHubBugReportBuilderCurrentDeviceDescriptionMatchesPlatform() {
        let description = GitHubBugReportBuilder.currentDeviceDescription()
        XCTAssertFalse(description.isEmpty)
        #if canImport(UIKit)
            XCTAssertFalse(description.hasPrefix("Headless"))
            XCTAssertTrue(description.contains("(") && description.contains(")"))
        #elseif os(macOS)
            XCTAssertTrue(description.hasPrefix("Mac (macOS "))
            XCTAssertTrue(description.contains(ProcessInfo.processInfo.operatingSystemVersionString))
            XCTAssertFalse(description.contains("Headless"))
        #else
            XCTAssertTrue(description.hasPrefix("Headless ("))
            XCTAssertTrue(description.contains(ProcessInfo.processInfo.operatingSystemVersionString))
        #endif
    }

    func testBugReportNoticeLabelsMirrorAndroidNotices() {
        let labels = BugReportNoticeLabels.english
        XCTAssertEqual(
            labels.crashAnnouncementText(title: "SIGSEGV"),
            "Crash detected from previous session: SIGSEGV"
        )
        XCTAssertEqual(
            labels.crashAnnouncementText(title: "  "),
            "Crash detected from previous session"
        )
        XCTAssertEqual(
            labels.diagnosticTestTitleText,
            "Diagnostic test bug report"
        )
        XCTAssertEqual(
            labels.diagnosticTestMessageText,
            "Triggered manually from Diagnostics to verify "
                + "automatic bug capture and sanitization."
        )
        XCTAssertEqual(labels.detailStackTraceText, "Stack Trace")
        // Blank / raw-key catalog values degrade to English.
        var broken = labels
        broken.detailStackTrace = ""
        broken.diagnosticTestTitle =
            "shell.bug_report.diagnostic_test_title"
        XCTAssertEqual(broken.detailStackTraceText, "Stack Trace")
        XCTAssertEqual(
            broken.diagnosticTestTitleText,
            "Diagnostic test bug report"
        )
        // Typed keys match the catalog convention.
        XCTAssertEqual(
            L10n.Shell.BugReport.allKeys.map(\.rawValue),
            [
                "shell.bug_report.crash_announcement",
                "shell.bug_report.detail_stack_trace",
                "shell.bug_report.diagnostic_test_message",
                "shell.bug_report.diagnostic_test_title",
                "shell.bug_report.manual_general",
                "shell.bug_report.manual_notes_title",
                "shell.bug_report.saved_notes_title",
                "shell.bug_report.saved_title_fallback",
                "shell.bug_report.upload_all_sent",
                "shell.bug_report.upload_auth_rejected_many",
                "shell.bug_report.upload_configure_endpoint",
                "shell.bug_report.upload_failed_many",
                "shell.bug_report.upload_ingest_key_missing_many",
                "shell.bug_report.upload_sent_many",
                "shell.bug_report.upload_sent_some_queued",
            ]
        )
    }

    // MARK: - BugReportTitleLabels (mirror cycle 812/813)

    func testBugReportTitleLabels() {
        let labels = BugReportTitleLabels.english
        XCTAssertEqual(
            labels.manualTitle(notes: "  "),
            "Manual Bug Report (General)"
        )
        XCTAssertEqual(
            labels.manualTitle(notes: "Crash on login"),
            "Manual Bug Report (Crash on login)"
        )
        XCTAssertEqual(
            labels.savedTitle(notes: ""),
            "Bug Report (Saved)"
        )
        // Excerpt is grapheme-safe and trimmed.
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(
            labels.manualTitle(notes: long),
            "Manual Bug Report ("
                + String(repeating: "a", count: 48) + ")"
        )
        // Blank / raw-key catalog values degrade to English.
        var broken = labels
        broken.manualNotesTitle = ""
        broken.savedTitleFallback =
            "shell.bug_report.saved_title_fallback"
        XCTAssertEqual(
            broken.manualTitle(notes: "x"),
            "Manual Bug Report (x)"
        )
        XCTAssertEqual(
            broken.savedTitle(notes: ""),
            "Bug Report (Saved)"
        )
    }

    // MARK: - BugReportUploadLabels (session 1636)

    func testBugReportUploadLabels() {
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            BugReportUploadLabels.summary(
                for: .allSent, in: en
            ),
            "All captured reports have already been sent."
        )
        // Singular exact form needs the compiled stringsdict;
        // the raw-catalog fallback prefers "other".
        XCTAssertTrue(
            BugReportUploadLabels.summary(
                for: .sent(1), in: en
            ).contains("Sent 1")
        )
        XCTAssertEqual(
            BugReportUploadLabels.summary(
                for: .sent(3), in: en
            ),
            "Sent 3 bug reports to reporting endpoint."
        )
        XCTAssertEqual(
            BugReportUploadLabels.summary(
                for: .sentSomeQueued(sent: 2, queued: 1),
                in: en
            ),
            "Sent 2 reports; 1 remain queued."
        )
        XCTAssertTrue(
            BugReportUploadLabels.summary(
                for: .failed(queued: 1), in: en
            ).contains("Failed to send 1")
        )
        XCTAssertTrue(
            BugReportUploadLabels.summary(
                for: .authRejected, in: en
            ).contains("HTTP 401")
        )
        XCTAssertTrue(
            BugReportUploadLabels.summary(
                for: .configureEndpoint, in: en
            ).contains("HTTPS")
        )
        XCTAssertTrue(
            BugReportUploadLabels.summary(
                for: .ingestKeyMissing, in: en
            ).contains("Ingest key")
        )
    }
}

// MARK: - TeleportMilestoneStateLabels (mirror cycle 887)

final class TeleportMilestoneStateLabelsTests: XCTestCase {
    func testEnglishDefaultsAndLabelMapping() {
        let labels = TeleportMilestoneStateLabels.english
        XCTAssertEqual(labels.completed, "Completed")
        XCTAssertEqual(labels.failed, "Failed")
        XCTAssertEqual(labels.inProgress, "In progress")
        XCTAssertEqual(labels.pending, "Pending")
        XCTAssertEqual(labels.label(for: .completed),
                       "Completed")
        XCTAssertEqual(labels.label(for: .failed), "Failed")
        XCTAssertEqual(labels.label(for: .inProgress),
                       "In progress")
        XCTAssertEqual(labels.label(for: .pending),
                       "Pending")
    }

    func testResolveLocalizesAndDegradesPerField() {
        let de = TeleportMilestoneStateLabels.resolve { key in
            switch key {
            case L10n.Shell.Teleport.milestoneStateCompleted:
                return "Abgeschlossen"
            case L10n.Shell.Teleport.milestoneStateFailed:
                return "Fehlgeschlagen"
            case L10n.Shell.Teleport.milestoneStateInProgress:
                return "In Bearbeitung"
            case L10n.Shell.Teleport.milestoneStatePending:
                return "Ausstehend"
            default:
                return key.rawValue
            }
        }
        XCTAssertEqual(de.completed, "Abgeschlossen")
        XCTAssertEqual(de.failed, "Fehlgeschlagen")
        XCTAssertEqual(de.inProgress, "In Bearbeitung")
        XCTAssertEqual(de.pending, "Ausstehend")
        for bad in ["",
                    "shell.teleport.milestone_state_pending",
                    "teleport_milestone_state_pending",
                    "Bad %1$@", "Bad\u{0007}State"] {
            let degraded =
                TeleportMilestoneStateLabels.resolve { _ in bad }
            XCTAssertEqual(degraded, .english)
        }
    }

    func testTypedKeysAndAllKeys() {
        XCTAssertEqual(
            L10n.Shell.Teleport.milestoneStateCompleted
                .rawValue,
            "shell.teleport.milestone_state_completed"
        )
        XCTAssertEqual(
            L10n.Shell.Teleport.milestoneStateFailed.rawValue,
            "shell.teleport.milestone_state_failed"
        )
        XCTAssertEqual(
            L10n.Shell.Teleport.milestoneStateInProgress
                .rawValue,
            "shell.teleport.milestone_state_in_progress"
        )
        XCTAssertEqual(
            L10n.Shell.Teleport.milestoneStatePending
                .rawValue,
            "shell.teleport.milestone_state_pending"
        )
        for key in [L10n.Shell.Teleport.milestoneStateCompleted,
                    L10n.Shell.Teleport.milestoneStateFailed,
                    L10n.Shell.Teleport
                        .milestoneStateInProgress,
                    L10n.Shell.Teleport.milestoneStatePending] {
            XCTAssertTrue(
                L10n.Shell.Teleport.allKeys.contains(key)
            )
        }
    }
}

/// s1898: companion alt-monitor badge policy
/// (Android 02746f9c + 3a86f1f7).
final class Session1898CompanionAltBadgeTests: XCTestCase {
    func testCompactLabelAndUnreadStateSplit() {
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy
                .visualLabel(activeCount: 2),
            "Alts \u{00B7} 2"
        )
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy
                .accessibilityLabel(activeCount: 2),
            "Alts \u{00B7} 2"
        )
        for count in [0, 1, 3, 0] {
            XCTAssertEqual(
                CompanionAltMonitorBadgePolicy
                    .accessibilityValue(unreadCount: count),
                "\(count) unread"
            )
            // Unread never expands the compact label.
            XCTAssertEqual(
                CompanionAltMonitorBadgePolicy
                    .visualLabel(activeCount: 2),
                "Alts \u{00B7} 2"
            )
        }
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy.openActionLabel,
            "Open Alt Monitor"
        )
    }

    func testVisibilityHighlightAndClamping() {
        XCTAssertTrue(CompanionAltMonitorBadgePolicy
            .isVisible(activeCount: 1, collapseSecondary: false))
        XCTAssertFalse(CompanionAltMonitorBadgePolicy
            .isVisible(activeCount: 0, collapseSecondary: false))
        XCTAssertFalse(CompanionAltMonitorBadgePolicy
            .isVisible(activeCount: 2, collapseSecondary: true))
        XCTAssertTrue(CompanionAltMonitorBadgePolicy
            .hasUnread(unreadCount: 1))
        XCTAssertFalse(CompanionAltMonitorBadgePolicy
            .hasUnread(unreadCount: 0))
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy
                .accessibilityValue(unreadCount: -2),
            "0 unread"
        )
    }

    func testLimitMessageFromCapSingularPlural() {
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy.limitMessage(),
            CompanionAltMonitorBadgePolicy.limitMessage(
                limit: CompanionAltMonitorBadgePolicy
                    .maxCompanionSessions)
        )
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy.limitMessage(limit: 1),
            "Up to 1 companion alt can be monitored at once."
        )
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy.limitMessage(limit: 2),
            "Up to 2 companion alts can be monitored at once."
        )
        XCTAssertEqual(
            CompanionAltMonitorBadgePolicy.limitMessage(limit: 7),
            "Up to 7 companion alts can be monitored at once."
        )
    }
}

/// Mirror cycle 1024: companion start-gate guard order
/// (Android CompanionSessionManager.startCompanion).
final class Mirror1024CompanionStartGateTests: XCTestCase {
    private func decide(
        scope: String = "alt@example",
        primary: String = "main@example",
        local: Bool = false,
        terms: Bool = true,
        password: Bool = true,
        monitored: Bool = false,
        count: Int = 0
    ) -> CompanionStartGatePolicy.Decision {
        CompanionStartGatePolicy.evaluate(
            accountScope: scope,
            primaryAccountScope: primary,
            isLocalGrid: local,
            termsAccepted: terms,
            hasSavedPassword: password,
            isAlreadyMonitored: monitored,
            monitoredCount: count
        )
    }

    func testGuardPrecedenceMatchesAndroid() {
        // Primary match wins over every later guard, and
        // the scope comparison ignores case.
        XCTAssertEqual(
            decide(scope: "Main@Example", terms: false,
                   password: false, monitored: true,
                   count: 9),
            .matchesPrimaryAccount
        )
        XCTAssertEqual(
            decide(terms: false, password: false),
            .termsNotAccepted
        )
        XCTAssertEqual(
            decide(password: false, monitored: true),
            .missingSavedPassword
        )
    }

    func testLocalGridSkipsTermsAndPassword() {
        XCTAssertEqual(
            decide(local: true, terms: false,
                   password: false),
            .started(accountScope: "alt@example")
        )
    }

    func testAlreadyActiveBeforeCapThenStarted() {
        XCTAssertEqual(
            decide(monitored: true, count: 2),
            .alreadyActive(accountScope: "alt@example")
        )
        XCTAssertEqual(decide(count: 2), .limitReached)
        XCTAssertEqual(
            decide(count: 1),
            .started(accountScope: "alt@example")
        )
    }
}

// MARK: - Gesture wait seconds active locale (s2037)

final class GestureWaitSecondsFormatterTests: XCTestCase {
    private let enUS = Locale(identifier: "en_US")
    private let deDE = Locale(identifier: "de_DE")

    func testFieldAndPreviewTextUseLocaleSeparator() {
        XCTAssertEqual(
            GestureWaitSecondsFormatter.fieldText(1.5, locale: enUS), "1.50"
        )
        XCTAssertEqual(
            GestureWaitSecondsFormatter.fieldText(1.5, locale: deDE), "1,50"
        )
        XCTAssertEqual(
            GestureWaitSecondsFormatter.previewText(1.5, locale: deDE), "1,5"
        )
        XCTAssertEqual(
            GestureWaitSecondsFormatter.fieldText(.nan, locale: deDE), "0,00"
        )
    }

    func testParseAcceptsLocaleSeparatorAndPastedDot() {
        XCTAssertEqual(
            GestureWaitSecondsFormatter.parse("1,5", locale: deDE), 1.5
        )
        XCTAssertEqual(
            GestureWaitSecondsFormatter.parse("1.5", locale: deDE), 1.5
        )
        XCTAssertEqual(
            GestureWaitSecondsFormatter.parse(" 2.25 ", locale: enUS), 2.25
        )
        XCTAssertEqual(
            GestureWaitSecondsFormatter.parse("0", locale: deDE), 0
        )
    }

    func testParseRejectsAmbiguousAndInvalid() {
        // Both separators: ambiguous grouping, never guess.
        XCTAssertNil(GestureWaitSecondsFormatter.parse("1.234,5", locale: deDE))
        XCTAssertNil(GestureWaitSecondsFormatter.parse("1,5", locale: enUS))
        XCTAssertNil(GestureWaitSecondsFormatter.parse("", locale: deDE))
        XCTAssertNil(GestureWaitSecondsFormatter.parse("-1,5", locale: deDE))
        XCTAssertNil(GestureWaitSecondsFormatter.parse("abc", locale: deDE))
        XCTAssertNil(GestureWaitSecondsFormatter.parse("inf", locale: enUS))
    }
}

// MARK: - Chat display preferences (mirror cycle 1126)

final class ChatDisplayPrefsPolicyTests: XCTestCase {
    func testFontSizeScalesAndKeysMatchAndroid() {
        XCTAssertEqual(ChatFontSize.small.scale, 0.85, accuracy: 1e-9)
        XCTAssertEqual(ChatFontSize.medium.scale, 1.0, accuracy: 1e-9)
        XCTAssertEqual(ChatFontSize.large.scale, 1.15, accuracy: 1e-9)
        XCTAssertEqual(ChatFontSize.huge.scale, 1.30, accuracy: 1e-9)
        XCTAssertEqual(ChatFontSize.fromKey("small"), .small)
        XCTAssertEqual(ChatFontSize.fromKey(" HUGE "), .huge)
        XCTAssertEqual(ChatFontSize.fromKey("bogus"), .medium)
        XCTAssertEqual(ChatFontSize.fromKey(nil), .medium)
        XCTAssertEqual(ChatDisplayPrefs.fontSizeKey, "chat_font_size")
        XCTAssertEqual(
            ChatDisplayPrefs.showTimestampsKey, "show_chat_timestamps"
        )
        XCTAssertEqual(
            ChatDisplayPrefs.showTimestampSecondsKey,
            "show_chat_timestamp_seconds"
        )
    }

    func testScaledPointSize() {
        // Android vector: 14pt base, medium identity, small 0.85x.
        XCTAssertEqual(
            ChatDisplayPrefsPolicy.scaledPointSize(
                basePt: 14, fontSize: .medium
            ), 14, accuracy: 1e-9
        )
        XCTAssertEqual(
            ChatDisplayPrefsPolicy.scaledPointSize(
                basePt: 14, fontSize: .small
            ), 14 * 0.85, accuracy: 1e-9
        )
        XCTAssertEqual(
            ChatDisplayPrefsPolicy.scaledPointSize(
                basePt: 14, fontSize: .huge
            ), 14 * 1.30, accuracy: 1e-9
        )
        XCTAssertEqual(
            ChatDisplayPrefsPolicy.scaledPointSize(
                basePt: .nan, fontSize: .large
            ), 0
        )
        XCTAssertEqual(
            ChatDisplayPrefsPolicy.scaledPointSize(
                basePt: -5, fontSize: .large
            ), 0
        )
    }

    func testTimestampVisibilityAndSeconds() {
        // Android vector: 2026-01-15 14:22:08 UTC, en_GB.
        let ms: Int64 = 1_768_486_928_000
        let utc = TimeZone(secondsFromGMT: 0)!
        let gb = Locale(identifier: "en_GB")
        XCTAssertNil(ChatDisplayPrefsPolicy.timestampText(
            timestampMs: ms,
            prefs: ChatDisplayPrefs(
                showChatTimestamps: false,
                showChatTimestampSeconds: true
            ),
            locale: gb, timeZone: utc
        ))
        let short = ChatDisplayPrefsPolicy.timestampText(
            timestampMs: ms, prefs: ChatDisplayPrefs(),
            locale: gb, timeZone: utc
        )
        XCTAssertEqual(short, "14:22")
        let medium = ChatDisplayPrefsPolicy.timestampText(
            timestampMs: ms,
            prefs: ChatDisplayPrefs(showChatTimestampSeconds: true),
            locale: gb, timeZone: utc
        )
        XCTAssertEqual(medium, "14:22:08")
    }

    func testDefaultsMatchAndroid() {
        let prefs = ChatDisplayPrefs()
        XCTAssertEqual(prefs.chatFontSize, .medium)
        XCTAssertTrue(prefs.showChatTimestamps)
        XCTAssertFalse(prefs.showChatTimestampSeconds)
    }
}

final class QueuedChatBubblePolicyTests: XCTestCase {
    func testCancelGuardAndStatusKeys() {
        XCTAssertTrue(QueuedChatBubblePolicy.showsCancel(
            status: .pending, hasCancelHandler: true))
        XCTAssertTrue(QueuedChatBubblePolicy.showsCancel(
            status: .failed, hasCancelHandler: true))
        XCTAssertFalse(QueuedChatBubblePolicy.showsCancel(
            status: .sending, hasCancelHandler: true))
        XCTAssertFalse(QueuedChatBubblePolicy.showsCancel(
            status: .pending, hasCancelHandler: false))
        XCTAssertEqual(QueuedChatStatus.pending.statusKey,
                       "chat_queued_will_send_on_reconnect")
        XCTAssertTrue(QueuedChatStatus.failed.usesErrorAccent)
        XCTAssertFalse(QueuedChatStatus.sending.usesErrorAccent)
    }

    func testQuietAndBubbleSurfaces() {
        let quiet = QueuedChatBubblePolicy.surface(
            isQuietCard: true, hostBottomRuleWidthPt: 0.5)
        XCTAssertEqual(quiet.borderAlpha, 0)
        XCTAssertEqual(quiet.bottomRuleWidthPt, 1)
        XCTAssertEqual(quiet.startAccentBarWidthPt, 3)
        XCTAssertNil(quiet.maxWidthPt)
        XCTAssertEqual(quiet.chromeContrastFloor, 3.0)
        let wide = QueuedChatBubblePolicy.surface(
            isQuietCard: true, hostBottomRuleWidthPt: 2.5)
        XCTAssertEqual(wide.bottomRuleWidthPt, 2.5)
        let garbage = QueuedChatBubblePolicy.surface(
            isQuietCard: true, hostBottomRuleWidthPt: .nan)
        XCTAssertEqual(garbage.bottomRuleWidthPt, 1)
        let bubble = QueuedChatBubblePolicy.surface(
            isQuietCard: false, hostBottomRuleWidthPt: 9)
        XCTAssertEqual(bubble.borderAlpha, 0.50)
        XCTAssertEqual(bubble.bottomRuleWidthPt, 0)
        XCTAssertEqual(bubble.startAccentBarWidthPt, 0)
        XCTAssertEqual(bubble.maxWidthPt, 320)
    }

    func testPrefsDriveTextSizeAndTimestamp() {
        let prefs = ChatDisplayPrefs(chatFontSize: .large)
        XCTAssertEqual(
            QueuedChatBubblePolicy.textPointSize(
                basePt: 16, prefs: prefs),
            18.4, accuracy: 0.0001)
        let hidden = ChatDisplayPrefs(showChatTimestamps: false)
        XCTAssertNil(QueuedChatBubblePolicy.headerTimestampText(
            enqueuedAtMs: 0, prefs: hidden,
            locale: Locale(identifier: "en_GB"),
            timeZone: TimeZone(secondsFromGMT: 0)!))
        XCTAssertNotNil(QueuedChatBubblePolicy.headerTimestampText(
            enqueuedAtMs: 0, prefs: ChatDisplayPrefs(),
            locale: Locale(identifier: "en_GB"),
            timeZone: TimeZone(secondsFromGMT: 0)!))
    }
}
