import Foundation

// Mirror cycle 591 (iOS): RLVa run + sit lock contract.
//
// Origin: Android PR #796 (merge 1eac544c, head
// d365f747) "Enforce RLVa run and sit locks end-to-end
// (@alwaysrun, @temprun, @sitground, @sittp)":
// - RlvaEngine: canAlwaysRun() / canTempRun() /
//   canSitGround() gates and maxSitDistanceMeters()
//   (bare @sittp = 1.5 m; minimum non-negative
//   @sittp:<dist> across all restricting objects;
//   null when unrestricted or RLVa disabled).
// - Owner-say handler: @alwaysrun=n clears the Always
//   Run preference, @temprun=n clears transient sprint,
//   FAST_AT / FAST_LEFT / FAST_UP are stripped and
//   locomotion.isRunning cleared when no run is
//   allowed, SetAlwaysRun is re-synced, AgentUpdate is
//   sent when connected and flags were stripped.
// - setAlwaysRun(true) is rejected with an error notice
//   under @alwaysrun=n; effective run = (preference &&
//   canAlwaysRun) || (transient && canTempRun).
// - setMovement masks transient sprint with canTempRun
//   and persistent run with canAlwaysRun (joystick
//   detent and autopilot > 8 m fall back to walking).
// - sitOn enforces 3D avatar-to-target distance
//   against maxSitDistanceMeters with 1e-3 m epsilon;
//   @sit:<uuid>=force bypasses @sit=n and @sittp.
//   sitOnGround rejects under @sitground=n. @unsit=n
//   still blocks leaving a seat in both paths.
// - UI: Always Run toggle disabled + lock badge +
//   locked accessibility state, ground-sit chip gated
//   on canSit && canSitGround, action-sheet sit gated
//   with inline RLVa notice, audit labels "Always Run
//   locked" / "Sprint locked" / "Sit locked" /
//   "Ground sit locked" / "Sit <= X.Xm", emergency
//   clear and disable-RLVa always enabled.
//
// iOS audit at dc879479: code search temprun = 0,
// sitground = 0, sittp = 0, canSit = 0 - the shell has
// no run/sit lock contract. Credited, not duplicated:
// RlvaSharedFolderPolicy (shared-folder tree),
// LocomotionSnapshot / MovementDispatch /
// WorldMovementPad (locomotion surface the live wiring
// will gate through this policy).
//
// Defects not copied:
// - Android sitOn fails OPEN when the target or avatar
//   position is unknown under @sittp; here an unknown
//   or non-finite avatar distance blocks (fail closed),
//   force-sit excepted.
// - Android's action sheet gates on camera hit
//   distance, which is not the avatar-to-target
//   distance the core enforces; here every sit gate
//   takes avatar distance explicitly.
// - Android accepts @sittp:inf (Float infinity passes
//   >= 0); here non-finite distances are ignored like
//   negative and unparseable ones.
//
// iOS parameters (translation, not copy): touch,
// single-window, safe areas, strict lifecycle. The
// Always Run toggle and ground-sit chip keep 44pt
// targets inside the safe area, show a lock badge, and
// expose the "Locked by RLVa" VoiceOver state; the
// touch joystick run detent is suppressed under
// @temprun=n; the sit action lives in the single-
// window action sheet with the inline limit notice.
// A restriction arriving while the scene is not active
// is applied locally at once, but SetAlwaysRun /
// AgentUpdate sends are deferred to scene activation -
// nothing is sent from the background. No entitlement
// is claimed; the same vectors govern device and
// simulator slices (iosArm64 / iosSimulatorArm64).
// UNVERIFIED-ON-APPLE.

enum RlvaRunSitLockPolicy {
    static let bareSitTpMeters: Double = 1.5
    static let sitDistanceEpsilonMeters: Double = 0.001
    static let autopilotFastThresholdMeters: Double = 8.0
    static let minimumTouchTarget: Double = 44
    static let lockedStateLabel = "Locked by RLVa"
    static let alwaysRunRestrictedNotice =
        "Always Run is restricted by RLVa"

    /// Localized display form of `alwaysRunRestrictedNotice`
    /// (session 1534: the stored notice had no host surface).
    /// A nil locale keeps the shipped English wording
    /// byte-for-byte, like the other RLVa blocked notices.
    static func localizedAlwaysRunRestrictedNotice(
        locale: Locale?
    ) -> String {
        guard let locale else {
            return alwaysRunRestrictedNotice
        }
        return L10n.Shell.Rlva.alwaysRunRestrictedNotice
            .localized(in: locale)
    }

    static let emergencyClearAlwaysEnabled = true
    static let disableRlvaAlwaysEnabled = true
    static let localizationKeys = [
        "world_always_run_locked_cd",
        "world_always_run_state_locked",
        "world_rlva_locked_state",
        "world_action_sit_blocked_rlva",
        "world_action_sit_blocked_rlva_max",
    ]

    struct Restrictions: Equatable, Sendable {
        var enabled: Bool = true
        var alwaysRunLocked: Bool = false
        var tempRunLocked: Bool = false
        var sitLocked: Bool = false
        var sitGroundLocked: Bool = false
        var unsitLocked: Bool = false
        var sitTpKeysByObject: [[String]] = []

        var canAlwaysRun: Bool { !enabled || !alwaysRunLocked }
        var canTempRun: Bool { !enabled || !tempRunLocked }
        var canSit: Bool { !enabled || !sitLocked }
        var canSitGround: Bool { !enabled || !sitGroundLocked }
        var canUnsit: Bool { !enabled || !unsitLocked }
        var maxSitDistanceMeters: Double? {
            RlvaRunSitLockPolicy.maxSitDistanceMeters(
                enabled: enabled, keysByObject: sitTpKeysByObject
            )
        }
    }

    static func maxSitDistanceMeters(
        enabled: Bool, keysByObject: [[String]]
    ) -> Double? {
        guard enabled else { return nil }
        var limit: Double?
        for keys in keysByObject {
            for key in keys {
                let candidate: Double?
                if key == "sittp" {
                    candidate = bareSitTpMeters
                } else if key.hasPrefix("sittp:") {
                    let raw = String(key.dropFirst("sittp:".count))
                    if let value = Double(raw),
                       value.isFinite, value >= 0 {
                        candidate = value
                    } else {
                        candidate = nil
                    }
                } else {
                    candidate = nil
                }
                if let candidate {
                    limit = min(limit ?? candidate, candidate)
                }
            }
        }
        return limit
    }

    enum FastControl: Equatable, Sendable {
        case fastAt, fastLeft, fastUp
    }

    struct RunState: Equatable, Sendable {
        var alwaysRunPreference: Bool = false
        var transientRunActive: Bool = false
        var fastControls: Set<FastControl> = []
        var isRunning: Bool = false
    }

    static func effectiveRun(
        alwaysRunPreference: Bool, transientFast: Bool,
        restrictions: Restrictions
    ) -> Bool {
        (alwaysRunPreference && restrictions.canAlwaysRun)
            || (transientFast && restrictions.canTempRun)
    }

    enum SetAlwaysRunDecision: Equatable, Sendable {
        case allow
        case rejectLocked(notice: String)
    }

    static func setAlwaysRunDecision(
        enabled: Bool, restrictions: Restrictions
    ) -> SetAlwaysRunDecision {
        if enabled && !restrictions.canAlwaysRun {
            return .rejectLocked(notice: alwaysRunRestrictedNotice)
        }
        return .allow
    }

    struct RestrictionTransition: Equatable, Sendable {
        var state: RunState
        var setAlwaysRunToSync: Bool?
        var sendAgentUpdate: Bool
        var deferredUntilSceneActive: Bool
    }

    static func applyRestrictions(
        _ restrictions: Restrictions, to state: RunState,
        connected: Bool, sceneActive: Bool
    ) -> RestrictionTransition {
        var next = state
        var runStateCleared = false
        if !restrictions.canAlwaysRun && next.alwaysRunPreference {
            next.alwaysRunPreference = false
            runStateCleared = true
        }
        if !restrictions.canTempRun && next.transientRunActive {
            next.transientRunActive = false
            runStateCleared = true
        }
        let effective = effectiveRun(
            alwaysRunPreference: next.alwaysRunPreference,
            transientFast: next.transientRunActive,
            restrictions: restrictions
        )
        var fastStripped = false
        if !effective {
            if !next.fastControls.isEmpty {
                next.fastControls = []
                fastStripped = true
            }
            next.isRunning = false
        }
        let sync: Bool? = (runStateCleared || !effective)
            ? effective : nil
        let agentUpdate = connected && fastStripped
        return RestrictionTransition(
            state: next,
            setAlwaysRunToSync: connected ? sync : nil,
            sendAgentUpdate: agentUpdate,
            deferredUntilSceneActive: !sceneActive && (sync != nil || agentUpdate)
        )
    }

    struct MovementDecision: Equatable, Sendable {
        var transientRunActive: Bool
        var fastRequested: Bool
        var runActive: Bool
    }

    static func movementDecision(
        fast: Bool, alwaysRunPreference: Bool,
        movingHorizontally: Bool, restrictions: Restrictions
    ) -> MovementDecision {
        let allowedTransient = fast && restrictions.canTempRun
        let allowedAlways = alwaysRunPreference
            && restrictions.canAlwaysRun
        let fastRequested = allowedTransient || allowedAlways
        return MovementDecision(
            transientRunActive: allowedTransient && movingHorizontally,
            fastRequested: fastRequested,
            runActive: fastRequested && movingHorizontally
        )
    }

    static func autopilotFast(
        horizontalDistanceMeters: Double,
        restrictions: Restrictions
    ) -> Bool {
        horizontalDistanceMeters > autopilotFastThresholdMeters
            && restrictions.canTempRun
    }

    enum SitBlock: Equatable, Sendable {
        case sitLocked
        case groundSitLocked
        case tooFar(maxMeters: Double)
        case unknownDistance(maxMeters: Double)
        case unsitLocked
    }

    enum SitDecision: Equatable, Sendable {
        case allow
        case blocked(SitBlock)
    }

    static func sitOnDecision(
        restrictions: Restrictions,
        avatarDistanceMeters: Double?,
        isSeated: Bool, forceSit: Bool = false
    ) -> SitDecision {
        if !forceSit {
            if !restrictions.canSit {
                return .blocked(.sitLocked)
            }
            if let maxSit = restrictions.maxSitDistanceMeters {
                guard let distance = avatarDistanceMeters,
                      distance.isFinite, distance >= 0 else {
                    return .blocked(.unknownDistance(maxMeters: maxSit))
                }
                if distance > maxSit + sitDistanceEpsilonMeters {
                    return .blocked(.tooFar(maxMeters: maxSit))
                }
            }
        }
        if isSeated && !restrictions.canUnsit {
            return .blocked(.unsitLocked)
        }
        return .allow
    }

    static func sitOnGroundDecision(
        restrictions: Restrictions, isSeatedOrParented: Bool
    ) -> SitDecision {
        if !restrictions.canSit {
            return .blocked(.sitLocked)
        }
        if !restrictions.canSitGround {
            return .blocked(.groundSitLocked)
        }
        if isSeatedOrParented && !restrictions.canUnsit {
            return .blocked(.unsitLocked)
        }
        return .allow
    }

    static func alwaysRunToggleEnabled(
        restrictions: Restrictions
    ) -> Bool {
        restrictions.canAlwaysRun
    }

    static func groundSitChipEnabled(
        restrictions: Restrictions
    ) -> Bool {
        restrictions.canSit && restrictions.canSitGround
    }

    static func joystickRunDetent(
        stickActive: Bool, runDetent: Bool,
        restrictions: Restrictions
    ) -> Bool {
        stickActive && runDetent && restrictions.canTempRun
    }

    static func actionSheetSitEnabled(
        restrictions: Restrictions, avatarDistanceMeters: Double?
    ) -> Bool {
        sitOnDecision(
            restrictions: restrictions,
            avatarDistanceMeters: avatarDistanceMeters,
            isSeated: false
        ) == .allow
    }

    static func auditLabels(restrictions: Restrictions) -> [String] {
        var labels: [String] = []
        if !restrictions.canAlwaysRun {
            labels.append("Always Run locked")
        }
        if !restrictions.canTempRun {
            labels.append("Sprint locked")
        }
        if !restrictions.canSit {
            labels.append("Sit locked")
        }
        if !restrictions.canSitGround {
            labels.append("Ground sit locked")
        }
        if let maxSit = restrictions.maxSitDistanceMeters {
            labels.append(String(format: "Sit \u{2264} %.1fm", maxSit))
        }
        return labels
    }
}

// Session 1794: shared Sit-chip enable/lock helpers,
// Android 1b736aa3 (Theater mode reuses the cockpit
// helpers; WorldQuickTouchControls.kt:146-160 at
// 25da2f64). Android rlvaCanSitGround is
// canSit && canSitGround (WorldScreenStateHost:1822),
// i.e. groundSitChipEnabled here. iOS has no Theater
// surface and no live falling/jumping source yet
// (ClientAo flags default false, never faked), so the
// helpers take those inputs explicitly and the host
// feeds what exists. UNVERIFIED-ON-APPLE.
extension RlvaRunSitLockPolicy {
    /// Android `isSitChipEnabled`, verbatim.
    static func sitChipEnabled(
        isConnected: Bool,
        isSeated: Bool,
        restrictions: Restrictions,
        isFlying: Bool = false,
        isFalling: Bool = false,
        isJumping: Bool = false
    ) -> Bool {
        isConnected && !isFlying && !isFalling
            && !isJumping
            && groundSitChipEnabled(
                restrictions: restrictions
            )
            && (!isSeated || restrictions.canUnsit)
    }

    /// Android `isSitChipRlvaLocked`, verbatim (with
    /// rlvaCanSitGround expanded as above).
    static func sitChipRlvaLocked(
        isSeated: Bool,
        restrictions: Restrictions
    ) -> Bool {
        !groundSitChipEnabled(restrictions: restrictions)
            || (isSeated && !restrictions.canUnsit)
    }

    /// iOS posture chip is one Sit/Stand toggle, not
    /// Android separate chips: seated, the tap stands,
    /// so only connected + canUnsit gate it (a
    /// sit-ground lock must not trap the resident in
    /// the seat); unseated it is the Android Sit chip.
    static func postureChipEnabled(
        isConnected: Bool,
        isSeated: Bool,
        restrictions: Restrictions,
        isFlying: Bool = false,
        isFalling: Bool = false,
        isJumping: Bool = false
    ) -> Bool {
        if isSeated {
            return isConnected && restrictions.canUnsit
        }
        return sitChipEnabled(
            isConnected: isConnected,
            isSeated: false,
            restrictions: restrictions,
            isFlying: isFlying,
            isFalling: isFalling,
            isJumping: isJumping
        )
    }

    static func postureChipRlvaLocked(
        isSeated: Bool,
        restrictions: Restrictions
    ) -> Bool {
        if isSeated {
            return !restrictions.canUnsit
        }
        return sitChipRlvaLocked(
            isSeated: false, restrictions: restrictions
        )
    }
}
