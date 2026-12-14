// Mirror cycle 565 — iOS translation of Android PR #573
// (merge 16c066df) "test(app): add layered Robolectric
// Compose UI tests and GMD instrumentation suite", at
// contract/policy level in iOS parameters: touch-first
// single-window SwiftUI scene, safe areas, scene lifecycle
// (scenePhase), UNUserNotificationCenter authorization,
// onOpenURL routing — no Android/macOS shell code copied.
//
// Contract mirrored: three test layers with distinct
// native/runtime requirements (host JVM UI tests with a
// native-graphics-free test Application; managed-device
// instrumentation for manifest components and JNI/native
// smoke; required-status-check gating with preflight skip
// when no app/core changes); the startup seam that makes
// the host layer possible (open Application, overridable
// initNativeGraphics() no-op in tests, everything else —
// bug reporter, host, image loader — still wired, in the
// pinned order); deep-link routing pins (secondlife://
// and maps.secondlife.com SLURLs become the pending login
// start location uri:Region&x&y&z, widget People selects
// People/Friends, voice action routes to World, granted
// notification permission never prompts); core login
// screen identifiers; native texture mip-chain shape
// (16x16 -> 5 levels, halving clamped at 1).
//
// iOS translation notes: Robolectric -> host XCTest with
// the native seam stubbed; Gradle Managed Device ->
// simulator XCUITest layer plus a device/Appetize native
// layer (Filament on Metal + linkpoint-base XCFramework
// instead of JNI .so); ASTC is the iOS texture format —
// ETC2/EAC is not a Metal-on-iOS format and is excluded,
// never silently substituted; manifest-component checks
// become Info.plist / entitlement declaration checks
// (URL schemes, background modes, app extensions).
//
// Origin defects NOT copied (named in
// docs/MIRROR-CYCLE-565.md): the voice-APM availability
// assertion is a tautology (assertTrue(available ||
// !available)); the instrumentation job's preflight skip
// still reports a passing required check, so "skipped"
// is indistinguishable from "passed" — here a skipped
// layer reports skipped, never passed; the test
// Application seam silently leaves isFilamentInitialized
// false with no recorded reason — here the stubbed seam
// records why; deep-link tests assert only the persisted
// start location, not that a malformed SLURL leaves it
// untouched — pinned here.
//
// UNVERIFIED-ON-APPLE (no Xcode on this VM); Appetize owed
// (G-565-2). Live wiring is G-565-1.

import Foundation

// MARK: - Test layers

/// The three verification layers, translated from the
/// Android Robolectric / GMD split to iOS parameters.
enum LayeredTestLayer: String, CaseIterable, Equatable {
    /// Host-process XCTest: pure policy + SwiftUI view
    /// hierarchy with native graphics stubbed at the seam.
    case hostUnit
    /// Simulator XCUITest: real scene lifecycle, onOpenURL
    /// delivery, notification authorization state, login
    /// screen identifiers in the single window.
    case simulatorUI
    /// Device (or Appetize) native smoke: Filament on
    /// Metal, linkpoint-base XCFramework, texture/voice
    /// native entry points actually load and run.
    case deviceNative

    /// Only the device layer may touch native graphics;
    /// the host layer must never load Filament/Metal.
    var requiresNativeGraphics: Bool {
        self == .deviceNative
    }

    /// Host layer runs anywhere; simulator layer needs a
    /// booted simulator; device layer needs hardware or
    /// the Appetize equivalent.
    var runtime: LayeredTestRuntime {
        switch self {
        case .hostUnit: return .hostProcess
        case .simulatorUI: return .simulator
        case .deviceNative: return .deviceOrAppetize
        }
    }

    /// Required status-check context, mirroring the
    /// Android ruleset addition. The device layer is the
    /// newly-required one; a layer that did not run must
    /// report `.skipped`, never a pass (defect not copied).
    var requiredCheckContext: String {
        switch self {
        case .hostUnit: return "verify / iOS Host Unit Tests"
        case .simulatorUI: return "verify / iOS Simulator UI Tests"
        case .deviceNative:
            return "verify / iOS Device Native & Filament Tests"
        }
    }
}

enum LayeredTestRuntime: String, Equatable {
    case hostProcess
    case simulator
    case deviceOrAppetize
}

/// Outcome of one layer in one CI run. `.skipped` is a
/// first-class result, distinct from `.passed`.
enum LayeredTestOutcome: String, Equatable {
    case passed
    case failed
    case skippedNoAppChanges
    case skippedRuntimeUnavailable

    var satisfiesRequiredCheck: Bool {
        // A docs-only / no-app-change skip satisfies the
        // gate (Android preflight behaviour, kept); a
        // runtime-unavailable skip does NOT — the layer
        // was owed and could not run.
        self == .passed || self == .skippedNoAppChanges
    }
}

enum LayeredTestStartupPolicy {
    /// Preflight gate: simulator/device layers run only
    /// when app, core, or material inputs changed; the
    /// host layer always runs (it is cheap and native-free).
    static func shouldRun(
        layer: LayeredTestLayer,
        appOrCoreChanged: Bool,
        runtimeAvailable: Bool
    ) -> LayeredTestOutcome? {
        // nil means "run it"; a value is the recorded skip.
        if layer != .hostUnit && !appOrCoreChanged {
            return .skippedNoAppChanges
        }
        if !runtimeAvailable {
            return .skippedRuntimeUnavailable
        }
        return nil
    }

    // MARK: - Startup seam

    /// Pinned production startup order. The native
    /// graphics step is the ONLY step a test host may
    /// stub; bug reporter, host, and image loader stay
    /// wired exactly as production (Android TestLinkpointApp
    /// contract), so host tests exercise real wiring.
    enum StartupStep: String, CaseIterable, Equatable {
        case bugReporterInstall
        case flushPendingReportsBlocking
        case nativeGraphicsInit
        case hostConstruction
        case imageLoaderInstall
        case localeSnapshot
    }

    /// Failure handling per step: host construction
    /// failure is captured synchronously to disk, then
    /// rethrown (the app cannot run without the host;
    /// issue #577 class). Image-loader failure is
    /// captured and swallowed. Native graphics failure
    /// is recorded as state, not thrown.
    enum StartupFailureMode: Equatable {
        case captureSyncAndRethrow
        case captureAndContinue
        case recordStateAndContinue
        case mustNotFailSilently
    }

    static func failureMode(
        for step: StartupStep
    ) -> StartupFailureMode {
        switch step {
        case .hostConstruction: return .captureSyncAndRethrow
        case .imageLoaderInstall: return .captureAndContinue
        case .nativeGraphicsInit: return .recordStateAndContinue
        case .bugReporterInstall, .flushPendingReportsBlocking,
             .localeSnapshot:
            return .mustNotFailSilently
        }
    }

    /// What a test host stubs, and the reason it must
    /// record (Android left the reason implicit in a
    /// comment and the initialized flag simply false).
    struct NativeSeamStub: Equatable {
        let stubbedStep: StartupStep
        let reason: String
        /// Steps that must still run in the test host.
        let stillWired: [StartupStep]
    }

    static let hostTestSeam = NativeSeamStub(
        stubbedStep: .nativeGraphicsInit,
        reason: "Filament/Metal native libraries are absent "
            + "in the host test process",
        stillWired: StartupStep.allCases.filter {
            $0 != .nativeGraphicsInit
        }
    )

    /// The seam is valid only if exactly the native step
    /// is stubbed and every other step remains wired in
    /// production order.
    static func seamIsValid(_ stub: NativeSeamStub) -> Bool {
        stub.stubbedStep == .nativeGraphicsInit
            && !stub.reason.isEmpty
            && stub.stillWired
            == StartupStep.allCases.filter {
                $0 != .nativeGraphicsInit
            }
    }

    // MARK: - Deep-link routing pins

    /// Where an incoming URL / widget / notification
    /// action lands in the single iOS window.
    enum DeepLinkDestination: Equatable {
        /// Persist as pending login start location; the
        /// login screen consumes it (disconnected state).
        case pendingLoginStartLocation(String)
        /// Select the People tab, Friends sub-tab.
        case peopleFriends
        /// Select the World tab (voice UI entry).
        case world
        /// Not a routable link: leave all state untouched.
        case ignored
    }

    /// secondlife://Region/x/y/z and
    /// https://maps.secondlife.com/secondlife/Region/x/y/z
    /// both become uri:Region&x&y&z. Coordinates are
    /// integers; a malformed link is ignored and must not
    /// clobber a previously persisted start location
    /// (pin the Android tests lacked).
    static func route(urlString: String) -> DeepLinkDestination {
        let trimmed = urlString.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let lower = trimmed.lowercased()
        let path: String
        if lower.hasPrefix("secondlife://") {
            path = String(trimmed.dropFirst("secondlife://".count))
        } else if lower.hasPrefix(
            "https://maps.secondlife.com/secondlife/"
        ) {
            path = String(trimmed.dropFirst(
                "https://maps.secondlife.com/secondlife/".count
            ))
        } else if lower.hasPrefix(
            "http://maps.secondlife.com/secondlife/"
        ) {
            path = String(trimmed.dropFirst(
                "http://maps.secondlife.com/secondlife/".count
            ))
        } else {
            return .ignored
        }
        let parts = path.split(
            separator: "/", omittingEmptySubsequences: false
        )
        guard parts.count == 4,
              !parts[0].isEmpty,
              let x = Int(parts[1]),
              let y = Int(parts[2]),
              let z = Int(parts[3]),
              (0 ... 512).contains(x),
              (0 ... 512).contains(y),
              z >= 0
        else { return .ignored }
        let region = String(parts[0])
            .replacingOccurrences(of: "%20", with: " ")
        guard !region.contains("&") else { return .ignored }
        return .pendingLoginStartLocation(
            "uri:\(region)&\(x)&\(y)&\(z)"
        )
    }

    /// Widget / notification action routing (Android
    /// PresenceWidget PEOPLE and voice-UI action pins).
    static func route(action: String) -> DeepLinkDestination {
        switch action {
        case "presenceWidget.people": return .peopleFriends
        case "voice.openVoiceUI": return .world
        default: return .ignored
        }
    }

    // MARK: - Notification authorization

    /// UNUserNotificationCenter authorization states,
    /// reduced to the prompt decision. Granted (incl.
    /// provisional/ephemeral) never prompts — the Android
    /// POST_NOTIFICATIONS pin; denied never re-prompts
    /// (Settings is the only route back on iOS).
    enum NotificationAuthorization: String, Equatable {
        case notDetermined
        case authorized
        case provisional
        case ephemeral
        case denied
    }

    static func shouldPromptForNotifications(
        _ status: NotificationAuthorization
    ) -> Bool {
        status == .notDetermined
    }

    // MARK: - Core screen identifiers

    /// Login screen accessibility identifiers the
    /// simulator layer asserts, mirroring the Android
    /// Compose test tags. Stable strings, never localized.
    static let loginIdentifiers = [
        "login_grid_selector",
        "login_name_input",
        "login_password_input",
        "login_password_visibility_button",
        "login_tos_checkbox",
    ]

    /// Layout-pack header identifier pattern
    /// (login_header_<pack>), asserted across a live
    /// layout switch without relaunch.
    static func loginHeaderIdentifier(pack: String) -> String? {
        let slug = pack.lowercased()
        guard !slug.isEmpty,
              slug.allSatisfy({
                  $0.isLetter || $0.isNumber || $0 == "_"
              })
        else { return nil }
        return "login_header_\(slug)"
    }

    // MARK: - Native smoke expectations

    /// Texture formats the device layer may smoke-test
    /// on iOS. ETC2/EAC (Android pin) is excluded: it is
    /// not a Metal-on-iOS format and must not be silently
    /// substituted with another format's byte sizes.
    enum NativeTextureFormat: String, CaseIterable, Equatable {
        case astc4x4
        case bc7 // Mac Catalyst / Apple silicon only
    }

    /// Mip-chain dimensions: halve each level, clamp at
    /// 1, stop at 1x1. 16x16 -> 5 levels (Android pin).
    static func mipChainDimensions(
        width: Int, height: Int
    ) -> [(width: Int, height: Int)] {
        guard width > 0, height > 0 else { return [] }
        var levels: [(width: Int, height: Int)] = []
        var w = width
        var h = height
        while true {
            levels.append((width: w, height: h))
            if w == 1 && h == 1 { break }
            w = max(1, w / 2)
            h = max(1, h / 2)
        }
        return levels
    }

    /// Native availability probe result must be asserted
    /// as a real expectation. A probe that returns
    /// "unknown" is a failure to probe, not a pass
    /// (Android tautology defect, not copied).
    enum NativeProbeResult: Equatable {
        case available
        case unavailable(reason: String)
        case probeFailed
    }

    static func probeSatisfiesSmoke(
        _ result: NativeProbeResult,
        availabilityRequired: Bool
    ) -> Bool {
        switch result {
        case .available: return true
        case .unavailable:
            return !availabilityRequired
        case .probeFailed: return false
        }
    }

    // MARK: - Declaration checks (manifest -> plist)

    /// Info.plist / entitlement declarations the
    /// simulator layer verifies, translated from the
    /// Android manifest-component instrumentation:
    /// URL schemes the app claims, and the rule that
    /// internal components are never exported.
    static let claimedURLSchemes = ["secondlife", "sl", "hop"]

    static func declarationIsValid(
        schemes: [String],
        internalComponentsExported: Bool
    ) -> Bool {
        !internalComponentsExported
            && claimedURLSchemes.allSatisfy(schemes.contains)
    }
}
