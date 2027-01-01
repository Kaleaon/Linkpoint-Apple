// Linkpoint for iOS — Director timeline sheet + recorder seam (U-66, design §14).
//
// The Director timeline sheet over a connected session: the
// timeline strip (keyframe chips on a time axis), the playback
// controls, keyframe capture from the live camera, the track
// settings (curve, picture format, pace, lens, isolation), and
// the recorder UI seam. Translation to iOS parameters, never a
// copy of the Windows/macOS/Android code:
//
// - WinUI child Window (non-modal) → a SwiftUI sheet over the
//   connected view, the same sheet-per-section pattern as Camera
//   / Text Mode / LOD. iOS is single-window; there is no child
//   window.
// - Timeline drag with the mouse → touch: the keyframe chips tap
//   to select + scrub, the playhead is a Slider, the selected
//   keyframe's time is a Slider clamped to (previous, next)
//   (D66.20 — a time edit moves only that keyframe).
// - Esc stops playback → iOS has no Esc: the Stop button ends
//   playback and returns the camera to its pre-play view, and
//   swiping the sheet down does the same (onDisappear stops).
// - Safe areas / notch: a List inside a NavigationStack lays out
//   inside the safe area by default; nothing here extends under it.
// - VoiceOver: every button is a labelled text button; keyframe
//   chips carry explicit accessibility labels naming the keyframe
//   index and time; both sliders carry labels with their current
//   values.
// - No background execution: capture / play / scrub / save all run
//   while the app is foregrounded; the ~33 ms tick timer runs only
//   while the sheet is up and playback is active.
//
// What this sheet does NOT do (honest limits):
// - No in-world path drawing and no format bars / rule-of-thirds
//   overlay — both need the 3D view (follow-up, recorded in
//   docs/DIRECTOR-IOS.md). The format picker stores the format;
//   the bars are not drawn over a view that does not exist yet.
// - No free-camera + photo-window integration — the orbit
//   controller is pure core math (OrbitCamera.kt); the shell
//   drive for it is follow-up.
// - No lock picking — setting a lock target needs the in-world
//   picking surface (follow-up). A locked keyframe shows its kind
//   + joint, never a name (D-U66-10); the sheet can clear a lock.
// - Hardware H.264 encoder — streams zero-copy Metal IOSurface
//   frames through VideoToolbox + AVAssetWriter at 24, 30, or 60 FPS
//   (480p / 720p / 1080p); ffmpeg is never shipped (D66.6).
// - Undo/redo is 100 steps, bridge-owned; the stacks live as long
//   as the session's Director state, not across logins.

import SwiftUI

/// The Director timeline sheet.
struct DirectorView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.scenePhase) private var scenePhase

    /// The selected keyframe's id, or nil when none is selected.
    @State private var selectedKeyframeId: String?
    /// The new-track name field.
    @State private var newTrackName = ""
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    @State private var saveToPhotosMessage: String?

    private var isPlaybackActive: Bool {
        cameraDirectorStore.directorPlaybackState != .idle
    }

    var body: some View {
        List {
            trackSection
            timelineSection
            playbackSection
            captureSection
            keyframeSection
            trackSettingsSection
            recorderSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .task(id: isPlaybackActive) {
            guard isPlaybackActive else { return }
            while !Task.isCancelled && cameraDirectorStore.directorPlaybackState != .idle {
                try? await Task.sleep(for: .nanoseconds(33_333_333))
                guard !Task.isCancelled, cameraDirectorStore.directorPlaybackState != .idle else { break }
                cameraDirectorStore.directorTick()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active, cameraDirectorStore.directorIsRecording {
                cameraDirectorStore.directorSetRecording(false, stopReason: .backgrounded)
            }
        }
        .onDisappear {
            if cameraDirectorStore.directorIsRecording {
                cameraDirectorStore.directorSetRecording(false, stopReason: .userStopped)
            }
            cameraDirectorStore.directorStop()
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Connected.director,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - Track

    private var trackSection: some View {
        Section(L10n.Shell.Director.track.key) {
            if let track = cameraDirectorStore.directorTrack {
                Text(track.name)
                    .linkpointFont(.headline)
                    .accessibilityLabel(L10n.Shell.Ui.track.formatted(in: locale, ["v1": "\(track.name)"]))
                    .linkpointHeading(.h3)
                Text(AppLocalization.string("director.keyframes_summary", locale: locale, placeholders: ["count": "\(track.keyframes.count)", "duration": formatTime(track.totalDuration())]))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                if !cameraDirectorStore.directorValidationErrors.isEmpty {
                    // Session 2088: ThemedInline
                    // adoption, director track
                    // validation errors (first
                    // of three sites in this
                    // file). Error role resolves
                    // via the adoption plan:
                    // error tone, assertive, no
                    // bottom action; incumbent
                    // font .caption kept, no
                    // identifier existed.
                    let validationPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: cameraDirectorStore
                            .directorValidationErrors
                            .joined(separator: "\n"),
                        tone: validationPlan.tone,
                        announcementOverride:
                            validationPlan
                            .announcementOverride,
                        font: .caption
                    )
                }
                Picker(L10n.Shell.Director.savedTracks.key, selection: Binding(
                    get: { cameraDirectorStore.directorTrack?.name ?? "" },
                    set: { cameraDirectorStore.directorLoadTrack(named: $0) }
                )) {
                    ForEach(cameraDirectorStore.directorTrackNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel(L10n.Shell.Director.savedTracks.key)
                HStack {
                    Button(L10n.Common.save.key) {
                        cameraDirectorStore.directorSaveTrack()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Ui.saveTrack.key)
                    Spacer()
                    Button(L10n.Shell.Common.delete.key, role: .destructive) {
                        if let name = cameraDirectorStore.directorTrack?.name {
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: "Delete track \"\(name)\"?",
                                message: "This permanently deletes the saved Director track \"\(name)\" and all of its keyframes.",
                                confirmLabel: "Delete",
                                confirmAccessibilityLabel: "Delete track \(name)",
                                onConfirm: {
                                    cameraDirectorStore.directorDeleteTrack(named: name)
                                }
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Ui.deleteTrack.key)
                }
            } else {
                Text(L10n.Shell.Director.noTrackLoadedStartA.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom) {
                // Bevel per-field adoption
                // (mirror cycle 1229): the
                // Director new-track name
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no disabled
                // gate; only the New Track
                // button beside it is
                // disabled on an empty
                // name), host on the field
                // control inside the
                // min-height frame, caption
                // label outside the
                // overlay, per field not to
                // the row. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host nil
                // on shipped packs,
                // G-544-1); the overlay is
                // decorative and
                // hit-test-transparent,
                // label, new-track-name
                // binding and the New Track
                // button untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Director.newTrackName.key,
                    text: $newTrackName,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                Button(L10n.Shell.Director.newTrack.key) {
                    cameraDirectorStore.directorNewTrack(name: newTrackName)
                    newTrackName = ""
                }
                .buttonStyle(.bordered)
                .disabled(newTrackName.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel(L10n.Shell.Director.newTrack.key)
            }
            HStack {
                Button(L10n.Shell.Director.undo.key) { cameraDirectorStore.directorUndo() }
                    .buttonStyle(.bordered)
                    .disabled(!cameraDirectorStore.directorCanUndo)
                    .accessibilityLabel(L10n.Shell.Director.undo.key)
                Button(L10n.Shell.Director.redo.key) { cameraDirectorStore.directorRedo() }
                    .buttonStyle(.bordered)
                    .disabled(!cameraDirectorStore.directorCanRedo)
                    .accessibilityLabel(L10n.Shell.Director.redo.key)
                Spacer()
                Text(L10n.Shell.Director.v100Steps.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Timeline strip

    private var timelineSection: some View {
        Section(L10n.Shell.Director.timeline.key) {
            if let track = cameraDirectorStore.directorTrack, !track.keyframes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(track.keyframes) { kf in
                            Button {
                                selectedKeyframeId = kf.id
                                cameraDirectorStore.directorScrub(to: kf.timeSeconds)
                            } label: {
                                VStack {
                                    Text(AppLocalization.string("director.keyframe_index", locale: locale, placeholders: ["index": "\(track.keyframes.firstIndex(where: { $0.id == kf.id }) ?? 0)"]))
                                        .linkpointFont(.headline)
                                    Text(formatTime(kf.timeSeconds))
                                        .linkpointFont(.caption)
                                    if kf.stop {
                                        Text(L10n.Shell.Director.hold.key)
                                            .linkpointFont(.caption2)
                                            .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                                    }
                                }
                                .padding(8)
                                .background(
                                    selectedKeyframeId == kf.id
                                        ? Color.accentColor.opacity(0.25)
                                        : Color.secondary.opacity(0.15)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.Shell.Ui.keyframeAt.formatted(in: locale, ["v1": "\(track.keyframes.firstIndex(where: { $0.id == kf.id }) ?? 0)", "v2": "\(formatTime(kf.timeSeconds))", "v3": "\(kf.stop ? ", hold" : "")"]))
                        }
                    }
                }
                AccessibleLabeledSlider(
                    label: L10n.Shell.Ui.playhead.localized(in: locale),
                    value: Binding(
                        get: { cameraDirectorStore.directorPlayheadSeconds },
                        set: { cameraDirectorStore.directorScrub(to: $0) }
                    ),
                    range: 0 ... (track.totalDuration() > 0 ? track.totalDuration() : 1),
                    step: 0.1,
                    formatValue: { "\(formatTime($0)) / \(formatTime(track.totalDuration()))" }
                )
            } else {
                Text(L10n.Shell.Director.noKeyframesYetCaptureThe.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Playback controls

    private var playbackSection: some View {
        Section(L10n.Shell.Director.playback.key) {
            if let denial = cameraDirectorStore.directorDenial {
                // Mirror cycle 1161: ThemedInline
                // adoption, director denial
                // (second of three sites in
                // this file). Error role
                // resolves via the adoption
                // plan: error tone, assertive,
                // no bottom action; Dismiss
                // stays a sibling button,
                // incumbent font .caption
                // kept, no identifier existed.
                let denialPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message:
                        "Director stopped: \(denial)",
                    tone: denialPlan.tone,
                    announcementOverride:
                        denialPlan
                        .announcementOverride,
                    font: .caption
                )
                Button(L10n.Common.dismiss.key) {
                    cameraDirectorStore.directorClearDenial()
                }
                .buttonStyle(.bordered)
            }
            WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                Button(L10n.Shell.Common.play.key) {
                    cameraDirectorStore.directorPlay(loop: false)
                }
                .buttonStyle(.borderedProminent)
                .disabled(cameraDirectorStore.directorTrack == nil || cameraDirectorStore.cameraState == nil)
                .accessibilityLabel(L10n.Shell.Ui.playTrack.key)
                Button(L10n.Shell.Common.stop.key) {
                    cameraDirectorStore.directorStop()
                }
                .buttonStyle(.bordered)
                .disabled(cameraDirectorStore.directorPlaybackState == .idle)
                .accessibilityLabel(L10n.Shell.Ui.stopPlayback.key)
                Button(L10n.Shell.Director.loop.key) {
                    cameraDirectorStore.directorPlay(loop: true)
                }
                .buttonStyle(.bordered)
                .disabled(cameraDirectorStore.directorTrack == nil || cameraDirectorStore.cameraState == nil)
                .accessibilityLabel(L10n.Shell.Ui.loopTrack.key)
                if cameraDirectorStore.directorPlaybackState == .stopHold {
                    Button(L10n.Shell.Director.resume.key) {
                        cameraDirectorStore.directorResume()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(L10n.Shell.Ui.resumeFromHold.key)
                }
                Button(L10n.Shell.Director.goToStart.key) {
                    cameraDirectorStore.directorGoToStart()
                }
                .buttonStyle(.bordered)
                .disabled(cameraDirectorStore.directorTrack == nil)
                .accessibilityLabel(L10n.Shell.Director.goToStart.key)
            }
            let localizedPlaybackState = cameraDirectorStore.directorPlaybackState.labelKey.localized(in: locale)
            Text(AppLocalization.string("director.state_value", locale: locale, placeholders: ["state": localizedPlaybackState]))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.Shell.Ui.playbackState.formatted(in: locale, ["v1": localizedPlaybackState]))
            if cameraDirectorStore.directorTrack == nil || cameraDirectorStore.cameraState == nil {
                Text(L10n.Shell.Director.playbackNeedsASessionLog.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Capture

    private var captureSection: some View {
        Section(L10n.Shell.Director.capture.key) {
            Button(L10n.Shell.Director.captureKeyframe.key) {
                cameraDirectorStore.directorCaptureKeyframe()
                if let id = cameraDirectorStore.directorTrack?.keyframes.last?.id {
                    selectedKeyframeId = id
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(cameraDirectorStore.directorTrack == nil || cameraDirectorStore.cameraState == nil)
            .accessibilityLabel(L10n.Shell.Ui.captureKeyframeFromTheLiveCamera.key)
            // Captures position, rotation with roll, view angle at playhead (D66.24);
            // positions are global (D66.1).
            Text(LocalizedStringKey("director.capture.description"))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            if let track = cameraDirectorStore.directorTrack, let kf = track.keyframes.last {
                Text(AppLocalization.string("director.last_capture_value", locale: locale, placeholders: ["value": "\(kf.toCameraSpec(focusDistance: track.lens.focusDistance ?? 10))"]))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.Shell.Ui.lastCaptureCameraSpec.key)
            }
        }
    }

    // MARK: - Selected keyframe

    private var selectedKeyframe: DirectorKeyframeValue? {
        guard let id = selectedKeyframeId else { return nil }
        return cameraDirectorStore.directorTrack?.keyframes.first { $0.id == id }
    }

    private var keyframeSection: some View {
        Section(L10n.Shell.Director.keyframe.key) {
            if let track = cameraDirectorStore.directorTrack, let kf = selectedKeyframe {
                let index = track.keyframes.firstIndex(where: { $0.id == kf.id }) ?? 0
                let prevTime = index > 0 ? track.keyframes[index - 1].timeSeconds : nil
                let nextTime = index + 1 < track.keyframes.count ? track.keyframes[index + 1].timeSeconds : nil
                Text(AppLocalization.string("director.keyframe_at_time", locale: locale, placeholders: ["index": "\(index)", "time": formatTime(kf.timeSeconds)]))
                    .linkpointFont(.headline)
                    .linkpointHeading(.h3)
                if index == 0 {
                    // First keyframe stays at 0 (D66.20).
                    Text(LocalizedStringKey("director.keyframe.first_locked"))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    AccessibleLabeledSlider(
                        label: L10n.Shell.Ui.keyframeTime.localized(in: locale),
                        value: Binding(
                            get: { kf.timeSeconds },
                            set: { cameraDirectorStore.directorMoveKeyframe(id: kf.id, to: $0) }
                        ),
                        range: (prevTime ?? 0) + 0.001 ... (nextTime ?? kf.timeSeconds + 60),
                        step: 0.1,
                        formatValue: { formatTime($0) }
                    )
                }
                HStack {
                    Text(L10n.Shell.Director.segmentDuration.key)
                    Spacer()
                    Stepper(
                        "\(formatTime(kf.durationSeconds))",
                        value: Binding(
                            get: { kf.durationSeconds },
                            set: { cameraDirectorStore.directorSetSegmentDuration(index: index, seconds: $0) }
                        ),
                        in: 0.5 ... 60,
                        step: 0.5
                    )
                    .accessibilityLabel(L10n.Shell.Ui.segmentDuration.formatted(in: locale, ["v1": "\(formatTime(kf.durationSeconds))"]))
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.Director.holdHereUntilResume.localized(in: locale),
                    isOn: Binding(
                        get: { kf.stop },
                        set: { cameraDirectorStore.directorSetKeyframeStop(id: kf.id, stop: $0) }
                    )
                )
                AccessibleLabeledSlider(
                    label: L10n.Shell.Director.viewAngle.localized(in: locale),
                    value: Binding(
                        get: { Double(kf.fovRadians) * 180.0 / Double.pi },
                        set: { cameraDirectorStore.directorSetKeyframeFov(id: kf.id, degrees: $0) }
                    ),
                    range: 30 ... 120,
                    step: 1,
                    unit: .degrees
                )
                if let lock = kf.lock {
                    HStack {
                        Text(AppLocalization.string("director.locked_value", locale: locale, placeholders: ["kind": lock.kind.labelKey.localized(in: locale), "joint": lock.joint?.labelKey.localized(in: locale) ?? "—"]))
                        Spacer()
                        Button(L10n.Shell.Director.clearLock.key) {
                            cameraDirectorStore.directorClearKeyframeLock(id: kf.id)
                        }
                        .buttonStyle(.bordered)
                    }
                    .linkpointFont(.caption)
                    // Lock steers rotation only (D66.4).
                    Text(LocalizedStringKey("director.keyframe.lock_note"))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    // Setting a lock target needs the in-world picking surface (follow-up).
                    Text(LocalizedStringKey("director.keyframe.no_lock_note"))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Button(L10n.Shell.Director.deleteKeyframe.key, role: .destructive) {
                    cameraDirectorStore.directorDeleteKeyframe(id: kf.id)
                    selectedKeyframeId = nil
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Director.deleteKeyframe.key)
            } else {
                Text(L10n.Shell.Director.tapAKeyframeChipOn.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Track settings

    private var trackSettingsSection: some View {
        Section(L10n.Shell.Director.trackSettings.key) {
            if let track = cameraDirectorStore.directorTrack {
                Picker(L10n.Shell.Director.curve.key, selection: Binding(
                    get: { track.curve },
                    set: { cameraDirectorStore.directorSetCurve($0) }
                )) {
                    Text(L10n.Shell.Director.catmullRom.key).tag(DirectorCurveValue.catmullRom)
                    Text(L10n.Shell.Director.straight.key).tag(DirectorCurveValue.straight)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(L10n.Shell.Director.curve.key)
                Picker(L10n.Shell.Director.pictureFormat.key, selection: Binding(
                    get: { track.format },
                    set: { cameraDirectorStore.directorSetFormat($0) }
                )) {
                    ForEach(DirectorFormatValue.allCases, id: \.self) { format in
                        Text(format.labelKey.key).tag(format)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel(L10n.Shell.Director.pictureFormat.key)
                AccessibleSwitchRow(
                    title: L10n.Shell.Director.evenSpeed.localized(in: locale),
                    isOn: Binding(
                        get: { track.evenSpeed },
                        set: { cameraDirectorStore.directorSetEvenSpeed($0) }
                    )
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Director.easeFirstLastSegment.localized(in: locale),
                    isOn: Binding(
                        get: { track.smoothStartEnd },
                        set: { cameraDirectorStore.directorSetSmoothStartEnd($0) }
                    ),
                    accessibilityLabelOverride: "Ease first and last segment"
                )
                HStack {
                    Text(L10n.Shell.Director.totalDuration.key)
                    Spacer()
                    Stepper(
                        "\(formatTime(track.totalDuration()))",
                        value: Binding(
                            get: { track.totalDuration() },
                            set: { cameraDirectorStore.directorSetTotalDuration($0) }
                        ),
                        in: 1 ... 600,
                        step: 1
                    )
                    .accessibilityLabel(L10n.Shell.Ui.totalDuration.formatted(in: locale, ["v1": "\(formatTime(track.totalDuration()))"]))
                }
                AccessibleLabeledField(L10n.Shell.Director.focusDistanceM.key) {
                    TextField("—", value: Binding(
                        get: { track.lens.focusDistance.map { Double($0) } },
                        set: { cameraDirectorStore.directorSetFocusDistance($0.map { Float($0) }) }
                    ), format: .number)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                        // Bevel per-field adoption
                        // (mirror cycle 1269): the
                        // Director focus-distance
                        // value field takes the s2066
                        // text-field bevel host
                        // (sunken, rimless), applied
                        // on the field control inside
                        // AccessibleLabeledField,
                        // caption outside. One hundred
                        // seventy-fifth per-field
                        // adoption site, eighth plain-
                        // TextField census gap after
                        // the labeled census completed
                        // at 144 opt-in call sites
                        // (c1266 abuse coordinate,
                        // s2243 radar IM, c1267 local
                        // chat input, s2244 custom
                        // channel, s2245 crash notes,
                        // c1268 EEP preset name, s2246
                        // inventory picker search
                        // first; AO rename and
                        // Graphics preset-name alert
                        // fields deferred, system
                        // alert chrome). Enabled true,
                        // no disabled gate on the
                        // field; theme env already
                        // present. The s2063 gate
                        // keeps non-skeuomorph packs
                        // unchanged (host nil on
                        // shipped packs, G-544-1);
                        // overlay decorative and hit-
                        // test-transparent, label,
                        // value binding, format,
                        // keyboard and style
                        // untouched.
                        .textFieldWellBevelHost(
                            enabled: true,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                }
                // Blank focus distance follows lock target (D66.13); overlays need 3D view.
                Text(LocalizedStringKey("director.track.focus_note"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                // Bevel per-field adoption
                // (session 2189): the
                // Director key-color well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no
                // disabled gate), host on
                // the field control inside
                // the min-height frame,
                // caption label outside
                // the overlay, per field
                // not to the section. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, key-color binding,
                // prompt and rounded-border
                // style untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Director.keyColor.key,
                    text: Binding(
                        get: { track.isolation.keyColor },
                        set: { cameraDirectorStore.directorSetKeyColor($0) }
                    ),
                    prompt: "#00FF00",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .textFieldStyle(.roundedBorder)
                // Isolation stored for round-trip; applying it is M3 renderer work.
                Text(LocalizedStringKey("director.track.isolation_note"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Recorder seam

    private var recorderSection: some View {
        Section(L10n.Shell.Director.recorder.key) {
            Picker(L10n.Shell.Director.recorder.key, selection: Binding(
                get: { cameraDirectorStore.directorRecordResolution },
                set: { cameraDirectorStore.directorSetRecordResolution($0) }
            )) {
                ForEach(VideoResolutionPreset.allCases, id: \.self) { preset in
                    Text(preset.label).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .disabled(cameraDirectorStore.directorIsRecording)

            Picker(L10n.Shell.Director.framesPerSecond.key, selection: Binding(
                get: { cameraDirectorStore.directorRecordFps },
                set: { cameraDirectorStore.directorSetRecordFps($0) }
            )) {
                Text("24").tag(24)
                Text("30").tag(30)
                Text("60").tag(60)
            }
            .pickerStyle(.segmented)
            .disabled(cameraDirectorStore.directorIsRecording)
            .accessibilityLabel(L10n.Shell.Director.framesPerSecond.key)
            HStack {
                Button(cameraDirectorStore.directorIsRecording ? "Stop recording" : "Record") {
                    cameraDirectorStore.directorSetRecording(!cameraDirectorStore.directorIsRecording)
                }
                .buttonStyle(.borderedProminent)
                .disabled(cameraDirectorStore.directorPlaybackState == .idle)
                .accessibilityLabel(cameraDirectorStore.directorIsRecording ? "Stop recording" : "Record")
                Spacer()
                if cameraDirectorStore.directorIsRecording {
                    let frame = max(cameraDirectorStore.directorEncodedFrameCount, cameraDirectorStore.directorFrameIndex())
                    Text(frame >= 0 ? "Frame \(frame)" : "Frame —")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(frame >= 0 ? "Recording frame \(frame)" : "Recording frame unknown")
                }
            }
            HStack(spacing: 8) {
                Button(cameraDirectorStore.directorIsReplayArmed ? "Disarm Replay" : "Arm Replay") {
                    cameraDirectorStore.directorSetReplayArmed(!cameraDirectorStore.directorIsReplayArmed)
                }
                .buttonStyle(.bordered)
                .disabled(cameraDirectorStore.directorIsRecording)
                .accessibilityIdentifier("director_replay_arm_button")

                if cameraDirectorStore.directorIsReplayArmed {
                    Button {
                        Task {
                            await cameraDirectorStore.directorSaveReplayClip()
                        }
                    } label: {
                        Label(L10n.Common.save.key, systemImage: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("director_replay_save_button")
                }
            }
            if let status = saveToPhotosMessage ?? cameraDirectorStore.directorRecordingStatusMessage {
                Text(status)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = cameraDirectorStore.directorRecordingError {
                // Session 2089: ThemedInline
                // adoption, director recording
                // error (last site in this
                // file). Error role resolves
                // via the adoption plan:
                // error tone, assertive, no
                // bottom action; incumbent
                // font .caption kept, no
                // identifier existed.
                let recordingErrorPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .error,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: error,
                    tone: recordingErrorPlan.tone,
                    announcementOverride:
                        recordingErrorPlan
                        .announcementOverride,
                    font: .caption
                )
            }
            if let savedURL = cameraDirectorStore.directorLastSavedVideoURL,
               !cameraDirectorStore.directorIsRecording {
                HStack(spacing: 12) {
                    #if os(iOS) || os(macOS)
                        Button {
                            Task {
                                let result = await ViewportVideoRecorder.saveVideoToPhotos(fileURL: savedURL)
                                switch result {
                                case .success:
                                    saveToPhotosMessage = savedURL.lastPathComponent
                                case .failure(let err):
                                    saveToPhotosMessage = err.localizedDescription
                                }
                            }
                        } label: {
                            Label(SnapshotPreviewPolicy.fallbackLocalSaveLabel, systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.bordered)
                    #endif
                    ShareLink(item: savedURL) {
                        Label(SnapshotPreviewPolicy.shareSheetActionLabel, systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                }
            }
            // Captures via hardware VideoToolbox H.264 + AVAssetWriter; ffmpeg is
            // never shipped (D66.6).
            Text(LocalizedStringKey("director.recorder.capture_note"))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            // U-67 recording-consent flag governs whether others appear in capture.
            Text(LocalizedStringKey("director.recorder.privacy_note"))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(seconds, 0)
        let minutes = Int(total) / 60
        let secs = total - Double(minutes * 60)
        if minutes > 0 {
            return String(format: "%d:%04.1f", minutes, secs)
        }
        return String(format: "%.1fs", secs)
    }
}
