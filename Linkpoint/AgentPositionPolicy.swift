// Mirror cycle 465 (iOS): pure policy mirror of Android PR #119
// feature c3e6f7b53b067e919d1a2a8a49add502b7393321
// "perf(session): decouple avatar position into
// ViewerSession.agentPosition StateFlow" (merge a6144439,
// 17 files +256/-172), HEAD form crediting bb4ca31e/052ce1a2+.
// RegionInfo loses its position field (static metadata only:
// name/access/handle/waterHeight/terrain); avatar position
// moves to its own StateFlow<Vec3?> channel. Walking therefore
// emits position updates WITHOUT re-emitting region metadata,
// so region subscribers (map header, info, chat) stop
// recomposing on every step. iOS translation: the position
// channel is a separately-scoped subscription — only surfaces
// that draw from live position (minimap, radar-scoped people)
// subscribe, and only while visible/foregrounded (strict iOS
// lifecycle/background limits); static-metadata surfaces never
// observe it. Touch/single-window/safe-area parameters are
// unaffected (no new surface). No live wiring: the base
// session owns ViewerSession/agentPosition (U-67, untouched);
// this is the contract it must satisfy. UNVERIFIED-ON-APPLE.
import Foundation

public enum AgentPositionPolicy {
    // followOwnAvatar cadence + jitter gate (Android: the
    // own-avatar follow tick runs every 100 ms; a step whose
    // per-axis deltas are ALL < 0.01 m is suppressed).
    public static let followCadenceMs: Int64 = 100
    public static let jitterThresholdMetres: Float = 0.01

    // Reader fallbacks when position is nil, verbatim Android:
    // most readers default (128, 128, 30); terraformLand and
    // the global-position z default use 25 for z.
    public static let defaultPosition = Vec3(128, 128, 30)
    public static let defaultZMetres: Float = 30
    public static let terraformDefaultZMetres: Float = 25
    public static let globalDefaultZMetres: Float = 25

    public struct Vec3: Equatable {
        public var x: Float
        public var y: Float
        public var z: Float
        public init(_ x: Float, _ y: Float, _ z: Float) {
            self.x = x
            self.y = y
            self.z = z
        }
    }

    /// Static region metadata ONLY. Deliberately has no
    /// position field — that is the whole point of PR #119.
    public struct RegionMetadata: Equatable {
        public var name: String?
        public var access: Int?
        public var handle: UInt64
        public var waterHeight: Float?
        public var hasTerrain: Bool
        public init(
            name: String?, access: Int?, handle: UInt64,
            waterHeight: Float?, hasTerrain: Bool
        ) {
            self.name = name
            self.access = access
            self.handle = handle
            self.waterHeight = waterHeight
            self.hasTerrain = hasTerrain
        }
    }

    /// Where a position update came from (Android write sites).
    public enum UpdateSource: Equatable {
        /// enterSimulator initialPosition (size >= 3 guard).
        case enterSimulator
        /// AgentMovementComplete (also sets region handle).
        case agentMovementComplete
        /// TeleportLocal (position only, metadata untouched).
        case teleportLocal
        /// followOwnAvatar own-object update (jitter-gated,
        /// skipped while seated/parented).
        case followOwnAvatar
    }

    /// Surfaces that read the position channel (Android reader
    /// switch). Radar-scoped people + minimap/autopilot are
    /// the high-frequency subscribers; the rest read on demand.
    public enum Reader: Equatable {
        case minimapAutopilot
        case map
        case radarScopedPeople
        case mcp
        case sound
        case search
        case info
        case chat
        case renderer
        case coreInternal
    }

    public static let liveSubscribers: [Reader] = [
        .minimapAutopilot, .radarScopedPeople,
    ]
    public static let onDemandReaders: [Reader] = [
        .map, .mcp, .sound, .search, .info, .chat, .renderer,
        .coreInternal,
    ]

    /// iOS shell contract: subscribe only while the surface is
    /// visible and the app is foregrounded; cancel on
    /// disappear/background (no background position churn).
    public static func shouldSubscribe(
        reader: Reader, surfaceVisible: Bool, appForeground: Bool
    ) -> Bool {
        liveSubscribers.contains(reader) && surfaceVisible
            && appForeground
    }

    /// Android guard: wire arrays shorter than 3 are ignored.
    public static func vec3(fromWire values: [Float]) -> Vec3? {
        guard values.count >= 3 else { return nil }
        return Vec3(values[0], values[1], values[2])
    }

    /// followOwnAvatar jitter gate: suppress when every axis
    /// moved < 0.01 m; emit when any axis moved >= 0.01 m.
    /// First position (nil current) always emits.
    public static func followEmits(
        current: Vec3?, next: Vec3,
        seated: Bool, parented: Bool
    ) -> Bool {
        if seated || parented { return false }
        guard let current else { return true }
        return abs(current.x - next.x) >= jitterThresholdMetres
            || abs(current.y - next.y) >= jitterThresholdMetres
            || abs(current.z - next.z) >= jitterThresholdMetres
    }

    /// 100 ms follow cadence gate.
    public static func followDue(
        lastFollowMs: Int64?, nowMs: Int64
    ) -> Bool {
        guard let lastFollowMs else { return true }
        return nowMs - lastFollowMs >= followCadenceMs
    }

    public struct Emission: Equatable {
        public var positionChanged: Bool
        public var regionChanged: Bool
        public init(positionChanged: Bool, regionChanged: Bool) {
            self.positionChanged = positionChanged
            self.regionChanged = regionChanged
        }

        public static let none = Emission(
            positionChanged: false, regionChanged: false
        )
    }

    /// Reducer modelling the two decoupled channels. Walking
    /// (followOwnAvatar) must never set regionChanged.
    public struct Channel: Equatable {
        public private(set) var position: Vec3?
        public private(set) var region: RegionMetadata?
        public init() {
            position = nil
            region = nil
        }

        /// connect(): both channels reset to nil.
        @discardableResult
        public mutating func connect() -> Emission {
            position = nil
            region = nil
            return Emission(positionChanged: true, regionChanged: true)
        }

        /// teardown/logout: position resets to nil.
        @discardableResult
        public mutating func teardown() -> Emission {
            position = nil
            return Emission(positionChanged: true, regionChanged: false)
        }

        /// RegionHandshake: metadata only, position untouched.
        @discardableResult
        public mutating func regionHandshake(
            _ metadata: RegionMetadata
        ) -> Emission {
            region = metadata
            return Emission(positionChanged: false, regionChanged: true)
        }

        @discardableResult
        public mutating func update(
            source: UpdateSource, wire: [Float],
            regionHandle: UInt64? = nil,
            seated: Bool = false, parented: Bool = false
        ) -> Emission {
            guard let next = vec3(fromWire: wire) else {
                return .none
            }
            switch source {
            case .followOwnAvatar:
                guard followEmits(
                    current: position, next: next,
                    seated: seated, parented: parented
                )
                else { return .none }
                position = next
                return Emission(
                    positionChanged: true, regionChanged: false
                )
            case .agentMovementComplete:
                position = next
                if let regionHandle {
                    if region == nil {
                        region = RegionMetadata(
                            name: nil, access: nil,
                            handle: regionHandle,
                            waterHeight: nil, hasTerrain: false
                        )
                    } else {
                        region?.handle = regionHandle
                    }
                    return Emission(
                        positionChanged: true, regionChanged: true
                    )
                }
                return Emission(
                    positionChanged: true, regionChanged: false
                )
            case .enterSimulator, .teleportLocal:
                position = next
                return Emission(
                    positionChanged: true, regionChanged: false
                )
            }
        }

        /// On-demand reader value with Android fallback.
        public func positionOrDefault(
            zDefault: Float = AgentPositionPolicy.defaultZMetres
        ) -> Vec3 {
            position ?? Vec3(128, 128, zDefault)
        }
    }
}
