// Linkpoint for iOS — In-world sound protocol event types, flags, and
// `ViewerAsset` sound URL builder (`?sound_id=<uuid>`).
//
// Pure Swift + Foundation so `LinkpointCore` compiles under SwiftPM.

import Foundation

/// Logical audio bus for volume scaling in `SoundAudioSettings`.
enum WorldSoundChannelKind: Equatable, Sendable {
    /// One-shot triggered sounds, gesture effects, scripted HUD/object effects.
    case sfx
    /// Looping attached / environmental ambient sounds.
    case ambient
    /// Interface / alert cues.
    case ui
}

/// Bitmask flags carried by Second Life `AttachedSound` packets.
struct WorldSoundFlags: OptionSet, Equatable, Sendable {
    let rawValue: UInt8

    static let loop = WorldSoundFlags(rawValue: 0x01)
    static let syncMaster = WorldSoundFlags(rawValue: 0x02)
    static let syncSlave = WorldSoundFlags(rawValue: 0x04)
    static let syncPending = WorldSoundFlags(rawValue: 0x08)
    static let queue = WorldSoundFlags(rawValue: 0x10)
    static let stop = WorldSoundFlags(rawValue: 0x20)
}

/// In-world sound protocol events bridged from `linkpoint-base`
/// (`SoundTrigger`, `AttachedSound`, `AttachedSoundGainChange`, `PreloadSound`).
enum WorldSoundEvent: Equatable, Sendable {
    /// Fire-and-forget spatial or HUD sound (`SoundTrigger`).
    case soundTrigger(
        soundId: UUID,
        ownerId: UUID?,
        objectId: UUID?,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        radius: Float
    )

    /// Object-attached sound, potentially looping (`AttachedSound`).
    case attachedSound(
        objectId: UUID,
        soundId: UUID,
        ownerId: UUID?,
        position: BinauralHrtfMixerPolicy.Vec3,
        gain: Float,
        flags: WorldSoundFlags,
        radius: Float
    )

    /// Live gain update for an active attached sound (`AttachedSoundGainChange`).
    case attachedSoundGainChange(
        objectId: UUID,
        gain: Float
    )

    /// Prefetch & decode sound assets without playing (`PreloadSound`).
    case preloadSound(
        objectId: UUID?,
        ownerId: UUID?,
        soundIds: [UUID]
    )
}

/// Builds and validates the `ViewerAsset` capability URL for fetching an Ogg
/// Vorbis sound asset (`?sound_id=<uuid>`), matching `ViewerAssetTextureURL`.
enum ViewerAssetSoundURL {
    static func build(
        capabilityUrl: String,
        soundId: UUID,
        policy: EndpointSecurityPolicy = .publicOnly
    ) -> URL? {
        let trimmed = capabilityUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let validated = try? policy.validateUrl(trimmed),
              var components = URLComponents(url: validated, resolvingAgainstBaseURL: false)
        else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "sound_id" }
        items.append(URLQueryItem(name: "sound_id", value: soundId.uuidString.lowercased()))
        components.queryItems = items
        guard let finalURL = components.url,
              (try? policy.validateUrl(finalURL.absoluteString)) != nil
        else {
            return nil
        }
        return finalURL
    }
}
