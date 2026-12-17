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
    var inviteCode: String {
        keychain.readOrCreate(
            service: Self.inviteService,
            account: Self.inviteAccount,
            acceptExisting: { !$0.isEmpty },
            create: { Self.generateInviteCode() }
        )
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
}

/// The runtime the settings panel binds to. This chunk
/// owns the state and the settings only: the embedded
/// server engine (BF-180-2) is what flips `status` to
/// `.hosting`. Until it lands the runtime stays
/// `.stopped`, and the panel's Run toggle stays disabled
/// with the reason on screen — never a Hosting state
/// without a listening socket behind it.
@Observable
final class LocalRegionRuntime {
    private(set) var status: LocalRegionStatus = .stopped
    var settings = LocalRegionSettings()

    /// The login URL this device will host on once the
    /// engine lands (device-only mode).
    var pendingLoginURL: String { LocalRegion.localLoginURL }
}
