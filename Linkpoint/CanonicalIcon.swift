import Foundation

/// Typed mapping of core shell and More hub icons to their canonical semantic
/// keys and Apple SF Symbol names defined in `icon-registry.v1.json`.
///
/// Verified by `IconRegistryContractTests` against the vendored
/// `LinkpointTests/Resources/icon-registry.v1.json` contract.
enum CanonicalIcon: String, CaseIterable {
    case chat = "comms.chat"
    case friends = "nav.friends_groups"
    case radar = "nav.radar"
    case worldMap = "nav.world_map"
    case world3D = "world.object_3d"
    case inventoryTab = "inventory.archive"
    case inventoryHub = "inventory.object"
    case outfit = "avatar.outfit"
    case objectsTab = "inventory.package"
    case parcelPin = "world.landmark_pin"
    case parcelLandscape = "world.parcel_landscape"
    case transactions = "world.pay_linden"
    case muteList = "media.volume_muted"
    case more = "nav.more_overflow"
    case groups = "avatar.nearby_group"
    case search = "action.search"
    case gestures = "comms.voice_speaking"
    case assetUpload = "system.cloud_upload"
    case controls = "system.gamepad"
    case experiences = "system.effects_sparkle"
    case regionEstate = "world.parcel_home"
    case sound = "media.volume_on"
    case contacts = "avatar.contact_card"
    case blocked = "action.block_ban"
    case calendar = "world.calendar"
    case marketplace = "inventory.shopping_bag"
    case settings = "nav.settings"
    case diagnostics = "system.bug_report"
    case developerSettings = "action.build_tools"

    /// Canonical dot-separated semantic key in `icon-registry.v1.json`.
    var semanticKey: String { rawValue }

    /// Canonical Apple SF Symbol name matching `appleSfSymbol.name` in `icon-registry.v1.json`.
    var sfSymbolName: String {
        switch self {
        case .chat: return "message.fill"
        case .friends: return "person.2.fill"
        case .radar: return "antenna.radiowaves.left.and.right"
        case .worldMap: return "map.fill"
        case .world3D: return "cube.fill"
        case .inventoryTab: return "archivebox.fill"
        case .inventoryHub: return "archivebox"
        case .outfit: return "tshirt.fill"
        case .objectsTab: return "cube.transparent.fill"
        case .parcelPin: return "mappin.and.ellipse"
        case .parcelLandscape: return "mountain.2.fill"
        case .transactions: return "dollarsign.circle.fill"
        case .muteList: return "speaker.slash.fill"
        case .more: return "ellipsis"
        case .groups: return "person.3"
        case .search: return "magnifyingglass"
        case .gestures: return "mic.fill"
        case .assetUpload: return "square.and.arrow.up"
        case .controls: return "gamecontroller.fill"
        case .experiences: return "sparkles"
        case .regionEstate: return "building.columns.fill"
        case .sound: return "speaker.wave.2.fill"
        case .contacts: return "person.text.rectangle"
        case .blocked: return "nosign"
        case .calendar: return "calendar"
        case .marketplace: return "bag"
        case .settings: return "gear"
        case .diagnostics: return "ladybug.fill"
        case .developerSettings: return "wrench.and.screwdriver"
        }
    }
}
