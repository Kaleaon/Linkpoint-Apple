import Foundation
@testable import LinkpointCore
import XCTest

final class SoundExplorerPolicyTests: XCTestCase {
    func testHistoryBufferEvictsOldestStoppedBeforeActiveAndRespectsCapacity() {
        var buffer = SoundExplorerHistoryBuffer(capacity: 3)
        let sound1 = UUID()
        let sound2 = UUID()
        let sound3 = UUID()
        let sound4 = UUID()

        buffer.recordStart(
            soundId: sound1,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Alice",
            objectName: "Looping Radio",
            position: BinauralHrtfMixerPolicy.Vec3(x: 10, y: 20, z: 30),
            channel: .ambient,
            sourceKind: .object,
            playbackKind: .looping,
            isPlaying: true,
            activeChannelId: 1,
            atMs: 1000
        )
        buffer.recordStart(
            soundId: sound2,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Bob",
            objectName: "Bell",
            position: BinauralHrtfMixerPolicy.Vec3(x: 11, y: 21, z: 31),
            channel: .sfx,
            sourceKind: .object,
            playbackKind: .triggered,
            isPlaying: false,
            activeChannelId: nil,
            atMs: 2000
        )
        buffer.recordStart(
            soundId: sound3,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Carol",
            objectName: "Gesture",
            position: BinauralHrtfMixerPolicy.Vec3(x: 12, y: 22, z: 32),
            channel: .gesture,
            sourceKind: .avatar,
            playbackKind: .triggered,
            isPlaying: true,
            activeChannelId: 3,
            atMs: 3000
        )

        buffer.recordStart(
            soundId: sound4,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Dave",
            objectName: "Fountain",
            position: BinauralHrtfMixerPolicy.Vec3(x: 13, y: 23, z: 33),
            channel: .ambient,
            sourceKind: .object,
            playbackKind: .looping,
            isPlaying: true,
            activeChannelId: 4,
            atMs: 4000
        )

        XCTAssertEqual(buffer.entries.count, 3)
        let ids = Set(buffer.entries.map(\.soundId))
        XCTAssertFalse(ids.contains(sound2), "Oldest stopped entry should be evicted first")
        XCTAssertTrue(ids.contains(sound1))
        XCTAssertTrue(ids.contains(sound3))
        XCTAssertTrue(ids.contains(sound4))
    }

    func testHistoryBufferTracksRepeatCountAndDeduplicatesWhenHidden() {
        var buffer = SoundExplorerHistoryBuffer(capacity: 10)
        let repeatedSound = UUID()
        let uniqueSound = UUID()
        let owner = UUID()
        let object = UUID()

        let first = buffer.recordStart(
            soundId: repeatedSound,
            objectId: object,
            ownerId: owner,
            ownerName: "Alice",
            objectName: "Chime",
            position: BinauralHrtfMixerPolicy.Vec3(x: 1, y: 2, z: 3),
            channel: .sfx,
            sourceKind: .object,
            playbackKind: .triggered,
            isPlaying: false,
            activeChannelId: nil,
            atMs: 1000
        )
        let second = buffer.recordStart(
            soundId: repeatedSound,
            objectId: object,
            ownerId: owner,
            ownerName: "Alice",
            objectName: "Chime",
            position: BinauralHrtfMixerPolicy.Vec3(x: 1, y: 2, z: 3),
            channel: .sfx,
            sourceKind: .object,
            playbackKind: .triggered,
            isPlaying: true,
            activeChannelId: 2,
            atMs: 2000
        )
        buffer.recordStart(
            soundId: uniqueSound,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Bob",
            objectName: "Clap",
            position: BinauralHrtfMixerPolicy.Vec3(x: 4, y: 5, z: 6),
            channel: .gesture,
            sourceKind: .avatar,
            playbackKind: .triggered,
            isPlaying: false,
            activeChannelId: nil,
            atMs: 3000
        )

        XCTAssertEqual(first.repeatCount, 1)
        XCTAssertEqual(second.repeatCount, 2)

        let snapshot = buffer.snapshot
        XCTAssertEqual(snapshot.count, 3)
        XCTAssertEqual(snapshot.first?.id, second.id, "Playing entry should sort first")

        let deduped = SoundExplorerPolicy.filter(
            entries: snapshot,
            filter: SoundExplorerFilter(
                showAvatars: true,
                showObjects: true,
                showRepeatedAssets: false,
                pauseLog: false
            )
        )
        XCTAssertEqual(deduped.count, 2)
        XCTAssertEqual(deduped.map(\.soundId), [repeatedSound, uniqueSound])
        XCTAssertEqual(deduped.first?.repeatCount, 2)
    }

    func testFilterPredicatesForAvatarsAndObjects() {
        var buffer = SoundExplorerHistoryBuffer(capacity: 10)
        let avatarSound = UUID()
        let objectSound = UUID()

        buffer.recordStart(
            soundId: avatarSound,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Avatar One",
            objectName: "Avatar One",
            position: nil,
            channel: .gesture,
            sourceKind: .avatar,
            playbackKind: .triggered,
            isPlaying: false,
            activeChannelId: nil,
            atMs: 1000
        )
        buffer.recordStart(
            soundId: objectSound,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Builder",
            objectName: "Speaker Box",
            position: BinauralHrtfMixerPolicy.Vec3(x: 128, y: 128, z: 25),
            channel: .ambient,
            sourceKind: .object,
            playbackKind: .looping,
            isPlaying: true,
            activeChannelId: 7,
            atMs: 2000
        )

        let snapshot = buffer.snapshot

        let avatarsOnly = SoundExplorerPolicy.filter(
            entries: snapshot,
            filter: SoundExplorerFilter(showAvatars: true, showObjects: false, showRepeatedAssets: true, pauseLog: false)
        )
        XCTAssertEqual(avatarsOnly.map(\.soundId), [avatarSound])

        let objectsOnly = SoundExplorerPolicy.filter(
            entries: snapshot,
            filter: SoundExplorerFilter(showAvatars: false, showObjects: true, showRepeatedAssets: true, pauseLog: false)
        )
        XCTAssertEqual(objectsOnly.map(\.soundId), [objectSound])

        let neither = SoundExplorerPolicy.filter(
            entries: snapshot,
            filter: SoundExplorerFilter(showAvatars: false, showObjects: false, showRepeatedAssets: true, pauseLog: false)
        )
        XCTAssertTrue(neither.isEmpty)
    }

    func testPauseLogFreezesSnapshotUntilUnpaused() {
        var buffer = SoundExplorerHistoryBuffer(capacity: 10)
        let firstSound = UUID()
        let secondSound = UUID()

        buffer.recordStart(
            soundId: firstSound,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Alice",
            objectName: "Radio",
            position: nil,
            channel: .ambient,
            sourceKind: .object,
            playbackKind: .looping,
            isPlaying: true,
            activeChannelId: 1,
            atMs: 1000
        )
        let frozenSnapshot = buffer.snapshot

        buffer.recordStart(
            soundId: secondSound,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Bob",
            objectName: "Horn",
            position: nil,
            channel: .sfx,
            sourceKind: .object,
            playbackKind: .triggered,
            isPlaying: true,
            activeChannelId: 2,
            atMs: 2000
        )
        let liveSnapshot = buffer.snapshot

        let pausedDisplayed = SoundExplorerPolicy.displayedEntries(
            liveEntries: liveSnapshot,
            frozenEntries: frozenSnapshot,
            filter: SoundExplorerFilter(showAvatars: true, showObjects: true, showRepeatedAssets: true, pauseLog: true)
        )
        XCTAssertEqual(pausedDisplayed.map(\.soundId), [firstSound])

        let resumedDisplayed = SoundExplorerPolicy.displayedEntries(
            liveEntries: liveSnapshot,
            frozenEntries: frozenSnapshot,
            filter: SoundExplorerFilter(showAvatars: true, showObjects: true, showRepeatedAssets: true, pauseLog: false)
        )
        XCTAssertEqual(resumedDisplayed.count, 2)
    }

    func testMarkStoppedByChannelAndByBlacklistedSoundIds() {
        var buffer = SoundExplorerHistoryBuffer(capacity: 10)
        let soundA = UUID()
        let soundB = UUID()

        buffer.recordStart(
            soundId: soundA,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Alice",
            objectName: "Alarm",
            position: BinauralHrtfMixerPolicy.Vec3(x: 1, y: 2, z: 3),
            channel: .ambient,
            sourceKind: .object,
            playbackKind: .looping,
            isPlaying: true,
            activeChannelId: 10,
            atMs: 1000
        )
        buffer.recordStart(
            soundId: soundB,
            objectId: UUID(),
            ownerId: UUID(),
            ownerName: "Bob",
            objectName: "Music Box",
            position: BinauralHrtfMixerPolicy.Vec3(x: 4, y: 5, z: 6),
            channel: .ambient,
            sourceKind: .object,
            playbackKind: .looping,
            isPlaying: true,
            activeChannelId: 11,
            atMs: 1500
        )

        buffer.markStopped(channelId: 10, atMs: 2000)
        XCTAssertEqual(buffer.entries.first { $0.soundId == soundA }?.isPlaying, false)
        XCTAssertEqual(buffer.entries.first { $0.soundId == soundA }?.stoppedAtMs, 2000)
        XCTAssertEqual(buffer.entries.first { $0.soundId == soundB }?.isPlaying, true)

        buffer.markStopped(soundIds: [soundB], atMs: 2500)
        XCTAssertEqual(buffer.entries.first { $0.soundId == soundB }?.isPlaying, false)
        XCTAssertEqual(buffer.entries.first { $0.soundId == soundB }?.stoppedAtMs, 2500)
    }

    func testAttachedEventPreservesOwnerId() {
        let soundId = UUID()
        let objectId = UUID()
        let ownerId = UUID()
        let event = InWorldAudioEvent.attached(
            soundId: soundId,
            objectId: objectId,
            ownerId: ownerId,
            gain: 0.75,
            flags: [.loop],
            position: nil
        )
        if case .attached(let s, let o, let owner, let gain, let flags, let pos) = event {
            XCTAssertEqual(s, soundId)
            XCTAssertEqual(o, objectId)
            XCTAssertEqual(owner, ownerId)
            XCTAssertEqual(gain, 0.75)
            XCTAssertTrue(flags.contains(.loop))
            XCTAssertNil(pos)
        } else {
            XCTFail("Expected .attached case")
        }
    }

    func testWorldToolsMenuExposesSoundExplorerWhenAvailable() {
        XCTAssertEqual(WorldToolsMenuItem.soundExplorer.testTag, "world_sound_explorer_chip")
        XCTAssertEqual(WorldToolsMenuItem.soundExplorer.label, "Sound Explorer")
        XCTAssertEqual(WorldToolsMenuItem.soundExplorer.systemImage, "speaker.wave.3.fill")
        XCTAssertTrue(WorldToolsMenu.hostSupportedItems.contains(.soundExplorer))

        var cockpit = WorldCockpitState()
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.soundExplorer))

        cockpit.soundExplorerAvailable = true
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.soundExplorer))

        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .soundExplorer,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(resolution.action, .presentSoundExplorerSheet)
    }
}
