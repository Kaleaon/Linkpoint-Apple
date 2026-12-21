# Mirror cycle 847 (iOS) - mic recorder typed failures

Android 6049d9a1 stopped raw mic recorder exception messages
reaching the UI: read-failed/empty-capture/playback failures
became a typed MicRecorderLocalizedException carrying a
caller-localized reason, recoverCatching passes only that
reason through (raw AudioRecord/runner failures become the
generic upload_mic_unavailable message), playback raw failures
become playback-failed, and encode failure always shows
upload_mic_encode_failed.

iOS had no mic recorder surface at 131ed685 (code search:
MicRecorder/upload_mic zero hits), so this lands the resolver
policy the recorder shell binds: MicRecorderLocalizedError
(readFailed/emptyCapture/playbackFailed/localized) plus
MicRecorderFailurePolicy capture/playback/encode display
messages appended to VoiceParityPolicy.swift, with XCTest.
Raw AVAudioRecorder/AVAudioPlayer errors never surface their
description; Task cancellation is silent; blank typed reasons
fall back. All strings are caller-localized seams - none
invented here. Catalog keys (upload_mic_*) and the recorder
shell itself remain catch-up. UNVERIFIED-ON-APPLE: no Xcode
in this sandbox.
