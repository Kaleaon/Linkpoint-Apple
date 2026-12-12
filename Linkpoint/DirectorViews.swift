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
// - No encoder — the recorder seam drives the playback clock and
//   shows the live frame index only. Apple platform capture
//   (ReplayKit) is the U-73 follow-up; ffmpeg is user-supplied,
//   never shipped (D66.6).
// - Undo/redo is 100 steps, bridge-owned; the stacks live as long
//   as the session's Director state, not across logins.

import SwiftUI

/// The Director timeline sheet.
struct DirectorView: View {
    @Environment(SessionBridge.self) private var bridge

    /// The selected keyframe's id, or nil when none is selected.
    @State private var selectedKeyframeId: String?
    /// The new-track name field.
    @State private var newTrackName = ""
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var isPlaybackActive: Bool {
        bridge.directorPlaybackState != .idle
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
            while !Task.isCancelled && bridge.directorPlaybackState != .idle {
                try? await Task.sleep(nanoseconds: 33_333_333)
                guard !Task.isCancelled, bridge.directorPlaybackState != .idle else { break }
                bridge.directorTick()
            }
        }
        .onDisappear {
            bridge.directorStop()
        }
        .linkpointSheetChrome(title: "Director")
        .destructiveConfirmation($pendingDestructiveAction)
    }

    // MARK: - Track

    private var trackSection: some View {
        Section("Track") {
            if let track = bridge.directorTrack {
                Text(track.name)
                    .linkpointFont(.headline)
                    .accessibilityLabel("Track \(track.name)")
                    .linkpointHeading(.h3)
                Text("\(track.keyframes.count) keyframes · \(formatTime(track.totalDuration())) total")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                if !bridge.directorValidationErrors.isEmpty {
                    AccessibleStatusBanner(
                        bridge.directorValidationErrors.joined(separator: "\n"),
                        role: .error,
                        font: .caption
                    )
                }
                Picker("Saved tracks", selection: Binding(
                    get: { bridge.directorTrack?.name ?? "" },
                    set: { bridge.directorLoadTrack(named: $0) }
                )) {
                    ForEach(bridge.directorTrackNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Saved tracks")
                HStack {
                    Button("Save") {
                        bridge.directorSaveTrack()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Save track")
                    Spacer()
                    Button("Delete", role: .destructive) {
                        if let name = bridge.directorTrack?.name {
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: "Delete track \"\(name)\"?",
                                message: "This permanently deletes the saved Director track \"\(name)\" and all of its keyframes.",
                                confirmLabel: "Delete",
                                confirmAccessibilityLabel: "Delete track \(name)",
                                onConfirm: {
                                    bridge.directorDeleteTrack(named: name)
                                }
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Delete track")
                }
            } else {
                Text("No track loaded. Start a new track to capture keyframes.")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                TextField("New track name", text: $newTrackName)
                    .accessibilityLabel("New track name")
                Button("New track") {
                    bridge.directorNewTrack(name: newTrackName)
                    newTrackName = ""
                }
                .buttonStyle(.bordered)
                .disabled(newTrackName.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("New track")
            }
            HStack {
                Button("Undo") { bridge.directorUndo() }
                    .buttonStyle(.bordered)
                    .disabled(!bridge.directorCanUndo)
                    .accessibilityLabel("Undo")
                Button("Redo") { bridge.directorRedo() }
                    .buttonStyle(.bordered)
                    .disabled(!bridge.directorCanRedo)
                    .accessibilityLabel("Redo")
                Spacer()
                Text("100 steps")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Timeline strip

    private var timelineSection: some View {
        Section("Timeline") {
            if let track = bridge.directorTrack, !track.keyframes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(track.keyframes) { kf in
                            Button {
                                selectedKeyframeId = kf.id
                                bridge.directorScrub(to: kf.timeSeconds)
                            } label: {
                                VStack {
                                    Text("K\(track.keyframes.firstIndex(where: { $0.id == kf.id }) ?? 0)")
                                        .linkpointFont(.headline)
                                    Text(formatTime(kf.timeSeconds))
                                        .linkpointFont(.caption)
                                    if kf.stop {
                                        Text("HOLD")
                                            .linkpointFont(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                .padding(8)
                                .background(
                                    selectedKeyframeId == kf.id
                                        ? Color.accentColor.opacity(0.25)
                                        : Color.secondary.opacity(0.15)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Keyframe \(track.keyframes.firstIndex(where: { $0.id == kf.id }) ?? 0) at \(formatTime(kf.timeSeconds))\(kf.stop ? ", hold" : "")")
                        }
                    }
                }
                Slider(
                    value: Binding(
                        get: { bridge.directorPlayheadSeconds },
                        set: { bridge.directorScrub(to: $0) }
                    ),
                    in: 0 ... (track.totalDuration() > 0 ? track.totalDuration() : 1),
                    step: 0.1
                )
                .accessibilityLabel("Playhead, \(formatTime(bridge.directorPlayheadSeconds)) of \(formatTime(track.totalDuration()))")
                Text("\(formatTime(bridge.directorPlayheadSeconds)) / \(formatTime(track.totalDuration()))")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No keyframes yet — capture the first one from the live camera.")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Playback controls

    private var playbackSection: some View {
        Section("Playback") {
            if let denial = bridge.directorDenial {
                AccessibleStatusBanner(
                    "Director stopped: \(denial)",
                    role: .error,
                    font: .caption
                )
                Button("Dismiss") {
                    bridge.directorClearDenial()
                }
                .buttonStyle(.bordered)
            }
            WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                Button("Play") {
                    bridge.directorPlay(loop: false)
                }
                .buttonStyle(.borderedProminent)
                .disabled(bridge.directorTrack == nil || bridge.cameraState == nil)
                .accessibilityLabel("Play track")
                Button("Stop") {
                    bridge.directorStop()
                }
                .buttonStyle(.bordered)
                .disabled(bridge.directorPlaybackState == .idle)
                .accessibilityLabel("Stop playback")
                Button("Loop") {
                    bridge.directorPlay(loop: true)
                }
                .buttonStyle(.bordered)
                .disabled(bridge.directorTrack == nil || bridge.cameraState == nil)
                .accessibilityLabel("Loop track")
                if bridge.directorPlaybackState == .stopHold {
                    Button("Resume") {
                        bridge.directorResume()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Resume from hold")
                }
                Button("Go to start") {
                    bridge.directorGoToStart()
                }
                .buttonStyle(.bordered)
                .disabled(bridge.directorTrack == nil)
                .accessibilityLabel("Go to start")
            }
            Text("State: \(bridge.directorPlaybackState.rawValue)")
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Playback state \(bridge.directorPlaybackState.rawValue)")
            if bridge.directorTrack == nil || bridge.cameraState == nil {
                Text("Playback needs a session — log in first. Track editing works offline.")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Capture

    private var captureSection: some View {
        Section("Capture") {
            Button("Capture keyframe") {
                bridge.directorCaptureKeyframe()
                if let id = bridge.directorTrack?.keyframes.last?.id {
                    selectedKeyframeId = id
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(bridge.directorTrack == nil || bridge.cameraState == nil)
            .accessibilityLabel("Capture keyframe from the live camera")
            // Captures position, rotation with roll, view angle at playhead (D66.24);
            // positions are global (D66.1).
            Text(LocalizedStringKey("director.capture.description"))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            if let track = bridge.directorTrack, let kf = track.keyframes.last {
                Text("Last capture: \(kf.toCameraSpec(focusDistance: track.lens.focusDistance ?? 10))")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Last capture camera spec")
            }
        }
    }

    // MARK: - Selected keyframe

    private var selectedKeyframe: DirectorKeyframeValue? {
        guard let id = selectedKeyframeId else { return nil }
        return bridge.directorTrack?.keyframes.first { $0.id == id }
    }

    private var keyframeSection: some View {
        Section("Keyframe") {
            if let track = bridge.directorTrack, let kf = selectedKeyframe {
                let index = track.keyframes.firstIndex(where: { $0.id == kf.id }) ?? 0
                let prevTime = index > 0 ? track.keyframes[index - 1].timeSeconds : nil
                let nextTime = index + 1 < track.keyframes.count ? track.keyframes[index + 1].timeSeconds : nil
                Text("Keyframe \(index) at \(formatTime(kf.timeSeconds))")
                    .linkpointFont(.headline)
                    .linkpointHeading(.h3)
                if index == 0 {
                    // First keyframe stays at 0 (D66.20).
                    Text(LocalizedStringKey("director.keyframe.first_locked"))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Slider(
                        value: Binding(
                            get: { kf.timeSeconds },
                            set: { bridge.directorMoveKeyframe(id: kf.id, to: $0) }
                        ),
                        in: (prevTime ?? 0) + 0.001 ... (nextTime ?? kf.timeSeconds + 60),
                        step: 0.1
                    )
                    .accessibilityLabel("Keyframe time, \(formatTime(kf.timeSeconds))")
                }
                HStack {
                    Text("Segment duration")
                    Spacer()
                    Stepper(
                        "\(formatTime(kf.durationSeconds))",
                        value: Binding(
                            get: { kf.durationSeconds },
                            set: { bridge.directorSetSegmentDuration(index: index, seconds: $0) }
                        ),
                        in: 0.5 ... 60,
                        step: 0.5
                    )
                    .accessibilityLabel("Segment duration, \(formatTime(kf.durationSeconds))")
                }
                Toggle("Hold here until resume", isOn: Binding(
                    get: { kf.stop },
                    set: { bridge.directorSetKeyframeStop(id: kf.id, stop: $0) }
                ))
                .accessibilityLabel("Hold here until resume")
                HStack {
                    Text("View angle")
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { Double(kf.fovRadians) * 180.0 / Double.pi },
                            set: { bridge.directorSetKeyframeFov(id: kf.id, degrees: $0) }
                        ),
                        in: 30 ... 120,
                        step: 1
                    )
                    .frame(width: 160)
                    .accessibilityLabel("View angle, \(Int(Double(kf.fovRadians) * 180.0 / Double.pi)) degrees")
                    Text("\(Int(Double(kf.fovRadians) * 180.0 / Double.pi))°")
                        .linkpointFont(.caption)
                }
                if let lock = kf.lock {
                    HStack {
                        Text("Locked: \(lock.kind.rawValue) · \(lock.joint?.rawValue ?? "—")")
                        Spacer()
                        Button("Clear lock") {
                            bridge.directorClearKeyframeLock(id: kf.id)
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
                Button("Delete keyframe", role: .destructive) {
                    bridge.directorDeleteKeyframe(id: kf.id)
                    selectedKeyframeId = nil
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Delete keyframe")
            } else {
                Text("Tap a keyframe chip on the timeline to edit it.")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Track settings

    private var trackSettingsSection: some View {
        Section("Track settings") {
            if let track = bridge.directorTrack {
                Picker("Curve", selection: Binding(
                    get: { track.curve },
                    set: { bridge.directorSetCurve($0) }
                )) {
                    Text("Catmull-Rom").tag(DirectorCurveValue.catmullRom)
                    Text("Straight").tag(DirectorCurveValue.straight)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Curve")
                Picker("Picture format", selection: Binding(
                    get: { track.format },
                    set: { bridge.directorSetFormat($0) }
                )) {
                    ForEach(DirectorFormatValue.allCases, id: \.self) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Picture format")
                Toggle("Even speed", isOn: Binding(
                    get: { track.evenSpeed },
                    set: { bridge.directorSetEvenSpeed($0) }
                ))
                .accessibilityLabel("Even speed")
                Toggle("Ease first/last segment", isOn: Binding(
                    get: { track.smoothStartEnd },
                    set: { bridge.directorSetSmoothStartEnd($0) }
                ))
                .accessibilityLabel("Ease first and last segment")
                HStack {
                    Text("Total duration")
                    Spacer()
                    Stepper(
                        "\(formatTime(track.totalDuration()))",
                        value: Binding(
                            get: { track.totalDuration() },
                            set: { bridge.directorSetTotalDuration($0) }
                        ),
                        in: 1 ... 600,
                        step: 1
                    )
                    .accessibilityLabel("Total duration, \(formatTime(track.totalDuration()))")
                }
                HStack {
                    Text("Focus distance (m)")
                    Spacer()
                    TextField("—", value: Binding(
                        get: { track.lens.focusDistance.map { Double($0) } },
                        set: { bridge.directorSetFocusDistance($0.map { Float($0) }) }
                    ), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                        .accessibilityLabel("Focus distance in metres, blank for lock target")
                }
                // Blank focus distance follows lock target (D66.13); overlays need 3D view.
                Text(LocalizedStringKey("director.track.focus_note"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Key color")
                    Spacer()
                    TextField("#00FF00", text: Binding(
                        get: { track.isolation.keyColor },
                        set: { bridge.directorSetKeyColor($0) }
                    ))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 110)
                    .accessibilityLabel("Green-screen key color")
                }
                // Isolation stored for round-trip; applying it is M3 renderer work.
                Text(LocalizedStringKey("director.track.isolation_note"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Recorder seam

    private var recorderSection: some View {
        Section("Recorder") {
            Picker("Frames per second", selection: Binding(
                get: { bridge.directorRecordFps },
                set: { bridge.directorSetRecordFps($0) }
            )) {
                Text("24").tag(24)
                Text("30").tag(30)
                Text("60").tag(60)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Frames per second")
            HStack {
                Button(bridge.directorIsRecording ? "Stop recording" : "Record") {
                    bridge.directorSetRecording(!bridge.directorIsRecording)
                }
                .buttonStyle(.borderedProminent)
                .disabled(bridge.directorPlaybackState == .idle)
                .accessibilityLabel(bridge.directorIsRecording ? "Stop recording" : "Record")
                Spacer()
                if bridge.directorIsRecording {
                    let frame = bridge.directorFrameIndex()
                    Text(frame >= 0 ? "Frame \(frame)" : "Frame —")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(frame >= 0 ? "Recording frame \(frame)" : "Recording frame unknown")
                }
            }
            // Captures via platform capture session (ReplayKit, U-73); ffmpeg is
            // user-supplied, never shipped (D66.6).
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
