// Mirror cycle 487 (iOS): Android PR #192 merge
// 48c5234575c85df9d58439e7ae7fe68b035681f6 (14 files
// +2301/-13) "persist LLWearable shape edits" — categorized
// visual-param sliders, Body Shape editor decision logic,
// RLVa shape gating, ShapeSaveResult, upload routes.
// Linux landed this target cycle 486; this is the iOS leg.
//
// Credited, not duplicated: cycle 479 SsaShapeSaveBakePolicy
// (LLWearable v22 codec, SSA route decision, two-step
// UpdateAgentInventory, canModify owner∩base), cycle 422 COF
// sync, cycle 456 RLVa engine, cycle 476 wearable link fetch,
// AppearanceViews/OutfitsView surfaces. The 83-row
// avatar_lad.xml slider table itself is base-owned (U-67)
// and absent on iOS, so specs arrive as input and this file
// pins the contract they must satisfy — never invented here.
// Live saveWornShape/saveWornShapeAs verbs are base (U-67).
//
// iOS PARAMETERS (translation, never Android/macOS copy):
// single-window touch shell, category chips + sliders in a
// sheet (not ModalBottomSheet), 44pt touch floor (not
// 48dp), safe-area insets, VoiceOver labels per slider,
// strict lifecycle: backgrounding mid-save never strands
// the pending-leave action — it resolves on the save
// result or cancels, per pendingLeaveOutcome below.
// No Xcode here: UNVERIFIED-ON-APPLE, Appetize owed.
//
// Android defects recorded, NOT copied:
//  - PR body claims 70 sliders / 11 categories (incl. Arms,
//    Extremities); tests pin 9 categories and >=80 sliders
//    (code comment 83). The pinned numbers govern here.
//  - categoryLabelRes falls back to Body for unknown
//    categories (Arms/Extremities arms exist but no slider
//    uses them); here unknown category -> nil label key.
//  - shouldHighlightSaveAs (!canModify || !dirty) vs the
//    screen highlighting on !canModifyShape only; the
//    logic-object rule is mirrored, screen divergence noted.
//  - Missing new_asset fabricates old/random UUID on
//    success; here that is an error, never a fabricated id.
//  - FIFO pendingAssetUploads waiter matching + tx-id asset
//    fallback; here waiters key by transaction, NULL asset
//    is an error.
//  - Fetch failure -> fresh default asset silently discards
//    unedited params/permissions (cf. cycle 479 guard);
//    explicit confirmation required, never silent.
//  - Synthetic worn item when inventory lookup misses, and
//    the triple RLVa gate also blocking Save-As (a new item
//    the user owns) — recorded; gate order below is exact
//    for in-place, Save-As gate flagged for base review.

import Foundation

/// One editable shape slider (Android ShapeSliderSpec).
struct ShapeSliderSpec: Equatable {
    /// avatar_lad.xml visual parameter ID.
    var id: Int
    /// Byte index in the 249-byte AvatarAppearance payload.
    var paramIndex: Int
    var label: String
    var category: String
    /// avatar_lad.xml sex applicability: "male" / "female" /
    /// nil = both (Android ShapeSliderSpec.sex).
    var sex: String?
    var defaultNormalized: Double = 0.5
    /// ID persisted in LLWearable v22 assets; defaults to id.
    var wearableParamId: Int?
    /// avatar_lad.xml float range; missing wire param -> 0/1.
    var valueMin: Double = 0
    var valueMax: Double = 1

    var resolvedWearableParamId: Int { wearableParamId ?? id }
}

/// Pending navigation/reset paused by unsaved-changes dialog.
enum PendingShapeLeaveAction: Equatable {
    case switchTab(targetTab: Int)
    case resetNeutral
}

/// Android ShapeSaveResult, exact reason strings below.
enum ShapeSaveResult: Equatable {
    case success(assetId: String, usedUdpFallback: Bool)
    case blockedByRlva(reason: String)
    case notModifiable(reason: String)
    case error(reason: String)
}

enum BodyShapeEditorPolicy {
    static let standardParamCount = 249
    static let idxEggHead = 102 // id 646
    static let eggHeadParamId = 646
    /// Code comment: 83 wearable="shape" specs; tests pin >=80.
    static let editableSliderCountComment = 83
    static let editableSliderCountFloor = 80
    static let minTouchTargetPt: Double = 44

    /// Android BodyShapeEditorLogic
    /// .defaultExportFileName verbatim: sanitize to
    /// [A-Za-z0-9._-], collapse other runs to "_", trim
    /// "_"/"." ends, cap stem at 48 chars, blank ->
    /// "my_shape", ensure a ".xml" suffix.
    static func defaultExportFileName(
        _ shapeName: String?
    ) -> String {
        var sanitized = ""
        var inBadRun = false
        for scalar in (shapeName ?? "")
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .unicodeScalars {
            let allowed = (65 ... 90).contains(scalar.value)
                || (97 ... 122).contains(scalar.value)
                || (48 ... 57).contains(scalar.value)
                || scalar == "." || scalar == "_"
                || scalar == "-"
            if allowed {
                sanitized.unicodeScalars.append(scalar)
                inBadRun = false
            } else if !inBadRun {
                sanitized += "_"
                inBadRun = true
            }
        }
        while sanitized.first == "_"
            || sanitized.first == "." {
            sanitized.removeFirst()
        }
        while sanitized.last == "_"
            || sanitized.last == "." {
            sanitized.removeLast()
        }
        let stem = String(sanitized.prefix(48))
        let resolved = stem.isEmpty ? "my_shape" : stem
        return resolved.lowercased().hasSuffix(".xml")
            ? resolved : resolved + ".xml"
    }

    /// Ordered categories; SLIDER_CATEGORIES aliases this.
    static let shapeCategories = [
        "Body", "Torso", "Legs", "Head", "Eyes",
        "Ears", "Nose", "Mouth", "Chin",
    ]
    static var sliderCategories: [String] { shapeCategories }

    /// Exact-match filter (Android slidersForCategory).
    static func slidersForCategory(
        _ category: String, in sliders: [ShapeSliderSpec]
    ) -> [ShapeSliderSpec] {
        sliders.filter { $0.category == category }
    }

    /// Contract the base-supplied table must satisfy.
    static func tableIsValid(_ sliders: [ShapeSliderSpec]) -> Bool {
        guard sliders.count >= editableSliderCountFloor else {
            return false
        }
        guard Set(sliders.map(\.id)).count == sliders.count,
              Set(sliders.map(\.paramIndex)).count == sliders.count
        else { return false }
        return sliders.allSatisfy {
            (0 ..< standardParamCount).contains($0.paramIndex)
                && $0.valueMax > $0.valueMin
                && shapeCategories.contains($0.category)
        }
    }

    /// Localization key per category; unknown -> nil (defect
    /// note above: Android falls back to Body).
    static func categoryLabelKey(_ category: String) -> String? {
        guard shapeCategories.contains(category) else { return nil }
        return "shell.shape_studio.category_"
            + category.lowercased()
    }

    // MARK: Float conversion (negative ranges preserved)

    static func normalizedToWearableFloat(
        spec: ShapeSliderSpec, normalized: Double
    ) -> Double {
        let clamped = min(max(normalized, 0), 1)
        return spec.valueMin + clamped * (spec.valueMax - spec.valueMin)
    }

    static func wearableFloatToNormalized(
        spec: ShapeSliderSpec, value: Double
    ) -> Double {
        let span = spec.valueMax - spec.valueMin
        guard span > 0, value.isFinite else {
            return spec.defaultNormalized
        }
        return min(max((value - spec.valueMin) / span, 0), 1)
    }

    /// Byte read; out-of-bounds -> defaultNormalized.
    static func readSlider(
        visualParams: [UInt8], spec: ShapeSliderSpec
    ) -> Double {
        guard visualParams.indices.contains(spec.paramIndex) else {
            return spec.defaultNormalized
        }
        return Double(visualParams[spec.paramIndex]) / 255.0
    }

    // MARK: Editor decision logic (BodyShapeEditorLogic)

    /// Dirty = editable-slider bytes only; OOB reads -1.
    static func hasUnsavedChanges(
        current: [UInt8], savedBaseline: [UInt8],
        sliders: [ShapeSliderSpec]
    ) -> Bool {
        for spec in sliders {
            let cur = current.indices.contains(spec.paramIndex)
                ? Int(current[spec.paramIndex]) : -1
            let base = savedBaseline.indices.contains(spec.paramIndex)
                ? Int(savedBaseline[spec.paramIndex]) : -1
            if cur != base { return true }
        }
        return false
    }

    static func canSaveInPlace(
        hasUnsavedChanges: Bool, canModifyWornShape: Bool,
        saving: Bool
    ) -> Bool {
        hasUnsavedChanges && canModifyWornShape && !saving
    }

    static func canSaveInPlace(
        hasUnsavedChanges: Bool,
        canModifyWornShape: Bool,
        saving: Bool,
        requiresLoadedAsset: Bool,
        assetLoadStateKind: AsyncStateKind
    ) -> Bool {
        if requiresLoadedAsset && assetLoadStateKind != .loaded {
            return false
        }
        return canSaveInPlace(
            hasUnsavedChanges: hasUnsavedChanges,
            canModifyWornShape: canModifyWornShape,
            saving: saving
        )
    }

    static func shouldHighlightSaveAs(
        canModifyWornShape: Bool, hasUnsavedChanges: Bool
    ) -> Bool {
        !canModifyWornShape || !hasUnsavedChanges
    }

    static func defaultSaveAsName(_ currentShapeName: String?) -> String {
        let clean = (currentShapeName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return "Custom Shape" }
        return "\(String(clean.prefix(56))) Copy"
    }

    static func sanitizeSaveAsName(_ raw: String) -> String? {
        let clean = String(
            raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(63)
        )
        return clean.isEmpty ? nil : clean
    }

    /// Save-As description cap (Android take(127)).
    static func sanitizeSaveAsDescription(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(127))
    }

    static func shouldPromptOnTabSwitch(
        currentTab: Int, targetTab: Int, bodyShapeTabIndex: Int,
        hasUnsavedChanges: Bool
    ) -> Bool {
        currentTab == bodyShapeTabIndex
            && targetTab != bodyShapeTabIndex && hasUnsavedChanges
    }

    /// Pending leave completes on save success, cancels on
    /// failure (incl. backgrounding resolving as failure).
    static func pendingLeaveOutcome(
        pending: PendingShapeLeaveAction?, saveSucceeded: Bool
    ) -> PendingShapeLeaveAction? {
        saveSucceeded ? pending : nil
    }

    // MARK: Gating (exact order + reason strings)

    static let rlvaReason = "Shape changes are restricted by RLVa"
    static let noWornShapeReason =
        "No worn shape found to update. Use Save As to create a new shape."
    static let notModifiableReason =
        "The currently worn shape is no-modify. Use Save As to create an editable copy."
    static let noBodyPartsFolderReason =
        "Body Parts inventory folder is not available yet."

    /// RLVa triple gate, checked first.
    static func rlvaBlocksShape(
        canModifyOutfit: Bool, canAddShape: Bool,
        canRemoveShape: Bool
    ) -> Bool {
        !canModifyOutfit || !canAddShape || !canRemoveShape
    }

    /// In-place preflight: RLVa, then worn item, then modify.
    /// nil = proceed to upload.
    static func inPlacePreflight(
        rlvaBlocked: Bool, hasWornShape: Bool, canModify: Bool
    ) -> ShapeSaveResult? {
        if rlvaBlocked { return .blockedByRlva(reason: rlvaReason) }
        if !hasWornShape { return .error(reason: noWornShapeReason) }
        if !canModify {
            return .notModifiable(reason: notModifiableReason)
        }
        return nil
    }

    /// Save-As preflight: RLVa gate (flagged above), then
    /// Body Parts folder required. Name defaults via
    /// sanitizeSaveAsName ?? "Custom Shape".
    static func saveAsPreflight(
        rlvaBlocked: Bool, hasBodyPartsFolder: Bool
    ) -> ShapeSaveResult? {
        if rlvaBlocked { return .blockedByRlva(reason: rlvaReason) }
        if !hasBodyPartsFolder {
            return .error(reason: noBodyPartsFolderReason)
        }
        return nil
    }

    // MARK: Upload routes

    /// Caps.WANTED addition (cycle 479 already records it;
    /// restated as the #192 route contract, not re-added).
    static let updateAgentInventoryCap = "UpdateAgentInventory"
    /// Legacy UDP fallback message numbers.
    static let assetUploadRequestLow = 333
    static let assetUploadCompleteLow = 334
    static let updateInventoryItemLow = 266
    static let udpUploadTimeoutMs = 4_000
    /// Save-As create: AT_BODYPART, then upload -> equip ->
    /// COF replace -> appearance sync.
    static let saveAsAssetTypeCode = 13
    static let saveAsInventoryTypeCode = 18

    enum UploadRoute: Equatable {
        case updateAgentInventoryTwoStep
        case legacyUdpFallback
    }

    static func uploadRoute(hasUpdateCap: Bool) -> UploadRoute {
        hasUpdateCap ? .updateAgentInventoryTwoStep
            : .legacyUdpFallback
    }

    static func wearableCacheKey(assetId: String) -> String {
        "wearable_\(assetId)"
    }

    static func viewerAssetQuery(assetId: String) -> String {
        "bodypart_id=\(assetId)"
    }

    // MARK: Sheet close guard + bounded sync indicator (mirror cycle 719; Android ffd685ee)

    /// Android's sheet close guard reads live sync/dirty state
    /// at tap time and refuses to close while a sync is active.
    /// SwiftUI state is already live at tap time here, but the
    /// iOS sheet had no sync-active block at all: Done and
    /// swipe-dismiss could leave mid-upload/bake.
    enum ShapeStudioCloseDecision: Equatable {
        case blockedBySync
        case promptDiscard
        case close
    }

    static func closeDecision(
        syncActive: Bool, hasUnsavedChanges: Bool
    ) -> ShapeStudioCloseDecision {
        if syncActive { return .blockedBySync }
        return hasUnsavedChanges ? .promptDiscard : .close
    }

    /// Swipe-dismiss follows the same guard as Done.
    static func interactiveDismissDisabled(
        syncActive: Bool, hasUnsavedChanges: Bool
    ) -> Bool {
        syncActive || hasUnsavedChanges
    }

    /// Android bounds its loader beside the interactive slider
    /// list to a single <4.5 s cycle (WCAG 2.2 SC 2.2.2) and
    /// settles in a static frame. The iOS banner's system
    /// spinner ran unbounded beside the same sliders; it now
    /// settles to a static glyph after this bound, and
    /// immediately under Reduce Motion. The status text and
    /// polite announcement are unchanged either way.
    static let boundedSyncIndicatorSeconds: Double = 4.5

    enum SyncIndicatorPhase: Equatable {
        case hidden
        case spinning
        case settled
    }

    static func syncIndicatorPhase(
        syncActive: Bool, elapsedSeconds: Double, reduceMotion: Bool
    ) -> SyncIndicatorPhase {
        guard syncActive else { return .hidden }
        if reduceMotion { return .settled }
        let elapsed = elapsedSeconds.isNaN ? 0 : elapsedSeconds
        return elapsed >= boundedSyncIndicatorSeconds
            ? .settled : .spinning
    }
}

// Mirror cycle 945 (iOS): landed c944 staged shape-import
// effective-sex filtering. Android truth 8d4010f5
// BodyShapeEditorLogic + VisualParams.matchesSex
// (IDX_MALE=31/id=80). Base slider table does not populate
// ShapeSliderSpec.sex yet: nil = both sexes, filtering is a
// no-op until populated (disclosed, never guessed).
// XML import sheet consumption owed. UNVERIFIED-ON-APPLE.

/// One changed slider in a shape-XML import preview
/// (Android ShapeSliderDiff, fields the filter needs).
struct ShapeImportSliderDiff: Equatable {
    var spec: ShapeSliderSpec
    var importedFloat: Double
    var beforeNormalized: Double = 0
    var afterNormalized: Double = 0
}

/// Import preview sex state (Android ShapeImportDiffPreview
/// fields used by 8d4010f5; full preview type is owed with
/// the iOS XML import sheet, which does not exist yet).
struct ShapeImportSexPreview: Equatable {
    var beforeIsMale: Bool
    var afterIsMale: Bool
    var changedByCategory: [String: [ShapeImportSliderDiff]]
    var sexChanges: Bool { beforeIsMale != afterIsMale }
}

extension BodyShapeEditorPolicy {
    /// Gender (id 80) wire index: avatar_lad.xml
    /// group="0" ID-sorted order, Android IDX_MALE.
    /// Session 1813 audit: currentParams is the 249-byte
    /// wire array (hydrated from wearable/appearance,
    /// fed to live preview), so idxMale is 31 and the
    /// catalog Gender paramIndex matches. The c951
    /// 55 followed the old hand catalog, whose indices
    /// were off-wire (65/83); both are fixed together.
    static let idxMale = 31
    static let maleParamId = 80

    /// Android VisualParams.matchesSex verbatim:
    /// "male" -> isMale, "female" -> !isMale, else true.
    static func matchesAvatarSex(
        spec: ShapeSliderSpec, isMale: Bool
    ) -> Bool {
        switch spec.sex {
        case "male": return isMale
        case "female": return !isMale
        default: return true
        }
    }

    /// Category containing the gender slider (id 80),
    /// Android genderCategory(); fallback "Body".
    static func genderCategory(
        in sliders: [ShapeSliderSpec]
    ) -> String {
        sliders.first { $0.paramIndex == idxMale }?.category
            ?? "Body"
    }

    /// Effective post-import sex for the selected
    /// categories: unchecking the gender category keeps
    /// the current sex even if the file changes it
    /// (Android effectiveIsMale, 8d4010f5).
    static func effectiveIsMale(
        preview: ShapeImportSexPreview,
        selectedCategories: Set<String>,
        sliders: [ShapeSliderSpec]
    ) -> Bool {
        if preview.sexChanges
            && !selectedCategories.contains(
                genderCategory(in: sliders)
            ) {
            return preview.beforeIsMale
        }
        return preview.afterIsMale
    }

    /// True when applying the selection changes sex;
    /// drives the warning banner (Android
    /// effectiveSexChanges; banner was preview.sexChanges
    /// pre-8d4010f5, which warned even when Body was
    /// unchecked and sex could not change).
    static func effectiveSexChanges(
        preview: ShapeImportSexPreview,
        selectedCategories: Set<String>,
        sliders: [ShapeSliderSpec]
    ) -> Bool {
        effectiveIsMale(
            preview: preview,
            selectedCategories: selectedCategories,
            sliders: sliders
        ) != preview.beforeIsMale
    }

    /// Changed diffs filtered to the effective sex,
    /// empty categories omitted, category order kept
    /// as given (Android effectiveChangedByCategory).
    /// iOS sheet must pass categories in shapeCategories
    /// order; Dictionary iteration here is sorted by
    /// that order for determinism.
    static func effectiveChangedByCategory(
        preview: ShapeImportSexPreview,
        selectedCategories: Set<String>,
        sliders: [ShapeSliderSpec]
    ) -> [(category: String, diffs: [ShapeImportSliderDiff])] {
        let target = effectiveIsMale(
            preview: preview,
            selectedCategories: selectedCategories,
            sliders: sliders
        )
        var result: [(String, [ShapeImportSliderDiff])] = []
        for category in shapeCategories {
            guard let diffs = preview.changedByCategory[category]
            else { continue }
            let matching = diffs.filter {
                matchesAvatarSex(spec: $0.spec, isMale: target)
            }
            if !matching.isEmpty {
                result.append((category, matching))
            }
        }
        return result
    }

    /// Imported params to apply: selected categories
    /// only, opposite-sex sliders omitted so they stay
    /// unchanged (Android filterImportedParamsByCategories
    /// post-8d4010f5). Empty selection -> empty.
    static func filterImportedParamsByCategories(
        preview: ShapeImportSexPreview,
        selectedCategories: Set<String>,
        sliders: [ShapeSliderSpec]
    ) -> [Int: Double] {
        if selectedCategories.isEmpty { return [:] }
        var filtered: [Int: Double] = [:]
        for entry in effectiveChangedByCategory(
            preview: preview,
            selectedCategories: selectedCategories,
            sliders: sliders
        )
            where selectedCategories.contains(entry.category) {
            for diff in entry.diffs {
                filtered[diff.spec.id] = diff.importedFloat
            }
        }
        return filtered
    }

    /// Mirror cycle 951: apply filtered imported params
    /// (id -> spec-range float) onto the editor param
    /// array. Each known slider's byte becomes its
    /// rounded normalized byte (preview afterByte
    /// semantics); unknown ids, non-finite values and
    /// out-of-bounds indices skip, every other byte is
    /// preserved (hover byte 248 included). Short arrays
    /// pad to standardParamCount with zeros first.
    static func applyingImportedParams(
        _ imported: [Int: Double],
        sliders: [ShapeSliderSpec],
        to visualParams: [UInt8]
    ) -> [UInt8] {
        var out = visualParams
        if out.count < standardParamCount {
            out += [UInt8](
                repeating: 0,
                count: standardParamCount - out.count
            )
        }
        for spec in sliders {
            guard let value = imported[spec.id],
                  value.isFinite,
                  out.indices.contains(spec.paramIndex)
            else { continue }
            let normalized = wearableFloatToNormalized(
                spec: spec, value: value
            )
            out[spec.paramIndex] = UInt8(min(max(
                Int((normalized * 255).rounded()), 0
            ), 255))
        }
        return out
    }
}

// Mirror cycle 946 (iOS): XML shape-import diff
// preview builder, queued since c944/c945.
// Android truth @bacca81e BodyShapeEditorLogic
// .buildImportDiffPreview + ShapeImportDiffPreview /
// ShapeSliderDiff; VisualParams.isMaleAvatar (IDX_MALE
// weight >= 0.5, missing male param -> 0 -> female).
// Queued XML import sheet consumer still owed: file picker,
// codec parse, category checkboxes, apply via c945
// filterImportedParamsByCategories. Base slider sex table
// population still owed (spec.sex nil until then, so the
// sex filter is inert on the real table — disclosed).

/// Full XML shape-import diff preview (Android
/// ShapeImportDiffPreview). Sex state reuses the c945
/// ShapeImportSexPreview so effective/filter helpers apply.
struct ShapeImportDiffPreview: Equatable {
    var fileName: String
    var archetypeName: String?
    var importedParams: [Int: Double]
    var changedByCategory: [String: [ShapeImportSliderDiff]]
    var totalChangedCount: Int
    var unchangedCount: Int
    var skippedNonShapeCount: Int
    var wornShapeModifiable: Bool
    var sexPreview: ShapeImportSexPreview

    var sexChanges: Bool { sexPreview.sexChanges }
    var beforeIsMale: Bool { sexPreview.beforeIsMale }
    var afterIsMale: Bool { sexPreview.afterIsMale }
}

extension ShapeImportSliderDiff {
    /// Android ShapeSliderDiff percents, clamped 0...100.
    var beforePercent: Int {
        min(max(Int((beforeNormalized * 100).rounded()), 0), 100)
    }

    var afterPercent: Int {
        min(max(Int((afterNormalized * 100).rounded()), 0), 100)
    }

    /// Session 1812 (iOS): Android
    /// ShapeXmlImportPreviewSheet.formatDiffSliderValue
    /// @7863bd09 — Hover (PARAM_ID_HOVER 11001) renders
    /// signed metres, every other slider percent. Metres
    /// = -2 + normalized * 4 with the Android dead zone
    /// (|m| < 0.016 -> 0, so neutral bytes 127/128 read
    /// +0.00 m, never -0.00/+0.02 m); formatting reuses
    /// AccessibleControlsDefaults.formatSignedMeters
    /// (%+0.2f m in the active UI locale since s2036,
    /// Android 9de17795 appearance-hover arm).
    /// Was percent for hover too (c949 owed note).
    func formattedValue(
        isAfter: Bool, locale: Locale = .current
    ) -> String {
        if spec.id == UnifiedShapeEditorPolicy.paramIdHover {
            let normalized = isAfter
                ? afterNormalized : beforeNormalized
            let metres = -2.0 + normalized * 4.0
            return AccessibleControlsDefaults
                .formatSignedMeters(
                    abs(metres) < 0.016 ? 0 : metres, locale: locale
                )
        }
        return "\(isAfter ? afterPercent : beforePercent)%"
    }

    var beforeText: String { formattedValue(isAfter: false) }
    var afterText: String { formattedValue(isAfter: true) }
}

extension BodyShapeEditorPolicy {
    /// Android VisualParams.isMaleAvatar: IDX_MALE byte
    /// weight >= 0.5; out-of-bounds -> 0 -> female (never
    /// readSlider's 0.5 default, which would read male).
    static func isMaleAvatar(visualParams: [UInt8]) -> Bool {
        guard visualParams.indices.contains(idxMale) else {
            return false
        }
        return Double(visualParams[idxMale]) / 255.0 >= 0.5
    }

    /// Android buildImportDiffPreview verbatim semantics:
    /// after-sex from imported male param (finite, >= 0.5)
    /// else current; sliders not matching after-sex are
    /// skipped entirely (not counted unchanged); missing /
    /// non-finite imported values count unchanged; imported
    /// floats clamp to spec range; change decided by
    /// rounded byte equality, not float equality; groups
    /// in shapeCategories order, unknown categories after
    /// in first-seen order; blank file name -> "shape.xml".
    static func buildImportDiffPreview(
        fileName: String,
        archetypeName: String?,
        currentParams: [UInt8],
        importedParams: [Int: Double],
        sliders: [ShapeSliderSpec],
        skippedNonShapeCount: Int = 0,
        wornShapeModifiable: Bool = true
    ) -> ShapeImportDiffPreview {
        let beforeIsMale = isMaleAvatar(visualParams: currentParams)
        let resolvedMaleParamId = sliders.first {
            $0.paramIndex == idxMale
        }?.id ?? maleParamId
        let afterIsMale: Bool
        if let importedMale = importedParams[resolvedMaleParamId],
           importedMale.isFinite {
            afterIsMale = importedMale >= 0.5
        } else {
            afterIsMale = beforeIsMale
        }

        var orderedCategories = shapeCategories.filter { category in
            sliders.contains { $0.category == category }
        }
        for spec in sliders
            where !orderedCategories.contains(spec.category) {
            orderedCategories.append(spec.category)
        }

        var grouped: [String: [ShapeImportSliderDiff]] = [:]
        var totalChanged = 0
        var unchanged = 0
        for category in orderedCategories {
            for spec in sliders where spec.category == category {
                guard matchesAvatarSex(
                    spec: spec, isMale: afterIsMale
                )
                else { continue }
                let beforeNormalized = readSlider(
                    visualParams: currentParams, spec: spec
                )
                let beforeByte = min(max(
                    Int((beforeNormalized * 255).rounded()), 0
                ), 255)
                guard let importedFloat = importedParams[spec.id],
                      importedFloat.isFinite
                else {
                    unchanged += 1
                    continue
                }
                let clamped = min(
                    max(importedFloat, spec.valueMin), spec.valueMax
                )
                let afterNormalized = wearableFloatToNormalized(
                    spec: spec, value: clamped
                )
                let afterByte = min(max(
                    Int((afterNormalized * 255).rounded()), 0
                ), 255)
                if beforeByte != afterByte {
                    grouped[category, default: []].append(
                        ShapeImportSliderDiff(
                            spec: spec,
                            importedFloat: clamped,
                            beforeNormalized: beforeNormalized,
                            afterNormalized: afterNormalized
                        )
                    )
                    totalChanged += 1
                } else {
                    unchanged += 1
                }
            }
        }

        let trimmedName = fileName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return ShapeImportDiffPreview(
            fileName: trimmedName.isEmpty ? "shape.xml" : fileName,
            archetypeName: archetypeName,
            importedParams: importedParams,
            changedByCategory: grouped,
            totalChangedCount: totalChanged,
            unchangedCount: unchanged,
            skippedNonShapeCount: skippedNonShapeCount,
            wornShapeModifiable: wornShapeModifiable,
            sexPreview: ShapeImportSexPreview(
                beforeIsMale: beforeIsMale,
                afterIsMale: afterIsMale,
                changedByCategory: grouped
            )
        )
    }
}

// Mirror cycle 949 (iOS): XML shape-import preview sheet
// policy + view consumer, queued since c944-c946.
// Android truth ShapeXmlImportPreviewSheet.kt @e939374d:
// all changed categories start selected + expanded,
// effective-sex diffs/count drive Apply (enabled only
// when selectedChangedCount > 0), no-modify banner when
// the worn shape is not modifiable, sex-change banner
// only on effectiveSexChanges. iOS parameters: single-
// window touch sheet, 44 pt targets, safe-area footer.
// File picker / codec parse / apply-to-draft wiring and
// base slider sex table still owed; title/banner strings
// are English floor until xcstrings keys land (counts /
// apply / category / disclosure reuse AppearanceXmlLabels).
// Hover diff signed-metres landed s1812.
// UNVERIFIED-ON-APPLE (no Xcode; balance + replica only).

enum ShapeXmlImportSheetPolicy {
    enum SexBanner: Equatable {
        case none, toMale, toFemale
    }

    static func defaultCategories(
        _ preview: ShapeImportDiffPreview
    ) -> Set<String> {
        Set(preview.changedByCategory.keys)
    }

    static func selectedChangedCount(
        effective: [(category: String,
                     diffs: [ShapeImportSliderDiff])],
        selectedCategories: Set<String>
    ) -> Int {
        effective.reduce(0) { total, entry in
            total + (selectedCategories.contains(entry.category)
                ? entry.diffs.count : 0)
        }
    }

    static func applyEnabled(selectedChangedCount: Int) -> Bool {
        selectedChangedCount > 0
    }

    static func showsNoModifyBanner(
        _ preview: ShapeImportDiffPreview
    ) -> Bool {
        !preview.wornShapeModifiable
    }

    static func sexBanner(
        preview: ShapeImportDiffPreview,
        selectedCategories: Set<String>,
        sliders: [ShapeSliderSpec]
    ) -> SexBanner {
        guard BodyShapeEditorPolicy.effectiveSexChanges(
            preview: preview.sexPreview,
            selectedCategories: selectedCategories,
            sliders: sliders
        )
        else { return .none }
        return preview.afterIsMale ? .toMale : .toFemale
    }
}

// Session 1807 (iOS): shape-XML import codec, the
// parse half owed since c946/c949 (sheet + preview
// builder landed without a parser). Android truth
// ShapeXmlCodec.importXml @4da7d291: 512 KiB cap,
// UTF-8 BOM stripped, blank -> emptyInput, XXE-hardened
// parse (here XmlSupportPolicy.hardenedParser: DOCTYPE/
// ENTITY pre-scan + external entities unresolved, so an
// XXE payload is malformed, matching Android's
// XmlSupport throw), root linden_genepool (version
// empty or "1.0", else unsupportedVersion; first direct
// <archetype> child required) or bare <archetype> root,
// else invalidSchema. Only DIRECT <param> children of
// the archetype count; a param with unparseable id/value,
// non-finite value, or an id outside the supplied slider
// table is skipped and counted; values clamp to the
// spec range (clamped ids recorded); duplicate ids:
// last wins. No surviving params -> emptyParams.
// Error cases mirror AppearanceXmlImportError names so
// the file-picker caller maps 1:1 into
// AppearanceXmlLabels.errorText. File picker and
// apply-to-draft caller still owed; export half
// landed s1808 (exportXml below).
// UNVERIFIED-ON-APPLE (no Xcode; balance + replica).

enum ShapeXmlImportError: Equatable {
    case emptyInput
    case tooLarge
    case malformed
    case unsupportedVersion
    case invalidSchema
    case emptyParams
}

struct ShapeXmlImportSuccess: Equatable {
    var archetypeName: String?
    var parameters: [Int: Double]
    var skippedNonShapeCount: Int
    var clampedParamIds: Set<Int>
}

enum ShapeXmlImportResult: Equatable {
    case success(ShapeXmlImportSuccess)
    case failure(ShapeXmlImportError)
}

enum ShapeXmlCodec {
    static let maxImportBytes = 512 * 1024
    static let formatVersion = "1.0"

    static let defaultArchetypeName = "My Shape"

    // Session 1808: export half, Android
    // ShapeXmlCodec.exportXml @4c341712 verbatim shape:
    // linden_genepool 1.0 document, one <param> per shape
    // slider in supplied-table order (Android emits its
    // wire-table order; the iOS table is caller-supplied),
    // value = byte/255 mapped into the spec range and
    // clamped, u8 = rounded normalized byte, %.6f
    // en_US_POSIX, name/label escaped with quotes, CR/LF
    // in the archetype name flattened, blank -> "My
    // Shape". Short visualParams pad to 249 with each
    // slider's defaultNormalized byte (Android pads from
    // its wire-table defaults); duplicate ids and
    // out-of-bounds paramIndex rows are skipped.
    static func exportXml(
        visualParams: [UInt8],
        sliders: [ShapeSliderSpec],
        archetypeName: String = defaultArchetypeName
    ) -> String {
        let standard = BodyShapeEditorPolicy
            .standardParamCount
        var padded = visualParams
        if padded.count < standard {
            padded += [UInt8](
                repeating: 128,
                count: standard - padded.count
            )
            for spec in sliders
                where spec.paramIndex >= visualParams.count
                && padded.indices.contains(spec.paramIndex) {
                let fallback = spec.defaultNormalized
                    .isFinite ? spec.defaultNormalized : 0.5
                let norm = min(max(fallback, 0), 1)
                padded[spec.paramIndex] = UInt8(
                    min(max((norm * 255).rounded(), 0), 255)
                )
            }
        }
        let clean = archetypeName
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        let name = clean.isEmpty
            ? defaultArchetypeName : clean
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\""
            + " standalone=\"yes\"?>\n"
        out += "<linden_genepool version=\""
            + formatVersion + "\">\n"
        out += "  <archetype name=\""
            + XmlSupportPolicy.escapeXml(
                name, escapeQuotes: true
            )
            + "\">\n"
        var seen: Set<Int> = []
        for spec in sliders {
            guard seen.insert(spec.id).inserted,
                  padded.indices.contains(spec.paramIndex)
            else { continue }
            let normalized = Double(
                padded[spec.paramIndex]
            ) / 255.0
            let raw = spec.valueMin + normalized
                * (spec.valueMax - spec.valueMin)
            let clamped = min(
                max(raw, spec.valueMin), spec.valueMax
            )
            let u8 = Int(min(max(
                (BodyShapeEditorPolicy
                    .wearableFloatToNormalized(
                        spec: spec, value: clamped
                    )
                    * 255).rounded(), 0
            ), 255))
            out += "    <param id=\"\(spec.id)\" name=\""
                + XmlSupportPolicy.escapeXml(
                    spec.label, escapeQuotes: true
                )
                + "\" value=\""
                + formatXmlFloat(clamped)
                + "\" u8=\"\(u8)\" type=\"f32\""
                + " wearable=\"shape\" group=\"0\"/>\n"
        }
        out += "  </archetype>\n</linden_genepool>\n"
        return out
    }

    private static func formatXmlFloat(
        _ value: Double
    ) -> String {
        if !value.isFinite || abs(value) < 1e-7 {
            return "0.000000"
        }
        let formatted = String(
            format: "%.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            value
        )
        return formatted == "-0.000000"
            ? "0.000000" : formatted
    }

    static func importXml(
        _ xml: String, sliders: [ShapeSliderSpec]
    ) -> ShapeXmlImportResult {
        if xml.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty {
            return .failure(.emptyInput)
        }
        return importXml(Data(xml.utf8), sliders: sliders)
    }

    static func importXml(
        _ data: Data, sliders: [ShapeSliderSpec]
    ) -> ShapeXmlImportResult {
        if data.isEmpty { return .failure(.emptyInput) }
        if data.count > maxImportBytes {
            return .failure(.tooLarge)
        }
        var bytes = [UInt8](data)
        if bytes.count >= 3, bytes[0] == 0xEF,
           bytes[1] == 0xBB, bytes[2] == 0xBF {
            bytes.removeFirst(3)
        }
        if bytes.allSatisfy({
            $0 == 0x20 || $0 == 0x0A || $0 == 0x0D
                || $0 == 0x09
        }) {
            return .failure(.emptyInput)
        }
        guard let parser = XmlSupportPolicy
            .hardenedParser(data: Data(bytes))
        else { return .failure(.malformed) }
        let delegate = ShapeXmlParserDelegate(
            sliders: sliders
        )
        parser.delegate = delegate
        guard parser.parse(), !delegate.parseFailed else {
            return .failure(.malformed)
        }
        switch delegate.rootName {
        case "linden_genepool":
            if !delegate.rootVersion.isEmpty,
               delegate.rootVersion != formatVersion {
                return .failure(.unsupportedVersion)
            }
            if !delegate.archetypeFound {
                return .failure(.invalidSchema)
            }
        case "archetype":
            break
        default:
            return .failure(.invalidSchema)
        }
        if delegate.parameters.isEmpty {
            return .failure(.emptyParams)
        }
        return .success(ShapeXmlImportSuccess(
            archetypeName: delegate.archetypeName,
            parameters: delegate.parameters,
            skippedNonShapeCount: delegate.skippedNonShapeCount,
            clampedParamIds: delegate.clampedParamIds
        ))
    }
}

private final class ShapeXmlParserDelegate:
    NSObject, XMLParserDelegate {
    private let slidersById: [Int: ShapeSliderSpec]
    private var depth = 0
    private var archetypeDepth: Int?
    private var archetypeClosed = false
    var parseFailed = false
    var rootName: String?
    var rootVersion = ""
    var archetypeFound = false
    var archetypeName: String?
    var parameters: [Int: Double] = [:]
    var skippedNonShapeCount = 0
    var clampedParamIds: Set<Int> = []

    init(sliders: [ShapeSliderSpec]) {
        slidersById = Dictionary(
            sliders.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func cleanName(
        _ raw: String?
    ) -> String? {
        let trimmed = (raw ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty ? nil : trimmed
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        depth += 1
        if depth == 1 {
            rootName = elementName
            rootVersion = (attributeDict["version"] ?? "")
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            if elementName == "archetype" {
                archetypeDepth = 1
                archetypeFound = true
                archetypeName = cleanName(
                    attributeDict["name"]
                )
            }
            return
        }
        if !archetypeFound {
            if rootName == "linden_genepool", depth == 2,
               elementName == "archetype" {
                archetypeDepth = depth
                archetypeFound = true
                archetypeName = cleanName(
                    attributeDict["name"]
                )
            }
            return
        }
        guard !archetypeClosed,
              let archetypeDepth,
              depth == archetypeDepth + 1,
              elementName == "param"
        else { return }
        let idText = (attributeDict["id"] ?? "")
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        var valueText = (attributeDict["value"] ?? "")
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        // Kotlin Float.parseFloat accepts an f/d suffix.
        if let last = valueText.last,
           "fFdD".contains(last) {
            valueText = String(valueText.dropLast())
        }
        guard let paramId = Int(idText),
              let rawValue = Double(valueText),
              rawValue.isFinite,
              let spec = slidersById[paramId]
        else {
            skippedNonShapeCount += 1
            return
        }
        let clamped = min(
            max(rawValue, spec.valueMin), spec.valueMax
        )
        if clamped != rawValue {
            clampedParamIds.insert(paramId)
        }
        parameters[paramId] = clamped
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "archetype",
           depth == archetypeDepth {
            archetypeClosed = true
        }
        depth -= 1
    }

    func parser(
        _ parser: XMLParser,
        parseErrorOccurred parseError: Error
    ) {
        parseFailed = true
    }
}
