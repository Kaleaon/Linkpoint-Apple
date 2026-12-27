// Linkpoint for iOS — script dialogs (llDialog / llTextBox, design §6).
//
// The pure-Swift mirror of the Android trunk's script-dialog landing
// (Kaleaon/Linkpoint-Android remote main da6e1b062, "feat: script dialogs
// + text boxes (llDialog/llTextBox) ported from React-Linkpoint"): the
// ScriptDialog model, the ScriptDialogReply builder, the cap-25
// drop-oldest dialogs queue, and the SwiftUI card — plus the base
// half, which the trunk does NOT have: linkpoint-base already decodes
// ScriptDialog and routes it into the core offers flow
// (`ViewerSession.onScriptDialog` → `PendingOffer.ScriptDialog`,
// `respondToScriptDialog(offer, buttonIndex)` sends the reply), so the
// iOS shell reads dialogs from the core's `offers` flow and answers
// through it, instead of owning a second wire decode.
//
// PRIMARY SOURCES (read 2026-12-01):
// - `message_template.msg` (the official template,
//   `~/workspace/secondlife-skills-repo/sources/message_template.msg`):
//   `ScriptDialog Low 190 Trusted Zerocoded` (:4321) — Data block
//   (ObjectID, FirstName Variable 1, LastName Variable 1, ObjectName
//   Variable 1, Message Variable 2, ChatChannel S32, ImageID) +
//   Buttons Variable block (ButtonLabel Variable 1 each) — and
//   `ScriptDialogReply Low 191 NotTrusted Zerocoded` (:4347) —
//   AgentData (AgentID, SessionID) + Data (ObjectID, ChatChannel S32,
//   ButtonIndex S32, ButtonLabel Variable 1). The Second Life Wiki
//   layouts agree field-for-field (ScriptDialog / ScriptDialogReply).
// - linkpoint-base (local base-seed, U-67 in flight there, NOT
//   modified): `Wire.kt:126-127` (`ScriptDialog = low(190)`,
//   `ScriptDialogReply = low(191)`), `Messages.kt:84-95` (decode —
//   Data block, variable Buttons block, optional OwnerData block),
//   `Messages.kt:665-675` (reply builder — AgentData + objectId +
//   channel + buttonIndex + str1 label), `ViewerSession.kt:1783-1792`
//   (`onScriptDialog`: mute-suppressed, then a `PendingOffer.
//   ScriptDialog`, auto-answered by the omnifilter first),
//   `ViewerSession.kt:4879-4884` (`respondToScriptDialog`: the label
//   comes from the offer's buttons), `Models.kt:335-348`
//   (`PendingOffer.ScriptDialog`: id, fromId, fromName, text,
//   objectId, ownerId, chatChannel, buttons).
// - Android trunk da6e1b062 (`Models.kt`, `Messages.kt`, `Wire.kt`,
//   `ViewerSession.kt`, `InfoScreens.kt`, `Root.kt`,
//   `ScriptDialogTest.kt`): the model shape, the reply layout, the
//   queue rule, the card layout, the test vectors. The trunk's wire
//   NUMBERS ARE WRONG (see F393.1 below) — everything else matches
//   the template and the base field-for-field.
// - React-Linkpoint `src/linkpoint/interactions.ts` (the semantics
//   donor): the `!!llTextBox!!` marker, the cap-25 queue, empty text
//   refused, dismiss sends nothing.
//
// F393.1 — THE ANDROID LANDING'S WIRE NUMBERS ARE WRONG (found this
// cycle, 2026-12-01; NOT a mirror gap — the target itself is wrong):
// da6e1b062 numbers the messages Low 430 / Low 431, citing "the
// official message_template.msg". The template says Low 190 / Low
// 191 (verified above, primary source). The base agrees (190/191).
// A viewer listening on 430 never sees a real sim's dialog (sims
// send 190), and a reply sent as 431 is not the message the sim
// expects (191) — the Android landing cannot complete one live
// dialog exchange until its numbers are corrected to 190/191. The
// trunk's own tests cannot catch this: its FakeSim speaks the same
// wrong numbers on both ends. This iOS mirror follows the TEMPLATE
// (190/191) and the base, NOT the trunk's numbers. The coordinator
// owns the Android correction (the fix is two constants in the
// trunk's `Wire.kt`); this leg does NOT touch the Android repo.
// Recorded here so the parity claim stays honest: iOS and base
// agree with the template; Android does not (yet).
//
// THE MODEL (verbatim from the trunk — do NOT "simplify" it):
// - A dialog exists only because the simulator sent ScriptDialog.
// - Text-box detection is the `!!llTextBox!!` marker label (React
//   sl-interactions semantics): the marker button is a prompt for
//   typed text, not a choice — `visibleButtons` excludes it.
// - MAX_REPLY_BYTES 254: the reply label is a Variable 1 field, and
//   the wire writer adds a NUL terminator inside the same 255-byte
//   budget, so the label's UTF-8 form must fit 254 bytes.
// - The queue holds 25 unanswered dialogs, oldest first; past the
//   cap the oldest drop off (React-Linkpoint's rule). The base
//   offers flow itself is UNCAPPED — the shell applies the cap when
//   it maps offers into this queue (a deliberate difference from
//   the base, matching the trunk).
// - Answering a button dialog sends ScriptDialogReply; the sim
//   delivers the label to the script as a listen event on the dialog
//   channel — NO separate ChatFromViewer is sent, so the script hears
//   exactly one answer.
// - A text-box answer sends the typed text as the marker button's
//   label, at the marker button's index.
// - Dismissing sends nothing; the script's listen times out.
// - Empty text is not an answer; overlong text (past 254 UTF-8
//   bytes) is refused and the dialog stays queued; a bad button
//   index answers nothing and keeps the dialog queued; buttons are
//   not an answer to a text box.
//
// WHERE THE DIALOGS COME FROM (the base half — the trunk has no
// equivalent, because the trunk IS the core there):
// - The base decodes ScriptDialog (Low 190) and routes it into
//   `session.offers` as a `PendingOffer.ScriptDialog` — muted
//   objects suppressed, the omnifilter auto-answer tried first
//   (U-65). The shell only ever sees what the core did not
//   auto-answer. The shell never re-implements the decode, the
//   mute check, or the auto-answer.
// - `SessionBridge.refreshScriptDialogs()` polls `session.offers.
//   value` (the `refreshFilterLog` idiom — polled, not pushed) and
//   maps ScriptDialog offers into this queue. The base offer drops
//   two trunk fields the shell cannot recover from it: the owner's
//   first/last name (the offer carries only `fromName`, which IS
//   the object name) and the image id. So a dialog built from a base
//   offer has `ownerName = ""` (shown as "—") and `imageId` nil —
//   recorded as O-SD-2, not papered over: the full owner name needs
//   either an offer field or an `Incoming.ScriptDialog` exposure
//   from the base, a base follow-up, not this chunk.
// - Answering a button dialog calls the base verb that EXISTS:
//   `session.respondToScriptDialog(offer, buttonIndex)` — then the
//   bridge refreshes (the core drops the answered offer). The
//   bridge NEVER calls `acceptOffer` for a dialog: the core's
//   accept path answers button 0 unconditionally, which would
//   answer the wrong button whenever the user picked another.
// - Answering a TEXT BOX has NO base verb yet (O-SD-1): the base's
//   `respondToScriptDialog` reads the label from the offer's
//   buttons, and for a text box that button IS the marker string —
//   sending it would hand the script "!!llTextBox!!" as the typed
//   text. The bridge validates the text, builds the reply payload,
//   and returns `.pendingCoreVerb` — the dialog STAYS QUEUED and
//   the view says so. The base follow-up is a
//   `respondToScriptDialogText(offer, text)` verb (or a label
//   override on the existing verb); until it lands, no text-box
//   reply can leave this shell, and this file does not pretend
//   otherwise.
// - Dismissing calls `session.declineOffer(offer)` — for a dialog
//   the core's decline path is local-only (sends nothing), which is
//   the viewer's ignore path.
//
// iOS parameters honoured (translation, never a copy of the
// Android code):
// - Touch input, single-window phone/tablet form factor, safe
//   areas/notch: the dialog is a sheet over ConnectedView (one at
//   a time, oldest first — the teleport-progress sheet's binding
//   idiom), never a floating window; the button grid is three to
//   a row like the official viewer's grid, tappable at phone size.
// - Strict app lifecycle: the queue lives in the bridge (in-memory
//   only, cleared on logout like the trunk's connect-clear) —
//   dialogs are NOT persisted; a backgrounded-then-killed app loses
//   unanswered dialogs exactly as the trunk's connect-clear does.
// - Sandbox: pure model + queue, no I/O, no background execution.
// - Unknown values are shown as "—", never invented (repo
//   FAKE_DATA_POLICY, carried from the trunk).
//
// NOT IN THIS CHUNK (pending, not landed — do NOT build them
// here): the base text-box reply verb (O-SD-1); the owner-name /
// image-id exposure on the base offer (O-SD-2); a live dialog leg
// (Joe-gated — needs a scripted object on the live grid).
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only for the model + queue.
// The bridge half pins the `session.offers.value` read and the
// `Uuid` → String conversion (`"\(uuid)"`, the Kotlin
// `toString()`) — TODO(first-Xcode-build) in the bridge, not
// guessed here. The offer type is pinned (`be43fcad`):
// `linkpoint_base.PendingOffer.ScriptDialog`.
// The pure model + queue need no framework at all.
//
// LANDED IN THIS CHUNK (mirror cycle 37 — script dialogs,
// Android trunk da6e1b062): the `ScriptDialog` model (marker,
// 254-byte cap, visible buttons) + the `ScriptDialogReply`
// payload + the cap-25 `ScriptDialogQueue` + the
// `SessionBridge` wiring (`refreshScriptDialogs` /
// `answerScriptDialog` / `answerScriptDialogText` /
// `dismissScriptDialog`) + the `ScriptDialogView` sheet
// (oldest first, wire-order button grid, text field + Submit
// for text boxes, Ignore dismisses silently). The wire numbers
// pinned here are the TEMPLATE's 190/191, not the trunk's
// 430/431 (F393.1).
//
// STILL OPEN: first Xcode build (interop pins, XCFramework link);
// the base text-box reply verb (O-SD-1); the owner-name /
// image-id exposure (O-SD-2); the Android 430/431 correction
// (F393.1, coordinator's); Simulator/device login + live dialog
// leg (Joe-gated).
//
// Test vectors: docs/SCRIPT-DIALOGS-IOS.md §Test vectors
// (SD1–SD12 from the trunk's `ScriptDialogTest` wire/model
// tests, SD13–SD20 queue + bridge pins).

import Foundation
import linkpoint_base

/// A script dialog an object is showing us (llDialog), or a text box
/// (llTextBox) when one of the button labels is
/// [ScriptDialog.textBoxMarker] — the behaviour follows the official
/// viewer's dialog handling, as in React-Linkpoint's interactions
/// layer: the typed text is sent back as the label of the marker
/// button. Nothing here is invented: an instance exists only because
/// the simulator sent the ScriptDialog message (Low 190).
struct ScriptDialog: Equatable, Identifiable {
    /// The base offer's id (the `PendingOffer.ScriptDialog` id the
    /// bridge answers/dismisses through); a locally built dialog
    /// gets a fresh UUID string. The queue keys on this, never on
    /// the object id — one object may show several dialogs.
    let id: String
    /// The object showing the dialog (the script's `llGetKey()`).
    let objectId: UUID
    /// The object name, as the simulator sent it (the base offer's
    /// `fromName` — see the O-SD-2 note in the file header).
    let objectName: String
    /// The object owner's name, first and last joined as the
    /// simulator sent them. Empty when the dialog was built from a
    /// base offer (the offer does not carry it — O-SD-2); the view
    /// shows "—" then, never a guessed name.
    let ownerName: String
    /// The dialog's message text.
    let message: String
    /// The chat channel the script listens on; the reply is
    /// addressed to it.
    let channel: Int
    /// The image shown with the dialog, when the simulator sent one.
    /// Nil when built from a base offer (the offer does not carry
    /// it — O-SD-2); never a made-up id.
    let imageId: UUID?
    /// Button labels in wire order, including the text-box marker
    /// when present.
    let buttons: [String]
    /// The owner's agent id when the simulator sent the OwnerData
    /// block, else nil. Nil when built from a base offer that
    /// carries no owner id (the offer's `fromId` falls back to the
    /// object itself, so it is not a reliable owner id — O-SD-2).
    let ownerId: UUID?
    /// When the shell received the dialog (the base offers carry no
    /// timestamp; the bridge stamps the mapping time).
    let receivedAt: Date

    /// Index of the text-box marker button, or -1 for an ordinary
    /// button dialog.
    var textBoxIndex: Int { buttons.firstIndex(of: Self.textBoxMarker) ?? -1 }
    var isTextBox: Bool { textBoxIndex >= 0 }
    /// Labels offered as buttons; the text-box marker is a prompt
    /// for typed text, not a choice.
    var visibleButtons: [String] {
        if isTextBox {
            return buttons.enumerated().filter { $0.offset != textBoxIndex }.map { $0.element }
        }
        return buttons
    }

    /// The object name for display — "—" when the simulator sent a
    /// blank one (repo FAKE_DATA_POLICY: never invented).
    var displayObjectName: String { objectName.isEmpty ? "—" : objectName }
    /// The owner name for display — "—" when unknown (O-SD-2).
    var displayOwnerName: String { ownerName.isEmpty ? "—" : ownerName }

    /// The button label a script uses (llTextBox) to ask for typed
    /// text instead of a choice.
    static let textBoxMarker = "!!llTextBox!!"
    /// Longest reply label in UTF-8 bytes: a ScriptDialogReply label
    /// is a Variable 1 field, and the wire writer adds a NUL
    /// terminator inside the same 255-byte budget.
    static let maxReplyBytes = 254
    /// Unanswered script dialogs kept in the queue; the oldest are
    /// dropped past this (React-Linkpoint's cap).
    static let maxPendingDialogs = 25

    /// The template message numbers (message_template.msg :4321 /
    /// :4347) — 190/191. NOT the Android trunk's 430/431 (F393.1).
    static let messageNumber = 190
    static let replyMessageNumber = 191

    init(
        id: String = UUID().uuidString,
        objectId: UUID,
        objectName: String,
        ownerName: String,
        message: String,
        channel: Int,
        imageId: UUID? = nil,
        buttons: [String],
        ownerId: UUID? = nil,
        receivedAt: Date = Date()
    ) {
        self.id = id
        self.objectId = objectId
        self.objectName = objectName
        self.ownerName = ownerName
        self.message = message
        self.channel = channel
        // Mirror cycle 1009 (Android 2b0c3d87): a
        // BoM sentinel names no dialog texture, so
        // it masks like the null UUID here, at the
        // model layer every constructor funnels
        // through; blank/invisible stay real. The
        // base-offer path passes nil (O-SD-2) and
        // is unaffected.
        self.imageId = CapabilityAssetSentinelPolicy
            .mapOrDialogImageId(imageId)
        self.buttons = buttons
        self.ownerId = ownerId
        self.receivedAt = receivedAt
    }

    /// Build a shell dialog from a base offer (`PendingOffer.
    /// ScriptDialog`). The offer's `fromName` IS the object name and
    /// its `text` IS the message (base `ViewerSession.onScriptDialog`);
    /// the owner's joined name and the image id do not survive the
    /// offer (O-SD-2), and `fromId` is the owner when the grid sent
    /// one, else the object itself — so it is NOT taken as the owner
    /// id; the offer's own `ownerId` is the only owner id used.
    ///
    /// Pinned (Appetize header dump, `be43fcad`): the offer type is
    /// `linkpoint_base.PendingOffer.ScriptDialog`.
    /// TODO(first-Xcode-build): pin the `Uuid` → String conversion
    /// (`"\(uuid)"`, the Kotlin `toString()`), and the `chatChannel`
    /// / `buttons` field spellings against the built framework's
    /// generated header.
    init?(base offer: linkpoint_base.PendingOffer.ScriptDialog) {
        // A base offer id that does not parse is not a dialog the
        // shell can answer — fail, never invent an id.
        guard let objectId = UUID(uuidString: "\(offer.objectId)") else { return nil }
        self.init(
            id: "\(offer.id)",
            objectId: objectId,
            objectName: offer.fromName,
            ownerName: "",
            message: offer.text,
            channel: Int(offer.chatChannel),
            imageId: nil,
            buttons: offer.buttons.map { "\($0)" },
            ownerId: offer.ownerId.map { UUID(uuidString: "\($0)") } ?? nil
        )
    }

    /// UTF-8 byte length of a string, as the wire writer measures it.
    static func utf8ByteCount(_ text: String) -> Int {
        text.utf8.count
    }
}

/// The ScriptDialogReply payload (Low 191): the viewer's answer to a
/// ScriptDialog. The AgentData (agent id, session id) comes from the
/// live session at send time — the base fills it — so this payload
/// carries only the Data block: the object, the channel, the button
/// index, and the label. For a text box the label is the typed text
/// and the index is the marker button's.
struct ScriptDialogReply: Equatable {
    /// The object being answered.
    let objectId: UUID
    /// The chat channel the script listens on.
    let channel: Int
    /// The button index the sim delivers with the label (wire order).
    let buttonIndex: Int
    /// The label the script hears as its listen event (a button label,
    /// or the typed text for a text box).
    let buttonLabel: String

    /// Whether the label can travel in the reply's Variable 1 field
    /// (254 UTF-8 bytes + the NUL terminator inside 255).
    var fitsWireBudget: Bool {
        ScriptDialog.utf8ByteCount(buttonLabel) <= ScriptDialog.maxReplyBytes
    }
}

/// What answering (or refusing to answer) a dialog produced. The
/// bridge removes the dialog from the queue only on `.sent`; on
/// `.refused` and `.pendingCoreVerb` the dialog stays queued.
enum ScriptDialogSendOutcome: Equatable {
    /// The reply was sent through the base verb.
    case sent(ScriptDialogReply)
    /// The reply is valid and built, but no base verb sends it yet
    /// (O-SD-1 — the text-box case today). The dialog stays queued.
    case pendingCoreVerb(ScriptDialogReply)
    /// Validation failed; nothing was sent and the dialog stays
    /// queued. The string is the reason (shown in the view, never
    /// a guessed label).
    case refused(String)
}

/// The unanswered-dialogs queue (cap 25, oldest dropped —
/// React-Linkpoint's rule). Pure value type: the bridge owns one and
/// the view reads it; no I/O, no framework, no clock beyond the
/// dialog's own `receivedAt`.
struct ScriptDialogQueue: Equatable {
    /// Unanswered dialogs in arrival order, oldest first; the UI
    /// shows the first.
    private(set) var dialogs: [ScriptDialog] = []

    /// Enqueue a dialog, dropping the oldest past the cap. A dialog
    /// already queued (same offer id) is not duplicated — the base
    /// offers flow is the source of truth and the bridge re-polls it.
    mutating func enqueue(_ dialog: ScriptDialog) {
        guard !dialogs.contains(where: { $0.id == dialog.id }) else { return }
        dialogs.append(dialog)
        if dialogs.count > ScriptDialog.maxPendingDialogs {
            dialogs.removeFirst(dialogs.count - ScriptDialog.maxPendingDialogs)
        }
    }

    /// Replace the queue from a fresh poll of the base offers (the
    /// bridge's refresh): dialogs the core no longer holds are
    /// dropped, new ones arrive in order, the cap still applies.
    /// Order is the poll's order (arrival order — the core appends).
    mutating func replace(with fresh: [ScriptDialog]) {
        var next: [ScriptDialog] = []
        for dialog in fresh {
            guard !next.contains(where: { $0.id == dialog.id }) else { continue }
            next.append(dialog)
            if next.count > ScriptDialog.maxPendingDialogs {
                next.removeFirst(next.count - ScriptDialog.maxPendingDialogs)
            }
        }
        dialogs = next
    }

    /// Drop one dialog without answering it. Nothing is sent; the
    /// script's listen times out on its own.
    mutating func dismiss(_ dialog: ScriptDialog) {
        dialogs.removeAll { $0.id == dialog.id }
    }

    /// Validate a button answer and build its reply. Returns
    /// `.refused` — and leaves the dialog queued — when the index
    /// names no button, the dialog is a text box (answer it with
    /// `replyForText`), or the label cannot travel in the reply's
    /// Variable 1 field.
    func replyForButton(dialog: ScriptDialog, buttonIndex: Int) -> ScriptDialogSendOutcome {
        if dialog.isTextBox {
            return .refused("This dialog asks for typed text — use the text field, not a button.")
        }
        guard let label = dialog.buttons[safe: buttonIndex] else {
            return .refused("No button at that position.")
        }
        let reply = ScriptDialogReply(
            objectId: dialog.objectId, channel: dialog.channel,
            buttonIndex: buttonIndex, buttonLabel: label
        )
        guard reply.fitsWireBudget else {
            return .refused("That button's label is too long to send.")
        }
        return .sent(reply)
    }

    /// Validate a text-box answer and build its reply. Returns
    /// `.refused` when the dialog is not a text box, the text is
    /// empty (React-Linkpoint's rule, matching the official viewer),
    /// or the text is past 254 UTF-8 bytes. A valid text reply is
    /// returned as `.sent(reply)` for live dispatch through
    /// `linkpoint-base` (`respondToScriptDialogText`, O-SD-1).
    func replyForText(dialog: ScriptDialog, text: String) -> ScriptDialogSendOutcome {
        guard dialog.isTextBox else {
            return .refused("This dialog has buttons — pick one, don't type.")
        }
        guard !text.isEmpty else {
            return .refused("Type something first — empty text is not an answer.")
        }
        let reply = ScriptDialogReply(
            objectId: dialog.objectId, channel: dialog.channel,
            buttonIndex: dialog.textBoxIndex, buttonLabel: text
        )
        guard reply.fitsWireBudget else {
            return .refused("That text is too long to send (254 bytes at most).")
        }
        return .sent(reply)
    }
}

private extension Array {
    /// The element at `index`, or nil — the queue never crashes on a
    /// stale button tap (the Android session's `getOrNull` rule).
    subscript(safe index: Int) -> Element? {
        guard index >= 0, index < count else { return nil }
        return self[index]
    }
}

// MARK: - Script-dialog wireframe chrome
// (session 1993, Android fe1e84c6 "Align script
// dialog modal controls with Brutalist layout
// tokens", SystemDialogSheetHost.kt read live at
// f9218c0a; opaqueContainerColors Theme.kt:351,
// statusDotShape LookResolver.kt:5001,
// usesWireframeHudChrome LookResolver.kt:1086)
//
// Android's script-dialog sheet has three modal
// controls whose fills change under flat
// wireframe HUD chrome (BRUTALIST / TERMINAL:
// BOX card, zero shadow -- the predicate iOS
// already carries in ChatTranscriptRowBorderPolicy):
// the macro-record toggle, the Active/History tab
// pills, and the history outcome badge. Under
// wireframe chrome the translucent container
// tints (0.28 / 0.26 alpha) become the opaque
// AA-verified container pairs, and the tab pill
// + badge gain the default border they otherwise
// suppress. Non-wireframe packs (Liquid Glass in
// Android's contract test) keep the translucent
// fills and no default border, verbatim.
//
// iOS has no macro/tab/history host yet
// (ScriptDialogView is the single-dialog card),
// so this lands as the pure policy that host
// will consume: points, single window, the host
// feeds usesWireframeHudChrome + sharpCorners
// from its resolved look. The recording dot is
// 8 pt; its shape is Android statusDotShape
// (35434491): a CHAMFER card (Cyberpunk/Stargate)
// resolves to the badge cut-corner shape BEFORE
// the sharp-corner rectangle fallback, then
// rectangle under sharp corners, else circle.
// It keys on card + corner profile, not on
// wireframe chrome itself -- separate inputs
// here, as on Android. Touch targets >= 48 pt.
enum ScriptDialogWireframeChromePolicy {
    /// Android record-toggle / tab-pill minimum
    /// height (48 dp; contract-tested >= 48).
    static let minControlHeightPt: Double = 48
    /// Android recording-dot size (8 dp).
    static let recordingDotSizePt: Double = 8
    /// Android `script_dialog_record_macro_dot`.
    static let recordingDotIdentifier =
        "script_dialog_record_macro_dot"

    /// A container fill: either the opaque
    /// AA pair's container, or a named colour
    /// at a fixed alpha over the sheet backdrop.
    enum ContainerFill: Equatable {
        case opaque(LinkpointRGB)
        case translucent(LinkpointRGB, alpha: Double)
    }

    /// Android `statusDotShape` (35434491): chamfer
    /// card -> badge cut-corner, else sharp ->
    /// rectangle, else circle.
    enum StatusDotShape: Equatable {
        case rectangle
        case circle
        case chamfer(cut: Double)
    }

    /// Chamfer resolves first, whatever the corner
    /// profile says (Android `when` order); the cut
    /// is badgeShapeFor's `max(cornerSmall, 4)`,
    /// garbage corner sanitised to the 4 pt floor.
    static func statusDotShape(
        card: CardStyle,
        sharpCorners: Bool,
        cornerSmallPt: Double
    ) -> StatusDotShape {
        if card == .chamfer {
            let corner = cornerSmallPt.isFinite
                ? max(cornerSmallPt, 0) : 0
            return .chamfer(cut: max(corner, 4))
        }
        return sharpCorners ? .rectangle : .circle
    }

    struct RecordingPlan: Equatable {
        var containerFill: ContainerFill
        var content: LinkpointRGB
        var dotColor: LinkpointRGB
        var dotShape: StatusDotShape

        /// Legacy rectangle test for existing hosts.
        var dotIsRectangle: Bool {
            dotShape == .rectangle
        }

        /// Cut to actually clip the 8 pt dot with:
        /// the badge cut clamped to half the dot so
        /// opposite cuts cannot self-intersect (the
        /// progress-track resolvedRadius precedent).
        var dotCutPt: Double {
            guard case .chamfer(let cut) = dotShape
            else { return 0 }
            return min(
                cut,
                ScriptDialogWireframeChromePolicy
                    .recordingDotSizePt / 2)
        }
    }

    /// Android macro-record toggle: recording +
    /// wireframe takes opaque tertiary pair
    /// (dot = onTertiaryContainer); recording
    /// alone keeps tertiaryContainer at 0.28
    /// alpha with tertiary content/dot; idle is
    /// surfaceContainerHigh / onSurface in both
    /// chromes (Android only swaps the recording
    /// arm). The dot shape is statusDotShape in
    /// every arm; card/corner default to the
    /// pre-35434491 sharp/circle behaviour.
    static func recordingPlan(
        isRecording: Bool,
        usesWireframeHudChrome: Bool,
        sharpCorners: Bool,
        scheme: LinkpointScheme,
        card: CardStyle = .soft,
        cornerSmallPt: Double = 0
    ) -> RecordingPlan {
        let dotShape = statusDotShape(
            card: card, sharpCorners: sharpCorners,
            cornerSmallPt: cornerSmallPt)
        if isRecording && usesWireframeHudChrome {
            let pair = scheme.opaqueContainerColors(
                tone: .tertiary)
            return RecordingPlan(
                containerFill: .opaque(pair.container),
                content: pair.content,
                dotColor: pair.content,
                dotShape: dotShape)
        }
        if isRecording {
            return RecordingPlan(
                containerFill: .translucent(
                    scheme.tertiaryContainer, alpha: 0.28),
                content: scheme.tertiary,
                dotColor: scheme.tertiary,
                dotShape: dotShape)
        }
        return RecordingPlan(
            containerFill: .opaque(
                scheme.surfaceContainerHigh),
            content: scheme.onSurface,
            dotColor: scheme.tertiary,
            dotShape: dotShape)
    }

    struct TabPillPlan: Equatable {
        var containerFill: ContainerFill
        var content: LinkpointRGB
        /// Android `useDefaultBorder =
        /// look.usesWireframeHudChrome` -- set on
        /// selected and unselected pills alike.
        var usesDefaultBorder: Bool
    }

    /// Android ScriptDialogTabPill: selected +
    /// wireframe takes the opaque primary pair;
    /// selected alone keeps primaryContainer at
    /// 0.26 alpha with primary content;
    /// unselected is surfaceContainerLow /
    /// onSurfaceVariant in both chromes.
    static func tabPillPlan(
        selected: Bool,
        usesWireframeHudChrome: Bool,
        scheme: LinkpointScheme
    ) -> TabPillPlan {
        if selected && usesWireframeHudChrome {
            let pair = scheme.opaqueContainerColors(
                tone: .primary)
            return TabPillPlan(
                containerFill: .opaque(pair.container),
                content: pair.content,
                usesDefaultBorder: true)
        }
        if selected {
            return TabPillPlan(
                containerFill: .translucent(
                    scheme.primaryContainer, alpha: 0.26),
                content: scheme.primary,
                usesDefaultBorder: usesWireframeHudChrome)
        }
        return TabPillPlan(
            containerFill: .opaque(
                scheme.surfaceContainerLow),
            content: scheme.onSurfaceVariant,
            usesDefaultBorder: usesWireframeHudChrome)
    }

    /// Android history outcome badge:
    /// `useDefaultBorder =
    /// look.usesWireframeHudChrome`, fill
    /// surfaceContainerLowest / onSurfaceVariant
    /// unchanged in both chromes.
    static func historyBadgePlan(
        usesWireframeHudChrome: Bool,
        scheme: LinkpointScheme
    ) -> TabPillPlan {
        TabPillPlan(
            containerFill: .opaque(
                scheme.surfaceContainerLowest),
            content: scheme.onSurfaceVariant,
            usesDefaultBorder: usesWireframeHudChrome)
    }

    /// Android `script_dialog_history_outcome_$index`.
    static func historyOutcomeIdentifier(
        index: Int
    ) -> String {
        "script_dialog_history_outcome_\(index)"
    }
}
