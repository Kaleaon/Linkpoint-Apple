import Foundation

// MARK: - Parcel edit draft, iOS (mirror cycle 697)

//
// Origin check: newest Apple landing ef16368e..b8e5a632 is
// session s1426 (G-696-1 wearable guard host in
// ShapeStudioSheet + SwiftFormat fixes) - iOS-internal shell
// wiring, nothing to mirror to other shells. This leg instead
// advances the queued Android burst remainder: PR #1558
// ParcelEditDraft (Android 59cccf90..30631c3d), the same
// contract the macOS leg staged in c696, translated to iOS
// parameters below - never a copy of the mac shell.
// Not a duplicate: iOS ParcelAdminGatingPolicy gates who may
// manage a parcel; it has no draft/dirty/conflict state.
//
// Android contract kept: 11 tracked fields; editing back to
// the baseline value clears that field's dirty flag and
// clearing the last one clears conflict/pending/dismissed;
// same-parcel reconcile syncs clean fields, preserves dirty
// ones, and flags serverChangedWhileDirty only when the
// server changed a dirty field to a value differing from
// the draft (convergence is not a conflict); crossing to a
// different parcel switches cleanly when clean, otherwise
// holds pendingParcelSwitch (a dismissed parcel does not
// re-prompt, a third parcel does); keep-local acknowledges
// the banner, reload discards to baseline, discard-and-load
// takes the pending parcel; scoped clear clears only the
// saved section, then reconciles the confirmed snapshot so
// clean fields sync and remaining dirty conflicts surface;
// retry bounds snap to the 4 m grid, centre 124..128 when
// position is missing/non-finite, clamped at region edges.
//
// iOS parameters, never an Android/mac copy:
// - One draft per presented parcel sheet (single-window,
//   touch): the sheet owns the draft in @State; there is no
//   second window to keep in sync, and backgrounding the app
//   must not drop dirty state (strict lifecycle).
// - Swipe-to-dismiss / Cancel while dirty prompts
//   (confirmationDialog: Apply / Discard / Keep Editing);
//   a clean sheet dismisses immediately. Interactive
//   dismissal is disabled while dirty so the prompt is the
//   only exit path.
// - Apply lives in the sheet toolbar, enabled only when
//   dirty and the can-manage gate passes; conflict and
//   parcel-switch banners are inline rows at the top of the
//   form (safe-area aware, 44 pt touch targets) and never
//   steal VoiceOver focus from the field being edited.
// - Text fields keep the user's raw text (auto-return,
//   pass price/hours) exactly as Android does; parsing and
//   validation stay with the apply path, not the draft.
// Defects not copied: Android clearDirty syncs cleared
// fields to the OLD baseline and relies on a later reconcile
// to fix them (a confirmed snapshot equal to baseline, or
// none, leaves the just-saved edit reverted in the UI);
// here cleared fields sync to the confirmed snapshot when
// given, else keep the draft value that was just saved.
// Android also compares raw passPrice for server change
// while the draft text is coerced >= 0, so a negative server
// price can flag a phantom conflict; comparisons here use
// the same coerced text on both sides.
// UNVERIFIED-ON-APPLE (no Xcode here). Host wiring (parcel
// sheet @State, ParcelProperties feed, update-flag bit
// mapping from base, banners) is G-697-1; no protocol
// behaviour invented.

struct ParcelDraftVec: Equatable {
    var x: Double
    var y: Double
    var z: Double
}

/// Server parcel snapshot fields the draft tracks (subset of
/// Android ParcelInfo; identity is localId).
struct ParcelDraftSnapshot: Equatable {
    var localId: Int
    var name: String
    var description: String
    var musicUrl: String
    var mediaUrl: String
    var obscureMusic: Bool
    var obscureMedia: Bool
    var parcelFlags: UInt32
    var landingTypeCode: Int
    var userLocation: ParcelDraftVec
    var userLookAt: ParcelDraftVec
    var otherCleanTime: Int
    var passPrice: Int
    var passHours: Double

    init(
        localId: Int,
        name: String,
        description: String,
        musicUrl: String,
        mediaUrl: String,
        obscureMusic: Bool = false,
        obscureMedia: Bool = false,
        parcelFlags: UInt32,
        landingTypeCode: Int,
        userLocation: ParcelDraftVec,
        userLookAt: ParcelDraftVec,
        otherCleanTime: Int,
        passPrice: Int,
        passHours: Double
    ) {
        self.localId = localId
        self.name = name
        self.description = description
        self.musicUrl = musicUrl
        self.mediaUrl = mediaUrl
        self.obscureMusic = obscureMusic
        self.obscureMedia = obscureMedia
        self.parcelFlags = parcelFlags
        self.landingTypeCode = landingTypeCode
        self.userLocation = userLocation
        self.userLookAt = userLookAt
        self.otherCleanTime = otherCleanTime
        self.passPrice = passPrice
        self.passHours = passHours
    }
}

enum ParcelDraftField: CaseIterable {
    case name, description, musicUrl, mediaUrl, obscureMusic, obscureMedia, flags
    case landingType, landingLocation, landingLookAt
    case autoReturn, passPrice, passHours
}

enum ParcelSheetDismissDecision: Equatable {
    case dismissNow
    case promptApplyDiscardKeepEditing
}

struct ParcelEditDraftPolicy: Equatable {
    private(set) var baseline: ParcelDraftSnapshot
    private(set) var name: String
    private(set) var description: String
    private(set) var musicUrl: String
    private(set) var mediaUrl: String
    private(set) var obscureMusic: Bool
    private(set) var obscureMedia: Bool
    private(set) var flags: UInt32
    private(set) var landingTypeCode: Int
    private(set) var landingLocation: ParcelDraftVec
    private(set) var landingLookAt: ParcelDraftVec
    private(set) var autoReturnText: String
    private(set) var passPriceText: String
    private(set) var passHoursText: String
    private(set) var dirtyFields: Set<ParcelDraftField> = []
    private(set) var serverChangedWhileDirty = false
    private(set) var pendingParcelSwitch: ParcelDraftSnapshot?
    private(set) var dismissedSwitchLocalId: Int?

    init(parcel: ParcelDraftSnapshot) {
        baseline = parcel
        name = parcel.name
        description = parcel.description
        musicUrl = parcel.musicUrl
        mediaUrl = parcel.mediaUrl
        obscureMusic = parcel.obscureMusic
        obscureMedia = parcel.obscureMedia
        flags = parcel.parcelFlags
        landingTypeCode = parcel.landingTypeCode
        landingLocation = parcel.userLocation
        landingLookAt = parcel.userLookAt
        autoReturnText = String(parcel.otherCleanTime)
        passPriceText = Self.passPriceText(parcel.passPrice)
        passHoursText = Self.passHoursText(parcel.passHours)
    }

    var localId: Int { baseline.localId }
    var hasDirtyFields: Bool { !dirtyFields.isEmpty }
    func isDirty(_ field: ParcelDraftField) -> Bool {
        dirtyFields.contains(field)
    }

    static func passPriceText(_ price: Int) -> String {
        String(max(0, price))
    }

    static func passHoursText(_ hours: Double) -> String {
        if hours == hours.rounded() && abs(hours) < 1e15 {
            return String(Int(hours))
        }
        return String(hours)
    }

    // MARK: Editing (reverting to baseline clears dirty)

    private mutating func update(
        _ field: ParcelDraftField, matchesBaseline: Bool
    ) {
        if matchesBaseline {
            dirtyFields.remove(field)
        } else {
            dirtyFields.insert(field)
        }
        if dirtyFields.isEmpty {
            serverChangedWhileDirty = false
            pendingParcelSwitch = nil
            dismissedSwitchLocalId = nil
        }
    }

    mutating func setName(_ value: String) {
        name = value
        update(.name, matchesBaseline: value == baseline.name)
    }

    mutating func setDescription(_ value: String) {
        description = value
        update(.description,
               matchesBaseline: value == baseline.description)
    }

    mutating func setMusicUrl(_ value: String) {
        musicUrl = value
        update(.musicUrl,
               matchesBaseline: value == baseline.musicUrl)
    }

    mutating func setMediaUrl(_ value: String) {
        mediaUrl = value
        update(.mediaUrl,
               matchesBaseline: value == baseline.mediaUrl)
    }

    mutating func setObscureMusic(_ value: Bool) {
        obscureMusic = value
        update(.obscureMusic,
               matchesBaseline: value == baseline.obscureMusic)
    }

    mutating func setObscureMedia(_ value: Bool) {
        obscureMedia = value
        update(.obscureMedia,
               matchesBaseline: value == baseline.obscureMedia)
    }

    mutating func setFlags(_ value: UInt32) {
        flags = value
        update(.flags,
               matchesBaseline: value == baseline.parcelFlags)
    }

    mutating func setLandingTypeCode(_ value: Int) {
        landingTypeCode = value
        update(.landingType,
               matchesBaseline: value == baseline.landingTypeCode)
    }

    mutating func setLandingLocation(_ value: ParcelDraftVec) {
        landingLocation = value
        update(.landingLocation,
               matchesBaseline: value == baseline.userLocation)
    }

    mutating func setLandingLookAt(_ value: ParcelDraftVec) {
        landingLookAt = value
        update(.landingLookAt,
               matchesBaseline: value == baseline.userLookAt)
    }

    mutating func setAutoReturnText(_ value: String) {
        autoReturnText = value
        update(.autoReturn, matchesBaseline:
            value == String(baseline.otherCleanTime))
    }

    mutating func setPassPriceText(_ value: String) {
        passPriceText = value
        update(.passPrice, matchesBaseline:
            value == Self.passPriceText(baseline.passPrice))
    }

    mutating func setPassHoursText(_ value: String) {
        passHoursText = value
        update(.passHours, matchesBaseline:
            value == Self.passHoursText(baseline.passHours))
    }

    // MARK: Reconcile live ParcelProperties

    private func draftMatches(
        _ server: ParcelDraftSnapshot,
        _ field: ParcelDraftField
    ) -> Bool {
        switch field {
        case .name: return name == server.name
        case .description: return description == server.description
        case .musicUrl: return musicUrl == server.musicUrl
        case .mediaUrl: return mediaUrl == server.mediaUrl
        case .obscureMusic: return obscureMusic == server.obscureMusic
        case .obscureMedia: return obscureMedia == server.obscureMedia
        case .flags: return flags == server.parcelFlags
        case .landingType:
            return landingTypeCode == server.landingTypeCode
        case .landingLocation:
            return landingLocation == server.userLocation
        case .landingLookAt:
            return landingLookAt == server.userLookAt
        case .autoReturn:
            return autoReturnText == String(server.otherCleanTime)
        case .passPrice:
            return passPriceText == Self.passPriceText(server.passPrice)
        case .passHours:
            return passHoursText == Self.passHoursText(server.passHours)
        }
    }

    private func serverChanged(
        _ field: ParcelDraftField,
        to incoming: ParcelDraftSnapshot
    ) -> Bool {
        switch field {
        case .name: return baseline.name != incoming.name
        case .description:
            return baseline.description != incoming.description
        case .musicUrl: return baseline.musicUrl != incoming.musicUrl
        case .mediaUrl: return baseline.mediaUrl != incoming.mediaUrl
        case .obscureMusic:
            return baseline.obscureMusic != incoming.obscureMusic
        case .obscureMedia:
            return baseline.obscureMedia != incoming.obscureMedia
        case .flags:
            return baseline.parcelFlags != incoming.parcelFlags
        case .landingType:
            return baseline.landingTypeCode != incoming.landingTypeCode
        case .landingLocation:
            return baseline.userLocation != incoming.userLocation
        case .landingLookAt:
            return baseline.userLookAt != incoming.userLookAt
        case .autoReturn:
            return baseline.otherCleanTime != incoming.otherCleanTime
        case .passPrice:
            return Self.passPriceText(baseline.passPrice)
                != Self.passPriceText(incoming.passPrice)
        case .passHours:
            return Self.passHoursText(baseline.passHours)
                != Self.passHoursText(incoming.passHours)
        }
    }

    mutating func reconcile(_ incoming: ParcelDraftSnapshot) {
        if incoming.localId != localId {
            if !hasDirtyFields {
                self = ParcelEditDraftPolicy(parcel: incoming)
            } else {
                pendingParcelSwitch = incoming.localId == dismissedSwitchLocalId ? nil : incoming
            }
            return
        }
        if incoming == baseline && pendingParcelSwitch == nil
            && dismissedSwitchLocalId == nil {
            return
        }
        let conflicted = dirtyFields.contains {
            serverChanged($0, to: incoming)
                && !draftMatches(incoming, $0)
        }
        if !isDirty(.name) { name = incoming.name }
        if !isDirty(.description) {
            description = incoming.description
        }
        if !isDirty(.musicUrl) { musicUrl = incoming.musicUrl }
        if !isDirty(.mediaUrl) { mediaUrl = incoming.mediaUrl }
        if !isDirty(.obscureMusic) {
            obscureMusic = incoming.obscureMusic
        }
        if !isDirty(.obscureMedia) {
            obscureMedia = incoming.obscureMedia
        }
        if !isDirty(.flags) { flags = incoming.parcelFlags }
        if !isDirty(.landingType) {
            landingTypeCode = incoming.landingTypeCode
        }
        if !isDirty(.landingLocation) {
            landingLocation = incoming.userLocation
        }
        if !isDirty(.landingLookAt) {
            landingLookAt = incoming.userLookAt
        }
        if !isDirty(.autoReturn) {
            autoReturnText = String(incoming.otherCleanTime)
        }
        if !isDirty(.passPrice) {
            passPriceText = Self.passPriceText(incoming.passPrice)
        }
        if !isDirty(.passHours) {
            passHoursText = Self.passHoursText(incoming.passHours)
        }
        baseline = incoming
        serverChangedWhileDirty =
            serverChangedWhileDirty || conflicted
        pendingParcelSwitch = nil
        dismissedSwitchLocalId = nil
    }

    // MARK: Banner resolutions

    mutating func keepLocalEdits() {
        serverChangedWhileDirty = false
    }

    mutating func reloadServerValues() {
        self = ParcelEditDraftPolicy(parcel: baseline)
    }

    mutating func discardAndLoadPendingParcel() {
        if let pending = pendingParcelSwitch {
            self = ParcelEditDraftPolicy(parcel: pending)
        }
    }

    mutating func keepEditingAfterParcelSwitch() {
        dismissedSwitchLocalId =
            pendingParcelSwitch?.localId ?? dismissedSwitchLocalId
        pendingParcelSwitch = nil
    }

    // MARK: Scoped clear after a confirmed save

    /// Clears only `fields` (the saved section; the caller maps
    /// ParcelUpdateFlags bits to fields from base), syncing
    /// cleared fields to `confirmed` when given and otherwise
    /// keeping the just-saved draft values, then reconciles
    /// `confirmed` so clean fields sync and remaining dirty
    /// conflicts surface.
    mutating func clearDirty(
        fields: Set<ParcelDraftField>,
        confirmed: ParcelDraftSnapshot? = nil
    ) {
        if let confirmed, confirmed.localId == localId {
            if fields.contains(.name) { name = confirmed.name }
            if fields.contains(.description) {
                description = confirmed.description
            }
            if fields.contains(.musicUrl) {
                musicUrl = confirmed.musicUrl
            }
            if fields.contains(.mediaUrl) {
                mediaUrl = confirmed.mediaUrl
            }
            if fields.contains(.obscureMusic) {
                obscureMusic = confirmed.obscureMusic
            }
            if fields.contains(.obscureMedia) {
                obscureMedia = confirmed.obscureMedia
            }
            if fields.contains(.flags) {
                flags = confirmed.parcelFlags
            }
            if fields.contains(.landingType) {
                landingTypeCode = confirmed.landingTypeCode
            }
            if fields.contains(.landingLocation) {
                landingLocation = confirmed.userLocation
            }
            if fields.contains(.landingLookAt) {
                landingLookAt = confirmed.userLookAt
            }
            if fields.contains(.autoReturn) {
                autoReturnText = String(confirmed.otherCleanTime)
            }
            if fields.contains(.passPrice) {
                passPriceText = Self.passPriceText(confirmed.passPrice)
            }
            if fields.contains(.passHours) {
                passHoursText = Self.passHoursText(confirmed.passHours)
            }
        }
        dirtyFields.subtract(fields)
        if dirtyFields.isEmpty {
            serverChangedWhileDirty = false
            pendingParcelSwitch = nil
            dismissedSwitchLocalId = nil
        }
        if let confirmed, confirmed.localId == localId,
           confirmed != baseline {
            reconcile(confirmed)
        }
    }

    mutating func clearDirtyForAutoReturn(
        confirmed: ParcelDraftSnapshot? = nil
    ) {
        clearDirty(fields: [.autoReturn], confirmed: confirmed)
    }

    // MARK: iOS sheet parameters

    /// Toolbar Apply enablement also requires the
    /// can-manage gate at the call site.
    func applyButtonEnabled(canManageParcel: Bool) -> Bool {
        canManageParcel && hasDirtyFields
    }

    /// Dirty sheets disable interactive (swipe) dismissal
    /// and prompt on Cancel; clean sheets dismiss freely.
    var interactiveDismissDisabled: Bool { hasDirtyFields }

    func sheetDismissDecision() -> ParcelSheetDismissDecision {
        hasDirtyFields ? .promptApplyDiscardKeepEditing : .dismissNow
    }

    /// 4 m-snapped retry cell (Android parcelRetryBounds);
    /// centre 124..128 when position is missing/non-finite.
    static func retryBounds(
        position: ParcelDraftVec?
    ) -> (west: Double, south: Double, east: Double, north: Double) {
        let step = 4.0
        let maxOrigin = 256.0 - step
        guard let position, position.x.isFinite,
              position.y.isFinite else {
            return (124, 124, 128, 128)
        }
        let snappedX = (min(maxOrigin, max(0, position.x)) / step).rounded(.down) * step
        let snappedY = (min(maxOrigin, max(0, position.y)) / step).rounded(.down) * step
        let west = min(maxOrigin, max(0, snappedX))
        let south = min(maxOrigin, max(0, snappedY))
        return (west, south, west + step, south + step)
    }
}
