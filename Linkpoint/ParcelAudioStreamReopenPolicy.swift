import Foundation

// Mirror cycle 756 (iOS), landed session 1536.
// Android 0e41149a `StreamMeta.forCandidate(url, reopening:)` parity:
// reopening the SAME stream endpoint after an interruption drops the
// track (it may have changed during the outage) but keeps the station.
// iOS has no fallback-candidate list or bitrate/probe-station surface:
// a different parcel music URL already clears all metadata in
// `ParcelAudioPlayerController.handleParcelChanged`, and an empty ICY
// `StreamTitle` already clears the track via
// `ParcelAudioPolicy.parseIcyStreamTitle` / `resolveStreamMetadata`
// (station preserved by the controller's `?? streamMetadata.stationName`).
// The remaining gap is `startPlayer(for:)`: it tears down and recreates
// the AVPlayerItem without touching `streamMetadata`, so a same-endpoint
// reopen (play() while playing, focus-gained with no player, remote
// play) keeps showing the previous track until new timed metadata
// arrives — or forever if the endpoint sends none.
//
// Wiring (session 1536): `startPlayer(for:)` applies
// `streamMetadata = streamMetadata.droppingTrackForReopen()` after
// `tearDownPlayer(deactivateFocus: false)`, before the new item.
// First start is a no-op (`.empty` maps to `.empty`); pause / failure /
// data-saver / parcel-video paths already cleared metadata, so this
// only changes genuine same-endpoint reopens. Background resume with a
// live player does not call `startPlayer`, so its track is kept —
// matching Android, where only a candidate (re)open drops the track.
// iOS parameters: single-window touch shell, AVPlayer/MPNowPlayingInfo
// only; no macOS shell or settings copied.

extension ParcelAudioStreamMetadata {
    /// Metadata to carry into reopening the same stream endpoint:
    /// track title, artist, and the raw ICY title are dropped; the
    /// station name (same endpoint, still valid) is kept.
    func droppingTrackForReopen() -> ParcelAudioStreamMetadata {
        ParcelAudioStreamMetadata(stationName: stationName)
    }
}
