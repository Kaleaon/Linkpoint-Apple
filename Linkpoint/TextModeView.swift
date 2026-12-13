// Linkpoint for iOS — text-mode view (U-60, design §14).
//
// The text shell's verb UI over a connected session: the no-asset-
// fetch toggle, the nearby-object list with touch / grab / release,
// landmarks (create + teleport), gestures + animations, and the
// Radegast World-menu verbs (sit, stand, teleport home). This is
// the text-mode PIECE, not the full native SwiftUI text shell —
// that shell (Chat / Friends / Groups / Inventory / Search / Map
// tabs, File + World menus, TTS/STT + screen-reader navigation)
// is the follow-up; this view is the settings mirror + verb adapter
// made tappable.
//
// iOS parameters honoured:
// - Touch-first: every verb is a large touch target; the move verb
//   takes numeric steppers (a text shell's honest equivalent of a
//   3D drag — there is no Filament pick to drag from yet).
// - Single-window: presented as a sheet over the connected view,
//   like the /lua console (see MacroConsoleView).
// - VoiceOver: every button is a labelled text button (labels
//   largely free from native controls — the accessibility point of
//   the text shell); the object rows carry explicit accessibility
//   labels because a bare local id reads poorly.
// - No names are ever shown for objects: an ObjectUpdate carries
//   no object name, so rows read "Object <local id>" — the view
//   never invents one (see docs/TEXT-MODE-IOS.md).
//
// The lists are pulled snapshots, refreshed on appear and by the
// Refresh button — a live StateFlow collector is the follow-up
// (same standing item as the voice gate's `refreshVoiceAvailability`).
// Every verb is a no-op while disconnected; this view only exists
// while the bridge reports a connected session.

import SwiftUI

struct TextModeView: View {
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @EnvironmentObject private var navigation: NavigationCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var objects: [TextModeObject] = []
    @State private var landmarks: [TextModeLandmark] = []
    @State private var gestures: [TextModeGesture] = []
    @State private var animations: [TextModeAnimation] = []
    @State private var selectedLocalId: Int64?
    @State private var inspectedObject: TextModeObject?
    @State private var paymentTarget: PaymentTarget?
    @State private var moveX: Double = 0
    @State private var moveY: Double = 0
    @State private var moveZ: Double = 0
    @State private var landmarkName = ""
    @State private var landmarkDescription = ""
    @State private var status: String?

    var body: some View {
        NavigationStack {
            List {
                if let textModeError = lifecycleStore.textModeErrorNotice {
                    Section(LocalizedStringKey("shell.notice.error_title")) {
                        HStack(alignment: .top, spacing: 12) {
                            Text(textModeError.message)
                                .linkpointFont(.footnote)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button(LocalizedStringKey("common.dismiss")) {
                                lifecycleStore.dismissViewerNotices(in: .textMode)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
                        }
                        .accessibilityIdentifier("text_mode_inline_error")
                    }
                }
                settingsSection
                objectsSection
                markersSection
                moveSection
                landmarksSection
                gesturesSection
                animationsSection
                worldSection
                if let status {
                    Section {
                        Text(status)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(status)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointPoliteStatus(status)
            .navigationTitle("Text mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh") { refresh() }
                        .accessibilityLabel("Refresh nearby objects, landmarks, gestures and animations")
                }
            }
            .onAppear { refresh() }
            // Confirmed L$ payment (mirror cycle 77): the sheet is
            // presented from inside Text Mode, not from
            // ConnectedView — iOS shows one modal at a time, and a
            // payment sheet mounted on the presenter would not
            // surface while this sheet is up (the teleport-progress
            // note in LinkpointApp). The bridge's `paymentTarget`
            // stays the API for entries that live outside sheets
            // (People/profile when it lands).
            .sheet(item: $paymentTarget) { target in
                LindenPaymentView(target: target, onDismiss: { paymentTarget = nil })
            }
            .sheet(item: $inspectedObject) { object in
                ObjectInteractionSheetView(object: object)
            }
        }
        .teleportProgressOverlay()
    }

    // MARK: - Settings

    /// The no-asset-fetch toggle. On: the session downloads no
    /// textures, meshes, materials, animations, sounds or gestures
    /// — the low-resource pitch. Off: the full client. The nearby
    /// list keeps flowing either way (D60.4); gesture play needs
    /// the fetch, so it fails while this is on — the gesture
    /// section says so rather than hiding it.
    private var settingsSection: some View {
        Section {
            AccessibleSwitchRow(
                title: "Skip scene-asset downloads",
                isOn: Binding(
                    get: { socialChatStore.textModePreferences.noAssetFetch },
                    set: { newValue in
                        socialChatStore.updateTextModePreferences(
                            TextModePreferences(noAssetFetch: newValue)
                        )
                        status = newValue
                            ? "Text mode on: no textures, meshes, materials, animations, sounds or gestures will download. Nearby objects, chat and landmarks keep working."
                            : "Text mode off: scene assets download normally."
                    }
                ),
                summary: "Takes effect at once — no restart, no reconnect. Applies to this account only, and survives logout.",
                accessibilityHint: "When on, the viewer downloads no textures, meshes, materials, animations, sounds or gestures. Nearby objects and chat keep working."
            )
        } header: {
            Text("Text mode")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Radegast-style text client: everything except the 3D view. VoiceOver reads this whole screen from the native controls.")
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Nearby objects

    private var objectsSection: some View {
        Section {
            if objects.isEmpty {
                Text("No objects in the region yet — they arrive with ObjectUpdate traffic. The local OpenSim sends it; a quiet region stays empty.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(objects) { object in
                AccessibleActionRow(customActions: objectCustomActions(for: object)) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(objectLabel(object))
                                .linkpointFont(.body)
                            Spacer()
                            if object.isAvatar {
                                Text("avatar")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if object.isAnimeshRoot {
                                Text("animesh")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(accessibilityLabel(object))

                        WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                            Button("Touch") {
                                touchObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)

                            Button("Grab") {
                                grabObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)

                            Button("Release") {
                                releaseObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)

                            Button(selectedLocalId == object.localId ? "Selected ✓" : "Select") {
                                selectObject(object)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel("Select object \(object.localId) for moving")

                            // Pay L$ (mirror cycle 77): opens the
                            // CONFIRMED payment sheet — never a direct
                            // pay verb on a tap. Shown only when the
                            // object's full id has arrived (a UUID
                            // string); without it there is no payment
                            // target to open, and none is invented.
                            // Avatars pay as residents, objects as
                            // in-world objects; the name is "" until
                            // the grid sends one — the sheet shows "—".
                            Button("Inspect") {
                                inspectedObject = object
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel("Inspect, buy, or view contents of object \(object.localId)")

                            if let fullId = object.fullId, let uuid = UUID(uuidString: fullId) {
                                Button("Pay") {
                                    payObject(object, uuid: uuid)
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .accessibilityLabel("Pay L$ to object \(object.localId)")
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
        } header: {
            Text("Nearby objects")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Objects have no names here — the grid sends names separately, and this shell does not fetch them yet. Touch is a tap (grab + release); Grab holds until Release.")
                .linkpointFont(.footnote)
        }
    }

    private func touchObject(_ object: TextModeObject) {
        commerceInventoryStore.touchObject(localId: object.localId)
        status = "Touched object \(object.localId)."
    }

    private func grabObject(_ object: TextModeObject) {
        commerceInventoryStore.grabObject(localId: object.localId)
        selectedLocalId = object.localId
        status = "Grabbed object \(object.localId). Release it below, or move it with the controls in the next section."
    }

    private func releaseObject(_ object: TextModeObject) {
        commerceInventoryStore.releaseGrab(localId: object.localId)
        if selectedLocalId == object.localId { selectedLocalId = nil }
        status = "Released object \(object.localId)."
    }

    private func selectObject(_ object: TextModeObject) {
        selectedLocalId = object.localId
        status = "Selected object \(object.localId) for moving."
    }

    private func payObject(_ object: TextModeObject, uuid: UUID) {
        paymentTarget = object.isAvatar
            ? .resident(id: uuid, name: "")
            // Mirror cycle 86 (PR #18): the
            // target goes through the
            // zero-UUID owner fallback — the
            // base SimObject carries no owner
            // id yet, so both ids are nil
            // today (BF-86-2); the rule is
            // vector-pinned in the factory.
            : PaymentTarget.objectTarget(
                id: uuid, name: "", localId: object.localId,
                knownOwnerId: nil, objectOwnerId: nil
            )
    }

    private func objectCustomActions(for object: TextModeObject) -> [AccessibleRowAction] {
        var actions: [AccessibleRowAction] = [
            AccessibleRowAction(name: "Touch") { touchObject(object) },
            AccessibleRowAction(name: "Grab") { grabObject(object) },
            AccessibleRowAction(name: "Release") { releaseObject(object) },
            AccessibleRowAction(name: "Select") { selectObject(object) },
        ]
        if let fullId = object.fullId, let uuid = UUID(uuidString: fullId) {
            actions.append(AccessibleRowAction(name: "Pay") { payObject(object, uuid: uuid) })
        }
        return actions
    }

    private func objectLabel(_ object: TextModeObject) -> String {
        if let fullId = object.fullId {
            return "Object \(object.localId) · \(String(fullId.prefix(8)))…"
        }
        return "Object \(object.localId)"
    }

    private func accessibilityLabel(_ object: TextModeObject) -> String {
        var parts = ["Object \(object.localId)"]
        if object.isAvatar { parts.append("avatar") }
        if object.isAnimeshRoot { parts.append("animesh root") }
        return parts.joined(separator: ", ")
    }

    /// The MARKERS section (U-79 §10, mirror cycle 44): the
    /// waypoint row + one row per marker with distance + bearing
    /// as numbers — the text-mode form of the minimap. No
    /// drawing, nothing invented as ASCII art. The rows reuse
    /// the nearby list's line format. The section appears only
    /// while connected; while disconnected it shows the honest
    /// `Not connected` line.
    private var markersSection: some View {
        Section {
            if let snapshot = teleportStore.minimapSnapshot {
                if let row = snapshot.waypointRowText() {
                    Text(row)
                        .linkpointFont(.body)
                        .accessibilityLabel("Waypoint: \(row)")
                } else {
                    Text("No waypoint — promote a ping from chat to set one.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(snapshot.markers) { marker in
                    if let row = marker.textModeRow {
                        Text(row)
                            .linkpointFont(.body)
                            .accessibilityLabel(row)
                    }
                }
            } else {
                Text("Not connected")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Markers")
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Move grabbed object

    /// The text-shell equivalent of dragging a grabbed object: the
    /// grab position as three region-space numbers. The sim caps
    /// the time since the last update at 100 ms; the bridge sends
    /// 50 ms per tap — one step per tap, never a flood.
    private var moveSection: some View {
        Section {
            if let selectedLocalId {
                Stepper("X: \(moveX, specifier: "%.2f")", value: $moveX, in: -256 ... 256, step: 0.5)
                Stepper("Y: \(moveY, specifier: "%.2f")", value: $moveY, in: -256 ... 256, step: 0.5)
                Stepper("Z: \(moveZ, specifier: "%.2f")", value: $moveZ, in: 0 ... 4096, step: 0.5)
                Button("Move grabbed object \(selectedLocalId)") {
                    let moved = commerceInventoryStore.moveGrabbedObject(
                        localId: selectedLocalId,
                        offset: [0, 0, 0],
                        position: [Float(moveX), Float(moveY), Float(moveZ)],
                        timeSinceLastMs: 50
                    )
                    status = moved
                        ? "Moved object \(selectedLocalId) to (\(moveX), \(moveY), \(moveZ))."
                        : "Could not move object \(selectedLocalId) — it has no full id yet (wait for a full update) or it left the region."
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Move grabbed object \(selectedLocalId) to the position above")
            } else {
                Text("Select an object above (after grabbing it) to move it.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Move grabbed object")
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Landmarks

    private var landmarksSection: some View {
        Section {
            TextField("Landmark name", text: $landmarkName)
                .textInputAutocapitalization(.words)
                .accessibilityLabel("New landmark name")
            TextField("Description (optional)", text: $landmarkDescription)
                .accessibilityLabel("New landmark description, optional")
            Button("Create landmark here") {
                let name = landmarkName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else {
                    status = "Give the landmark a name first."
                    return
                }
                let created = commerceInventoryStore.createLandmark(name: name, description: landmarkDescription)
                if created {
                    lifecycleStore.dismissViewerNotices(in: .textMode)
                    status = "Landmark “\(name)” requested — its id is assigned by the simulator and appears here after the next inventory fetch."
                    landmarkName = ""
                    landmarkDescription = ""
                } else {
                    status = ViewerNoticeKey.inventoryLandmarksUnknown.localizedMessage(locale: locale)
                }
            }
            .buttonStyle(.bordered)
            if landmarks.isEmpty {
                Text("No landmarks in the Landmarks folder yet — they appear after the folder is fetched.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(landmarks) { landmark in
                HStack {
                    Text(landmark.name)
                        .linkpointFont(.body)
                    Spacer()
                    Button("Teleport") {
                        navigation.teleportToLandmark(id: landmark.id, name: landmark.name)
                        status = "Teleporting to “\(landmark.name)”."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Teleport to landmark \(landmark.name)")
                }
            }
        } header: {
            Text("Landmarks")
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Gestures & animations

    private var gesturesSection: some View {
        Section {
            if socialChatStore.textModePreferences.noAssetFetch {
                Text("Gesture play needs the asset fetch — turn “Skip scene-asset downloads” off to play a gesture.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            if gestures.isEmpty {
                Text("No gestures in the loaded inventory yet.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(gestures) { gesture in
                HStack {
                    Text(gesture.name)
                        .linkpointFont(.body)
                    Spacer()
                    Button("Play") {
                        let played = commerceInventoryStore.playGesture(itemId: gesture.id)
                        if played {
                            lifecycleStore.dismissViewerNotices(in: .textMode)
                            status = "Playing gesture “\(gesture.name)”."
                        } else {
                            status = ViewerNoticeKey.gestureFetchFailed.localizedMessage(locale: locale)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Play gesture \(gesture.name)")
                }
            }
        } header: {
            Text("Gestures")
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var animationsSection: some View {
        Section {
            if animations.isEmpty {
                Text("No animations in the loaded inventory yet.")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(animations) { animation in
                HStack {
                    Text(animation.name)
                        .linkpointFont(.body)
                    Spacer()
                    Button("Start") {
                        commerceInventoryStore.startAnimation(id: animation.id)
                        status = "Started animation “\(animation.name)”."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Start animation \(animation.name)")
                    Button("Stop") {
                        commerceInventoryStore.stopAnimation(id: animation.id)
                        status = "Stopped animation “\(animation.name)”."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Stop animation \(animation.name)")
                }
            }
            Button("Stop all animations", role: .destructive) {
                commerceInventoryStore.stopAllAnimations()
                status = "Stopped all animations."
            }
            .buttonStyle(.bordered)
        } header: {
            Text("Animations")
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - World menu

    private var worldSection: some View {
        Section {
            HStack(spacing: 12) {
                Button("Sit on ground") {
                    commerceInventoryStore.sitOnGround()
                    status = "Sitting on the ground."
                }
                .buttonStyle(.bordered)
                Button("Stand up") {
                    commerceInventoryStore.standUp()
                    status = "Standing up."
                }
                .buttonStyle(.bordered)
                Button("Teleport home") {
                    navigation.teleportHome()
                    status = "Teleporting home."
                }
                .buttonStyle(.bordered)
            }
        } header: {
            Text("World")
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text("Radegast's World-menu verbs, in iOS form. Fly, always-run and the rest of the menu arrive with the full text shell.")
                .linkpointFont(.footnote)
        }
    }

    // MARK: - Refresh

    private func refresh() {
        objects = commerceInventoryStore.nearbyObjects()
        landmarks = commerceInventoryStore.landmarks()
        gestures = commerceInventoryStore.gestures()
        animations = commerceInventoryStore.animations()
        if selectedLocalId != nil && !objects.contains(where: { $0.localId == selectedLocalId }) {
            selectedLocalId = nil
        }
    }
}
