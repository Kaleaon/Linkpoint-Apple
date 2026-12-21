import Foundation
import Observation
#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Mirror cycle 180 — Android PR #23 ("Add on-device local region
/// simulator", merge b9b7629c, parents e70ddb41 + 1b814082):
/// the on-device local region simulator's rules, translated to
/// the iOS shell's own surface.
///
/// Android's shape (core/.../sim/LocalGridServer.kt, 655 lines,
/// + app/.../LocalGridService.kt foreground service + the
/// Settings "Your Local Region" panel): a deliberately small,
/// single-region OpenSimulator-compatible runtime — XML-RPC
/// login, seed capabilities, a small inventory tree, one UDP
/// region, prim/avatar updates and nearby chat. Scripts,
/// physics, uploads and crossings are NOT implemented.
///
/// iOS parameters: touch input, single-window phone/tablet,
/// safe areas/notch, strict lifecycle. There is no Android
/// foreground service on iOS — hosting runs while the app is
/// in the foreground and stops when it backgrounds (a
/// background task keeps nothing listening; iOS kills it).
/// This chunk lands the shell surface that is real today:
///
/// - the `local` grid preset (always offered, like Android's
///   PR #23 `Grid.ALL` change) + the legacy `mock` key
///   migrating to it — so this shell can log into a region
///   hosted by another Linkpoint on the same LAN, through the
///   existing login path, with the invite code as password;
/// - the simulator's deterministic rules as pure Swift
///   (names, UUID derivation, inventory skeleton, scene
///   objects, movement, grid-info, LAN gating) with test
///   vectors pinned against Android's Kotlin values;
/// - the Settings "Your Local Region" panel + persisted
///   settings + Keychain invite code.
///
/// NOT in this chunk: the embedded HTTP/UDP server engine
/// itself (the Swift `Network`-framework listener that would
/// answer /login, /seed, /eq, /inv and the UDP circuit).
/// The panel's Run toggle is disabled until that engine
/// lands (BF-180-2) — this shell never claims to host a
/// region it is not listening on. The renderer remainder
/// (terrain LayerData decode of the flat 24 m plane, the 4
/// starter prims through the Metal world view) rides the
/// same next chunk; see docs/PR23-LOCAL-REGION-IOS.md.
///
/// No base-seed touch (U-67 in flight; Session 2 flag
/// blocks base-seed ops). The shared-core home for the
/// server is linkpoint-base commonMain (BF-180-1) — Android
/// put it in its own core module, not in base, so the other
/// shells cannot reuse it yet.
enum LocalRegion {
    // MARK: - Grid preset (Android Login.kt: Grid.LOCAL)

    /// The grid key Android PR #23 added (`Grid.LOCAL`).
    static let gridKey = "local"
    /// The retired development key (`Grid.MOCK`, DEBUG-only on
    /// Android before PR #23, `Grid.LEGACY_MOCK_KEY` after).
    /// Stored values still carrying it migrate to `gridKey`.
    static let legacyMockKey = "mock"
    /// The label Android shows on the login screen.
    static let gridLabel = "On-device Local Region"

    /// The login URL for a region hosted on this device.
    /// Android: `Grid.LOCAL.loginUrl`, built from
    /// `LocalGridServer.DEFAULT_HTTP_PORT`.
    static let localLoginURL = "http://127.0.0.1:19000/login"

    // MARK: - Server constants (LocalGridServer companion)

    /// HTTP port the simulator listens on (Android
    /// `DEFAULT_HTTP_PORT`). The login URL, seed caps and
    /// event queue all hang off this port.
    static let defaultHTTPPort = 19000
    /// UDP port the region circuit runs on (Android
    /// `DEFAULT_UDP_PORT`).
    static let defaultUDPPort = 19001
    /// The region's display name (Android `REGION_NAME`).
    static let regionName = "Linkpoint Local"
    /// The grid nickname in /get_grid_info (Android
    /// `linkpointlocal`).
    static let gridNick = "linkpointlocal"
    /// Region coordinates in region units (Android `REGION_X`
    /// / `REGION_Y`); the login reply reports them ×256.
    static let regionX = 1000
    static let regionY = 1000
    /// The flat terrain height in metres (Android
    /// `TERRAIN_HEIGHT`); every patch is this height.
    static let terrainHeight: Float = 24
    /// The water level in metres (Android `WATER_HEIGHT`).
    static let waterHeight: Float = 20
    /// Region id, deterministic (Android `REGION_ID` =
    /// nameUUIDFromBytes("linkpoint-local-region")).
    static let regionID = nameUUID(from: "linkpoint-local-region")
    /// Event-queue long-poll hold (Android
    /// `EVENT_QUEUE_POLL_MS`); the queue answers empty
    /// events — no events are produced yet.
    static let eventQueuePollMilliseconds = 8_000
    /// HTTP guard rails (Android `MAX_HEADER_BYTES` /
    /// `MAX_BODY_BYTES`).
    static let maxHeaderBytes = 16 * 1024
    static let maxBodyBytes = 1 * 1024 * 1024

    /// The login URL for a region hosted at `host`.
    static func loginURL(host: String, httpPort: Int = defaultHTTPPort) -> String {
        "http://\(host):\(httpPort)/login"
    }

    /// The /get_grid_info body (Android `route()` GET
    /// branch), byte-identical in shape: gridnick, gridname,
    /// login, and empty welcome/economy/help/register, with an
    /// optional `<destination_guide>` directory URL when configured.
    static func gridInfoXML(
        host: String,
        httpPort: Int = defaultHTTPPort,
        destinationGuideURL: String? = nil
    ) -> String {
        let trimmedDest = destinationGuideURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let destElement: String
        if trimmedDest.isEmpty {
            destElement = ""
        } else {
            let escaped = trimmedDest
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            destElement = "<destination_guide>\(escaped)</destination_guide>"
        }
        return "<?xml version=\"1.0\"?><gridinfo><gridnick>\(gridNick)</gridnick><gridname>\(regionName)</gridname><login>\(loginURL(host: host, httpPort: httpPort))</login><welcome></welcome><economy></economy><help></help><register></register>\(destElement)</gridinfo>"
    }

    /// Derives `<scheme>://<host>[:port]/get_grid_info` from an OpenSim/custom grid
    /// login URL so the Destination Guide can probe optional grid metadata.
    static func gridInfoURL(fromLoginURL loginURL: String) -> URL? {
        let trimmed = loginURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return nil
        }
        components.path = "/get_grid_info"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Extracts an optional destination directory URL from a `/get_grid_info` XML
    /// document. Rejects DTD/XXE declarations and malformed XML defensively,
    /// returning `nil` when absent or invalid (`XmlSupportPolicy.gridInfoFallsBackToNil`).
    static func extractDestinationGuideURL(fromGridInfoXML xml: String) -> String? {
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.contains("<!doctype") || lower.contains("<!entity") {
            return nil
        }
        guard let data = trimmed.data(using: .utf8) else { return nil }
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        let delegate = GridInfoDestinationXMLDelegate()
        parser.delegate = delegate
        guard parser.parse(), delegate.sawGridInfoRoot else { return nil }
        return delegate.extractedURL
    }

    // MARK: - Names (LocalGridServer.normalizeName)

    /// A login name, cleaned the way the server cleans it:
    /// trimmed, stripped of anything outside
    /// `[A-Za-z0-9' -]`, trimmed again, capped at 31
    /// characters; blank falls back (Android: "Resident"
    /// for first, "Visitor" for last).
    static func normalizeName(_ input: String?, fallback: String) -> String {
        let stripped = (input ?? "")
            .trimmingCharacters(in: .whitespaces)
            .unicodeScalars
            .filter { scalar in
                scalar.value == 0x27 || scalar.value == 0x20 || scalar.value == 0x2D
                    || (scalar.value >= 0x30 && scalar.value <= 0x39)
                    || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                    || (scalar.value >= 0x61 && scalar.value <= 0x7A)
            }
            .map { Character($0) }
        // Android order: trim, strip, trim, take(31).
        let taken = String(stripped).trimmingCharacters(in: .whitespaces).prefix(31)
        let result = String(taken)
        return result.isEmpty ? fallback : result
    }

    // MARK: - Deterministic UUIDs (UUID.nameUUIDFromBytes)

    /// Java's `UUID.nameUUIDFromBytes`: MD5 of the UTF-8
    /// bytes, with the version (3) and variant bits set.
    /// The values below are pinned against Android's Kotlin
    /// (see LocalRegionTests): the same resident name yields
    /// the same agent id on every host, so a resident's
    /// identity survives a restart and matches across shells.
    static func nameUUID(from string: String) -> UUID {
        var digest = md5(Array(string.utf8))
        digest[6] = (digest[6] & 0x0F) | 0x30
        digest[8] = (digest[8] & 0x3F) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3],
                           digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11],
                           digest[12], digest[13], digest[14], digest[15]))
    }

    /// The agent id for a resident (Android `Account.id` =
    /// nameUUIDFromBytes("linkpoint-local:<first> <last>"),
    /// lowercased key).
    static func agentID(first: String, last: String) -> UUID {
        nameUUID(from: "linkpoint-local:\(first.lowercased()) \(last.lowercased())")
    }

    /// The inventory root for a resident (Android
    /// `Account.root` = nameUUIDFromBytes
    /// ("linkpoint-inventory:<first> <last>")).
    static func inventoryRootID(first: String, last: String) -> UUID {
        nameUUID(from: "linkpoint-inventory:\(first.lowercased()) \(last.lowercased())")
    }

    /// A child folder id (Android `childId(root, name)` =
    /// nameUUIDFromBytes("<root>:<name>")). Kotlin's
    /// `"$root:$name"` renders the UUID via Java's
    /// `toString()` — LOWERCASE hex — while Swift's
    /// `uuidString` is UPPERCASE, so the root is lowercased
    /// here; feeding the uppercase string hashes a
    /// different name and the folder ids diverge (run 146).
    static func childFolderID(root: UUID, name: String) -> UUID {
        nameUUID(from: "\(root.uuidString.lowercased()):\(name)")
    }

    /// The avatar's region-local id (Android `avatarUpdate`:
    /// `40 + (account.id.leastSignificantBits & 0x7FFF)`).
    static func avatarLocalID(agentID: UUID) -> Int {
        let lsb = UInt64(agentID.uuid.15)
            | (UInt64(agentID.uuid.14) << 8)
            | (UInt64(agentID.uuid.13) << 16)
            | (UInt64(agentID.uuid.12) << 24)
            | (UInt64(agentID.uuid.11) << 32)
            | (UInt64(agentID.uuid.10) << 40)
            | (UInt64(agentID.uuid.9) << 48)
            | (UInt64(agentID.uuid.8) << 56)
        return 40 + Int(lsb & 0x7FFF)
    }

    // MARK: - Inventory skeleton (LocalGridServer.inventorySkeleton)

    /// One folder in the login reply's inventory skeleton.
    struct InventoryFolder: Equatable {
        let id: UUID
        let parentID: UUID
        let name: String
        /// Android folder `type_default`: 8 = root, 6 =
        /// object, 7 = notecard, 0 = texture.
        let type: Int
    }

    /// The four folders every local resident starts with
    /// (Android `inventorySkeleton`): "My Inventory" (type
    /// 8) with Objects (6), Notecards (7) and Textures (0).
    static func inventorySkeleton(root: UUID) -> [InventoryFolder] {
        [
            InventoryFolder(id: root, parentID: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)), name: "My Inventory", type: 8),
            InventoryFolder(id: childFolderID(root: root, name: "Objects"), parentID: root, name: "Objects", type: 6),
            InventoryFolder(id: childFolderID(root: root, name: "Notecards"), parentID: root, name: "Notecards", type: 7),
            InventoryFolder(id: childFolderID(root: root, name: "Textures"), parentID: root, name: "Textures", type: 0),
        ]
    }

    /// One starter item (Android `inventoryItem`): the item
    /// id is nameUUIDFromBytes("<folderId>:<name>") and the
    /// asset id is nameUUIDFromBytes("<itemId>:asset").
    struct StarterItem: Equatable {
        let itemID: UUID
        let folderID: UUID
        let name: String
        let type: Int
        let assetID: UUID
    }

    /// The three starter items (Android `inventory()`):
    /// "Starter cube" (6) in Objects, "Welcome" (7) in
    /// Notecards, "Local texture" (0) in Textures.
    static func starterItems(root: UUID) -> [StarterItem] {
        [
            ("Objects", "Starter cube", 6),
            ("Notecards", "Welcome", 7),
            ("Textures", "Local texture", 0),
        ].map { folderName, itemName, type in
            let folderID = childFolderID(root: root, name: folderName)
            // Same lowercase rule as childFolderID: Java's
            // `toString()` is lowercase, Swift's `uuidString`
            // is uppercase (run 146).
            let itemID = nameUUID(from: "\(folderID.uuidString.lowercased()):\(itemName)")
            return StarterItem(
                itemID: itemID, folderID: folderID, name: itemName, type: type,
                assetID: nameUUID(from: "\(itemID.uuidString.lowercased()):asset")
            )
        }
    }

    // MARK: - Scene objects (LocalGridServer.SCENE_OBJECTS)

    /// One starter prim (Android `SceneObject`): local id,
    /// centre and size. All four sit on the flat terrain
    /// around 128, 128.
    struct SceneObject: Equatable {
        let localID: Int
        let x: Float
        let y: Float
        let z: Float
        let sizeX: Float
        let sizeY: Float
        let sizeZ: Float
        let clickAction: UInt8

        init(
            localID: Int,
            x: Float,
            y: Float,
            z: Float,
            sizeX: Float,
            sizeY: Float,
            sizeZ: Float,
            clickAction: UInt8 = 0
        ) {
            self.localID = localID
            self.x = x
            self.y = y
            self.z = z
            self.sizeX = sizeX
            self.sizeY = sizeY
            self.sizeZ = sizeZ
            self.clickAction = clickAction
        }
    }

    static let sceneObjects: [SceneObject] = [
        SceneObject(localID: 1, x: 128, y: 128, z: terrainHeight + 1, sizeX: 2, sizeY: 2, sizeZ: 2),
        SceneObject(localID: 2, x: 134, y: 128, z: terrainHeight + 1.5, sizeX: 2, sizeY: 2, sizeZ: 3),
        SceneObject(localID: 3, x: 122, y: 128, z: terrainHeight + 1, sizeX: 3, sizeY: 3, sizeZ: 2),
        SceneObject(localID: 4, x: 128, y: 134, z: terrainHeight + 1, sizeX: 3, sizeY: 3, sizeZ: 2),
    ]

    // MARK: - Movement (LocalGridServer.movePeer)

    /// Control bits (Android `AgentUpdate` handling):
    /// 0x1 +X, 0x2 −X, 0x4 +Y, 0x8 −Y, 0x400 run.
    static let controlForward: UInt32 = 0x1
    static let controlBack: UInt32 = 0x2
    static let controlLeft: UInt32 = 0x4
    static let controlRight: UInt32 = 0x8
    static let controlRun: UInt32 = 0x400

    /// One movement step: 1 m running, 0.35 m walking.
    static func movementStep(controls: UInt32) -> Float {
        (controls & controlRun) != 0 ? 1 : 0.35
    }

    /// Apply one AgentUpdate's controls to a position
    /// (Android `movePeer`): step along X/Y, clamp to
    /// 1...255, and pin Z to terrain + 1 — the region is
    /// flat, so there is no height to walk up.
    static func applyMovement(x: Float, y: Float, controls: UInt32) -> (x: Float, y: Float, z: Float) {
        let step = movementStep(controls: controls)
        var nextX = x
        var nextY = y
        if (controls & controlForward) != 0 { nextX += step }
        if (controls & controlBack) != 0 { nextX -= step }
        if (controls & controlLeft) != 0 { nextY += step }
        if (controls & controlRight) != 0 { nextY -= step }
        return (x: min(max(nextX, 1), 255), y: min(max(nextY, 1), 255), z: terrainHeight + 1)
    }

    // MARK: - Grounded terrain sampler & session (`LocalWorldGroundedTerrainPolicy`)

    /// Deterministic seeded fractional Brownian motion (fBm) height sampler
    /// for offline local-world grounded locomotion. Pure value type; identical
    /// seeds always produce identical heights.
    struct TerrainSampler: Equatable {
        let seed: UInt64
        let baseHeight: Double
        let amplitude: Double
        let octaves: Int

        init(
            seed: UInt64 = 0x4C50_574F_524C_4401,
            baseHeight: Double = Double(LocalRegion.terrainHeight),
            amplitude: Double = 6.0,
            octaves: Int = 4
        ) {
            self.seed = seed
            self.baseHeight = baseHeight
            self.amplitude = amplitude
            self.octaves = max(octaves, 1)
        }

        func heightAt(x: Double, y: Double) -> Double {
            guard x.isFinite, y.isFinite else { return baseHeight }
            var total = 0.0
            var freq = 0.02
            var amp = 1.0
            var norm = 0.0
            for octave in 0 ..< octaves {
                total += valueNoise(x: x * freq, y: y * freq, octave: UInt64(octave)) * amp
                norm += amp
                freq *= 2.0
                amp *= 0.5
            }
            let normalized = norm > 0 ? (total / norm) : 0
            return baseHeight + (normalized * 2.0 - 1.0) * amplitude
        }

        func heightAt(direction: LocalWorldGroundedTerrainPolicy.Vec3) -> Double {
            let unit = direction.normalized(fallback: .up)
            return heightAt(x: unit.x * 256.0 + unit.z * 64.0, y: unit.y * 256.0 - unit.z * 64.0)
        }

        private func valueNoise(x: Double, y: Double, octave: UInt64) -> Double {
            let xi = Int64(floor(x))
            let yi = Int64(floor(y))
            let fx = x - floor(x)
            let fy = y - floor(y)
            let ux = fx * fx * (3.0 - 2.0 * fx)
            let uy = fy * fy * (3.0 - 2.0 * fy)
            let n00 = hashUnit(xi, yi, octave)
            let n10 = hashUnit(xi &+ 1, yi, octave)
            let n01 = hashUnit(xi, yi &+ 1, octave)
            let n11 = hashUnit(xi &+ 1, yi &+ 1, octave)
            let nx0 = n00 + (n10 - n00) * ux
            let nx1 = n01 + (n11 - n01) * ux
            return nx0 + (nx1 - nx0) * uy
        }

        private func hashUnit(_ x: Int64, _ y: Int64, _ octave: UInt64) -> Double {
            var h = seed ^ (octave &* 0x9E37_79B9_7F4A_7C15)
            h ^= UInt64(bitPattern: x) &* 0xBF58_476D_1CE4_E5B9
            h ^= UInt64(bitPattern: y) &* 0x94D0_49BB_1331_11EB
            h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
            h = (h ^ (h >> 27)) &* 0x94D0_49BB_1331_11EB
            h ^= h >> 31
            return Double(h & 0x001F_FFFF_FFFF_FFFF) / Double(0x001F_FFFF_FFFF_FFFF)
        }
    }

    /// Offline local-world session driving grounded slope-snap, jump, fly, and
    /// scene-active tick gating through `LocalWorldGroundedTerrainPolicy`.
    struct GroundedSession: Equatable {
        let planetRadius: Double
        let terrainSampler: TerrainSampler
        private(set) var state: LocalWorldGroundedTerrainPolicy.State
        var isSceneActive: Bool

        init(
            planetRadius: Double = 512.0,
            terrainSampler: TerrainSampler = TerrainSampler(),
            initialDirection: LocalWorldGroundedTerrainPolicy.Vec3 = .up,
            isSceneActive: Bool = true
        ) {
            self.planetRadius = planetRadius
            self.terrainSampler = terrainSampler
            let dir = initialDirection.normalized(fallback: .up)
            let groundR = planetRadius + terrainSampler.heightAt(direction: dir)
            self.state = LocalWorldGroundedTerrainPolicy.State(
                position: dir * groundR,
                radialVelocity: 0,
                grounded: true
            )
            self.isSceneActive = isSceneActive
        }

        /// Resolves a supported ProMotion/standard tick rate from
        /// `LocalWorldGroundedTerrainPolicy.supportedTickRatesHz`.
        static func preferredTickRateHz(requestedHz: Int) -> Int {
            let rates = LocalWorldGroundedTerrainPolicy.supportedTickRatesHz
            return rates.contains(requestedHz) ? requestedHz : (rates.first ?? 60)
        }

        /// Horizontal movement speed in m/s for walking vs. flying.
        static func movementSpeed(fly: Bool) -> Double {
            fly ? LocalWorldGroundedTerrainPolicy.flySpeed
                : LocalWorldGroundedTerrainPolicy.walkSpeed
        }

        /// Vertical lift/jump impulse speed in m/s.
        static func verticalImpulseSpeed(fly: Bool, jump: Bool) -> Double {
            guard jump else { return 0 }
            if fly {
                return LocalWorldGroundedTerrainPolicy.flySpeed
                    * LocalWorldGroundedTerrainPolicy.flyLiftFactor
            }
            return LocalWorldGroundedTerrainPolicy.jumpSpeed
        }

        @discardableResult
        mutating func tick(
            tangentMove: LocalWorldGroundedTerrainPolicy.Vec3,
            jump: Bool = false,
            fly: Bool = false,
            dtSeconds: Double
        ) -> LocalWorldGroundedTerrainPolicy.State {
            guard LocalWorldGroundedTerrainPolicy.sceneTickAllowed(
                isSceneActive: isSceneActive
            ) else {
                return state
            }
            guard dtSeconds.isFinite, dtSeconds > 0, tangentMove.isFinite else {
                return state
            }
            let clampedDt = min(dtSeconds, LocalWorldGroundedTerrainPolicy.maxTickSeconds)
            let groundedBeforeMove = LocalWorldGroundedTerrainPolicy.wasGrounded(
                previousGrounded: state.grounded,
                fly: fly
            )
            let movedPosition = state.position + (tangentMove * clampedDt)
            state = LocalWorldGroundedTerrainPolicy.radialStep(
                positionAfterTangentMove: movedPosition,
                previousGrounded: groundedBeforeMove,
                previousRadialVelocity: state.radialVelocity,
                jump: jump,
                fly: fly,
                dtSeconds: clampedDt,
                planetRadius: planetRadius,
                heightAt: { terrainSampler.heightAt(direction: $0) }
            )
            return state
        }
    }

    // MARK: - LAN gating (LocalGridService.isPrivateLanAddress)

    /// Whether a dotted-quad address is a private LAN
    /// address (10/8, 172.16/12, 192.168/16). LAN sharing
    /// only ever advertises one of these — never a public
    /// address, never an internet host.
    static func isPrivateLanAddress(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        return octets[0] == 10
            || (octets[0] == 172 && (16 ... 31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }

    // MARK: - MD5 (RFC 1321, pure Swift)

    /// MD5, written here instead of CryptoKit so this
    /// pure-Swift module compiles on every target the
    /// LinkpointCore SPM package builds for (CryptoKit is
    /// not importable under `swift test` on Linux).
    /// Verified against hashlib vectors in
    /// LocalRegionTests (empty → d41d8cd9…, "abc" →
    /// 90015098…).
    static func md5(_ message: [UInt8]) -> [UInt8] {
        // Per-round shift amounts.
        let shifts: [UInt32] = [
            7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
            5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
            4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
            6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
        ]
        // K[i] = floor(abs(sin(i + 1)) * 2^32).
        let table: [UInt32] = [
            0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
            0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
            0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
            0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
            0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
            0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
            0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
            0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
        ]
        var a0: UInt32 = 0x67452301
        var b0: UInt32 = 0xefcdab89
        var c0: UInt32 = 0x98badcfe
        var d0: UInt32 = 0x10325476

        var padded = message
        let bitLength = UInt64(message.count) * 8
        padded.append(0x80)
        while padded.count % 64 != 56 { padded.append(0) }
        for shift in 0 ..< 8 {
            padded.append(UInt8((bitLength >> (shift * 8)) & 0xFF))
        }

        for chunkStart in stride(from: 0, to: padded.count, by: 64) {
            var words = [UInt32](repeating: 0, count: 16)
            for i in 0 ..< 16 {
                let base = chunkStart + i * 4
                words[i] = UInt32(padded[base])
                    | (UInt32(padded[base + 1]) << 8)
                    | (UInt32(padded[base + 2]) << 16)
                    | (UInt32(padded[base + 3]) << 24)
            }
            var a = a0, b = b0, c = c0, d = d0
            for i in 0 ..< 64 {
                var f: UInt32
                var g: Int
                switch i / 16 {
                case 0:
                    f = (b & c) | (~b & d); g = i
                case 1:
                    f = (d & b) | (~d & c); g = (5 * i + 1) % 16
                case 2:
                    f = b ^ c ^ d; g = (3 * i + 5) % 16
                default:
                    f = c ^ (b | ~d); g = (7 * i) % 16
                }
                let temp = d
                d = c
                c = b
                let rotated = (a &+ f &+ table[i] &+ words[g])
                let shift = shifts[i]
                b = b &+ ((rotated << shift) | (rotated >> (32 - shift)))
                a = temp
            }
            a0 = a0 &+ a
            b0 = b0 &+ b
            c0 = c0 &+ c
            d0 = d0 &+ d
        }

        var digest = [UInt8]()
        for word in [a0, b0, c0, d0] {
            digest.append(UInt8(word & 0xFF))
            digest.append(UInt8((word >> 8) & 0xFF))
            digest.append(UInt8((word >> 16) & 0xFF))
            digest.append(UInt8((word >> 24) & 0xFF))
        }
        return digest
    }
}

// MARK: - Hosting state (Android LocalGridStatus / LocalGridService)

/// The hosting state, mirroring Android's `LocalGridStatus`
/// sealed interface: Stopped / Starting / Hosting(loginUrl,
/// shareable, inviteCode) / Failed(message).
enum LocalRegionStatus: Equatable {
    case stopped
    case starting
    case hosting(loginURL: String, shareable: Bool, inviteCode: String?)
    case failed(message: String)

    var isHosting: Bool {
        if case .hosting = self { return true }
        return false
    }

    var activeLoginURL: String? {
        if case .hosting(let loginURL, _, _) = self { return loginURL }
        return nil
    }

    var activeInviteCode: String? {
        if case .hosting(_, true, let inviteCode) = self { return inviteCode }
        return nil
    }
}

/// Localized local-region start-failure copy mirroring
/// Android 11bfb72d (login_local_region_* x11), adapted to
/// the dotted catalog convention as
/// shell.login.local_region_*. Live iOS surfaces: the
/// defer-until-foreground login/reconnect failures in
/// SessionBridge (previously hardcoded English) and the
/// ensure-ready start timeout below (Android's 10 s
/// LOCAL_GRID_START_TIMEOUT_MS; iOS previously awaited a
/// hung engine forever). The Android foreground-service
/// failure has no iOS equivalent and stays queued.
/// Android b6db794e turned the timeout copy into CLDR
/// plurals x11; the catalog entry carries those variations
/// verbatim and `startTimeoutMessage` resolves the plural
/// category for the locale captured by `localized(in:)`
/// (English labels keep the singular/plural pair inline).
public struct LocalRegionStartFailureLabels: Equatable, Sendable {
    public var backgroundStart: String
    /// Template containing one %lld for the timeout seconds.
    public var startTimeout: String
    /// Locale captured by `localized(in:)` for plural
    /// resolution; nil for hand-built/English labels.
    public var localeIdentifier: String? = nil

    public static let english = LocalRegionStartFailureLabels(
        backgroundStart:
            "Local Region cannot start while Linkpoint is in "
            + "the background. Return to the app to resume.",
        startTimeout:
            "Local region simulator did not start within "
            + "%lld seconds."
    )

    /// Resolve every label in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> LocalRegionStartFailureLabels {
        LocalRegionStartFailureLabels(
            backgroundStart: L10n.Shell.Login
                .localRegionBackgroundStart.localized(in: locale),
            startTimeout: L10n.Shell.Login
                .localRegionStartTimeout.localized(in: locale),
            localeIdentifier: locale.identifier
        )
    }

    public func backgroundStartMessage() -> String {
        Self.plain(
            backgroundStart,
            fallback: Self.english.backgroundStart
        )
    }

    /// Negative seconds clamp to zero rather than rendering
    /// a negative wait (Android interpolates raw).
    public func startTimeoutMessage(seconds: Int) -> String {
        let clamped = max(seconds, 0)
        if let localeIdentifier {
            let resolved = AppLocalization.plural(
                L10n.Shell.Login.localRegionStartTimeout.rawValue,
                count: clamped,
                locale: Locale(identifier: localeIdentifier)
            )
            let trimmed = resolved.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !trimmed.isEmpty,
               trimmed
                   != L10n.Shell.Login.localRegionStartTimeout
                       .rawValue {
                return resolved
            }
        }
        var template = Self.plain(
            startTimeout,
            fallback: Self.english.startTimeout
        )
        if clamped == 1,
           template == Self.english.startTimeout {
            template = template.replacingOccurrences(
                of: "seconds.",
                with: "second."
            )
        }
        let value = String(clamped)
        for token in ["%1$lld", "%lld", "{seconds}", "%1$d"] {
            if let range = template.range(of: token) {
                return template.replacingCharacters(
                    in: range,
                    with: value
                )
            }
        }
        return template
    }

    /// Blank or raw-key catalog values degrade to English.
    private static func plain(
        _ value: String,
        fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.login.local_region_")
            || trimmed.hasPrefix("login_local_region_")
        {
            return fallback
        }
        return value
    }
}

/// Process-wide ephemeral invite-code fallback used when Keychain access
/// fails (for example `errSecMissingEntitlement` / `-34018` on unsigned
/// simulator builds) so the UI, local server, and visitors observe one
/// stable 8-digit code for the lifetime of the process.
private final class EphemeralInviteCodeCache: @unchecked Sendable {
    static let shared = EphemeralInviteCodeCache()
    private let lock = NSLock()
    private var cachedCode: String?

    func getOrCreate(_ generator: () -> String) -> String {
        lock.withLock {
            if let existing = cachedCode, !existing.isEmpty {
                return existing
            }
            let fresh = generator()
            cachedCode = fresh
            return fresh
        }
    }

    func resetForTesting() {
        lock.withLock {
            cachedCode = nil
        }
    }
}

/// The persisted hosting settings (Android `Prefs`
/// `localGridEnabled` / `localGridShareable` /
/// `localGridAccessCode`): UserDefaults for the two
/// switches, Keychain for the invite code — the code is a
/// shared secret, so it never sits beside the preferences.
struct LocalRegionSettings {
    static let enabledKey = "linkpoint.localRegionEnabled"
    static let shareableKey = "linkpoint.localRegionShareable"
    private static let inviteService = "linkpoint.local-region-invite-code"
    private static let inviteAccount = "invite"

    private let defaults: UserDefaults
    private let keychain: KeychainStore

    init(defaults: UserDefaults = .standard, keychain: KeychainStore = .shared) {
        self.defaults = defaults
        self.keychain = keychain
    }

    var enabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var shareable: Bool {
        get { defaults.bool(forKey: Self.shareableKey) }
        set { defaults.set(newValue, forKey: Self.shareableKey) }
    }

    /// The 8-digit LAN invite code (Android
    /// `Prefs.localGridAccessCode`): generated once with the
    /// system RNG, zero-padded, then kept in the Keychain.
    /// Visitors enter it as the login password; anyone who
    /// knows it can choose a resident name.
    ///
    /// When Keychain access fails (e.g. `-34018` on unsigned
    /// iOS Simulator builds), falls back to a stable in-memory
    /// ephemeral code for the lifetime of the process.
    var inviteCode: String {
        switch keychain.readResult(service: Self.inviteService, account: Self.inviteAccount) {
        case .found(let existing) where !existing.isEmpty:
            return existing
        case .found, .notFound:
            let fresh = Self.generateInviteCode()
            let writeStatus = keychain.write(fresh, service: Self.inviteService, account: Self.inviteAccount)
            if writeStatus == 0 {
                return fresh
            }
            return EphemeralInviteCodeCache.shared.getOrCreate { fresh }
        case .failure:
            return EphemeralInviteCodeCache.shared.getOrCreate { Self.generateInviteCode() }
        }
    }

    /// An 8-digit zero-padded code from the caller's RNG
    /// (Android: `SecureRandom().nextInt(100_000_000)`).
    static func generateInviteCode<RNG: RandomNumberGenerator>(using generator: inout RNG) -> String {
        let value = Int.random(in: 0 ..< 100_000_000, using: &generator)
        return String(format: "%08d", value)
    }

    static func generateInviteCode() -> String {
        var generator = SystemRandomNumberGenerator()
        return generateInviteCode(using: &generator)
    }

    static func resetEphemeralInviteCodeCacheForTesting() {
        EphemeralInviteCodeCache.shared.resetForTesting()
    }
}

/// Shared app-owned `@Observable` runtime managing the embedded HTTP + UDP
/// local region server (`LocalRegionHostEngine`), active hosting status,
/// ephemeral runtime active secret (never persisted or logged), and Apple
/// scene-lifecycle teardown.
@MainActor
@Observable
final class LocalRegionRuntime {
    private(set) var status: LocalRegionStatus = .stopped
    private(set) var boundHTTPPort: Int?
    private(set) var boundUDPPort: Int?
    private(set) var isSceneActive: Bool = true
    var settings: LocalRegionSettings

    var sceneTickAllowed: Bool {
        LocalWorldGroundedTerrainPolicy.sceneTickAllowed(isSceneActive: isSceneActive)
    }

    private let engineFactory: () -> LocalRegionHostEngine
    private let requestedHTTPPort: UInt16
    private let requestedUDPPort: UInt16
    private let eventQueuePollMilliseconds: Int
    private var activeEngine: LocalRegionHostEngine?
    private var activeSecret: String?
    private var activeShareable: Bool?
    private var startGeneration: UInt64 = 0
    private var inFlightStartTask: Task<LocalRegionStatus, Never>?
    private var inFlightShareable: Bool?

    var isHostingSupported: Bool {
        activeEngine?.isSupported ?? engineFactory().isSupported
    }

    /// The default device-only login URL (`http://127.0.0.1:19000/login`).
    var pendingLoginURL: String { LocalRegion.localLoginURL }

    init(
        settings: LocalRegionSettings = LocalRegionSettings(),
        httpPort: UInt16 = UInt16(LocalRegion.defaultHTTPPort),
        udpPort: UInt16 = UInt16(LocalRegion.defaultUDPPort),
        eventQueuePollMilliseconds: Int = LocalRegion.eventQueuePollMilliseconds,
        engineFactory: @escaping () -> LocalRegionHostEngine = { LocalRegionHostEngineFactory.makeDefault() }
    ) {
        self.settings = settings
        self.requestedHTTPPort = httpPort
        self.requestedUDPPort = udpPort
        self.eventQueuePollMilliseconds = eventQueuePollMilliseconds
        self.engineFactory = engineFactory
    }

    /// Returns the live runtime active secret only while actively `.hosting`.
    /// Never persisted to disk, Keychain, or logs.
    func currentActiveSecret() -> String? {
        guard status.isHosting else { return nil }
        return activeSecret
    }

    /// Starts the embedded HTTP + UDP local region server (or coalesces with
    /// an in-flight start for the same `shareable` mode).
    @discardableResult
    func start(shareable: Bool? = nil) async -> LocalRegionStatus {
        await beginStart(shareable: shareable).value
    }

    /// Synchronous start/coalesce: status is `.starting`
    /// (or the in-flight task is returned) before any
    /// suspension, so ensure-ready can poll status without
    /// mistaking a stale `.failed` for this attempt.
    private func beginStart(
        shareable: Bool?
    ) -> Task<LocalRegionStatus, Never> {
        let targetShareable = shareable ?? settings.shareable

        if case .hosting = status, activeShareable == targetShareable {
            let current = status
            return Task { @MainActor in current }
        }

        if let existingTask = inFlightStartTask, inFlightShareable == targetShareable {
            return existingTask
        }

        stop()

        startGeneration &+= 1
        let generation = startGeneration
        inFlightShareable = targetShareable
        status = .starting

        let task = Task<LocalRegionStatus, Never> { @MainActor [weak self] in
            guard let self else { return .stopped }
            let engine = self.engineFactory()
            guard engine.isSupported else {
                guard self.startGeneration == generation else { return self.status }
                self.inFlightStartTask = nil
                self.inFlightShareable = nil
                self.status = .failed(message: LocalRegionServerError.unsupportedPlatform.localizedDescription)
                return self.status
            }

            let secret = Self.generateActiveSecret()
            let inviteCode = targetShareable ? self.settings.inviteCode : nil

            do {
                let handle = try await engine.start(
                    shareable: targetShareable,
                    httpPort: self.requestedHTTPPort,
                    udpPort: self.requestedUDPPort,
                    activeSecret: secret,
                    inviteCode: inviteCode,
                    eventQueuePollMilliseconds: self.eventQueuePollMilliseconds,
                    onUnexpectedStop: { [weak self] detail in
                        Task { @MainActor [weak self] in
                            guard let self, self.startGeneration == generation else { return }
                            self.activeEngine = nil
                            self.activeSecret = nil
                            self.activeShareable = nil
                            self.boundHTTPPort = nil
                            self.boundUDPPort = nil
                            self.status = .failed(message: detail)
                        }
                    }
                )
                guard self.startGeneration == generation else {
                    engine.stop()
                    return self.status
                }
                self.activeEngine = engine
                self.activeSecret = secret
                self.activeShareable = handle.shareable
                self.boundHTTPPort = handle.httpPort
                self.boundUDPPort = handle.udpPort
                self.inFlightStartTask = nil
                self.inFlightShareable = nil
                self.status = .hosting(
                    loginURL: handle.loginURL,
                    shareable: handle.shareable,
                    inviteCode: handle.inviteCode
                )
                return self.status
            } catch {
                engine.stop()
                guard self.startGeneration == generation else { return self.status }
                self.activeEngine = nil
                self.activeSecret = nil
                self.activeShareable = nil
                self.boundHTTPPort = nil
                self.boundUDPPort = nil
                self.inFlightStartTask = nil
                self.inFlightShareable = nil
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.status = .failed(message: message)
                return self.status
            }
        }

        inFlightStartTask = task
        return task
    }

    /// Ensures the local region server is hosting for an auto-started local
    /// login. Coalesces with an in-flight start if already `.starting`, or
    /// starts in the persisted `settings.shareable` mode if `.stopped`/`.failed`.
    /// A start that neither hosts nor fails within
    /// `timeoutSeconds` (Android's 10 s) returns the localized
    /// timeout failure instead of hanging the login; the
    /// underlying start is left running and may still flip
    /// status to `.hosting` for the next attempt, matching
    /// Android's status-flow timeout.
    @discardableResult
    func ensureReadyForLocalLogin(
        shareable: Bool? = nil,
        labels: LocalRegionStartFailureLabels = .english,
        timeoutSeconds: Double = 10
    ) async -> LocalRegionStatus {
        if case .hosting = status {
            return status
        }
        if inFlightStartTask == nil {
            _ = beginStart(shareable: shareable)
        }
        let waitSeconds = max(timeoutSeconds, 0)
        let deadline = ContinuousClock.now + .seconds(waitSeconds)
        while ContinuousClock.now < deadline {
            if status.isHosting {
                return status
            }
            if case .failed = status {
                return status
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        if status.isHosting {
            return status
        }
        if case .failed = status {
            return status
        }
        return .failed(
            message: labels.startTimeoutMessage(
                seconds: Int(waitSeconds.rounded())
            )
        )
    }

    /// Stops any active or in-flight local region listeners and clears the
    /// ephemeral runtime secret immediately.
    func stop() {
        startGeneration &+= 1
        inFlightStartTask?.cancel()
        inFlightStartTask = nil
        inFlightShareable = nil
        activeEngine?.stop()
        activeEngine = nil
        activeSecret = nil
        activeShareable = nil
        boundHTTPPort = nil
        boundUDPPort = nil
        status = .stopped
    }

    /// Applies Apple scene lifecycle transitions: iOS and visionOS pause
    /// background sockets, so entering `.background` stops active hosting
    /// cleanly (`keepAliveInBackground == false`). macOS keeps hosting active
    /// while the app runs (`keepAliveInBackground == true`).
    func handleScenePhaseChanged(
        _ phase: LocalSimulatorAutoStartPolicy.SceneActivity,
        keepAliveInBackground: Bool
    ) {
        isSceneActive = (phase == .active)
        guard !keepAliveInBackground else { return }
        if phase == .background, status.isHosting || status == .starting {
            stop()
        }
    }

    private static func generateActiveSecret() -> String {
        var generator = SystemRandomNumberGenerator()
        let a = UInt64.random(in: .min ... .max, using: &generator)
        let b = UInt64.random(in: .min ... .max, using: &generator)
        return String(format: "%016llx%016llx", a, b)
    }
}
