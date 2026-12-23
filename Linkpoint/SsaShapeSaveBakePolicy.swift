// Mirror cycle 479 (iOS): Android PR #304 merge 259a70ea
// "Save edited shapes to SSA grids with live bake status"
// (11f +1831/-81, HEAD 5bdff57c form PAT-read), translated to iOS
// parameters: touch (44pt floor, not Android 48dp), single-window
// phone/tablet sheet, safe areas, strict lifecycle (backgrounding
// cancels/never strands an active banner — base verb owed).
//
// Bounded chunk: the pure contract — AppearanceSyncState, LLWearable
// shape parse/serialize preserving metadata, no-modify guard, save
// routing (UpdateAgentInventory in place vs NewFileAgentInventory
// create+wear+COF vs legacy AgentSetAppearance), two-step upload
// constants, bake-outcome mapping, banner/chip UI policy. Live
// ViewerSession/saveAndSyncShape, caps negotiation and COF sync are
// linkpoint-base verbs (U-67), not duplicated in this shell.
// Edited slider values arrive as [paramId: value]; Android reads
// VisualParams.EDITABLE_SLIDERS from a byte array — that table is
// base-owned and absent on iOS, so it is an input, not invented here.
//
// Credited prior iOS work, not duplicated: Outfits.swift mandatory
// body-part codes (Shape 0/Skin 1/Hair 2/Eyes 3), AgentWearables*
// COF/foundation policies, WearableResolution/LinkFetch policies,
// AppearancePreview/Views (theme picker, unrelated), cycle-476
// shape-code-zero. No AppearanceSyncState/serializer existed.
//
// Android defects recorded, NOT copied:
//  - canModify checks ownerMask only; effective modify needs
//    baseMask too (intersection), used here.
//  - Unknown worn-shape item (inventory unloaded) could update in
//    place unchecked; here unknown modify state refuses in-place.
//  - Failed existing-asset fetch silently serializes default
//    permissions/sale/params, clobbering metadata; caller must
//    pass fetchFailed and this policy refuses (see savePlan).
//  - Bake coordinator early-returns (disconnect/generation) can
//    strand Baking; reset/clear rules below never strand active.
//  - Non-2xx bake marked retryable=true even for 4xx; here only
//    408/429/5xx retry. Legacy bake "Succeeded" is send-only.
//  - Name take(63) can cut "(Edited)"; preserved as wire limit,
//    applied after suffix exactly as Android (documented).
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

enum SsaAppearanceSyncState: Equatable {
    case idle
    case uploading(message: String)
    case baking(message: String)
    case succeeded(message: String)
    case failed(message: String, requiresSaveAsNew: Bool, retryable: Bool)

    static let defaultUploading = SsaAppearanceSyncState.uploading(message: "Uploading Shape wearable\u{2026}")
    static let defaultBaking = SsaAppearanceSyncState.baking(message: "Requesting grid bake\u{2026}")
    static let defaultSucceeded = SsaAppearanceSyncState.succeeded(message: "Appearance synced to grid")

    var isActive: Bool {
        switch self {
        case .uploading, .baking: return true
        case .idle, .succeeded, .failed: return false
        }
    }

    /// clearAppearanceSyncStatus: only non-active states clear.
    func cleared() -> SsaAppearanceSyncState { isActive ? self : .idle }
    /// Connect/logout always reset, even mid-flight (job cancelled by base).
    static func resetForSessionBoundary() -> SsaAppearanceSyncState { .idle }
}

enum SsaShapeSaveBakePolicy {
    // Caps: UpdateAgentInventory added alongside NewFileAgentInventory.
    static let wantedCapsAdded = ["UpdateAgentInventory"]
    static let companionCap = "NewFileAgentInventory"
    static let ssaCap = "UpdateAvatarAppearance"
    static let viewerAssetCap = "ViewerAsset"

    static let permModify: UInt32 = 0x0000_4000
    static let permCopy: UInt32 = 0x0000_8000
    static let permAll: UInt32 = 0x7FFF_FFFF
    static let shapeTypeCode = 0
    static let wearableVersion = 22
    static let maxNameLength = 63
    static let mandatorySlotCodes: Set<Int> = [0, 1, 2, 3] // Shape/Skin/Hair/Eyes

    // New-wearable upload constants (body parts vs clothing).
    static let newAssetType = "bodypart"
    private static let newClothingAssetType = "clothing"
    static let newInventoryType = "wearable"
    static let newAssetTypeCode = 13
    private static let newClothingAssetTypeCode = 5
    static let newInventoryTypeCode = 18
    static let newTypeDefaultFolder = 13
    static let newClothingTypeDefaultFolder = 5
    static let newExpectedCost = 0
    static let newDescription = "Edited in Linkpoint Wearable Studio"

    static func newAssetType(forSlotCode slotCode: Int) -> String {
        WearableResolutionPolicy.Slot.fromCode(slotCode)?.isBodyPart == true
            ? newAssetType : newClothingAssetType
    }

    static func newAssetTypeCode(forSlotCode slotCode: Int) -> Int {
        WearableResolutionPolicy.Slot.fromCode(slotCode)?.isBodyPart == true
            ? newAssetTypeCode : newClothingAssetTypeCode
    }

    static let fetchTimeoutMs = 15_000
    static let updateStep1TimeoutMs = 30_000
    static let updateStep2TimeoutMs = 45_000
    static let minTouchTargetPt: Double = 44 // iOS translation of 48dp

    static func canModify(ownerMask: UInt32, baseMask: UInt32) -> Bool {
        (ownerMask & baseMask & permModify) != 0
    }

    static func sanitizedName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(maxNameLength))
    }

    /// Base-name fallback chain, then save-as-new naming, take(63) last.
    static func targetName(itemName: String?, wornName: String?,
                           assetName: String?, saveAsNew: Bool,
                           newShapeName: String?) -> String {
        let base = sanitizedName(itemName) ?? sanitizedName(wornName)
            ?? sanitizedName(assetName) ?? "My Shape"
        if saveAsNew {
            if let given = sanitizedName(newShapeName) { return given }
            return String("\(base) (Edited)".prefix(maxNameLength))
        }
        return base
    }

    enum SavePlan: Equatable {
        case disconnected
        case legacyAgentSetAppearance // no SSA cap: Baking -> Succeeded/Failed
        case refuseNoModify // Failed(requiresSaveAsNew, retryable: false)
        case refuseUnknownModify // iOS guard, see header
        case refuseExistingFetchFailed // iOS guard, see header
        case updateInPlace // UpdateAgentInventory two-step
        case createWearAndLinkCof // NewFileAgentInventory + wear + COF
        case missingCap(message: String)
    }

    static func savePlan(connected: Bool, hasSsaCap: Bool, hasUpdateCap: Bool,
                         hasNewFileCap: Bool, saveAsNew: Bool,
                         shapeItemKnown: Bool, shapeCanModify: Bool,
                         hasInPlaceItemId: Bool,
                         existingFetchFailed: Bool) -> SavePlan {
        guard connected else { return .disconnected }
        guard hasSsaCap else { return .legacyAgentSetAppearance }
        if !saveAsNew && shapeItemKnown && !shapeCanModify { return .refuseNoModify }
        if !saveAsNew && !shapeItemKnown && hasInPlaceItemId { return .refuseUnknownModify }
        if existingFetchFailed && shapeItemKnown { return .refuseExistingFetchFailed }
        if !saveAsNew && hasInPlaceItemId && hasUpdateCap { return .updateInPlace }
        guard hasNewFileCap else {
            return .missingCap(message: saveAsNew
                ? "This region does not advertise NewFileAgentInventory to save a new Shape."
                : "This region does not advertise UpdateAgentInventory or NewFileAgentInventory.")
        }
        return .createWearAndLinkCof
    }

    static func failure(for plan: SavePlan) -> SsaAppearanceSyncState? {
        switch plan {
        case .disconnected:
            return .failed(message: "Not connected to a grid.",
                           requiresSaveAsNew: false, retryable: true)
        case .refuseNoModify:
            return .failed(message: "Worn Shape is no-modify. Use Save as New Shape to create an editable copy.",
                           requiresSaveAsNew: true, retryable: false)
        case .refuseUnknownModify:
            return .failed(message: "Worn Shape permissions are not loaded yet. Use Save as New Shape to create an editable copy.",
                           requiresSaveAsNew: true, retryable: false)
        case .refuseExistingFetchFailed:
            return .failed(message: "Could not load the existing Shape asset; refusing to overwrite its metadata.",
                           requiresSaveAsNew: false, retryable: true)
        case .missingCap(let message):
            return .failed(message: message, requiresSaveAsNew: false, retryable: true)
        case .legacyAgentSetAppearance, .updateInPlace, .createWearAndLinkCof:
            return nil
        }
    }

    static func uploadingState(saveAsNew: Bool) -> SsaAppearanceSyncState {
        .uploading(message: saveAsNew ? "Saving new Shape wearable\u{2026}"
            : "Uploading Shape wearable\u{2026}")
    }

    static func bakeSucceededState(saveAsNew: Bool, targetName: String) -> SsaAppearanceSyncState {
        .succeeded(message: saveAsNew
            ? "Saved \"\(targetName)\" and baked on grid"
            : "Saved and synced Shape to grid")
    }

    static let bakeAfterUploadFailed = SsaAppearanceSyncState.failed(
        message: "Shape uploaded, but the grid bake request failed. Tap Retry to rebake.",
        requiresSaveAsNew: false, retryable: true
    )

    /// Bake HTTP outcome. 2xx without version mismatch succeeds
    /// (coordinator); mismatch/error text fails after retries.
    static func bakeHttpState(status: Int, versionMismatch: Bool,
                              successFlag: Bool?, errorText: String) -> SsaAppearanceSyncState {
        if (200 ... 299).contains(status) && !versionMismatch && successFlag != false {
            return .succeeded(message: "Appearance baked on grid")
        }
        let retryable = status == 408 || status == 429 || (500 ... 599).contains(status)
            || versionMismatch
        let message = errorText.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Grid bake request failed (HTTP \(status)). Please try again."
            : errorText
        return .failed(message: message, requiresSaveAsNew: false, retryable: retryable)
    }

    static func viewerAssetParam(isBodyPart: Bool) -> String {
        isBodyPart ? "bodypart_id" : "clothing_id"
    }

    // Banner / chip UI policy (sheet translation, not ModalBottomSheet).
    enum BannerAction: Equatable { case none, retry, saveAsNew, retryAndSaveAsNew }
    static func bannerAction(for state: SsaAppearanceSyncState) -> BannerAction {
        guard case .failed(_, let requiresNew, let retryable) = state else { return .none }
        if requiresNew && retryable { return .retryAndSaveAsNew }
        if requiresNew { return .saveAsNew }
        return retryable ? .retry : .none
    }

    static func saveControlsEnabled(state: SsaAppearanceSyncState, connected: Bool) -> Bool {
        connected && !state.isActive // duplicate-tap protection
    }

    static func rebakeEnabled(state: SsaAppearanceSyncState) -> Bool {
        if case .baking = state { return false }
        return true
    }

    struct ChipActions: Equatable { let editInShapeStudio: Bool; let takeOff: Bool }
    static func chipActions(slotCode: Int) -> ChipActions {
        ChipActions(
            editInShapeStudio: WearableResolutionPolicy.Slot.fromCode(slotCode) != nil,
            takeOff: !mandatorySlotCodes.contains(slotCode)
        )
    }
}

struct SsaParsedWearableAsset: Equatable {
    var name: String
    var wearableTypeCode: Int
    var parameters: [Int: Float]
    var textures: [Int: String]
    var version: Int = 22
    var permissionsBlock: String?
    var saleInfoBlock: String?
}

enum SsaWearableAssetCodec {
    static func parse(_ text: String) -> SsaParsedWearableAsset? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first,
              first.lowercased().hasPrefix("llwearable") else { return nil }
        var version = 22
        if let range = first.range(of: "version", options: .caseInsensitive) {
            let rest = first[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if let value = Int(rest.split(separator: " ").first ?? "") { version = value }
        }
        let name = lines.count > 1 ? lines[1] : ""
        var typeCode = -1
        var params: [Int: Float] = [:]
        var textures: [Int: String] = [:]
        var permissions: String?
        var saleInfo: String?
        var i = 2
        while i < lines.count {
            let line = lines[i]
            if line.hasPrefix("permissions") || line.hasPrefix("sale_info") {
                var block = line
                i += 1
                if i < lines.count && lines[i] == "{" {
                    block += "\n\t{"
                    i += 1
                    while i < lines.count && lines[i] != "}" {
                        block += "\n\t\t" + lines[i]
                        i += 1
                    }
                    if i < lines.count { block += "\n\t}"; i += 1 }
                }
                if line.hasPrefix("permissions") { permissions = block } else { saleInfo = block }
            } else if line.hasPrefix("type ") {
                typeCode = Int(line.dropFirst(5).trimmingCharacters(in: .whitespaces)) ?? -1
                i += 1
            } else if line.hasPrefix("parameters ") {
                let count = Int(line.dropFirst(11).trimmingCharacters(in: .whitespaces)) ?? 0
                i += 1
                for _ in 0 ..< count where i < lines.count {
                    let parts = lines[i].split(separator: " ")
                    if parts.count == 2, let id = Int(parts[0]), let v = Float(parts[1]) {
                        params[id] = v
                    }
                    i += 1
                }
            } else if line.hasPrefix("textures ") {
                let count = Int(line.dropFirst(9).trimmingCharacters(in: .whitespaces)) ?? 0
                i += 1
                for _ in 0 ..< count where i < lines.count {
                    let parts = lines[i].split(separator: " ")
                    if parts.count == 2, let id = Int(parts[0]) {
                        textures[id] = String(parts[1])
                    }
                    i += 1
                }
            } else {
                i += 1
            }
        }
        return SsaParsedWearableAsset(name: name, wearableTypeCode: typeCode,
                                      parameters: params, textures: textures,
                                      version: version, permissionsBlock: permissions,
                                      saleInfoBlock: saleInfo)
    }

    /// Serialize Shape (type 0), merging edited sliders over existing
    /// params, preserving permissions/sale/textures/unedited params.
    static func serializeShape(editedParams: [Int: Float], name: String?,
                               existing: SsaParsedWearableAsset?,
                               ownerId: String, creatorId: String) -> String {
        let version = existing?.version ?? SsaShapeSaveBakePolicy.wearableVersion
        let effectiveName = SsaShapeSaveBakePolicy.sanitizedName(name)
            ?? SsaShapeSaveBakePolicy.sanitizedName(existing?.name) ?? "My Shape"
        var merged = existing?.parameters ?? [:]
        for (id, value) in editedParams { merged[id] = value }
        let nullId = "00000000-0000-0000-0000-000000000000"
        let permissions = existing?.permissionsBlock ?? [
            "\tpermissions 0", "\t{",
            "\t\tbase_mask\t7fffffff", "\t\towner_mask\t7fffffff",
            "\t\tgroup_mask\t00000000", "\t\teveryone_mask\t00000000",
            "\t\tnext_owner_mask\t00082000",
            "\t\tcreator_id\t\(creatorId)", "\t\towner_id\t\(ownerId)",
            "\t\tlast_owner_id\t\(nullId)", "\t\tgroup_id\t\(nullId)", "\t}",
        ].joined(separator: "\n")
        let saleInfo = existing?.saleInfoBlock ?? [
            "\tsale_info\t0", "\t{", "\t\tsale_type\tnot",
            "\t\tsale_price\t10", "\t}",
        ].joined(separator: "\n")
        var out = "LLWearable version \(version)\n\(effectiveName)\n\n"
        out += permissions + "\n" + saleInfo + "\n"
        out += "type \(SsaShapeSaveBakePolicy.shapeTypeCode)\n"
        out += "parameters \(merged.count)\n"
        for id in merged.keys.sorted() {
            out += "\(id) \(String(format: "%.4f", locale: Locale(identifier: "en_US"), merged[id] ?? 0))\n"
        }
        let textures = existing?.textures ?? [:]
        out += "textures \(textures.count)\n"
        for id in textures.keys.sorted() {
            out += "\(id) \(textures[id] ?? "")\n"
        }
        return out
    }
}

// MARK: - ShapeSyncFallbackLabels (session 1726)

/// Android a9618a04: BodyShapeStudio's shape-sync and
/// rebake actions now pass the localized
/// settings_outfits_error_shape_sync_failed /
/// bom_layer_error_rebake_unavailable fallbacks (x11)
/// instead of surfacing hardcoded English defaults.
/// iOS has no generic exception fallback at those call
/// sites -- SsaShapeSyncCoordinator failures carry
/// specific messages (not-connected, missing
/// UpdateAvatarAppearance cap, HTTP detail) that must
/// not be flattened to a generic string -- so this
/// seam carries the localized generic fallbacks,
/// resolved in the in-app locale, for the first
/// generic-failure surface. Blank, raw-key,
/// placeholder, or control-character catalog values
/// degrade per-field to English.
struct ShapeSyncFallbackLabels: Equatable {
    var shapeSyncFailed = "Shape sync failed."
    var rebakeUnavailable = "Rebake unavailable"

    static let english = ShapeSyncFallbackLabels()

    static func localized(
        in locale: Locale
    ) -> ShapeSyncFallbackLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ShapeSyncFallbackLabels {
        ShapeSyncFallbackLabels(
            shapeSyncFailed: plain(
                localized(
                    L10n.Shell.Outfits
                        .errorShapeSyncFailed
                ),
                rawKey: L10n.Shell.Outfits
                    .errorShapeSyncFailed.rawValue,
                androidKey: "settings_outfits_error_shape_sync_failed"
            ) ?? english.shapeSyncFailed,
            rebakeUnavailable: plain(
                localized(
                    L10n.Shell.Outfits
                        .errorRebakeUnavailable
                ),
                rawKey: L10n.Shell.Outfits
                    .errorRebakeUnavailable.rawValue,
                androidKey: "bom_layer_error_rebake_unavailable"
            ) ?? english.rebakeUnavailable
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// Session 1729 (iOS): appearance-XML import/export +
// unpack-not-owner labels (Android 6566fcfa remainder,
// c890 staged; cancel reuses generic iOS cancel, Sun/Moon
// Metal wording still owed). Seam only, no caller yet:
// single-window sheet + document picker parameters.
enum AppearanceXmlImportError: Equatable {
    case emptyInput
    case emptyParams
    case invalidSchema
    case malformed
    case tooLarge
    case unsupportedVersion
    case readFailed(reason: String)
}

enum AppearanceXmlLabels {
    private static let englishExportFailed =
        "Could not export shape XML: {reason}"
    private static let englishApplied =
        "Applied {count} imported shape sliders to draft"
    private static let englishApplyButton = "Apply to Draft ({count})"
    private static let englishCategoryHeader =
        "{category} ({changed} changed)"
    private static let englishCounts =
        "{changed} changed · {unchanged} unchanged sliders"
    private static let englishCollapse = "Collapse {category}"
    private static let englishExpand = "Expand {category}"
    private static let englishReadError =
        "Could not read shape XML: {reason}"
    private static let englishUnpackNotOwner =
        "You do not have permission to unpack \"{name}\"."
    // s1806: c949 sheet title/banners, verbatim Android
    // settings_outfits_appearance_xml_import_* English;
    // catalog + typed keys already landed x11, the sheet
    // hardcoded paraphrases until now.
    private static let englishPreviewTitle = "Import Shape Preview"
    private static let englishNoModifyNotice =
        "Worn shape is no-modify. Apply to preview, "
            + "then use Save as New Shape."
    private static let englishSexChangeToMale =
        "This XML changes avatar sex from Female to Male "
            + "and updates sex-specific sliders."
    private static let englishSexChangeToFemale =
        "This XML changes avatar sex from Male to Female "
            + "and updates sex-specific sliders."
    private static let englishNoChanges =
        "All shape sliders in this XML file already "
            + "match your current draft."

    /// Plain (slot-free) label; blank/raw-key/placeholder
    /// catalog values degrade to the English floor.
    static func plain(
        _ key: String,
        english: String,
        resolved: (String) -> String
    ) -> String {
        let value = resolved(key).trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !value.isEmpty, value != key,
              !value.contains("{"), !value.contains("%"),
              value.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
              })
        else { return english }
        return value
    }

    static func errorText(
        _ error: AppearanceXmlImportError,
        resolved: (String) -> String
    ) -> String {
        switch error {
        case .emptyInput:
            return plain(
                L10n.Shell.Outfits.appearanceXmlImportEmptyInput.rawValue,
                english: "Selected XML file is empty.",
                resolved: resolved
            )
        case .emptyParams:
            return plain(
                L10n.Shell.Outfits.appearanceXmlImportEmptyParams.rawValue,
                english: "Selected XML file contains no "
                    + "recognized shape parameters.",
                resolved: resolved
            )
        case .invalidSchema:
            return plain(
                L10n.Shell.Outfits.appearanceXmlImportInvalidSchema.rawValue,
                english: "Selected XML file is not a valid "
                    + "Firestorm linden_genepool shape.",
                resolved: resolved
            )
        case .malformed:
            return plain(
                L10n.Shell.Outfits.appearanceXmlImportMalformed.rawValue,
                english: "Selected file is not valid XML.",
                resolved: resolved
            )
        case .tooLarge:
            return plain(
                L10n.Shell.Outfits.appearanceXmlImportTooLarge.rawValue,
                english: "Selected XML file exceeds the "
                    + "512 KB safety limit.",
                resolved: resolved
            )
        case .unsupportedVersion:
            return plain(
                L10n.Shell.Outfits.appearanceXmlImportUnsupportedVersion.rawValue,
                english: "Unsupported linden_genepool XML "
                    + "version. Expected version 1.0.",
                resolved: resolved
            )
        case let .readFailed(reason):
            return fill(
                resolved(
                    L10n.Shell.Outfits.appearanceXmlImportReadError.rawValue
                ),
                english: englishReadError,
                slots: ["reason": clean(reason) ?? "unknown"]
            )
        }
    }

    static func counts(
        changed: Int,
        unchanged: Int,
        locale: Locale,
        resolved: (String) -> String
    ) -> String {
        fill(
            resolved(L10n.Shell.Outfits.appearanceXmlImportCounts.rawValue),
            english: englishCounts,
            slots: [
                "changed": grouped(max(0, changed), locale),
                "unchanged": grouped(max(0, unchanged), locale),
            ]
        )
    }

    static func applyButton(
        changed: Int,
        locale: Locale,
        resolved: (String) -> String
    ) -> String {
        fill(
            resolved(
                L10n.Shell.Outfits.appearanceXmlImportApplyButton.rawValue
            ),
            english: englishApplyButton,
            slots: ["count": grouped(max(0, changed), locale)]
        )
    }

    /// nil for a blank/control category: the caller omits
    /// the header rather than announcing a dangling label.
    static func categoryHeader(
        category: String,
        changed: Int,
        locale: Locale,
        resolved: (String) -> String
    ) -> String? {
        guard let name = clean(category) else { return nil }
        return fill(
            resolved(
                L10n.Shell.Outfits.appearanceXmlImportCategoryHeader.rawValue
            ),
            english: englishCategoryHeader,
            slots: [
                "category": name,
                "changed": grouped(max(0, changed), locale),
            ]
        )
    }

    static func disclosureLabel(
        category: String,
        expanded: Bool,
        resolved: (String) -> String
    ) -> String? {
        guard let name = clean(category) else { return nil }
        return fill(
            resolved(expanded
                ? L10n.Shell.Outfits.appearanceXmlImportCollapseCatCd.rawValue
                : L10n.Shell.Outfits.appearanceXmlImportExpandCatCd.rawValue),
            english: expanded ? englishCollapse : englishExpand,
            slots: ["category": name]
        )
    }

    static func previewTitle(
        resolved: (String) -> String
    ) -> String {
        plain(
            L10n.Shell.Outfits
                .appearanceXmlImportPreviewTitle.rawValue,
            english: englishPreviewTitle,
            resolved: resolved
        )
    }

    static func noModifyNotice(
        resolved: (String) -> String
    ) -> String {
        plain(
            L10n.Shell.Outfits
                .appearanceXmlImportNoModifyNotice.rawValue,
            english: englishNoModifyNotice,
            resolved: resolved
        )
    }

    static func sexChangeNotice(
        toMale: Bool,
        resolved: (String) -> String
    ) -> String {
        plain(
            (toMale
                ? L10n.Shell.Outfits
                .appearanceXmlImportSexChangeToMale
                : L10n.Shell.Outfits
                .appearanceXmlImportSexChangeToFemale)
                .rawValue,
            english: toMale
                ? englishSexChangeToMale
                : englishSexChangeToFemale,
            resolved: resolved
        )
    }

    static func noChanges(
        resolved: (String) -> String
    ) -> String {
        plain(
            L10n.Shell.Outfits
                .appearanceXmlImportNoChanges.rawValue,
            english: englishNoChanges,
            resolved: resolved
        )
    }

    /// nil for a blank/control item name: never announce
    /// a dangling quoted placeholder.
    static func unpackNotOwner(
        name: String,
        resolved: (String) -> String
    ) -> String? {
        guard let item = clean(name) else { return nil }
        return fill(
            resolved(L10n.Shell.Inventory.unpackNotOwner.rawValue),
            english: englishUnpackNotOwner,
            slots: ["name": item]
        )
    }

    /// Export write failure (Android
    /// settings_outfits_appearance_xml_export_failed;
    /// catalog key x11 since s1729, English floor when
    /// the resolved value is blank/raw/malformed).
    static func exportFailed(
        reason: String,
        resolved: (String) -> String
    ) -> String {
        fill(
            resolved(
                L10n.Shell.Outfits
                    .appearanceXmlExportFailed.rawValue
            ),
            english: englishExportFailed,
            slots: ["reason": clean(reason) ?? "unknown"]
        )
    }

    static func clean(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !value.isEmpty, value.count <= 200,
              value.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return value
    }

    static func grouped(_ value: Int, _ locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: value))
            ?? String(value)
    }

    /// Template must carry each slot exactly once and no
    /// stray %/brace; otherwise the English floor is used.
    /// Substitution is by range, so a %-bearing name is
    /// rendered verbatim, never re-interpreted.
    static func fill(
        _ template: String,
        english: String,
        slots: [String: String]
    ) -> String {
        func valid(_ text: String) -> Bool {
            guard !text.contains("%") else { return false }
            var rest = text
            for slot in slots.keys {
                let token = "{\(slot)}"
                guard rest.components(separatedBy: token).count == 2
                else { return false }
                rest = rest.replacingOccurrences(
                    of: token, with: ""
                )
            }
            return !rest.contains("{") && !rest.contains("}")
        }
        var result = valid(template) ? template : english
        for (slot, value) in slots {
            if let range = result.range(of: "{\(slot)}") {
                result.replaceSubrange(range, with: value)
            }
        }
        return result
    }
}
