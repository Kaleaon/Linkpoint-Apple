// Linkpoint for iOS — RLVa #RLV shared folders, gates,
// camera clamp, vision sphere (mirror cycle 456, STAGED).
//
// Swift translation of Android PR #114 FEATURE commit
// ec4793eb2e0bc27dc6c1676d71b1fb5962c3d902 (17 files
// +1417/-74, parent abbdd3dd77388387cfc8e0e6d4cbae73919d3254;
// merge ed89d920). HEAD form checked at Android 5cec0993:
// RlvaEngine.kt blob 42c63547 identical to the feature
// commit; CameraRig/ViewerSession later touches are CI fixes
// (052ce1a2, c92c46c3, 4bb38177), not RLVa. Landing BLOCKED
// on s896 execution-risk flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple, NOT re-asked. No Xcode — Apple
// proof pending, UNVERIFIED-ON-APPLE, honestly unwired:
// iOS today has NO RlvaEngine (Director/MacroConsole gate is
// AllowAll until U-42), so this is the pure policy half; the
// live session seam (owner-say intake, effect dispatch,
// rez/detach verbs) is base-candidate work (U-67) plus
// SessionBridge wiring at landing — see LANDING-NOTE.md.
//
// Exact Android contract mirrored:
// - normalizeOption: trim, trim '/', lowercase; restriction
//   keys are "behaviour" or "behaviour:normalizedOption".
// - hasException: explicit "behaviour:option" key present
//   (fixes tplure/sendim/recvim: a bare restriction plus a
//   per-sender exception now allows that sender; previously
//   isRestricted's bare-key match made exceptions dead).
// - New effects: findfolder (channel>0), attach/attachover/
//   attachall/attachallover=force (recursive x replaceExisting
//   matrix; non-force records an "attach" restriction),
//   detach/detachall=force (non-force "detach" restriction).
//   force matching is now case-insensitive (also sit/unsit/
//   tpto/setrot).
// - setsphere=n/add activates per-object sphere state, option
//   "distMin/distMax" or single "distMax" (>=0.1); =y/rem
//   clears. setsphere_distmin/distmax/valuemin/valuemax/
//   tint/mode accept force/n/add only, values clamped
//   (dist >=0, value/tint 0...1, mode 0...2, tint needs 3
//   components). @clear and releaseObject/clearAll drop
//   sphere state. Aggregate: distMin=min, distMax=min
//   (>=distMin), valueMin=max, valueMax=max, tint/mode from
//   the last config. Overlay alpha: inactive 0; else lerp
//   valueMin->valueMax over distMin...distMax (distMax at
//   least distMin+0.01), clamped 0...0.94.
// - Folder locks: canAttachSharedFolder = no bare
//   "sharedwear" and no exact attach/sharedwear lock on the
//   folder or any ancestor prefix; detach mirrors with
//   sharedunwear/detach. isFolderLocked = either denied.
// - Camera: camdistmin/camzoommin floor = MAX of values
//   >=0; camdistmax/camzoommax ceiling = MIN (floor lowered
//   from 0.25 to 0). CameraRig effective min/max clamp into
//   [0, MAX_DISTANCE], min never above max; zoom clamps,
//   mouselook entry only when no floor above MIN_DISTANCE,
//   mouselook exit only when ceiling > 0.05, exit distance
//   2.5 clamped; focus/preset/bookmark/reset/resolve clamp.
// - #RLV tree: root is a direct child of inventory root
//   named "#RLV" case-insensitively; resolve ignores/rejects
//   dot-folders at every segment; visible children are
//   non-blank, non-dot, name-sorted (snapshot children()).
//   getinv reply = child names comma-joined; getinvworn =
//   "|<selfMask>,<child>|<mask>,..." with 2-digit masks
//   (direct, descendant; 0 none, 1 none worn, 2 some, 3 all)
//   over effective asset types {5,13,6,49}, worn via item id
//   or link target. findfolder: &&-keywords all contained in
//   the lowercase relative path, BFS, dot subtrees excluded.
//   collect: BFS, relative lowercase paths, recursive flag.
// - Session gates: setenv blocks environment apply (error
//   notice), tplure accept gate, teleport-home needs both
//   tploc+tplm, fartouch touch gate (HUD/self-attached
//   exempt; dist > max + 0.001 refused), worn snapshot =
//   wearables + session attachments + COF items and targets.
//   Attach dispatch: attachmentPt 0 replace / 0x80 add;
//   wearable slot gates canAddOutfit (+canRemoveOutfit when
//   replacing); object types 6/49 rez; detach never removes
//   body parts, object detach needs canDetach.
// - UI gates: inventory/world-map locked placeholders with
//   emergency-clear + disable always reachable, hide names/
//   location, lure accept blocked, EEP/env locked, status
//   chips. Opt-in: disabled RLVa restricts nothing.
//
// iOS PARAMETERS (translation, never a macOS copy):
// - Touch, single-window: locked placeholders are full-screen
//   replacements inside the one window with safe-area insets;
//   emergency controls stay thumb-reachable and are never
//   gated. Vision sphere is a non-interactive overlay above
//   the Metal view, below HUD controls, alpha from policy.
// - Strict lifecycle: restriction/sphere state is session
//   state only — cleared on logout/disable, never persisted
//   across backgrounding into a stale lock.
// - InventorySnapshot lacks effective-asset-type/link-target
//   (base record fields), so those arrive as closures with
//   identity defaults — the bridge supplies real ones at
//   landing; nothing is invented shell-side.

import Foundation

/// Active `@setsphere` vision-sphere state (Android
/// `RlvaVisionSphereState`, Firestorm `RlvSphereEffect`).
struct RlvaVisionSphereState: Equatable {
    var active: Bool = false
    var distMinMeters: Float = 0
    var distMaxMeters: Float = 10
    var valueMin: Float = 0
    var valueMax: Float = 1
    var tintRed: Float = 0
    var tintGreen: Float = 0
    var tintBlue: Float = 0
    var mode: Int = 0

    static let inactive = RlvaVisionSphereState(active: false)

    /// Vignette alpha in [0, 0.94]; 0 when inactive.
    func overlayAlpha(cameraDistanceMeters: Float) -> Float {
        guard active else { return 0 }
        let dMin = max(distMinMeters, 0)
        let dMax = max(distMaxMeters, dMin + 0.01)
        let t = min(max((cameraDistanceMeters - dMin) / (dMax - dMin), 0), 1)
        let vMin = min(max(valueMin, 0), 1)
        let vMax = min(max(valueMax, 0), 1)
        return min(max(vMin + (vMax - vMin) * t, 0), 0.94)
    }
}

/// Effects added by PR #114 (existing reply/force effects
/// stay with the base engine seam).
enum RlvaSharedEffect: Equatable {
    case querySharedFolder(channel: Int, subPath: String, includeWornState: Bool)
    case findSharedFolder(channel: Int, criteria: String)
    case attachSharedFolder(subPath: String, recursive: Bool, replaceExisting: Bool)
    case detachSharedFolder(subPath: String, recursive: Bool)
}

/// One parsed `@behaviour[:option]=param` (or `@clear[:option]`) directive
/// extracted from an incoming RLVa owner-say message.
struct RlvaParsedCommand: Equatable {
    let behaviour: String
    let option: String
    let param: String
}

/// Pure parser for incoming RLVa owner-say lines (`@cmd1:opt=val,cmd2=val`).
enum RlvaCommandParser {
    /// Parses an owner-say message starting with `@` into one or more RLVa
    /// directives. Returns `[]` for non-RLVa chat lines (including normal
    /// `@Name hello` mentions or malformed lines) so non-RLVa chat is never
    /// suppressed from the local chat log.
    static func parseOwnerSay(_ text: String) -> [RlvaParsedCommand] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("@") else { return [] }
        let body = String(trimmed.dropFirst())
        guard !body.isEmpty else { return [] }

        let segments = body.split(separator: ",", omittingEmptySubsequences: false)
        var parsed: [RlvaParsedCommand] = []
        for rawSegment in segments {
            var token = rawSegment.trimmingCharacters(in: .whitespacesAndNewlines)
            if token.isEmpty { continue }
            if token.hasPrefix("@") {
                token = String(token.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !token.isEmpty else { return [] }

            let lhs: String
            let param: String
            if let eqIndex = token.firstIndex(of: "=") {
                lhs = String(token[..<eqIndex])
                param = String(token[token.index(after: eqIndex)...])
                    .trimmingCharacters(in: .whitespaces)
                guard !param.isEmpty else { return [] }
            } else {
                lhs = token
                param = ""
            }

            let rawBehaviour: String
            let option: String
            if let colonIndex = lhs.firstIndex(of: ":") {
                rawBehaviour = String(lhs[..<colonIndex])
                option = String(lhs[lhs.index(after: colonIndex)...])
                    .trimmingCharacters(in: .whitespaces)
            } else {
                rawBehaviour = lhs
                option = ""
            }

            let behaviour = rawBehaviour.trimmingCharacters(in: .whitespaces).lowercased()
            guard isValidBehaviourName(behaviour) else { return [] }
            if param.isEmpty && behaviour != "clear" {
                return []
            }
            parsed.append(RlvaParsedCommand(behaviour: behaviour, option: option, param: param))
        }
        return parsed
    }

    private static func isValidBehaviourName(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            (scalar >= "a" && scalar <= "z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "_"
                || scalar == "-"
        }
    }
}

/// Pure restriction store + gates (Android `RlvaEngine`
/// PR #114 delta). Value type: the session owns one copy.
struct RlvaRestrictionStore: Equatable {
    var enabled: Bool = false
    private(set) var byObject: [UUID: Set<String>] = [:]
    /// Per-option exceptions (`@behaviour:option=add`), kept
    /// apart from restrictions so a targeted `=n` can never
    /// read back as an exception (session 2033).
    private(set) var exceptionsByObject: [UUID: Set<String>] = [:]
    private(set) var sphereByObject: [UUID: RlvaVisionSphereState] = [:]

    static func normalizeOption(_ option: String) -> String {
        option.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()
    }

    private mutating func applyRestriction(object: UUID, behaviour: String,
                                           option: String, param: String) {
        let norm = Self.normalizeOption(option)
        let key = norm.isEmpty ? behaviour : "\(behaviour):\(norm)"
        // Session 2033 (Android 2850d7a6 RlvaRestrictionStore):
        // a per-option =add/=rem is an exception and lives in
        // exceptionsByObject; =n/=y and bare =add/=rem are
        // restrictions. One shared set made @sendim:<uuid>=n
        // indistinguishable from @sendim:<uuid>=add.
        let p = param.lowercased()
        let isException = !norm.isEmpty && (p == "add" || p == "rem")
        switch p {
        case "n", "add":
            if isException {
                exceptionsByObject[object, default: []].insert(key)
            } else {
                byObject[object, default: []].insert(key)
            }
        case "y", "rem":
            if isException {
                exceptionsByObject[object]?.remove(key)
                if exceptionsByObject[object]?.isEmpty == true {
                    exceptionsByObject[object] = nil
                }
            } else {
                byObject[object]?.remove(key)
                if byObject[object]?.isEmpty == true { byObject[object] = nil }
            }
        default:
            break
        }
    }

    /// Handle one parsed `@behaviour:option=param` command for
    /// the PR #114 surface; returns effects to dispatch.
    /// Other behaviours fall through to plain restriction.
    mutating func handle(object: UUID, behaviour rawBehaviour: String,
                         option: String, param: String) -> [RlvaSharedEffect] {
        let behaviour = rawBehaviour.lowercased()
        let force = param.caseInsensitiveCompare("force") == .orderedSame
        switch behaviour {
        case "clear":
            if option.isEmpty {
                byObject[object] = nil
                exceptionsByObject[object] = nil
                sphereByObject[object] = nil
            } else {
                byObject[object] = byObject[object]?.filter {
                    $0.range(of: option, options: .caseInsensitive) == nil
                }
                if byObject[object]?.isEmpty == true { byObject[object] = nil }
                exceptionsByObject[object] = exceptionsByObject[object]?.filter {
                    $0.range(of: option, options: .caseInsensitive) == nil
                }
                if exceptionsByObject[object]?.isEmpty == true {
                    exceptionsByObject[object] = nil
                }
                if option.range(of: "setsphere", options: .caseInsensitive) != nil
                    || option.range(of: "sphere", options: .caseInsensitive) != nil {
                    sphereByObject[object] = nil
                }
            }
        case "getinv":
            if let ch = Int(param), ch > 0 {
                return [.querySharedFolder(channel: ch, subPath: option, includeWornState: false)]
            }
        case "getinvworn":
            if let ch = Int(param), ch > 0 {
                return [.querySharedFolder(channel: ch, subPath: option, includeWornState: true)]
            }
        case "findfolder":
            if let ch = Int(param), ch > 0 {
                return [.findSharedFolder(channel: ch, criteria: option)]
            }
        case "attach", "attachover", "attachall", "attachallover":
            if force {
                return [.attachSharedFolder(
                    subPath: option,
                    recursive: behaviour.hasPrefix("attachall"),
                    replaceExisting: !behaviour.hasSuffix("over")
                )]
            }
            applyRestriction(object: object, behaviour: "attach",
                             option: option, param: param)
        case "detach", "detachall":
            if force {
                return [.detachSharedFolder(subPath: option,
                                            recursive: behaviour == "detachall")]
            }
            applyRestriction(object: object, behaviour: "detach",
                             option: option, param: param)
        case "setsphere":
            handleSetSphere(object: object, option: option, param: param)
        case "setsphere_distmin", "setsphere_distmax",
             "setsphere_valuemin", "setsphere_valuemax",
             "setsphere_tint", "setsphere_mode":
            handleSetSphereParam(object: object, behaviour: behaviour,
                                 option: option, param: param)
        default:
            applyRestriction(object: object, behaviour: behaviour,
                             option: option, param: param)
        }
        return []
    }

    private mutating func handleSetSphere(object: UUID, option: String, param: String) {
        switch param.lowercased() {
        case "n", "add":
            applyRestriction(object: object, behaviour: "setsphere",
                             option: "", param: "n")
            var updated = sphereByObject[object] ?? RlvaVisionSphereState(active: true)
            updated.active = true
            if !option.isEmpty {
                let parts = option.split(separator: "/").compactMap { Float($0) }
                if parts.count >= 2 {
                    updated.distMinMeters = max(parts[0], 0)
                    updated.distMaxMeters = max(parts[1], max(parts[0], 0))
                } else if parts.count == 1 {
                    updated.distMaxMeters = max(parts[0], 0.1)
                }
            }
            sphereByObject[object] = updated
        case "y", "rem":
            byObject[object] = byObject[object]?.filter {
                $0 != "setsphere" && !$0.hasPrefix("setsphere:")
            }
            if byObject[object]?.isEmpty == true { byObject[object] = nil }
            sphereByObject[object] = nil
        default:
            break
        }
    }

    private mutating func handleSetSphereParam(object: UUID, behaviour: String,
                                               option: String, param: String) {
        let p = param.lowercased()
        guard p == "force" || p == "n" || p == "add" else { return }
        var cur = sphereByObject[object] ?? RlvaVisionSphereState(active: true)
        switch behaviour {
        case "setsphere_distmin":
            if let v = Float(option) { cur.distMinMeters = max(v, 0) }
        case "setsphere_distmax":
            if let v = Float(option) { cur.distMaxMeters = max(v, 0) }
        case "setsphere_valuemin":
            if let v = Float(option) { cur.valueMin = min(max(v, 0), 1) }
        case "setsphere_valuemax":
            if let v = Float(option) { cur.valueMax = min(max(v, 0), 1) }
        case "setsphere_mode":
            if let v = Int(option) { cur.mode = min(max(v, 0), 2) }
        case "setsphere_tint":
            let rgb = option.split(separator: "/").compactMap { Float($0) }
            if rgb.count >= 3 {
                cur.tintRed = min(max(rgb[0], 0), 1)
                cur.tintGreen = min(max(rgb[1], 0), 1)
                cur.tintBlue = min(max(rgb[2], 0), 1)
            }
        default:
            break
        }
        sphereByObject[object] = cur
    }

    mutating func releaseObject(_ object: UUID) {
        byObject[object] = nil
        exceptionsByObject[object] = nil
        sphereByObject[object] = nil
    }

    mutating func clearAll() {
        byObject.removeAll()
        exceptionsByObject.removeAll()
        sphereByObject.removeAll()
    }

    func isRestricted(_ behaviour: String, option: String = "") -> Bool {
        guard enabled else { return false }
        let b = behaviour.lowercased()
        let norm = Self.normalizeOption(option)
        let exact = norm.isEmpty ? b : "\(b):\(norm)"
        return byObject.values.contains { $0.contains(b) || $0.contains(exact) }
    }

    /// Explicit per-option exception (`@behaviour:option=add`).
    /// Reads the exceptions map only: a targeted restriction
    /// (`@behaviour:option=n`) is never an exception.
    func hasException(_ behaviour: String, option: String) -> Bool {
        guard enabled else { return false }
        let norm = Self.normalizeOption(option)
        guard !norm.isEmpty else { return false }
        let exact = "\(behaviour.lowercased()):\(norm)"
        return exceptionsByObject.values.contains { $0.contains(exact) }
    }

    /// True when any per-resident `@behaviour:<uuid>=add`
    /// exception is active (Android hasUuidException).
    func hasUuidException(_ behaviour: String) -> Bool {
        guard enabled else { return false }
        let prefix = "\(behaviour.lowercased()):"
        for set in exceptionsByObject.values {
            for key in set where key.hasPrefix(prefix) {
                let option = String(key.dropFirst(prefix.count))
                if !option.isEmpty && UUID(uuidString: option) != nil {
                    return true
                }
            }
        }
        return false
    }

    private func isRestrictedExact(_ behaviour: String, option: String) -> Bool {
        let norm = Self.normalizeOption(option)
        guard !norm.isEmpty else { return false }
        let exact = "\(behaviour.lowercased()):\(norm)"
        return byObject.values.contains { $0.contains(exact) }
    }

    // MARK: Gates (PR #114 delta + corrected exceptions)

    func canSetEnvironment() -> Bool { !isRestricted("setenv") }
    func canOpenInventory() -> Bool { !isRestricted("showinv") }
    func canOpenWorldMap() -> Bool { !isRestricted("showworldmap") }
    func canShowNames() -> Bool {
        !isRestricted("shownames") && !isRestricted("shownametags")
    }

    func canShowLocation() -> Bool { !isRestricted("showloc") }

    /// True when nearby chat may be received/shown
    /// (`@recvchat=n` blocks it; Android
    /// RlvaEngine.canReceiveChat, session 1792).
    /// Feeds the c937 overhead chat-bubble gate;
    /// Android applies it to bubbles only, not to
    /// the chat list, and iOS matches that scope.
    func canReceiveChat() -> Bool { !isRestricted("recvchat") }

    /// True when worn HUDs may be displayed (`@showhud=n` hides
    /// all worn HUDs; Android RlvaEngine.canShowHud, cycle 723).
    func canShowHud() -> Bool { !isRestricted("showhud") }

    /// True when the worn HUD `hudObjectId` may be touched.
    /// Blocked while `@showhud=n` is active, or while
    /// `@touchhud=n` / `@touchall=n` is active without a
    /// matching `@touchhud:<uuid>=add` exception. A nil id
    /// probes the global lock (notice state), so it is false
    /// under a touch lock even if some HUD is excepted.
    func canTouchHud(hudObjectId: UUID? = nil) -> Bool {
        guard enabled else { return true }
        guard canShowHud() else { return false }
        // Targeted @touchhud:<uuid>=n blocks that HUD even
        // with no bare lock and no exception (Android
        // canTouchHud exact check, session 2033).
        if let hudObjectId,
           isRestrictedExact("touchhud", option: hudObjectId.uuidString) {
            return false
        }
        guard isRestricted("touchhud") || isRestricted("touchall") else {
            return true
        }
        guard let hudObjectId else { return false }
        return hasException("touchhud", option: hudObjectId.uuidString)
    }

    /// True when a non-HUD world object may be touched.
    /// `@touchall=n` blocks every touch; `@touchhud=n` and
    /// `@showhud=n` govern worn HUDs only and never block
    /// world objects, and the per-HUD `@touchhud:<uuid>=add`
    /// exception does not except world objects.
    func canTouchWorldObject() -> Bool {
        guard enabled else { return true }
        return !isRestricted("touchall")
    }

    /// `@fartouch:<metres>=n` reach ceiling: the smallest
    /// finite value >= 0 across issuing objects, or nil when
    /// no usable limit is set (session 1531; the gate policy
    /// `RlvaUiGateDecision.touchAllowed` and the c754 notice
    /// policy both predate any host seam reading this).
    func maxTouchDistanceMeters() -> Float? {
        guard enabled else { return nil }
        var limit: Float?
        for set in byObject.values {
            for k in set where k.hasPrefix("fartouch:") {
                if let d = Float(k.drop(while: { $0 != ":" }).dropFirst()),
                   d.isFinite, d >= 0 {
                    limit = min(limit ?? d, d)
                }
            }
        }
        return limit
    }

    /// Android canPerformExceptable: a targeted
    /// `@behaviour:<uuid>=n` blocks that target outright;
    /// otherwise a bare lock blocks everyone except a
    /// per-target `=add` exception. A nil target probes
    /// the bare lock only.
    func canPerformExceptable(_ behaviour: String, targetId: UUID?) -> Bool {
        guard enabled else { return true }
        if let targetId,
           isRestrictedExact(behaviour, option: targetId.uuidString) {
            return false
        }
        return !isRestricted(behaviour)
            || (targetId != nil
                && hasException(behaviour, option: targetId!.uuidString))
    }

    func canAcceptTeleportLure(senderId: UUID? = nil) -> Bool {
        canPerformExceptable("tplure", targetId: senderId)
    }

    /// `@share` inventory-share gate (Android canShare).
    func canShare(recipientId: UUID? = nil) -> Bool {
        canPerformExceptable("share", targetId: recipientId)
    }

    /// True when sharing is unrestricted or at least one
    /// resident is excepted (Android canShareWithAnyResident).
    func canShareWithAnyResident() -> Bool {
        if !isRestricted("share") { return true }
        return hasUuidException("share")
    }

    /// Session 1895 (Android RlvaEngine.canSendChat):
    /// `sendchat` restricts channel 0 only; explicit
    /// channels always send.
    func canSendChat(channel: Int = 0) -> Bool {
        channel == 0 ? !isRestricted("sendchat") : true
    }

    /// Session 1895 (Android RlvaEngine.canReceiveChat).
    func canReceiveChat() -> Bool {
        !isRestricted("recvchat")
    }

    func canSendIm(targetId: UUID? = nil) -> Bool {
        canPerformExceptable("sendim", targetId: targetId)
    }

    func canReceiveIm(senderId: UUID? = nil) -> Bool {
        canPerformExceptable("recvim", targetId: senderId)
    }

    /// Teleport-home needs both location and landmark allowed.
    func canTeleportHome() -> Bool {
        !isRestricted("tploc") && !isRestricted("tplm")
    }

    // MARK: Outfit & Attachment Gates (`@addoutfit`, `@remoutfit`, `@detach`)

    /// True when adding an outfit layer (or any outfit item if `layer` is nil/blank)
    /// is permitted. Defaults to allow-all when RLVa is disabled.
    func canAddOutfit(layer: String? = nil) -> Bool {
        guard enabled else { return true }
        if isRestricted("addoutfit") { return false }
        if let layer {
            let norm = Self.normalizeOption(layer)
            if !norm.isEmpty && isRestricted("addoutfit", option: norm) {
                return false
            }
        }
        return true
    }

    /// True when removing an outfit layer (or any outfit item if `layer` is nil/blank)
    /// is permitted. Defaults to allow-all when RLVa is disabled.
    func canRemoveOutfit(layer: String? = nil) -> Bool {
        guard enabled else { return true }
        if isRestricted("remoutfit") { return false }
        if let layer {
            let norm = Self.normalizeOption(layer)
            if !norm.isEmpty && isRestricted("remoutfit", option: norm) {
                return false
            }
        }
        return true
    }

    /// True when detaching an attachment (optionally matching `itemId`) is permitted.
    /// Defaults to allow-all when RLVa is disabled.
    func canDetach(itemId: UUID? = nil) -> Bool {
        guard enabled else { return true }
        if isRestricted("detach") { return false }
        if let itemId, isRestricted("detach", option: itemId.uuidString) {
            return false
        }
        return true
    }

    /// True when both adding and removing outfit layers globally are permitted.
    func canModifyOutfit() -> Bool {
        canAddOutfit(layer: nil) && canRemoveOutfit(layer: nil)
    }

    private func folderPathPrefixes(_ folderPath: String) -> [String] {
        let segments = Self.normalizeOption(folderPath)
            .split(separator: "/").filter { !$0.isEmpty }
        var out: [String] = []
        var acc = ""
        for seg in segments {
            acc = acc.isEmpty ? String(seg) : "\(acc)/\(seg)"
            out.append(acc)
        }
        return out
    }

    func canAttachSharedFolder(_ folderPath: String) -> Bool {
        guard enabled else { return true }
        if isRestricted("sharedwear") { return false }
        return !folderPathPrefixes(folderPath).contains {
            isRestrictedExact("attach", option: $0)
                || isRestrictedExact("sharedwear", option: $0)
        }
    }

    func canDetachSharedFolder(_ folderPath: String) -> Bool {
        guard enabled else { return true }
        if isRestricted("sharedunwear") { return false }
        return !folderPathPrefixes(folderPath).contains {
            isRestrictedExact("detach", option: $0)
                || isRestrictedExact("sharedunwear", option: $0)
        }
    }

    func isFolderLocked(_ folderPath: String) -> Bool {
        !canAttachSharedFolder(folderPath) || !canDetachSharedFolder(folderPath)
    }

    // MARK: Camera distance limits

    /// `@camdistmax`/`@camzoommax` ceiling: min of values >= 0.
    func maxCameraDistanceMeters() -> Float? {
        guard enabled else { return nil }
        var limit: Float?
        for set in byObject.values {
            for k in set where k.hasPrefix("camdistmax:") || k.hasPrefix("camzoommax:") {
                if let d = Float(k.drop(while: { $0 != ":" }).dropFirst()), d >= 0 {
                    limit = min(limit ?? d, d)
                }
            }
        }
        return limit
    }

    /// `@camdistmin`/`@camzoommin` floor: max of values >= 0.
    func minCameraDistanceMeters() -> Float? {
        guard enabled else { return nil }
        var limit: Float?
        for set in byObject.values {
            for k in set where k.hasPrefix("camdistmin:") || k.hasPrefix("camzoommin:") {
                if let d = Float(k.drop(while: { $0 != ":" }).dropFirst()), d >= 0 {
                    limit = max(limit ?? d, d)
                }
            }
        }
        return limit
    }

    /// Aggregated vision-sphere state across issuing objects.
    func visionSphereState() -> RlvaVisionSphereState {
        guard enabled, isRestricted("setsphere") else { return .inactive }
        let configs = byObject
            .filter { $0.value.contains("setsphere") }
            .map { sphereByObject[$0.key] ?? RlvaVisionSphereState(active: true) }
        guard let first = configs.first else {
            return RlvaVisionSphereState(active: true)
        }
        var agg = first
        for cfg in configs.dropFirst() {
            agg.distMinMeters = min(agg.distMinMeters, cfg.distMinMeters)
            agg.distMaxMeters = min(agg.distMaxMeters, cfg.distMaxMeters)
            agg.valueMin = max(agg.valueMin, cfg.valueMin)
            agg.valueMax = max(agg.valueMax, cfg.valueMax)
            agg.tintRed = cfg.tintRed
            agg.tintGreen = cfg.tintGreen
            agg.tintBlue = cfg.tintBlue
            agg.mode = cfg.mode
        }
        agg.active = true
        agg.distMaxMeters = max(agg.distMaxMeters, agg.distMinMeters)
        return agg
    }
}

/// CameraRig distance-clamp decisions (Android CameraRig
/// PR #114). MIN/MAX are the rig's own constants, passed in.
enum RlvaCameraClampPolicy {
    static func effectiveMax(maxLimit: Float?, rigMax: Float) -> Float {
        maxLimit.map { min(max($0, 0), rigMax) } ?? rigMax
    }

    static func effectiveMin(minLimit: Float?, maxLimit: Float?,
                             rigMin: Float, rigMax: Float) -> Float {
        let hi = effectiveMax(maxLimit: maxLimit, rigMax: rigMax)
        let lo = minLimit.map { min(max($0, 0), rigMax) } ?? rigMin
        return min(lo, hi)
    }

    static func clamp(_ distance: Float, minLimit: Float?, maxLimit: Float?,
                      rigMin: Float, rigMax: Float) -> Float {
        let lo = effectiveMin(minLimit: minLimit, maxLimit: maxLimit,
                              rigMin: rigMin, rigMax: rigMax)
        let hi = effectiveMax(maxLimit: maxLimit, rigMax: rigMax)
        return min(max(distance, lo), hi)
    }

    /// Mouselook entry on zoom-in is blocked by a floor above
    /// the rig minimum; exit needs a ceiling above 0.05 and
    /// lands at 2.5 m clamped.
    static func allowsMouselookEntry(minLimit: Float?, rigMin: Float) -> Bool {
        minLimit == nil || minLimit! <= rigMin
    }

    static func mouselookExitDistance(minLimit: Float?, maxLimit: Float?,
                                      rigMin: Float, rigMax: Float) -> Float? {
        guard effectiveMax(maxLimit: maxLimit, rigMax: rigMax) > 0.05 else {
            return nil
        }
        return clamp(2.5, minLimit: minLimit, maxLimit: maxLimit,
                     rigMin: rigMin, rigMax: rigMax)
    }
}

/// #RLV shared-folder tree queries over the shell snapshot.
/// `effectiveAssetType`/`linkTargetId` are base-record fields
/// the snapshot does not carry; identity defaults until the
/// bridge supplies them.
enum RlvaSharedFolderPolicy {
    static let sharedRootName = "#RLV"
    static let wearableAssetTypes: Set<Int> = [5, 13, 6, 49]

    /// True when an item or folder name carries the Firestorm/RLVa `(nostrip)` tag.
    static func isNoStripName(_ name: String) -> Bool {
        name.range(of: "(nostrip)", options: .caseInsensitive) != nil
    }

    /// True when an item, its resolved link target, or its `#RLV` folder path
    /// is protected by `(nostrip)`.
    static func isNoStripProtected(
        item: InventoryItemInfo,
        resolvedItem: InventoryItemInfo,
        folderPath: String
    ) -> Bool {
        isNoStripName(item.name)
            || isNoStripName(resolvedItem.name)
            || isNoStripName(folderPath)
    }

    /// Combines worn wearable item IDs with Current Outfit Folder (COF) items
    /// and their resolved link targets for `#RLV` worn-mask queries.
    static func wornItemIds(
        in inv: InventorySnapshot,
        worn: [WearableResolutionPolicy.Worn]
    ) -> Set<UUID> {
        var ids: Set<UUID> = []
        ids.reserveCapacity(worn.count)
        for entry in worn {
            ids.insert(entry.itemId)
        }
        if let cofId = inv.currentOutfitFolderId(),
           let cofItems = inv.items[cofId] {
            for item in cofItems {
                ids.insert(item.id)
                ids.insert(inv.linkTargetId(item))
            }
        }
        return ids
    }

    static func findSharedRoot(in inv: InventorySnapshot) -> InventoryFolderInfo? {
        guard let rootId = inv.rootId else { return nil }
        return inv.folders.values.first {
            $0.parentId == rootId
                && $0.name.caseInsensitiveCompare(sharedRootName) == .orderedSame
        }
    }

    static func visibleSubfolders(in inv: InventorySnapshot,
                                  folderId: UUID) -> [InventoryFolderInfo] {
        inv.children(of: folderId).filter {
            !$0.name.trimmingCharacters(in: .whitespaces).isEmpty
                && !$0.name.hasPrefix(".")
        }
    }

    /// Resolve `#RLV/<subPath>`; dot segments never resolve.
    static func resolve(in inv: InventorySnapshot,
                        subPath: String) -> InventoryFolderInfo? {
        guard var current = findSharedRoot(in: inv) else { return nil }
        let segments = subPath.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        for seg in segments {
            if seg.hasPrefix(".") { return nil }
            guard let next = inv.folders.values.first(where: {
                $0.parentId == current.id && !$0.name.hasPrefix(".")
                    && $0.name.caseInsensitiveCompare(seg) == .orderedSame
            }) else { return nil }
            current = next
        }
        return current
    }

    private static func wearableItems(
        in inv: InventorySnapshot, folderId: UUID,
        effectiveAssetType: (InventoryItemInfo) -> Int,
        excludeNoStrip: Bool = false
    ) -> [InventoryItemInfo] {
        (inv.items[folderId] ?? []).filter { item in
            guard wearableAssetTypes.contains(effectiveAssetType(item)) else {
                return false
            }
            if excludeNoStrip && isNoStripName(item.name) {
                return false
            }
            return true
        }
    }

    private static func descendantItems(
        in inv: InventorySnapshot, folderId: UUID,
        effectiveAssetType: (InventoryItemInfo) -> Int,
        excludeNoStrip: Bool = false
    ) -> [InventoryItemInfo] {
        var out: [InventoryItemInfo] = []
        var visited: Set<UUID> = []
        var queue = visibleSubfolders(in: inv, folderId: folderId)
        while !queue.isEmpty {
            let folder = queue.removeFirst()
            guard visited.insert(folder.id).inserted else { continue }
            if excludeNoStrip && isNoStripName(folder.name) { continue }
            out += wearableItems(in: inv, folderId: folder.id,
                                 effectiveAssetType: effectiveAssetType,
                                 excludeNoStrip: excludeNoStrip)
            queue += visibleSubfolders(in: inv, folderId: folder.id)
        }
        return out
    }

    private static func wornDigit(
        _ items: [InventoryItemInfo], wornItemIds: Set<UUID>,
        linkTargetId: (InventoryItemInfo) -> UUID
    ) -> Int {
        guard !items.isEmpty else { return 0 }
        let worn = items.filter {
            wornItemIds.contains($0.id) || wornItemIds.contains(linkTargetId($0))
        }.count
        if worn == 0 { return 1 }
        return worn == items.count ? 3 : 2
    }

    /// 2-digit `@getinvworn` mask: direct digit, descendant digit.
    static func wornMask(
        in inv: InventorySnapshot, folderId: UUID, wornItemIds: Set<UUID>,
        effectiveAssetType: (InventoryItemInfo) -> Int = { $0.assetType },
        linkTargetId: (InventoryItemInfo) -> UUID = { $0.id }
    ) -> String {
        let direct = wornDigit(
            wearableItems(in: inv, folderId: folderId,
                          effectiveAssetType: effectiveAssetType,
                          excludeNoStrip: true),
            wornItemIds: wornItemIds, linkTargetId: linkTargetId
        )
        let descendant = wornDigit(
            descendantItems(in: inv, folderId: folderId,
                            effectiveAssetType: effectiveAssetType,
                            excludeNoStrip: true),
            wornItemIds: wornItemIds, linkTargetId: linkTargetId
        )
        return "\(direct)\(descendant)"
    }

    /// `@getinv` / `@getinvworn` reply; "" when unresolvable.
    static func queryReply(
        in inv: InventorySnapshot, subPath: String,
        includeWornState: Bool, wornItemIds: Set<UUID>,
        effectiveAssetType: (InventoryItemInfo) -> Int = { $0.assetType },
        linkTargetId: (InventoryItemInfo) -> UUID = { $0.id }
    ) -> String {
        guard let target = resolve(in: inv, subPath: subPath) else { return "" }
        let children = visibleSubfolders(in: inv, folderId: target.id)
        guard includeWornState else {
            return children.map(\.name).joined(separator: ",")
        }
        let targetMask = wornMask(in: inv, folderId: target.id,
                                  wornItemIds: wornItemIds,
                                  effectiveAssetType: effectiveAssetType,
                                  linkTargetId: linkTargetId)
        var entries = ["|\(targetMask)"]
        for child in children {
            let childMask = wornMask(
                in: inv, folderId: child.id, wornItemIds: wornItemIds,
                effectiveAssetType: effectiveAssetType,
                linkTargetId: linkTargetId
            )
            entries.append("\(child.name)|\(childMask)")
        }
        return entries.joined(separator: ",")
    }

    /// `@findfolder`: &&-keywords all in the relative path, BFS.
    static func findPath(in inv: InventorySnapshot, criteria: String) -> String {
        guard let root = findSharedRoot(in: inv) else { return "" }
        let keywords = criteria.components(separatedBy: "&&")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        guard !keywords.isEmpty else { return "" }
        var queue: [(InventoryFolderInfo, String)] =
            visibleSubfolders(in: inv, folderId: root.id).map { ($0, $0.name) }
        var visited: Set<UUID> = []
        while !queue.isEmpty {
            let (folder, relPath) = queue.removeFirst()
            guard visited.insert(folder.id).inserted else { continue }
            let lower = relPath.lowercased()
            if keywords.allSatisfy({ lower.contains($0) }) { return relPath }
            for child in visibleSubfolders(in: inv, folderId: folder.id) {
                queue.append((child, "\(relPath)/\(child.name)"))
            }
        }
        return ""
    }

    /// Wearable/attachable items with relative lowercase paths.
    static func collectItems(
        in inv: InventorySnapshot, subPath: String, recursive: Bool,
        effectiveAssetType: (InventoryItemInfo) -> Int = { $0.assetType }
    ) -> [(path: String, item: InventoryItemInfo)] {
        guard let target = resolve(in: inv, subPath: subPath) else { return [] }
        var out: [(String, InventoryItemInfo)] = []
        var visited: Set<UUID> = []
        var queue: [(InventoryFolderInfo, String)] =
            [(target, RlvaRestrictionStore.normalizeOption(subPath))]
        while !queue.isEmpty {
            let (folder, relPath) = queue.removeFirst()
            guard visited.insert(folder.id).inserted else { continue }
            for item in wearableItems(in: inv, folderId: folder.id,
                                      effectiveAssetType: effectiveAssetType) {
                out.append((relPath, item))
            }
            if recursive {
                for child in visibleSubfolders(in: inv, folderId: folder.id) {
                    let next = relPath.isEmpty
                        ? child.name.lowercased()
                        : "\(relPath)/\(child.name.lowercased())"
                    queue.append((child, next))
                }
            }
        }
        return out
    }
}

/// UI/session gate decisions for the shell (Android app half
/// of PR #114). Emergency clear/disable are NEVER gated.
struct RlvaUiGateDecision: Equatable {
    var inventoryLocked: Bool
    var worldMapLocked: Bool
    var hideNames: Bool
    var hideLocation: Bool
    var environmentLocked: Bool
    var lureAcceptBlocked: Bool
    var hudHidden: Bool = false
    var hudTouchLocked: Bool = false
    var imReceiveBlocked: Bool = false
    var imSendBlocked: Bool = false
    /// Session 1792: @recvchat gate for the c937
    /// overhead chat-bubble surface. True unless
    /// RLVa is on and @recvchat=n stands (Android
    /// WorldScreenStateHost rlvaCanReceiveChat).
    var canReceiveChat: Bool = true
    var emergencyControlsAvailable: Bool = true

    static func decide(store: RlvaRestrictionStore,
                       lureSenderId: UUID? = nil) -> RlvaUiGateDecision {
        let on = store.enabled
        return RlvaUiGateDecision(
            inventoryLocked: on && !store.canOpenInventory(),
            worldMapLocked: on && !store.canOpenWorldMap(),
            hideNames: on && !store.canShowNames(),
            hideLocation: on && !store.canShowLocation(),
            environmentLocked: on && !store.canSetEnvironment(),
            lureAcceptBlocked: on && !store.canAcceptTeleportLure(senderId: lureSenderId),
            hudHidden: on && !store.canShowHud(),
            hudTouchLocked: on && store.canShowHud() && !store.canTouchHud(),
            imReceiveBlocked: on && !store.canReceiveIm(),
            imSendBlocked: on && !store.canSendIm(),
            canReceiveChat: !on || store.canReceiveChat()
        )
    }

    /// Mirror cycle 935: Privacy Shield effective
    /// minimap gates (Android WorldMinimapHud:
    /// rlvaCanShowLocation = !effectiveHideLocation(
    /// rlvaHidesLocation:) and rlvaCanShowNames =
    /// canShowNames && !shield.isActive). While the
    /// shield is active the minimap hides the region
    /// label / location readouts and resident names
    /// exactly as @showloc=n / @shownames=n do; the
    /// RLVa decision itself is never mutated, so
    /// turning the shield off restores precisely the
    /// RLVa-only gates (an RLVa-hidden location or
    /// name stays hidden). Display only: snapshot,
    /// waypoint, and session state keep real values.
    func applyingPrivacyShield(
        active: Bool
    ) -> RlvaUiGateDecision {
        guard active else { return self }
        var copy = self
        copy.hideNames = true
        copy.hideLocation = true
        return copy
    }

    /// Localized key for the blocked-touch notice for a
    /// worn HUD prim, or nil when the touch may proceed
    /// (cycle 723 contract, session 1473 host consumption;
    /// localized session 1490). `@showhud=n` wording wins
    /// over the touch lock, matching `canTouchHud`
    /// precedence; a per-HUD `@touchhud:<uuid>=add`
    /// exception yields nil for that HUD even while the
    /// global lock stands.
    static func hudTouchBlockedNoticeKey(
        store: RlvaRestrictionStore,
        hudObjectId: UUID?
    ) -> L10nKey? {
        guard store.enabled,
              !store.canTouchHud(hudObjectId: hudObjectId) else {
            return nil
        }
        if !store.canShowHud() {
            return L10n.Shell.Rlva.hudHiddenNotice
        }
        return L10n.Shell.Rlva.hudTouchBlockedNotice
    }

    /// Localized key for the blocked-touch notice for a
    /// non-HUD world object under `@touchall=n`, or nil
    /// when the touch may proceed (session 1474 host
    /// consumption; localized session 1490).
    static func worldTouchBlockedNoticeKey(
        store: RlvaRestrictionStore
    ) -> L10nKey? {
        guard store.enabled, !store.canTouchWorldObject() else {
            return nil
        }
        return L10n.Shell.Rlva.worldTouchBlockedNotice
    }

    /// Localized key for the blocked-send notice for a
    /// 1:1 IM under `@sendim=n`, or nil when the IM may
    /// be sent (session 1476 host consumption; localized
    /// session 1490). A per-target `@sendim:<uuid>=add`
    /// exception yields nil for that target even while
    /// the global lock stands.
    static func sendImBlockedNoticeKey(
        store: RlvaRestrictionStore,
        targetId: UUID?
    ) -> L10nKey? {
        guard store.enabled,
              !store.canSendIm(targetId: targetId) else {
            return nil
        }
        return L10n.Shell.Rlva.sendImBlockedNotice
    }

    /// Localized key for the blocked-receive notice for
    /// a 1:1 IM under `@recvim=n`, or nil when the IM
    /// may be received (session 1475 host consumption;
    /// localized session 1490). A per-sender
    /// `@recvim:<uuid>=add` exception yields nil for
    /// that sender even while the global lock stands.
    static func receiveImBlockedNoticeKey(
        store: RlvaRestrictionStore,
        senderId: UUID?
    ) -> L10nKey? {
        guard store.enabled,
              !store.canReceiveIm(senderId: senderId) else {
            return nil
        }
        return L10n.Shell.Rlva.receiveImBlockedNotice
    }

    /// Localized key for the blocked-inventory notice
    /// under `@showinv=n`, or nil when the inventory
    /// may be shown (session 1480 host consumption;
    /// localized session 1490).
    static func inventoryBlockedNoticeKey(
        store: RlvaRestrictionStore
    ) -> L10nKey? {
        guard store.enabled, !store.canOpenInventory() else {
            return nil
        }
        return L10n.Shell.Rlva.inventoryBlockedNotice
    }

    /// Localized key for the blocked-world-map notice
    /// under `@showworldmap=n`, or nil when the world
    /// map may be shown (session 1480 host consumption;
    /// localized session 1490). Minimap/landmarks/
    /// history modes are separate surfaces and stay
    /// available.
    static func worldMapBlockedNoticeKey(
        store: RlvaRestrictionStore
    ) -> L10nKey? {
        guard store.enabled, !store.canOpenWorldMap() else {
            return nil
        }
        return L10n.Shell.Rlva.worldMapBlockedNotice
    }

    /// Localized key for the blocked-accept notice for a
    /// teleport lure under `@tplure=n`, or nil when the
    /// lure may be accepted (session 1518 host
    /// consumption; `lureAcceptBlocked` had no host
    /// consumer before this). A per-sender
    /// `@tplure:<uuid>=add` exception yields nil for
    /// that sender even while the global lock stands.
    /// Teleport requests are not lures: accepting one
    /// sends a lure, so `@tplure` never gates them.
    static func teleportLureBlockedNoticeKey(
        store: RlvaRestrictionStore,
        senderId: UUID?
    ) -> L10nKey? {
        guard store.enabled,
              !store.canAcceptTeleportLure(senderId: senderId) else {
            return nil
        }
        return L10n.Shell.Rlva.teleportLureBlockedNotice
    }

    /// Resolves a blocked-notice key for display: the
    /// catalog string in `locale` when the host passes
    /// one (live language switching follows the host's
    /// environment locale), else the exact English
    /// wording the notice shipped with, so non-UI
    /// callers and existing tests keep their text.
    private static func noticeText(
        key: L10nKey?,
        english: String,
        locale: Locale?
    ) -> String? {
        guard let key else { return nil }
        guard let locale else { return english }
        return key.localized(in: locale)
    }

    static func hudTouchBlockedNotice(
        store: RlvaRestrictionStore,
        hudObjectId: UUID?,
        locale: Locale? = nil
    ) -> String? {
        let key = hudTouchBlockedNoticeKey(
            store: store, hudObjectId: hudObjectId
        )
        let english = key == L10n.Shell.Rlva.hudHiddenNotice
            ? "HUDs are hidden by an RLVa restriction (@showhud)."
            : "Touching this HUD is blocked by an RLVa restriction (@touchhud)."
        return noticeText(key: key, english: english, locale: locale)
    }

    static func worldTouchBlockedNotice(
        store: RlvaRestrictionStore,
        locale: Locale? = nil
    ) -> String? {
        noticeText(
            key: worldTouchBlockedNoticeKey(store: store),
            english: "Touching objects is blocked by an RLVa restriction (@touchall).",
            locale: locale
        )
    }

    static func sendImBlockedNotice(
        store: RlvaRestrictionStore,
        targetId: UUID?,
        locale: Locale? = nil
    ) -> String? {
        noticeText(
            key: sendImBlockedNoticeKey(store: store, targetId: targetId),
            english: "Sending IMs is blocked by an RLVa restriction (@sendim).",
            locale: locale
        )
    }

    static func receiveImBlockedNotice(
        store: RlvaRestrictionStore,
        senderId: UUID?,
        locale: Locale? = nil
    ) -> String? {
        noticeText(
            key: receiveImBlockedNoticeKey(store: store, senderId: senderId),
            english: "Receiving IMs is blocked by an RLVa restriction (@recvim).",
            locale: locale
        )
    }

    static func inventoryBlockedNotice(
        store: RlvaRestrictionStore,
        locale: Locale? = nil
    ) -> String? {
        noticeText(
            key: inventoryBlockedNoticeKey(store: store),
            english: "Inventory is hidden by an RLVa restriction (@showinv).",
            locale: locale
        )
    }

    static func worldMapBlockedNotice(
        store: RlvaRestrictionStore,
        locale: Locale? = nil
    ) -> String? {
        noticeText(
            key: worldMapBlockedNoticeKey(store: store),
            english: "The world map is hidden by an RLVa restriction (@showworldmap).",
            locale: locale
        )
    }

    static func teleportLureBlockedNotice(
        store: RlvaRestrictionStore,
        senderId: UUID?,
        locale: Locale? = nil
    ) -> String? {
        noticeText(
            key: teleportLureBlockedNoticeKey(
                store: store, senderId: senderId
            ),
            english: "Accepting teleport lures is blocked by an RLVa restriction (@tplure).",
            locale: locale
        )
    }

    /// Resident name as it may be displayed under
    /// `@shownames=n` / `@shownametags=n` (session 1481 host
    /// consumption; `hideNames` had no host consumer before
    /// this). Nil while names are hidden, so hosts fall back
    /// to their unresolved-name label and no surface — list,
    /// scope, summary, or action sheet — can leak the real
    /// name. The resident id is untouched: actions by id
    /// (pay, follow, profile) keep working.
    static func displayResidentName(
        _ name: String?,
        store: RlvaRestrictionStore
    ) -> String? {
        guard store.enabled, !store.canShowNames() else {
            return name
        }
        return nil
    }

    /// Nearby-chat sender name as it may be displayed under
    /// `@shownames=n` / `@shownametags=n` (session 1482 host
    /// consumption; s1481 gated the radar, local chat still
    /// rendered real sender names). Only other residents are
    /// anonymised: the signed-in resident's own lines and
    /// object senders keep their names, matching RLVa where
    /// the lock hides avatar names, not objects or self.
    /// Empty names keep the caller's fallback either way.
    /// Display only — ids, profile resolution, and the stored
    /// transcript keep the real name.
    static func chatSenderDisplayName(
        _ name: String,
        outgoing: Bool,
        isObject: Bool,
        hideNames: Bool,
        fallback: String
    ) -> String {
        if hideNames, !outgoing, !isObject {
            return fallback
        }
        return name.isEmpty ? fallback : name
    }

    /// Location (region/parcel) name as it may be displayed
    /// under `@showloc=n` (session 1481 host consumption;
    /// `hideLocation` had no host consumer before this).
    /// The caller's fallback while location is hidden or
    /// the name is missing/blank; the trimmed name otherwise.
    /// Display only — teleport and session state keep the
    /// real region name.
    static func displayLocationName(
        _ name: String?,
        store: RlvaRestrictionStore,
        fallback: String
    ) -> String {
        guard !store.enabled || store.canShowLocation() else {
            return fallback
        }
        let trimmed = name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// Region name as it may appear on telemetry surfaces
    /// (diagnostics summary, telemetry snapshot export, help
    /// system info) under `@showloc=n` (session 1487: those
    /// surfaces printed the real region, and their copy/share
    /// exports carried it off-device, while the minimap and
    /// docked panel already hid it). A blank name stays blank
    /// so callers keep their honest "not connected" line; a
    /// real name under the lock becomes an explicit hidden
    /// marker, never a false "not connected". Display/export
    /// only — session state and bug-report context keep the
    /// real region for support.
    static func telemetryRegionName(
        _ name: String,
        hideLocation: Bool
    ) -> String {
        let trimmed = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        return hideLocation
            ? "hidden by an RLVa restriction (@showloc)"
            : trimmed
    }

    /// `@fartouch` touch gate: HUD/self-attached exempt;
    /// unknown positions never block (Android behaviour).
    static func touchAllowed(maxTouchMeters: Float?,
                             isHudOrSelfAttached: Bool,
                             distanceMeters: Float?) -> Bool {
        guard let maxTouch = maxTouchMeters, !isHudOrSelfAttached,
              let distance = distanceMeters else { return true }
        return distance <= maxTouch + 0.001
    }

    /// Notice for a touch refused by the `@fartouch` reach
    /// limit, or nil when the touch may proceed (session
    /// 1531 host seam; localized session 1532). With a
    /// `locale` the catalog string resolves in that locale
    /// (the limit is always known here — an unset limit
    /// never blocks); without one the exact English wording
    /// from the cycle-754 `SharedMediaTouchNoticePolicy`
    /// stands, so non-UI callers keep their text.
    /// HUD/self-attached touches are exempt and an unknown
    /// distance never blocks. Hosts read the limit via
    /// `RlvaRestrictionStore.maxTouchDistanceMeters()`
    /// (session 1533: the store read lives at the host seam,
    /// so the policy takes the value, like `touchAllowed`).
    static func farTouchBlockedNotice(
        maxTouchMeters limit: Float?,
        distanceMeters: Float?,
        isHudOrSelfAttached: Bool,
        locale: Locale? = nil
    ) -> String? {
        guard !touchAllowed(
            maxTouchMeters: limit,
            isHudOrSelfAttached: isHudOrSelfAttached,
            distanceMeters: distanceMeters
        ) else { return nil }
        guard let locale, let limit else {
            return SharedMediaTouchNoticePolicy.notice(
                maxDistanceMeters: limit
            )
        }
        return L10n.Shell.Rlva.farTouchBlockedNotice.formatted(
            in: locale,
            ["distance": String(format: "%.1f", Double(limit))]
        )
    }

    /// Rez attachment point: replace = 0, add-over = 0x80.
    static func attachmentPoint(replaceExisting: Bool) -> Int {
        replaceExisting ? 0 : 0x80
    }
}

/// Thread-safe snapshot box for `RlvaRestrictionStore` outfit/detach gates,
/// safe to read synchronously from `ViewerSession.outfitRlvaGate` on any
/// Kotlin coroutine thread without hopping to `@MainActor`.
final class RlvaOutfitGateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var store = RlvaRestrictionStore()

    func update(_ newStore: RlvaRestrictionStore) {
        lock.lock()
        store = newStore
        lock.unlock()
    }

    func reset() {
        lock.lock()
        store.clearAll()
        lock.unlock()
    }

    func canAddOutfit(layer: String? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return store.canAddOutfit(layer: layer)
    }

    func canRemoveOutfit(layer: String? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return store.canRemoveOutfit(layer: layer)
    }

    func canDetach(itemId: UUID? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return store.canDetach(itemId: itemId)
    }

    func canModifyOutfit() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return store.canModifyOutfit()
    }
}

/// Concrete session actions produced by `RlvaSharedEffectPlanner`.
enum RlvaSharedEffectAction: Equatable {
    case sendChatReply(channel: Int, text: String)
    case wearInventoryItem(itemId: UUID)
    case attachInventoryItem(itemId: UUID, attachmentPoint: Int)
    case takeOffWearable(slotCode: Int)
    case detachInventoryItem(itemId: UUID)
}

/// Pure planner translating `RlvaSharedEffect` values into concrete session
/// chat replies and wearable/attachment mutations while enforcing `#RLV`
/// folder locks, outfit/detach gates, `(nostrip)` protection, and body-part
/// preservation.
enum RlvaSharedEffectPlanner {
    static func plan(
        effects: [RlvaSharedEffect],
        store: RlvaRestrictionStore,
        inventory: InventorySnapshot,
        worn: [WearableResolutionPolicy.Worn]
    ) -> [RlvaSharedEffectAction] {
        guard store.enabled, !effects.isEmpty else { return [] }
        let policyInv = inventory.toWearablePolicyInventory()
        var cachedWornIds: Set<UUID>?
        var actions: [RlvaSharedEffectAction] = []

        for effect in effects {
            switch effect {
            case .querySharedFolder(let channel, let subPath, let includeWornState):
                guard channel > 0 else { continue }
                let wornIds: Set<UUID>
                if includeWornState {
                    if let existing = cachedWornIds {
                        wornIds = existing
                    } else {
                        let computed = RlvaSharedFolderPolicy.wornItemIds(in: inventory, worn: worn)
                        cachedWornIds = computed
                        wornIds = computed
                    }
                } else {
                    wornIds = []
                }
                let reply = RlvaSharedFolderPolicy.queryReply(
                    in: inventory,
                    subPath: subPath,
                    includeWornState: includeWornState,
                    wornItemIds: wornIds,
                    effectiveAssetType: { inventory.effectiveAssetType($0) },
                    linkTargetId: { inventory.linkTargetId($0) }
                )
                actions.append(.sendChatReply(channel: channel, text: reply))

            case .findSharedFolder(let channel, let criteria):
                guard channel > 0 else { continue }
                let path = RlvaSharedFolderPolicy.findPath(in: inventory, criteria: criteria)
                actions.append(.sendChatReply(channel: channel, text: path))

            case .attachSharedFolder(let subPath, let recursive, let replaceExisting):
                let collected = RlvaSharedFolderPolicy.collectItems(
                    in: inventory,
                    subPath: subPath,
                    recursive: recursive,
                    effectiveAssetType: { inventory.effectiveAssetType($0) }
                )
                for (folderPath, item) in collected {
                    guard store.canAttachSharedFolder(folderPath) else { continue }
                    let targetId = inventory.linkTargetId(item)
                    switch inventory.classifyOutfitItem(item, worn: worn) {
                    case .wearable(let slot):
                        let layer = slot.rlvaLayerName
                        guard store.canAddOutfit(layer: layer) else { continue }
                        if replaceExisting && !store.canRemoveOutfit(layer: layer) {
                            continue
                        }
                        actions.append(.wearInventoryItem(itemId: targetId))
                    case .attachment:
                        let attachPoint = RlvaUiGateDecision.attachmentPoint(
                            replaceExisting: replaceExisting
                        )
                        actions.append(.attachInventoryItem(
                            itemId: targetId,
                            attachmentPoint: attachPoint
                        ))
                    case .ignored:
                        continue
                    }
                }

            case .detachSharedFolder(let subPath, let recursive):
                let collected = RlvaSharedFolderPolicy.collectItems(
                    in: inventory,
                    subPath: subPath,
                    recursive: recursive,
                    effectiveAssetType: { inventory.effectiveAssetType($0) }
                )
                for (folderPath, item) in collected {
                    guard store.canDetachSharedFolder(folderPath) else { continue }
                    let resolved = inventory.resolveLinkedItem(item)
                    guard !RlvaSharedFolderPolicy.isNoStripProtected(
                        item: item,
                        resolvedItem: resolved,
                        folderPath: folderPath
                    ) else { continue }
                    if WearableResolutionPolicy.isBodyPartItem(
                        item.toWearablePolicyItem(),
                        inventory: policyInv,
                        worn: worn
                    ) {
                        continue
                    }
                    switch inventory.classifyOutfitItem(item, worn: worn) {
                    case .wearable(let slot):
                        guard !slot.isBodyPart else { continue }
                        guard store.canRemoveOutfit(layer: slot.rlvaLayerName) else { continue }
                        actions.append(.takeOffWearable(slotCode: slot.code))
                    case .attachment:
                        let targetId = inventory.linkTargetId(item)
                        guard store.canDetach(itemId: targetId)
                            && store.canDetach(itemId: item.id) else { continue }
                        actions.append(.detachInventoryItem(itemId: targetId))
                    case .ignored:
                        continue
                    }
                }
            }
        }
        return actions
    }
}

// MARK: - Mirror cycle 1122: RLVa fail-closed trust policy
//
// Android 1c7f455b (Enforce fail-closed CUSTOM RLVa trust
// policy and non-owner clamping). iOS had no RlvaTrustPolicy
// at all (grep-verified absent at 505bf427), so this lands
// the pure policy half in iOS parameters: a touch Safety
// sheet toggle calls withCategoryAllowed (any manual edit
// drops to CUSTOM and clears non-owner access, fail
// closed), persistence is the same pipe format in
// UserDefaults, and the session host (owed) supplies
// ownerAuthorized from its owner check before dispatch.
// No macOS code; single-window sheet, safe-area host owed.

enum RlvaCommandCategory: String, CaseIterable, Sendable {
    case movementAndSit = "MOVEMENT_AND_SIT"
    case teleportAndMap = "TELEPORT_AND_MAP"
    case outfitAndInventory = "OUTFIT_AND_INVENTORY"
    case chatAndIm = "CHAT_AND_IM"
    case cameraAndVision = "CAMERA_AND_VISION"
    case worldAndEnvironment = "WORLD_AND_ENVIRONMENT"

    init?(key: String?) {
        let raw = (key ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines).uppercased()
        guard let value = Self(rawValue: raw) else { return nil }
        self = value
    }
}

enum RlvaTrustPreset: String, CaseIterable, Sendable {
    case strictOwnerOnly = "STRICT_OWNER_ONLY"
    case furnitureSafe = "FURNITURE_SAFE"
    case roleplayRelay = "ROLEPLAY_RELAY"
    case custom = "CUSTOM"

    static func fromKey(_ key: String?) -> RlvaTrustPreset {
        let raw = (key ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines).uppercased()
        return RlvaTrustPreset(rawValue: raw) ?? .strictOwnerOnly
    }
}

struct RlvaTrustPolicy: Equatable, Sendable {
    var preset: RlvaTrustPreset
    var allowedCategories: Set<RlvaCommandCategory>
    var allowNonOwnerSafeCategories: Bool

    init(
        preset: RlvaTrustPreset = .strictOwnerOnly,
        allowedCategories: Set<RlvaCommandCategory> =
            Set(RlvaCommandCategory.allCases),
        allowNonOwnerSafeCategories: Bool = false
    ) {
        self.preset = preset
        self.allowedCategories = allowedCategories
        self.allowNonOwnerSafeCategories =
            allowNonOwnerSafeCategories
    }

    static let furnitureSafeCategories: Set<RlvaCommandCategory> =
        [.movementAndSit]

    static let roleplayRelayCategories: Set<RlvaCommandCategory> = [
        .movementAndSit, .teleportAndMap, .chatAndIm,
        .cameraAndVision, .worldAndEnvironment,
    ]

    static func forPreset(
        _ preset: RlvaTrustPreset
    ) -> RlvaTrustPolicy {
        switch preset {
        case .strictOwnerOnly:
            return RlvaTrustPolicy(preset: .strictOwnerOnly)
        case .furnitureSafe:
            return RlvaTrustPolicy(
                preset: .furnitureSafe,
                allowedCategories: furnitureSafeCategories,
                allowNonOwnerSafeCategories: true)
        case .roleplayRelay:
            return RlvaTrustPolicy(
                preset: .roleplayRelay,
                allowedCategories: roleplayRelayCategories)
        case .custom:
            return RlvaTrustPolicy(preset: .custom)
        }
    }

    func isCategoryAllowed(
        _ category: RlvaCommandCategory
    ) -> Bool {
        allowedCategories.contains(category)
    }

    /// Non-owners clamp to furniture-safe categories even
    /// when every category is enabled (Android 1c7f455b).
    func isCategoryAllowed(
        _ category: RlvaCommandCategory,
        ownerAuthorized: Bool
    ) -> Bool {
        if ownerAuthorized {
            return allowedCategories.contains(category)
        }
        return allowNonOwnerSafeCategories
            && allowedCategories.contains(category)
            && Self.furnitureSafeCategories.contains(category)
    }

    /// Any manual category edit becomes CUSTOM and clears
    /// non-owner access: fail closed, never inherited.
    func withCategoryAllowed(
        _ category: RlvaCommandCategory,
        _ allowed: Bool
    ) -> RlvaTrustPolicy {
        var next = allowedCategories
        if allowed { next.insert(category) }
        else { next.remove(category) }
        return RlvaTrustPolicy(
            preset: .custom,
            allowedCategories: next,
            allowNonOwnerSafeCategories: false)
    }

    /// @getstatusall is owner-only (cross-object locks);
    /// @clear/@version*/@getstatus and =y/=rem releases
    /// stay exempt so locks can never trap.
    static func isPolicyExemptCommand(
        behaviour: String,
        param: String,
        ownerAuthorized: Bool
    ) -> Bool {
        let b = behaviour.trimmingCharacters(
            in: .whitespacesAndNewlines).lowercased()
        if ["clear", "version", "versionnew", "versionnum",
            "getstatus"].contains(b) {
            return true
        }
        if b == "getstatusall" { return ownerAuthorized }
        let p = param.trimmingCharacters(
            in: .whitespacesAndNewlines).lowercased()
        return p == "y" || p == "rem"
    }

    func allowsCommand(
        category: RlvaCommandCategory,
        behaviour: String,
        param: String,
        ownerAuthorized: Bool
    ) -> Bool {
        Self.isPolicyExemptCommand(
            behaviour: behaviour, param: param,
            ownerAuthorized: ownerAuthorized)
            || isCategoryAllowed(
                category, ownerAuthorized: ownerAuthorized)
    }

    /// Persisted "PRESET|1|CAT,CAT" decode, fail closed:
    /// the non-owner flag survives only for FURNITURE_SAFE.
    static func decodedPersisted(
        _ raw: String?
    ) -> RlvaTrustPolicy? {
        let text = (raw ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        let parts = text.split(
            separator: "|", maxSplits: 2,
            omittingEmptySubsequences: false)
            .map(String.init)
        let preset = RlvaTrustPreset.fromKey(parts.first)
        if parts.count < 3 { return forPreset(preset) }
        let flag = parts[1].trimmingCharacters(
            in: .whitespacesAndNewlines)
        let allowNonOwner = preset == .furnitureSafe
            && (flag == "1" || flag.lowercased() == "true")
        let categoriesPart = parts[2].trimmingCharacters(
            in: .whitespacesAndNewlines)
        let categories: Set<RlvaCommandCategory> =
            categoriesPart.isEmpty ? [] : Set(
                categoriesPart.split(separator: ",")
                    .compactMap {
                        RlvaCommandCategory(key: String($0))
                    })
        return RlvaTrustPolicy(
            preset: preset,
            allowedCategories: categories,
            allowNonOwnerSafeCategories: allowNonOwner)
    }

    var persistedString: String {
        let flag = allowNonOwnerSafeCategories ? "1" : "0"
        let categories = allowedCategories
            .map(\.rawValue).sorted().joined(separator: ",")
        return "\(preset.rawValue)|\(flag)|\(categories)"
    }
}

/// Session 2049 (Android 8c03489f): `@showinv=n` locks
/// every inventory-backed gesture surface, not just the
/// inventory workspace. The manager, the in-world
/// quick-play sheet and the gesture editor all hide
/// their inventory rows, suppress inventory reads and
/// asset fetches while locked, drop any pending editor
/// launch, and keep the emergency release controls
/// reachable -- the same contract Android enforces in
/// GesturesScreen / WorldGesturesSheet /
/// GestureEditorDialog. Identifiers match the Android
/// test tags so cross-platform UI audits line up.
enum RlvaGestureInventoryGatePolicy {
    enum Surface: Equatable {
        case manager
        case worldQuickPlay
        case editor

        var accessibilityIdentifier: String {
            switch self {
            case .manager:
                return "gestures_rlva_locked"
            case .worldQuickPlay:
                return "world_gestures_rlva_locked"
            case .editor:
                return "gesture_editor_rlva_locked"
            }
        }
    }

    /// Locked only while RLVa is enabled and `@showinv=n`
    /// stands; a disabled store never locks (Android
    /// rememberRlvaInventoryLocked).
    static func isLocked(store: RlvaRestrictionStore) -> Bool {
        store.enabled && !store.canOpenInventory()
    }

    /// While locked no surface may read the inventory
    /// snapshot or fetch a gesture asset.
    static func shouldSuppressInventoryFetch(
        store: RlvaRestrictionStore
    ) -> Bool {
        isLocked(store: store)
    }

    /// A lock arriving while the manager is open drops
    /// any pending editor launch (Android clears its
    /// creating/editing targets on lock).
    static func shouldClearPendingEditorLaunch(
        store: RlvaRestrictionStore
    ) -> Bool {
        isLocked(store: store)
    }

    /// Emergency clear / disable stay reachable from
    /// every locked surface, locked or not.
    static let emergencyControlsAvailable = true
}
