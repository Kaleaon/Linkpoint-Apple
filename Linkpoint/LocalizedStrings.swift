// Linkpoint for iOS — Typed SwiftUI localization helpers.
//
// Every key defined here maps 1-to-1 to a verified entry in
// `Linkpoint/Localizable.xcstrings` with `en`, `fr`, and `ja` translations.
// SwiftUI controls (`Text`, `Button`, `Section`, `Toggle`, `TextField`,
// `.navigationTitle`, `.accessibilityLabel`, etc.) pass `key` (`LocalizedStringKey`),
// which automatically follows `.environment(\.locale, bridge.appLocale)`
// for live language switching without an app restart.
// Computed strings, alerts, and formatted templates resolve via
// `LocalizedStrings.resolve(_:locale:)` / `LocalizedStrings.format(_:locale:values:)`
// using `LocalizedStringResource` bound to `@Environment(\.locale)` or `bridge.appLocale`.

import Foundation
import SwiftUI

/// Type-safe wrapper for a verified localization key in `Localizable.xcstrings`.
public struct L10nKey: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// SwiftUI `LocalizedStringKey` that resolves against `@Environment(\.locale)`.
    public var key: LocalizedStringKey {
        LocalizedStringKey(rawValue)
    }

    /// Resolves this key to a `String` using an explicit `Locale`
    /// (such as `@Environment(\.locale)` or `bridge.appLocale`) via `LocalizedStringResource`.
    public func localized(in locale: Locale, bundle: Bundle = .main) -> String {
        LocalizedStrings.resolve(self, locale: locale, bundle: bundle)
    }

    /// Resolves this key in `locale` and substitutes `{var}` placeholders in a single pass.
    public func formatted(
        in locale: Locale,
        _ values: [String: String],
        bundle: Bundle = .main
    ) -> String {
        LocalizedStrings.format(self, locale: locale, values: values, bundle: bundle)
    }

    /// Resolves this key in `locale` and substitutes `{var}` placeholders in a single pass.
    public func formatted(
        in locale: Locale,
        values: [String: String],
        bundle: Bundle = .main
    ) -> String {
        LocalizedStrings.format(self, locale: locale, values: values, bundle: bundle)
    }
}

/// Shorthand alias for `LocalizedStrings`.
public typealias L10n = LocalizedStrings

/// Typed localization keys and locale-aware string resolution helpers.
public enum LocalizedStrings {
    /// Resolves a key in the given `locale` via `LocalizedStringResource`,
    /// honoring `.environment(\.locale, bridge.appLocale)` for live language switching.
    public static func resolve(
        _ key: L10nKey,
        locale: Locale,
        bundle: Bundle = .main
    ) -> String {
        let bundleDescription: LocalizedStringResource.BundleDescription =
            bundle == .main ? .main : .atURL(bundle.bundleURL)
        let resource = LocalizedStringResource(
            String.LocalizationValue(key.rawValue),
            locale: locale,
            bundle: bundleDescription
        )
        return String(localized: resource)
    }

    /// English plural category ("one" / "other") backed by `LocalizationCatalogPolicy`.
    public static func englishPluralCategory(count: Int) -> String {
        LocalizationCatalogPolicy.englishCategory(count: count)
    }

    /// Validates positional format specifiers using `LocalizationCatalogPolicy`.
    public static func isValidFormatTemplate(_ text: String) -> Bool {
        LocalizationCatalogPolicy.formatIsValid(text)
    }

    /// Resolves a key in `locale` and substitutes `{var}` placeholders,
    /// leaving any unknown placeholders literal.
    public static func format(
        _ key: L10nKey,
        locale: Locale,
        values: [String: String],
        bundle: Bundle = .main
    ) -> String {
        resolve(key, locale: locale, bundle: bundle)
            .substitutingPlaceholders(values)
    }

    public enum Camera {
        public static let presetBuiltinLocked = L10nKey(rawValue: "camera.preset.builtin_locked")
        public static let presetNeedsName = L10nKey(rawValue: "camera.preset.needs_name")
        public static let presetNotFound = L10nKey(rawValue: "camera.preset.not_found")
        public static let allKeys: [L10nKey] = [presetBuiltinLocked, presetNeedsName, presetNotFound]
    }

    public enum Chat {
        public static let activeVoice = L10nKey(rawValue: "chat.active_voice")
        public static let closeParticipants = L10nKey(rawValue: "chat.close_participants")
        public static let inviteFailed = L10nKey(rawValue: "chat.invite.failed")
        public static let inviteRefused = L10nKey(rawValue: "chat.invite.refused")
        public static let messagePlaceholder = L10nKey(rawValue: "chat.message_placeholder")
        public static let participantRoster = L10nKey(rawValue: "chat.participant_roster")
        public static let sendMessage = L10nKey(rawValue: "chat.send_message")
        public static let sessionClosed = L10nKey(rawValue: "chat.session.closed")
        public static let sessionClosedReason = L10nKey(rawValue: "chat.session.closed_reason")
        public static let sessionNoCap = L10nKey(rawValue: "chat.session.no_cap")
        public static let allKeys: [L10nKey] = [activeVoice, closeParticipants, inviteFailed, inviteRefused, messagePlaceholder, participantRoster, sendMessage, sessionClosed, sessionClosedReason, sessionNoCap]
    }

    public enum Chrome {
        public static let addFriend = L10nKey(rawValue: "chrome.add_friend")
        public static let addSlot = L10nKey(rawValue: "chrome.add_slot")
        public static let backspace = L10nKey(rawValue: "chrome.backspace")
        public static let bottomTabsNav = L10nKey(rawValue: "chrome.bottom_tabs_nav")
        public static let cancelEdit = L10nKey(rawValue: "chrome.cancel_edit")
        public static let cancelRadial = L10nKey(rawValue: "chrome.cancel_radial")
        public static let closeKeypad = L10nKey(rawValue: "chrome.close_keypad")
        public static let closeRadialMenu = L10nKey(rawValue: "chrome.close_radial_menu")
        public static let consoleNav = L10nKey(rawValue: "chrome.console_nav")
        public static let desktopMenuBar = L10nKey(rawValue: "chrome.desktop_menu_bar")
        public static let dismissError = L10nKey(rawValue: "chrome.dismiss_error")
        public static let enterValue = L10nKey(rawValue: "chrome.enter_value")
        public static let finishEditingDock = L10nKey(rawValue: "chrome.finish_editing_dock")
        public static let hideMovePad = L10nKey(rawValue: "chrome.hide_move_pad")
        public static let levelMeter = L10nKey(rawValue: "chrome.level_meter")
        public static let linkpointLogo = L10nKey(rawValue: "chrome.linkpoint_logo")
        public static let loading = L10nKey(rawValue: "chrome.loading")
        public static let mainContent = L10nKey(rawValue: "chrome.main_content")
        public static let makePaletteYours = L10nKey(rawValue: "chrome.make_palette_yours")
        public static let nearbyChatMessage = L10nKey(rawValue: "chrome.nearby_chat_message")
        public static let nearbyChatPlaceholder = L10nKey(rawValue: "chrome.nearby_chat_placeholder")
        public static let prototypeControls = L10nKey(rawValue: "chrome.prototype_controls")
        public static let pushToTalk = L10nKey(rawValue: "chrome.push_to_talk")
        public static let quickMute = L10nKey(rawValue: "chrome.quick_mute")
        public static let railNav = L10nKey(rawValue: "chrome.rail_nav")
        public static let reRunProbe = L10nKey(rawValue: "chrome.re_run_probe")
        public static let retryComponent = L10nKey(rawValue: "chrome.retry_component")
        public static let sections = L10nKey(rawValue: "chrome.sections")
        public static let sectionsHint = L10nKey(rawValue: "chrome.sections_hint")
        public static let showMovePad = L10nKey(rawValue: "chrome.show_move_pad")
        public static let skipToMain = L10nKey(rawValue: "chrome.skip_to_main")
        public static let threadSelection = L10nKey(rawValue: "chrome.thread_selection")
        public static let tileNav = L10nKey(rawValue: "chrome.tile_nav")
        public static let viewFilters = L10nKey(rawValue: "chrome.view_filters")
        public static let allKeys: [L10nKey] = [addFriend, addSlot, backspace, bottomTabsNav, cancelEdit, cancelRadial, closeKeypad, closeRadialMenu, consoleNav, desktopMenuBar, dismissError, enterValue, finishEditingDock, hideMovePad, levelMeter, linkpointLogo, loading, mainContent, makePaletteYours, nearbyChatMessage, nearbyChatPlaceholder, prototypeControls, pushToTalk, quickMute, railNav, reRunProbe, retryComponent, sections, sectionsHint, showMovePad, skipToMain, threadSelection, tileNav, viewFilters]
    }

    public enum Common {
        public static let accept = L10nKey(rawValue: "common.accept")
        public static let back = L10nKey(rawValue: "common.back")
        public static let cancel = L10nKey(rawValue: "common.cancel")
        public static let clear = L10nKey(rawValue: "common.clear")
        public static let close = L10nKey(rawValue: "common.close")
        public static let decline = L10nKey(rawValue: "common.decline")
        public static let dismiss = L10nKey(rawValue: "common.dismiss")
        public static let goBack = L10nKey(rawValue: "common.go_back")
        public static let loading = L10nKey(rawValue: "common.loading")
        public static let minimize = L10nKey(rawValue: "common.minimize")
        public static let moreOptions = L10nKey(rawValue: "common.more_options")
        public static let off = L10nKey(rawValue: "common.off")
        public static let on = L10nKey(rawValue: "common.on")
        public static let retry = L10nKey(rawValue: "common.retry")
        public static let save = L10nKey(rawValue: "common.save")
        public static let search = L10nKey(rawValue: "common.search")
        public static let send = L10nKey(rawValue: "common.send")
        public static let allKeys: [L10nKey] = [accept, back, cancel, clear, close, decline, dismiss, goBack, loading, minimize, moreOptions, off, on, retry, save, search, send]
    }

    public enum Diagnostics {
        public static let dumpLogs = L10nKey(rawValue: "diagnostics.dump_logs")
        public static let inWorldPrims = L10nKey(rawValue: "diagnostics.in_world_prims")
        public static let packetLoss = L10nKey(rawValue: "diagnostics.packet_loss")
        public static let pingRtt = L10nKey(rawValue: "diagnostics.ping_rtt")
        public static let simulatorFps = L10nKey(rawValue: "diagnostics.simulator_fps")
        public static let timeDilation = L10nKey(rawValue: "diagnostics.time_dilation")
        public static let allKeys: [L10nKey] = [dumpLogs, inWorldPrims, packetLoss, pingRtt, simulatorFps, timeDilation]
    }

    public enum Friends {
        public static let acceptRequest = L10nKey(rawValue: "friends.accept_request")
        public static let clearFilter = L10nKey(rawValue: "friends.clear_filter")
        public static let declineRequest = L10nKey(rawValue: "friends.decline_request")
        public static let filterByName = L10nKey(rawValue: "friends.filter_by_name")
        public static let findAndAdd = L10nKey(rawValue: "friends.find_and_add")
        public static let isOnline = L10nKey(rawValue: "friends.is_online")
        public static let toggleEditObjects = L10nKey(rawValue: "friends.toggle_edit_objects")
        public static let toggleSeeOnMap = L10nKey(rawValue: "friends.toggle_see_on_map")
        public static let toggleSeeOnline = L10nKey(rawValue: "friends.toggle_see_online")
        public static let allKeys: [L10nKey] = [acceptRequest, clearFilter, declineRequest, filterByName, findAndAdd, isOnline, toggleEditObjects, toggleSeeOnMap, toggleSeeOnline]
    }

    public enum Gesture {
        public static let fetchFailed = L10nKey(rawValue: "gesture.fetch_failed")
        public static let noAsset = L10nKey(rawValue: "gesture.no_asset")
        public static let notInInventory = L10nKey(rawValue: "gesture.not_in_inventory")
        public static let playFailed = L10nKey(rawValue: "gesture.play_failed")
        public static let allKeys: [L10nKey] = [fetchFailed, noAsset, notInInventory, playFailed]
    }

    public enum GridConsole {
        public static let clearLogs = L10nKey(rawValue: "gridconsole.clear_logs")
        public static let copyLogs = L10nKey(rawValue: "gridconsole.copy_logs")
        public static let downloadLogs = L10nKey(rawValue: "gridconsole.download_logs")
        public static let filterLogs = L10nKey(rawValue: "gridconsole.filter_logs")
        public static let filterPlaceholder = L10nKey(rawValue: "gridconsole.filter_placeholder")
        public static let allKeys: [L10nKey] = [clearLogs, copyLogs, downloadLogs, filterLogs, filterPlaceholder]
    }

    public enum Group {
        public static let inviteFailed = L10nKey(rawValue: "group.invite.failed")
        public static let inviteNoCap = L10nKey(rawValue: "group.invite.no_cap")
        public static let inviteRefused = L10nKey(rawValue: "group.invite.refused")
        public static let allKeys: [L10nKey] = [inviteFailed, inviteNoCap, inviteRefused]
    }

    public enum Groups {
        public static let activateTitleTag = L10nKey(rawValue: "groups.activate_title_tag")
        public static let allGroups = L10nKey(rawValue: "groups.all_groups")
        public static let backToGroups = L10nKey(rawValue: "groups.back_to_groups")
        public static let createNewGroup = L10nKey(rawValue: "groups.create_new_group")
        public static let memberJoined = L10nKey(rawValue: "groups.member_joined")
        public static let rolesAndAbilities = L10nKey(rawValue: "groups.roles_and_abilities")
        public static let toggleNotices = L10nKey(rawValue: "groups.toggle_notices")
        public static let allKeys: [L10nKey] = [activateTitleTag, allGroups, backToGroups, createNewGroup, memberJoined, rolesAndAbilities, toggleNotices]
    }

    public enum Inventory {
        public static let byAssetType = L10nKey(rawValue: "inventory.by_asset_type")
        public static let clearSearch = L10nKey(rawValue: "inventory.clear_search")
        public static let filterPlaceholder = L10nKey(rawValue: "inventory.filter_placeholder")
        public static let landmarksUnknown = L10nKey(rawValue: "inventory.landmarks.unknown")
        public static let offerReceived = L10nKey(rawValue: "inventory.offer_received")
        public static let retryFetch = L10nKey(rawValue: "inventory.retry_fetch")
        public static let skeletonRebuild = L10nKey(rawValue: "inventory.skeleton_rebuild")
        public static let toggleSelection = L10nKey(rawValue: "inventory.toggle_selection")
        public static let allKeys: [L10nKey] = [byAssetType, clearSearch, filterPlaceholder, landmarksUnknown, offerReceived, retryFetch, skeletonRebuild, toggleSelection]
    }

    public enum Login {
        public static let addCustomGrid = L10nKey(rawValue: "login.add_custom_grid")
        public static let allowInsecureHttp = L10nKey(rawValue: "login.allow_insecure_http")
        public static let authenticatorCode = L10nKey(rawValue: "login.authenticator_code")
        public static let avatarName = L10nKey(rawValue: "login.avatar_name")
        public static let avatarNameExample = L10nKey(rawValue: "login.avatar_name_example")
        public static let cancelAddingGrid = L10nKey(rawValue: "login.cancel_adding_grid")
        public static let deleteCustomGrid = L10nKey(rawValue: "login.delete_custom_grid")
        public static let gridName = L10nKey(rawValue: "login.grid_name")
        public static let gridNamePlaceholder = L10nKey(rawValue: "login.grid_name_placeholder")
        public static let insecureHttpConfirm = L10nKey(rawValue: "login.insecure_http.confirm")
        public static let insecureHttpMessage = L10nKey(rawValue: "login.insecure_http.message")
        public static let insecureHttpTitle = L10nKey(rawValue: "login.insecure_http.title")
        public static let loginUri = L10nKey(rawValue: "login.login_uri")
        public static let loginUriPlaceholder = L10nKey(rawValue: "login.login_uri_placeholder")
        public static let openSettings = L10nKey(rawValue: "login.open_settings")
        public static let password = L10nKey(rawValue: "login.password")
        public static let removeProfile = L10nKey(rawValue: "login.remove_profile")
        public static let saveCustomGrid = L10nKey(rawValue: "login.save_custom_grid")
        public static let saveProfile = L10nKey(rawValue: "login.save_profile")
        public static let savedProfile = L10nKey(rawValue: "login.saved_profile")
        public static let selectSavedProfile = L10nKey(rawValue: "login.select_saved_profile")
        public static let toggleLogoAnimation = L10nKey(rawValue: "login.toggle_logo_animation")
        public static let allKeys: [L10nKey] = [addCustomGrid, allowInsecureHttp, authenticatorCode, avatarName, avatarNameExample, cancelAddingGrid, deleteCustomGrid, gridName, gridNamePlaceholder, insecureHttpConfirm, insecureHttpMessage, insecureHttpTitle, loginUri, loginUriPlaceholder, openSettings, password, removeProfile, saveCustomGrid, saveProfile, savedProfile, selectSavedProfile, toggleLogoAnimation]
    }

    public enum Map {
        public static let bookmarkLocation = L10nKey(rawValue: "map.bookmark_location")
        public static let mapTile = L10nKey(rawValue: "map.map_tile")
        public static let recenterViewport = L10nKey(rawValue: "map.recenter_viewport")
        public static let searchRegionOrCoords = L10nKey(rawValue: "map.search_region_or_coords")
        public static let searchRegionPlaceholder = L10nKey(rawValue: "map.search_region_placeholder")
        public static let teleportToRegion = L10nKey(rawValue: "map.teleport_to_region")
        public static let zoomIn = L10nKey(rawValue: "map.zoom_in")
        public static let zoomOut = L10nKey(rawValue: "map.zoom_out")
        public static let allKeys: [L10nKey] = [bookmarkLocation, mapTile, recenterViewport, searchRegionOrCoords, searchRegionPlaceholder, teleportToRegion, zoomIn, zoomOut]
    }

    public enum MuteList {
        public static let addBlockRule = L10nKey(rawValue: "mutelist.add_block_rule")
        public static let blockedEntities = L10nKey(rawValue: "mutelist.blocked_entities")
        public static let searchBlocked = L10nKey(rawValue: "mutelist.search_blocked")
        public static let searchPlaceholder = L10nKey(rawValue: "mutelist.search_placeholder")
        public static let allKeys: [L10nKey] = [addBlockRule, blockedEntities, searchBlocked, searchPlaceholder]
    }

    public enum Notices {
        public static let acceptItem = L10nKey(rawValue: "notices.accept_item")
        public static let acceptTeleport = L10nKey(rawValue: "notices.accept_teleport")
        public static let dismiss = L10nKey(rawValue: "notices.dismiss")
        public static let estateMessage = L10nKey(rawValue: "notices.estate_message")
        public static let groupNotice = L10nKey(rawValue: "notices.group_notice")
        public static let invite = L10nKey(rawValue: "notices.invite")
        public static let markAllRead = L10nKey(rawValue: "notices.mark_all_read")
        public static let offlineIm = L10nKey(rawValue: "notices.offline_im")
        public static let teleportViaLandmark = L10nKey(rawValue: "notices.teleport_via_landmark")
        public static let allKeys: [L10nKey] = [acceptItem, acceptTeleport, dismiss, estateMessage, groupNotice, invite, markAllRead, offlineIm, teleportViaLandmark]
    }

    public enum Objects {
        public static let backToNearby = L10nKey(rawValue: "objects.back_to_nearby")
        public static let clearFilter = L10nKey(rawValue: "objects.clear_filter")
        public static let filterByNameOwner = L10nKey(rawValue: "objects.filter_by_name_owner")
        public static let filterObjects = L10nKey(rawValue: "objects.filter_objects")
        public static let nearbyObjects = L10nKey(rawValue: "objects.nearby_objects")
        public static let scriptCpu = L10nKey(rawValue: "objects.script_cpu")
        public static let allKeys: [L10nKey] = [backToNearby, clearFilter, filterByNameOwner, filterObjects, nearbyObjects, scriptCpu]
    }

    public enum OfflineGrid {
        public static let accountSetup = L10nKey(rawValue: "offlinegrid.account_setup")
        public static let addAsset = L10nKey(rawValue: "offlinegrid.add_asset")
        public static let assetTitle = L10nKey(rawValue: "offlinegrid.asset_title")
        public static let assetTitlePlaceholder = L10nKey(rawValue: "offlinegrid.asset_title_placeholder")
        public static let assetType = L10nKey(rawValue: "offlinegrid.asset_type")
        public static let cancelModal = L10nKey(rawValue: "offlinegrid.cancel_modal")
        public static let cancelRecovery = L10nKey(rawValue: "offlinegrid.cancel_recovery")
        public static let clearCache = L10nKey(rawValue: "offlinegrid.clear_cache")
        public static let firstName = L10nKey(rawValue: "offlinegrid.first_name")
        public static let importOar = L10nKey(rawValue: "offlinegrid.import_oar")
        public static let lastName = L10nKey(rawValue: "offlinegrid.last_name")
        public static let localPassword = L10nKey(rawValue: "offlinegrid.local_password")
        public static let retryReconnection = L10nKey(rawValue: "offlinegrid.retry_reconnection")
        public static let saveAccount = L10nKey(rawValue: "offlinegrid.save_account")
        public static let toggleGridStatus = L10nKey(rawValue: "offlinegrid.toggle_grid_status")
        public static let typePlaceholder = L10nKey(rawValue: "offlinegrid.type_placeholder")
        public static let uploadToSl = L10nKey(rawValue: "offlinegrid.upload_to_sl")
        public static let allKeys: [L10nKey] = [accountSetup, addAsset, assetTitle, assetTitlePlaceholder, assetType, cancelModal, cancelRecovery, clearCache, firstName, importOar, lastName, localPassword, retryReconnection, saveAccount, toggleGridStatus, typePlaceholder, uploadToSl]
    }

    public enum Outfits {
        public static let editOutfit = L10nKey(rawValue: "outfits.edit_outfit")
        public static let resetSkeleton = L10nKey(rawValue: "outfits.reset_skeleton")
        public static let saveAsNew = L10nKey(rawValue: "outfits.save_as_new")
        public static let takeOffAll = L10nKey(rawValue: "outfits.take_off_all")
        public static let takeOffAllShort = L10nKey(rawValue: "outfits.take_off_all_short")
        public static let wearOutfit = L10nKey(rawValue: "outfits.wear_outfit")
        public static let wornAttachments = L10nKey(rawValue: "outfits.worn_attachments")
        public static let allKeys: [L10nKey] = [editOutfit, resetSkeleton, saveAsNew, takeOffAll, takeOffAllShort, wearOutfit, wornAttachments]
    }

    public enum Parcel {
        public static let addEntry = L10nKey(rawValue: "parcel.add_entry")
        public static let createLandmark = L10nKey(rawValue: "parcel.create_landmark")
        public static let description = L10nKey(rawValue: "parcel.description")
        public static let parcelCapacity = L10nKey(rawValue: "parcel.parcel_capacity")
        public static let parcelFlags = L10nKey(rawValue: "parcel.parcel_flags")
        public static let parcelOwner = L10nKey(rawValue: "parcel.parcel_owner")
        public static let permissions = L10nKey(rawValue: "parcel.permissions")
        public static let primCapacity = L10nKey(rawValue: "parcel.prim_capacity")
        public static let regionInfo = L10nKey(rawValue: "parcel.region_info")
        public static let reloadMedia = L10nKey(rawValue: "parcel.reload_media")
        public static let returnPrims = L10nKey(rawValue: "parcel.return_prims")
        public static let sectionFlags = L10nKey(rawValue: "parcel.section.flags")
        public static let teleportHere = L10nKey(rawValue: "parcel.teleport_here")
        public static let allKeys: [L10nKey] = [addEntry, createLandmark, description, parcelCapacity, parcelFlags, parcelOwner, permissions, primCapacity, regionInfo, reloadMedia, returnPrims, sectionFlags, teleportHere]
    }

    public enum Profile {
        public static let firstLife = L10nKey(rawValue: "profile.first_life")
        public static let gridProfileUnavailable = L10nKey(rawValue: "profile.grid_profile_unavailable")
        public static let mutedSuffix = L10nKey(rawValue: "profile.muted_suffix")
        public static let offerTeleport = L10nKey(rawValue: "profile.offer_teleport")
        public static let resident = L10nKey(rawValue: "profile.resident")
        public static let sendIm = L10nKey(rawValue: "profile.send_im")
        public static let yourAccount = L10nKey(rawValue: "profile.your_account")
        public static let allKeys: [L10nKey] = [firstLife, gridProfileUnavailable, mutedSuffix, offerTeleport, resident, sendIm, yourAccount]
    }

    public enum Screen {
        public static let cache = L10nKey(rawValue: "screen.cache")
        public static let chat = L10nKey(rawValue: "screen.chat")
        public static let diagnostics = L10nKey(rawValue: "screen.diagnostics")
        public static let friends = L10nKey(rawValue: "screen.friends")
        public static let gridconsole = L10nKey(rawValue: "screen.gridconsole")
        public static let groups = L10nKey(rawValue: "screen.groups")
        public static let inventory = L10nKey(rawValue: "screen.inventory")
        public static let login = L10nKey(rawValue: "screen.login")
        public static let map = L10nKey(rawValue: "screen.map")
        public static let mutelist = L10nKey(rawValue: "screen.mutelist")
        public static let notices = L10nKey(rawValue: "screen.notices")
        public static let objects = L10nKey(rawValue: "screen.objects")
        public static let offlinegrid = L10nKey(rawValue: "screen.offlinegrid")
        public static let outfits = L10nKey(rawValue: "screen.outfits")
        public static let parcel = L10nKey(rawValue: "screen.parcel")
        public static let profile = L10nKey(rawValue: "screen.profile")
        public static let radar = L10nKey(rawValue: "screen.radar")
        public static let search = L10nKey(rawValue: "screen.search")
        public static let settings = L10nKey(rawValue: "screen.settings")
        public static let teleport = L10nKey(rawValue: "screen.teleport")
        public static let transactions = L10nKey(rawValue: "screen.transactions")
        public static let world3d = L10nKey(rawValue: "screen.world3d")
        public static let allKeys: [L10nKey] = [cache, chat, diagnostics, friends, gridconsole, groups, inventory, login, map, mutelist, notices, objects, offlinegrid, outfits, parcel, profile, radar, search, settings, teleport, transactions, world3d]
    }

    public enum Search {
        public static let retrySearch = L10nKey(rawValue: "search.retry_search")
        public static let allKeys: [L10nKey] = [retrySearch]
    }

    public enum Session {
        public static let capsUnreachable = L10nKey(rawValue: "session.caps.unreachable")
        public static let circuitNoAnswer = L10nKey(rawValue: "session.circuit.no_answer")
        public static let disconnectedBySimulator = L10nKey(rawValue: "session.disconnected.by_simulator")
        public static let disconnectedNoResponse = L10nKey(rawValue: "session.disconnected.no_response")
        public static let recoveryDismiss = L10nKey(rawValue: "session.recovery.dismiss")
        public static let recoveryFailed = L10nKey(rawValue: "session.recovery.failed")
        public static let recoveryReconnecting = L10nKey(rawValue: "session.recovery.reconnecting")
        public static let recoveryRecovered = L10nKey(rawValue: "session.recovery.recovered")
        public static let recoveryRetry = L10nKey(rawValue: "session.recovery.retry")
        public static let recoveryWaitingBackground = L10nKey(rawValue: "session.recovery.waiting_background")
        public static let recoveryWaitingNetwork = L10nKey(rawValue: "session.recovery.waiting_network")
        public static let teleportArrived = L10nKey(rawValue: "session.teleport.arrived")
        public static let teleportArriving = L10nKey(rawValue: "session.teleport.arriving")
        public static let teleportArrivingProgress = L10nKey(rawValue: "session.teleport.arriving_progress")
        public static let teleportContacting = L10nKey(rawValue: "session.teleport.contacting")
        public static let teleportContinuing = L10nKey(rawValue: "session.teleport.continuing")
        public static let teleportDestination = L10nKey(rawValue: "session.teleport.destination")
        public static let teleportFailed = L10nKey(rawValue: "session.teleport.failed")
        public static let teleportRegionCrossFailed = L10nKey(rawValue: "session.teleport.region_cross_failed")
        public static let teleportResolving = L10nKey(rawValue: "session.teleport.resolving")
        public static let teleportRetrying = L10nKey(rawValue: "session.teleport.retrying")
        public static let teleportStarted = L10nKey(rawValue: "session.teleport.started")
        public static let teleportTeleporting = L10nKey(rawValue: "session.teleport.teleporting")
        public static let teleportWithinRegion = L10nKey(rawValue: "session.teleport.within_region")
        public static let allKeys: [L10nKey] = [capsUnreachable, circuitNoAnswer, disconnectedBySimulator, disconnectedNoResponse, recoveryDismiss, recoveryFailed, recoveryReconnecting, recoveryRecovered, recoveryRetry, recoveryWaitingBackground, recoveryWaitingNetwork, teleportArrived, teleportArriving, teleportArrivingProgress, teleportContacting, teleportContinuing, teleportDestination, teleportFailed, teleportRegionCrossFailed, teleportResolving, teleportRetrying, teleportStarted, teleportTeleporting, teleportWithinRegion]
    }

    public enum Settings {
        public static let advancedTechnical = L10nKey(rawValue: "settings.advanced_technical")
        public static let audioMusicStream = L10nKey(rawValue: "settings.audio_music_stream")
        public static let autoplayMedia = L10nKey(rawValue: "settings.autoplay_media")
        public static let autoresponseAway = L10nKey(rawValue: "settings.autoresponse_away")
        public static let autoresponseState = L10nKey(rawValue: "settings.autoresponse_state")
        public static let avatarComplexity = L10nKey(rawValue: "settings.avatar_complexity")
        public static let bandwidthLimit = L10nKey(rawValue: "settings.bandwidth_limit")
        public static let batterySaver = L10nKey(rawValue: "settings.battery_saver")
        public static let browsePacks = L10nKey(rawValue: "settings.browse_packs")
        public static let cacheAndStorage = L10nKey(rawValue: "settings.cache_and_storage")
        public static let cacheCapacityMeter = L10nKey(rawValue: "settings.cache_capacity_meter")
        public static let cacheLocation = L10nKey(rawValue: "settings.cache_location")
        public static let cacheSizeLimit = L10nKey(rawValue: "settings.cache_size_limit")
        public static let chatAndIm = L10nKey(rawValue: "settings.chat_and_im")
        public static let chatChannelCommands = L10nKey(rawValue: "settings.chat_channel_commands")
        public static let chatLogs = L10nKey(rawValue: "settings.chat_logs")
        public static let clearAll = L10nKey(rawValue: "settings.clear_all")
        public static let clearCacheOnExit = L10nKey(rawValue: "settings.clear_cache_on_exit")
        public static let clearHistory = L10nKey(rawValue: "settings.clear_history")
        public static let colourPack = L10nKey(rawValue: "settings.colour_pack")
        public static let colourPalette = L10nKey(rawValue: "settings.colour_palette")
        public static let compactDensity = L10nKey(rawValue: "settings.compact_density")
        public static let connectionDiagnostics = L10nKey(rawValue: "settings.connection_diagnostics")
        public static let disconnect = L10nKey(rawValue: "settings.disconnect")
        public static let diskCache = L10nKey(rawValue: "settings.disk_cache")
        public static let drawDistance = L10nKey(rawValue: "settings.draw_distance")
        public static let frameRateCap = L10nKey(rawValue: "settings.frame_rate_cap")
        public static let graphicsAndPerformance = L10nKey(rawValue: "settings.graphics_and_performance")
        public static let graphicsQuality = L10nKey(rawValue: "settings.graphics_quality")
        public static let keepImLogs = L10nKey(rawValue: "settings.keep_im_logs")
        public static let keepLandmark = L10nKey(rawValue: "settings.keep_landmark")
        public static let largeTypeContrast = L10nKey(rawValue: "settings.large_type_contrast")
        public static let layoutPack = L10nKey(rawValue: "settings.layout_pack")
        public static let mapTiles = L10nKey(rawValue: "settings.map_tiles")
        public static let markRead = L10nKey(rawValue: "settings.mark_read")
        public static let masterVolume = L10nKey(rawValue: "settings.master_volume")
        public static let maturityRating = L10nKey(rawValue: "settings.maturity_rating")
        public static let meshCache = L10nKey(rawValue: "settings.mesh_cache")
        public static let muteBlockList = L10nKey(rawValue: "settings.mute_block_list")
        public static let navLayout = L10nKey(rawValue: "settings.nav_layout")
        public static let networkAndStorage = L10nKey(rawValue: "settings.network_and_storage")
        public static let openCacheManager = L10nKey(rawValue: "settings.open_cache_manager")
        public static let openChat = L10nKey(rawValue: "settings.open_chat")
        public static let openMedia = L10nKey(rawValue: "settings.open_media")
        public static let openMuteList = L10nKey(rawValue: "settings.open_mute_list")
        public static let playStream = L10nKey(rawValue: "settings.play_stream")
        public static let previewAll = L10nKey(rawValue: "settings.preview_all")
        public static let privacyAndSafety = L10nKey(rawValue: "settings.privacy_and_safety")
        public static let purgeDiskCache = L10nKey(rawValue: "settings.purge_disk_cache")
        public static let rebuildNow = L10nKey(rawValue: "settings.rebuild_now")
        public static let recent = L10nKey(rawValue: "settings.recent")
        public static let reconnectGrid = L10nKey(rawValue: "settings.reconnect_grid")
        public static let releaseNotes = L10nKey(rawValue: "settings.release_notes")
        public static let reportBug = L10nKey(rawValue: "settings.report_bug")
        public static let restrainedLove = L10nKey(rawValue: "settings.restrained_love")
        public static let runProbe = L10nKey(rawValue: "settings.run_probe")
        public static let savePreferences = L10nKey(rawValue: "settings.save_preferences")
        public static let scriptedPermissions = L10nKey(rawValue: "settings.scripted_permissions")
        public static let scripts = L10nKey(rawValue: "settings.scripts")
        public static let sendTyping = L10nKey(rawValue: "settings.send_typing")
        public static let sessionInfo = L10nKey(rawValue: "settings.session_info")
        public static let shadowsLighting = L10nKey(rawValue: "settings.shadows_lighting")
        public static let sharedMedia = L10nKey(rawValue: "settings.shared_media")
        public static let showAsOnline = L10nKey(rawValue: "settings.show_as_online")
        public static let simCircuit = L10nKey(rawValue: "settings.sim_circuit")
        public static let simpleFriendly = L10nKey(rawValue: "settings.simple_friendly")
        public static let soundAndVoice = L10nKey(rawValue: "settings.sound_and_voice")
        public static let soundCache = L10nKey(rawValue: "settings.sound_cache")
        public static let systemMatch = L10nKey(rawValue: "settings.system_match")
        public static let tcpTls = L10nKey(rawValue: "settings.tcp_tls")
        public static let telemetryVerbosity = L10nKey(rawValue: "settings.telemetry_verbosity")
        public static let textureCache = L10nKey(rawValue: "settings.texture_cache")
        public static let timestampsChat = L10nKey(rawValue: "settings.timestamps_chat")
        public static let translateChat = L10nKey(rawValue: "settings.translate_chat")
        public static let voiceIndicator = L10nKey(rawValue: "settings.voice_indicator")
        public static let allKeys: [L10nKey] = [advancedTechnical, audioMusicStream, autoplayMedia, autoresponseAway, autoresponseState, avatarComplexity, bandwidthLimit, batterySaver, browsePacks, cacheAndStorage, cacheCapacityMeter, cacheLocation, cacheSizeLimit, chatAndIm, chatChannelCommands, chatLogs, clearAll, clearCacheOnExit, clearHistory, colourPack, colourPalette, compactDensity, connectionDiagnostics, disconnect, diskCache, drawDistance, frameRateCap, graphicsAndPerformance, graphicsQuality, keepImLogs, keepLandmark, largeTypeContrast, layoutPack, mapTiles, markRead, masterVolume, maturityRating, meshCache, muteBlockList, navLayout, networkAndStorage, openCacheManager, openChat, openMedia, openMuteList, playStream, previewAll, privacyAndSafety, purgeDiskCache, rebuildNow, recent, reconnectGrid, releaseNotes, reportBug, restrainedLove, runProbe, savePreferences, scriptedPermissions, scripts, sendTyping, sessionInfo, shadowsLighting, sharedMedia, showAsOnline, simCircuit, simpleFriendly, soundAndVoice, soundCache, systemMatch, tcpTls, telemetryVerbosity, textureCache, timestampsChat, translateChat, voiceIndicator]
    }

    public enum Teleport {
        public static let clearHistory = L10nKey(rawValue: "teleport.clear_history")
        public static let clearInput = L10nKey(rawValue: "teleport.clear_input")
        public static let copySlurl = L10nKey(rawValue: "teleport.copy_slurl")
        public static let enterSlurl = L10nKey(rawValue: "teleport.enter_slurl")
        public static let offerReceived = L10nKey(rawValue: "teleport.offer_received")
        public static let openKeypad = L10nKey(rawValue: "teleport.open_keypad")
        public static let pasteSlurl = L10nKey(rawValue: "teleport.paste_slurl")
        public static let setHome = L10nKey(rawValue: "teleport.set_home")
        public static let slurlInput = L10nKey(rawValue: "teleport.slurl_input")
        public static let teleportHome = L10nKey(rawValue: "teleport.teleport_home")
        public static let teleportToSlurl = L10nKey(rawValue: "teleport.teleport_to_slurl")
        public static let allKeys: [L10nKey] = [clearHistory, clearInput, copySlurl, enterSlurl, offerReceived, openKeypad, pasteSlurl, setHome, slurlInput, teleportHome, teleportToSlurl]
    }

    public enum Transactions {
        public static let buyLinden = L10nKey(rawValue: "transactions.buy_linden")
        public static let exportLedger = L10nKey(rawValue: "transactions.export_ledger")
        public static let paymentReceived = L10nKey(rawValue: "transactions.payment_received")
        public static let searchPlaceholder = L10nKey(rawValue: "transactions.search_placeholder")
        public static let searchTransactions = L10nKey(rawValue: "transactions.search_transactions")
        public static let sendLinden = L10nKey(rawValue: "transactions.send_linden")
        public static let viewReceipt = L10nKey(rawValue: "transactions.view_receipt")
        public static let allKeys: [L10nKey] = [buyLinden, exportLedger, paymentReceived, searchPlaceholder, searchTransactions, sendLinden, viewReceipt]
    }

    public enum World {
        public static let clearTarget = L10nKey(rawValue: "world.clear_target")
        public static let closeHud = L10nKey(rawValue: "world.close_hud")
        public static let closeNavMenu = L10nKey(rawValue: "world.close_nav_menu")
        public static let closePanel = L10nKey(rawValue: "world.close_panel")
        public static let closeTargetPicker = L10nKey(rawValue: "world.close_target_picker")
        public static let donePickingHuds = L10nKey(rawValue: "world.done_picking_huds")
        public static let flyDown = L10nKey(rawValue: "world.fly_down")
        public static let flyUp = L10nKey(rawValue: "world.fly_up")
        public static let hideTouchControls = L10nKey(rawValue: "world.hide_touch_controls")
        public static let moveBackward = L10nKey(rawValue: "world.move_backward")
        public static let moveForward = L10nKey(rawValue: "world.move_forward")
        public static let moveLeft = L10nKey(rawValue: "world.move_left")
        public static let moveRight = L10nKey(rawValue: "world.move_right")
        public static let openHudPicker = L10nKey(rawValue: "world.open_hud_picker")
        public static let openNavMenu = L10nKey(rawValue: "world.open_nav_menu")
        public static let openTargetPicker = L10nKey(rawValue: "world.open_target_picker")
        public static let orbitDown = L10nKey(rawValue: "world.orbit_down")
        public static let orbitLeft = L10nKey(rawValue: "world.orbit_left")
        public static let orbitRight = L10nKey(rawValue: "world.orbit_right")
        public static let orbitUp = L10nKey(rawValue: "world.orbit_up")
        public static let payAmount = L10nKey(rawValue: "world.pay_amount")
        public static let pieMenuHint = L10nKey(rawValue: "world.pie_menu_hint")
        public static let resetView = L10nKey(rawValue: "world.reset_view")
        public static let showTouchControls = L10nKey(rawValue: "world.show_touch_controls")
        public static let takeSnapshot = L10nKey(rawValue: "world.take_snapshot")
        public static let toggleCameraHud = L10nKey(rawValue: "world.toggle_camera_hud")
        public static let toggleMode = L10nKey(rawValue: "world.toggle_mode")
        public static let toggleRun = L10nKey(rawValue: "world.toggle_run")
        public static let viewportIosOnly = L10nKey(rawValue: "world.viewport_ios_only")
        public static let viewportUnavailable = L10nKey(rawValue: "world.viewport.unavailable")
        public static let allKeys: [L10nKey] = [clearTarget, closeHud, closeNavMenu, closePanel, closeTargetPicker, donePickingHuds, flyDown, flyUp, hideTouchControls, moveBackward, moveForward, moveLeft, moveRight, openHudPicker, openNavMenu, openTargetPicker, orbitDown, orbitLeft, orbitRight, orbitUp, payAmount, pieMenuHint, resetView, showTouchControls, takeSnapshot, toggleCameraHud, toggleMode, toggleRun, viewportIosOnly, viewportUnavailable]
    }

    public enum Shell {}

    /// All 362 core keys from `Localizable.xcstrings`.
    public static var coreKeys: [L10nKey] { [Camera.allKeys, Chat.allKeys, Chrome.allKeys, Common.allKeys, Diagnostics.allKeys, Friends.allKeys, Gesture.allKeys, GridConsole.allKeys, Group.allKeys, Groups.allKeys, Inventory.allKeys, Login.allKeys, Map.allKeys, MuteList.allKeys, Notices.allKeys, Objects.allKeys, OfflineGrid.allKeys, Outfits.allKeys, Parcel.allKeys, Profile.allKeys, Screen.allKeys, Search.allKeys, Session.allKeys, Settings.allKeys, Teleport.allKeys, Transactions.allKeys, World.allKeys].flatMap { $0 } }

    /// All shell-owned `shell.*` keys from `Localizable.xcstrings`.
    public static var shellKeys: [L10nKey] { Shell.allKeys }

    /// All typed keys exposed by `LocalizedStrings` (core + shell).
    public static var allKeys: [L10nKey] { coreKeys + shellKeys }

    /// All 18 core keys that contain `{var}` placeholders.
    public static let placeholderKeys: [L10nKey] = [Camera.presetNotFound, Chat.inviteFailed, Chat.inviteRefused, Chat.sessionClosedReason, Friends.isOnline, Gesture.playFailed, Group.inviteFailed, Group.inviteRefused, Groups.memberJoined, Inventory.offerReceived, Session.capsUnreachable, Session.teleportFailed, Session.teleportRegionCrossFailed, Session.teleportResolving, Settings.autoresponseState, Teleport.offerReceived, World.payAmount, World.pieMenuHint]
}

extension LocalizedStrings.Shell {
    public enum Accessibility {
        public static let colourblindPreset = L10nKey(rawValue: "shell.accessibility.colourblind_preset")
        public static let comfortFieldOfView = L10nKey(rawValue: "shell.accessibility.comfort_field_of_view")
        public static let conflict = L10nKey(rawValue: "shell.accessibility.conflict")
        public static let highContrast = L10nKey(rawValue: "shell.accessibility.high_contrast")
        public static let highContrastThemeArrivesWith = L10nKey(rawValue: "shell.accessibility.high_contrast_theme_arrives_with")
        public static let hold = L10nKey(rawValue: "shell.accessibility.hold")
        public static let holdOnly = L10nKey(rawValue: "shell.accessibility.hold_only")
        public static let holdOrToggle = L10nKey(rawValue: "shell.accessibility.hold_or_toggle")
        public static let inputRemapping = L10nKey(rawValue: "shell.accessibility.input_remapping")
        public static let keyboardAvatarMode = L10nKey(rawValue: "shell.accessibility.keyboard_avatar_mode")
        public static let keyboardTableWithAHold = L10nKey(rawValue: "shell.accessibility.keyboard_table_with_a_hold")
        public static let liveCaptions = L10nKey(rawValue: "shell.accessibility.live_captions")
        public static let liveCaptionsUnavailableTheVoice = L10nKey(rawValue: "shell.accessibility.live_captions_unavailable_the_voice")
        public static let onUiTransitionsBecomeCrossfades = L10nKey(rawValue: "shell.accessibility.on_ui_transitions_become_crossfades")
        public static let oneOkabeItoCueMapping = L10nKey(rawValue: "shell.accessibility.one_okabe_ito_cue_mapping")
        public static let rebindingAKeyNeedsThe = L10nKey(rawValue: "shell.accessibility.rebinding_a_key_needs_the")
        public static let reduceMotion = L10nKey(rawValue: "shell.accessibility.reduce_motion")
        public static let resetToStandard60On = L10nKey(rawValue: "shell.accessibility.reset_to_standard_60_on")
        public static let savedForThisAccountIn = L10nKey(rawValue: "shell.accessibility.saved_for_this_account_in")
        public static let savedForThisAccountThe = L10nKey(rawValue: "shell.accessibility.saved_for_this_account_the")
        public static let screenReader = L10nKey(rawValue: "shell.accessibility.screen_reader")
        public static let screenReaderVoiceoverReadsNative = L10nKey(rawValue: "shell.accessibility.screen_reader_voiceover_reads_native")
        public static let standardIsTheOfficial60 = L10nKey(rawValue: "shell.accessibility.standard_is_the_official_60")
        public static let swapExchangeTheTwoBindings = L10nKey(rawValue: "shell.accessibility.swap_exchange_the_two_bindings")
        public static let textSize = L10nKey(rawValue: "shell.accessibility.text_size")
        public static let toggle = L10nKey(rawValue: "shell.accessibility.toggle")
        public static let allKeys: [L10nKey] = [colourblindPreset, comfortFieldOfView, conflict, highContrast, highContrastThemeArrivesWith, hold, holdOnly, holdOrToggle, inputRemapping, keyboardAvatarMode, keyboardTableWithAHold, liveCaptions, liveCaptionsUnavailableTheVoice, onUiTransitionsBecomeCrossfades, oneOkabeItoCueMapping, rebindingAKeyNeedsThe, reduceMotion, resetToStandard60On, savedForThisAccountIn, savedForThisAccountThe, screenReader, screenReaderVoiceoverReadsNative, standardIsTheOfficial60, swapExchangeTheTwoBindings, textSize, toggle]
    }

    public enum Account {
        public static let accountCreationCouldnTLoad = L10nKey(rawValue: "shell.account.account_creation_couldn_t_load")
        public static let thisPageCouldnTLoad = L10nKey(rawValue: "shell.account.this_page_couldn_t_load")
        public static let allKeys: [L10nKey] = [accountCreationCouldnTLoad, thisPageCouldnTLoad]
    }

    public enum Ao {
        public static let animationName = L10nKey(rawValue: "shell.ao.animation_name")
        public static let animationOverrider = L10nKey(rawValue: "shell.ao.animation_overrider")
        public static let animationSlots = L10nKey(rawValue: "shell.ao.animation_slots")
        public static let aoSets = L10nKey(rawValue: "shell.ao.ao_sets")
        public static let assetUuid = L10nKey(rawValue: "shell.ao.asset_uuid")
        public static let deleteSet = L10nKey(rawValue: "shell.ao.delete_set")
        public static let enableClientSideAo = L10nKey(rawValue: "shell.ao.enable_client_side_ao")
        public static let newSetName = L10nKey(rawValue: "shell.ao.new_set_name")
        public static let nextStand = L10nKey(rawValue: "shell.ao.next_stand")
        public static let notConnectedTheAoApplies = L10nKey(rawValue: "shell.ao.not_connected_the_ao_applies")
        public static let nowPlaying = L10nKey(rawValue: "shell.ao.now_playing")
        public static let overrideFurnitureSits = L10nKey(rawValue: "shell.ao.override_furniture_sits")
        public static let playingNow = L10nKey(rawValue: "shell.ao.playing_now")
        public static let resetToViewerDefaults = L10nKey(rawValue: "shell.ao.reset_to_viewer_defaults")
        public static let set = L10nKey(rawValue: "shell.ao.set")
        public static let shuffleStands = L10nKey(rawValue: "shell.ao.shuffle_stands")
        public static let slot = L10nKey(rawValue: "shell.ao.slot")
        public static let standCycling = L10nKey(rawValue: "shell.ao.stand_cycling")
        public static let thisIsTheD261Client = L10nKey(rawValue: "shell.ao.this_is_the_d261_client")
        public static let allKeys: [L10nKey] = [animationName, animationOverrider, animationSlots, aoSets, assetUuid, deleteSet, enableClientSideAo, newSetName, nextStand, notConnectedTheAoApplies, nowPlaying, overrideFurnitureSits, playingNow, resetToViewerDefaults, set, shuffleStands, slot, standCycling, thisIsTheD261Client]
    }

    public enum AppShell {
        public static let accessibility = L10nKey(rawValue: "shell.app_shell.accessibility")
        public static let animationOverrider = L10nKey(rawValue: "shell.app_shell.animation_overrider")
        public static let appearance = L10nKey(rawValue: "shell.app_shell.appearance")
        public static let assetStreaming = L10nKey(rawValue: "shell.app_shell.asset_streaming")
        public static let authenticatorCodePlaceholder = L10nKey(rawValue: "shell.app_shell.authenticator_code_placeholder")
        public static let bugReports = L10nKey(rawValue: "shell.app_shell.bug_reports")
        public static let cache = L10nKey(rawValue: "shell.app_shell.cache")
        public static let chatLogs = L10nKey(rawValue: "shell.app_shell.chat_logs")
        public static let controls = L10nKey(rawValue: "shell.app_shell.controls")
        public static let diagnostics = L10nKey(rawValue: "shell.app_shell.diagnostics")
        public static let director = L10nKey(rawValue: "shell.app_shell.director")
        public static let doNotDisturb = L10nKey(rawValue: "shell.app_shell.do_not_disturb")
        public static let dockedLayout = L10nKey(rawValue: "shell.app_shell.docked_layout")
        public static let externalTeleportConfirmBody = L10nKey(rawValue: "shell.app_shell.external_teleport_confirm_body")
        public static let externalTeleportGridHost = L10nKey(rawValue: "shell.app_shell.external_teleport_grid_host")
        public static let gestures = L10nKey(rawValue: "shell.app_shell.gestures")
        public static let glowBloom = L10nKey(rawValue: "shell.app_shell.glow_bloom")
        public static let graphics = L10nKey(rawValue: "shell.app_shell.graphics")
        public static let language = L10nKey(rawValue: "shell.app_shell.language")
        public static let lindenBalanceUnknown = L10nKey(rawValue: "shell.app_shell.linden_balance_unknown")
        public static let lindenBalanceValue = L10nKey(rawValue: "shell.app_shell.linden_balance_value")
        public static let localRegion = L10nKey(rawValue: "shell.app_shell.local_region")
        public static let lod = L10nKey(rawValue: "shell.app_shell.lod")
        public static let logOut = L10nKey(rawValue: "shell.app_shell.log_out")
        public static let markAllRead = L10nKey(rawValue: "shell.app_shell.mark_all_read")
        public static let markRead = L10nKey(rawValue: "shell.app_shell.mark_read")
        public static let menuHideShowHud = L10nKey(rawValue: "shell.app_shell.menu_hide_show_hud")
        public static let menuLocalChat = L10nKey(rawValue: "shell.app_shell.menu_local_chat")
        public static let menuToggleVoiceMute = L10nKey(rawValue: "shell.app_shell.menu_toggle_voice_mute")
        public static let menuWorld = L10nKey(rawValue: "shell.app_shell.menu_world")
        public static let messageRules = L10nKey(rawValue: "shell.app_shell.message_rules")
        public static let motionSmoothing = L10nKey(rawValue: "shell.app_shell.motion_smoothing")
        public static let notAvailableYetTitle = L10nKey(rawValue: "shell.app_shell.not_available_yet_title")
        public static let notificationsCountHeader = L10nKey(rawValue: "shell.app_shell.notifications_count_header")
        public static let notificationsFilter = L10nKey(rawValue: "shell.app_shell.notifications_filter")
        public static let notificationsLiveProtocolsNotice = L10nKey(rawValue: "shell.app_shell.notifications_live_protocols_notice")
        public static let notificationsTitle = L10nKey(rawValue: "shell.app_shell.notifications_title")
        public static let passwordPlaceholder = L10nKey(rawValue: "shell.app_shell.password_placeholder")
        public static let privacy = L10nKey(rawValue: "shell.app_shell.privacy")
        public static let quickPrefs = L10nKey(rawValue: "shell.app_shell.quick_prefs")
        public static let savedAccounts = L10nKey(rawValue: "shell.app_shell.saved_accounts")
        public static let sectionAccountCommerce = L10nKey(rawValue: "shell.app_shell.section_account_commerce")
        public static let sectionAccountSystem = L10nKey(rawValue: "shell.app_shell.section_account_system")
        public static let sectionAppearanceInterface = L10nKey(rawValue: "shell.app_shell.section_appearance_interface")
        public static let sectionChatPrivacy = L10nKey(rawValue: "shell.app_shell.section_chat_privacy")
        public static let sectionCommunicationPrivacy = L10nKey(rawValue: "shell.app_shell.section_communication_privacy")
        public static let sectionConnectionBackground = L10nKey(rawValue: "shell.app_shell.section_connection_background")
        public static let sectionControlsVoicePrivacy = L10nKey(rawValue: "shell.app_shell.section_controls_voice_privacy")
        public static let sectionControlsWorld = L10nKey(rawValue: "shell.app_shell.section_controls_world")
        public static let sectionGraphicsRendering = L10nKey(rawValue: "shell.app_shell.section_graphics_rendering")
        public static let sectionLayoutSession = L10nKey(rawValue: "shell.app_shell.section_layout_session")
        public static let sectionSystemDiagnostics = L10nKey(rawValue: "shell.app_shell.section_system_diagnostics")
        public static let sectionToolsAutomation = L10nKey(rawValue: "shell.app_shell.section_tools_automation")
        public static let sectionWorldAvatar = L10nKey(rawValue: "shell.app_shell.section_world_avatar")
        public static let settingsAndToolsTitle = L10nKey(rawValue: "shell.app_shell.settings_and_tools_title")
        public static let shadowDetail = L10nKey(rawValue: "shell.app_shell.shadow_detail")
        public static let teleportAction = L10nKey(rawValue: "shell.app_shell.teleport_action")
        public static let teleportHome = L10nKey(rawValue: "shell.app_shell.teleport_home")
        public static let teleportToSlurlTitle = L10nKey(rawValue: "shell.app_shell.teleport_to_slurl_title")
        public static let updates = L10nKey(rawValue: "shell.app_shell.updates")
        public static let allKeys: [L10nKey] = [accessibility, animationOverrider, appearance, assetStreaming, authenticatorCodePlaceholder, bugReports, cache, chatLogs, controls, diagnostics, director, doNotDisturb, dockedLayout, externalTeleportConfirmBody, externalTeleportGridHost, gestures, glowBloom, graphics, language, lindenBalanceUnknown, lindenBalanceValue, localRegion, lod, logOut, markAllRead, markRead, menuHideShowHud, menuLocalChat, menuToggleVoiceMute, menuWorld, messageRules, motionSmoothing, notAvailableYetTitle, notificationsCountHeader, notificationsFilter, notificationsLiveProtocolsNotice, notificationsTitle, passwordPlaceholder, privacy, quickPrefs, savedAccounts, sectionAccountCommerce, sectionAccountSystem, sectionAppearanceInterface, sectionChatPrivacy, sectionCommunicationPrivacy, sectionConnectionBackground, sectionControlsVoicePrivacy, sectionControlsWorld, sectionGraphicsRendering, sectionLayoutSession, sectionSystemDiagnostics, sectionToolsAutomation, sectionWorldAvatar, settingsAndToolsTitle, shadowDetail, teleportAction, teleportHome, teleportToSlurlTitle, updates]
    }

    public enum Appearance {
        public static let actionExportJson = L10nKey(rawValue: "shell.appearance.action_export_json")
        public static let actionImportJson = L10nKey(rawValue: "shell.appearance.action_import_json")
        public static let actionReset = L10nKey(rawValue: "shell.appearance.action_reset")
        public static let actionSave = L10nKey(rawValue: "shell.appearance.action_save")
        public static let actionShareLink = L10nKey(rawValue: "shell.appearance.action_share_link")
        public static let colorSwatchA11yLabel = L10nKey(rawValue: "shell.appearance.color_swatch_a11y_label")
        public static let colorSwatchHint = L10nKey(rawValue: "shell.appearance.color_swatch_hint")
        public static let colorTokensSection = L10nKey(rawValue: "shell.appearance.color_tokens_section")
        public static let colorTokensSubtitle = L10nKey(rawValue: "shell.appearance.color_tokens_subtitle")
        public static let dismissErrorLabel = L10nKey(rawValue: "shell.appearance.dismiss_error_label")
        public static let errorExportFailed = L10nKey(rawValue: "shell.appearance.error_export_failed")
        public static let errorImportFailed = L10nKey(rawValue: "shell.appearance.error_import_failed")
        public static let errorImportTooLarge = L10nKey(rawValue: "shell.appearance.error_import_too_large")
        public static let errorImportUnreadable = L10nKey(rawValue: "shell.appearance.error_import_unreadable")
        public static let lowContrastPairItem = L10nKey(rawValue: "shell.appearance.low_contrast_pair_item")
        public static let lowContrastSubtitle = L10nKey(rawValue: "shell.appearance.low_contrast_subtitle")
        public static let lowContrastTitle = L10nKey(rawValue: "shell.appearance.low_contrast_title")
        public static let optionalBadge = L10nKey(rawValue: "shell.appearance.optional_badge")
        public static let statusExported = L10nKey(rawValue: "shell.appearance.status_exported")
        public static let statusImported = L10nKey(rawValue: "shell.appearance.status_imported")
        public static let statusReset = L10nKey(rawValue: "shell.appearance.status_reset")
        public static let statusSaved = L10nKey(rawValue: "shell.appearance.status_saved")
        public static let structuralGeometryAndNavigationChrome = L10nKey(rawValue: "shell.appearance.structural_geometry_and_navigation_chrome")
        public static let tabCustomize = L10nKey(rawValue: "shell.appearance.tab_customize")
        public static let tabLayouts = L10nKey(rawValue: "shell.appearance.tab_layouts")
        public static let tabPalettes = L10nKey(rawValue: "shell.appearance.tab_palettes")
        public static let theLayoutPackChangesGeometry = L10nKey(rawValue: "shell.appearance.the_layout_pack_changes_geometry")
        public static let themeNameCounter = L10nKey(rawValue: "shell.appearance.theme_name_counter")
        public static let themeNameHint = L10nKey(rawValue: "shell.appearance.theme_name_hint")
        public static let themeNameLabel = L10nKey(rawValue: "shell.appearance.theme_name_label")
        public static let themeNamePlaceholder = L10nKey(rawValue: "shell.appearance.theme_name_placeholder")
        public static let themeStudioTitle = L10nKey(rawValue: "shell.appearance.theme_studio_title")
        public static let allKeys: [L10nKey] = [actionExportJson, actionImportJson, actionReset, actionSave, actionShareLink, colorSwatchA11yLabel, colorSwatchHint, colorTokensSection, colorTokensSubtitle, dismissErrorLabel, errorExportFailed, errorImportFailed, errorImportTooLarge, errorImportUnreadable, lowContrastPairItem, lowContrastSubtitle, lowContrastTitle, optionalBadge, statusExported, statusImported, statusReset, statusSaved, structuralGeometryAndNavigationChrome, tabCustomize, tabLayouts, tabPalettes, theLayoutPackChangesGeometry, themeNameCounter, themeNameHint, themeNameLabel, themeNamePlaceholder, themeStudioTitle]
    }

    public enum AssetBlacklist {
        public static let all = L10nKey(rawValue: "shell.asset_blacklist.all")
        public static let allTypes = L10nKey(rawValue: "shell.asset_blacklist.all_types")
        public static let chatAndContentOmnifilter = L10nKey(rawValue: "shell.asset_blacklist.chat_and_content_omnifilter")
        public static let clearTemporary = L10nKey(rawValue: "shell.asset_blacklist.clear_temporary")
        public static let derenderEntry = L10nKey(rawValue: "shell.asset_blacklist.derender_entry")
        public static let derenderedCount = L10nKey(rawValue: "shell.asset_blacklist.derendered_count")
        public static let derenderedEmptyDescription = L10nKey(rawValue: "shell.asset_blacklist.derendered_empty_description")
        public static let muteEntry = L10nKey(rawValue: "shell.asset_blacklist.mute_entry")
        public static let muteSyncUnavailable = L10nKey(rawValue: "shell.asset_blacklist.mute_sync_unavailable")
        public static let noDerenderedAssets = L10nKey(rawValue: "shell.asset_blacklist.no_derendered_assets")
        public static let permanent = L10nKey(rawValue: "shell.asset_blacklist.permanent")
        public static let restore = L10nKey(rawValue: "shell.asset_blacklist.restore")
        public static let restoreSessionTemporaryConfirm = L10nKey(rawValue: "shell.asset_blacklist.restore_session_temporary_confirm")
        public static let scope = L10nKey(rawValue: "shell.asset_blacklist.scope")
        public static let searchPrompt = L10nKey(rawValue: "shell.asset_blacklist.search_prompt")
        public static let session = L10nKey(rawValue: "shell.asset_blacklist.session")
        public static let sessionDerendersFooter = L10nKey(rawValue: "shell.asset_blacklist.session_derenders_footer")
        public static let temporary = L10nKey(rawValue: "shell.asset_blacklist.temporary")
        public static let title = L10nKey(rawValue: "shell.asset_blacklist.title")
        public static let allKeys: [L10nKey] = [all, allTypes, chatAndContentOmnifilter, clearTemporary, derenderEntry, derenderedCount, derenderedEmptyDescription, muteEntry, muteSyncUnavailable, noDerenderedAssets, permanent, restore, restoreSessionTemporaryConfirm, scope, searchPrompt, session, sessionDerendersFooter, temporary, title]
    }

    public enum Cache {
        public static let cache5010ThePersistentCache = L10nKey(rawValue: "shell.cache.cache_5010_the_persistent_cache")
        public static let cacheBuckets = L10nKey(rawValue: "shell.cache.cache_buckets")
        public static let cacheBudget = L10nKey(rawValue: "shell.cache.cache_budget")
        public static let clearAllCaches = L10nKey(rawValue: "shell.cache.clear_all_caches")
        public static let enableDiskCache = L10nKey(rawValue: "shell.cache.enable_disk_cache")
        public static let freeSpace = L10nKey(rawValue: "shell.cache.free_space")
        public static let localSoundsStreamingMediaTextures = L10nKey(rawValue: "shell.cache.local_sounds_streaming_media_textures")
        public static let maxTotal = L10nKey(rawValue: "shell.cache.max_total")
        public static let noteConfiguredCapExceedsCurrent = L10nKey(rawValue: "shell.cache.note_configured_cap_exceeds_current")
        public static let perAccountCacheInThe = L10nKey(rawValue: "shell.cache.per_account_cache_in_the")
        public static let used = L10nKey(rawValue: "shell.cache.used")
        public static let v256MbTo100Gb = L10nKey(rawValue: "shell.cache.v_256_mb_to_100_gb")
        public static let allKeys: [L10nKey] = [cache5010ThePersistentCache, cacheBuckets, cacheBudget, clearAllCaches, enableDiskCache, freeSpace, localSoundsStreamingMediaTextures, maxTotal, noteConfiguredCapExceedsCurrent, perAccountCacheInThe, used, v256MbTo100Gb]
    }

    public enum Calendar {
        public static let calendarSaveFallbackHint = L10nKey(rawValue: "shell.calendar.calendar_save_fallback_hint")
        public static let calendarSaved = L10nKey(rawValue: "shell.calendar.calendar_saved")
        public static let cancelReminder = L10nKey(rawValue: "shell.calendar.cancel_reminder")
        public static let cancelShort = L10nKey(rawValue: "shell.calendar.cancel_short")
        public static let chooseLeadTime = L10nKey(rawValue: "shell.calendar.choose_lead_time")
        public static let countdownEnded = L10nKey(rawValue: "shell.calendar.countdown_ended")
        public static let countdownInProgress = L10nKey(rawValue: "shell.calendar.countdown_in_progress")
        public static let countdownStartingNow = L10nKey(rawValue: "shell.calendar.countdown_starting_now")
        public static let descriptionA11y = L10nKey(rawValue: "shell.calendar.description_a11y")
        public static let descriptionOptional = L10nKey(rawValue: "shell.calendar.description_optional")
        public static let deviceLocalTimeZone = L10nKey(rawValue: "shell.calendar.device_local_time_zone")
        public static let duration = L10nKey(rawValue: "shell.calendar.duration")
        public static let enterTitleToExport = L10nKey(rawValue: "shell.calendar.enter_title_to_export")
        public static let eventDetails = L10nKey(rawValue: "shell.calendar.event_details")
        public static let eventTitle = L10nKey(rawValue: "shell.calendar.event_title")
        public static let exportAndShare = L10nKey(rawValue: "shell.calendar.export_and_share")
        public static let exportFooter = L10nKey(rawValue: "shell.calendar.export_footer")
        public static let exportSection = L10nKey(rawValue: "shell.calendar.export_section")
        public static let filename = L10nKey(rawValue: "shell.calendar.filename")
        public static let hoursCount = L10nKey(rawValue: "shell.calendar.hours_count")
        public static let hoursMinutes = L10nKey(rawValue: "shell.calendar.hours_minutes")
        public static let leadTime15Min = L10nKey(rawValue: "shell.calendar.lead_time_15_min")
        public static let leadTime1Hour = L10nKey(rawValue: "shell.calendar.lead_time_1_hour")
        public static let leadTime30Min = L10nKey(rawValue: "shell.calendar.lead_time_30_min")
        public static let localTimeLabel = L10nKey(rawValue: "shell.calendar.local_time_label")
        public static let locationA11y = L10nKey(rawValue: "shell.calendar.location_a11y")
        public static let locationAndNotes = L10nKey(rawValue: "shell.calendar.location_and_notes")
        public static let locationPlaceholder = L10nKey(rawValue: "shell.calendar.location_placeholder")
        public static let minutesCount = L10nKey(rawValue: "shell.calendar.minutes_count")
        public static let noUpcomingEvents = L10nKey(rawValue: "shell.calendar.no_upcoming_events")
        public static let notificationsDeniedNotice = L10nKey(rawValue: "shell.calendar.notifications_denied_notice")
        public static let oneHour = L10nKey(rawValue: "shell.calendar.one_hour")
        public static let remindMe = L10nKey(rawValue: "shell.calendar.remind_me")
        public static let remindMeA11y = L10nKey(rawValue: "shell.calendar.remind_me_a11y")
        public static let reminder = L10nKey(rawValue: "shell.calendar.reminder")
        public static let reminderMinutesBefore = L10nKey(rawValue: "shell.calendar.reminder_minutes_before")
        public static let reminderNone = L10nKey(rawValue: "shell.calendar.reminder_none")
        public static let reminderScheduled = L10nKey(rawValue: "shell.calendar.reminder_scheduled")
        public static let reminderSet = L10nKey(rawValue: "shell.calendar.reminder_set")
        public static let reminderSetA11y = L10nKey(rawValue: "shell.calendar.reminder_set_a11y")
        public static let saveToCalendar = L10nKey(rawValue: "shell.calendar.save_to_calendar")
        public static let saveToCalendarA11y = L10nKey(rawValue: "shell.calendar.save_to_calendar_a11y")
        public static let savedUpcomingEvents = L10nKey(rawValue: "shell.calendar.saved_upcoming_events")
        public static let sltTimeLabel = L10nKey(rawValue: "shell.calendar.slt_time_label")
        public static let sltTimeZoneName = L10nKey(rawValue: "shell.calendar.slt_time_zone_name")
        public static let snooze10Min = L10nKey(rawValue: "shell.calendar.snooze_10_min")
        public static let starts = L10nKey(rawValue: "shell.calendar.starts")
        public static let teleportNow = L10nKey(rawValue: "shell.calendar.teleport_now")
        public static let teleportNowA11y = L10nKey(rawValue: "shell.calendar.teleport_now_a11y")
        public static let useCurrentRegionSlurl = L10nKey(rawValue: "shell.calendar.use_current_region_slurl")
        public static let useSltTimeZone = L10nKey(rawValue: "shell.calendar.use_slt_time_zone")
        public static let allKeys: [L10nKey] = [calendarSaveFallbackHint, calendarSaved, cancelReminder, cancelShort, chooseLeadTime, countdownEnded, countdownInProgress, countdownStartingNow, descriptionA11y, descriptionOptional, deviceLocalTimeZone, duration, enterTitleToExport, eventDetails, eventTitle, exportAndShare, exportFooter, exportSection, filename, hoursCount, hoursMinutes, leadTime15Min, leadTime1Hour, leadTime30Min, localTimeLabel, locationA11y, locationAndNotes, locationPlaceholder, minutesCount, noUpcomingEvents, notificationsDeniedNotice, oneHour, remindMe, remindMeA11y, reminder, reminderMinutesBefore, reminderNone, reminderScheduled, reminderSet, reminderSetA11y, saveToCalendar, saveToCalendarA11y, savedUpcomingEvents, sltTimeLabel, sltTimeZoneName, snooze10Min, starts, teleportNow, teleportNowA11y, useCurrentRegionSlurl, useSltTimeZone]
    }

    public enum Camera {
        public static let cameraMode = L10nKey(rawValue: "shell.camera.camera_mode")
        public static let cameraPresets = L10nKey(rawValue: "shell.camera.camera_presets")
        public static let cameraReadOutLeapGetcamera = L10nKey(rawValue: "shell.camera.camera_read_out_leap_getcamera")
        public static let copyActivePresetIntoThe = L10nKey(rawValue: "shell.camera.copy_active_preset_into_the")
        public static let currentPose = L10nKey(rawValue: "shell.camera.current_pose")
        public static let discardEdits = L10nKey(rawValue: "shell.camera.discard_edits")
        public static let editing = L10nKey(rawValue: "shell.camera.editing")
        public static let fieldOfView = L10nKey(rawValue: "shell.camera.field_of_view")
        public static let focus = L10nKey(rawValue: "shell.camera.focus")
        public static let fov = L10nKey(rawValue: "shell.camera.fov")
        public static let leapGetcameraReadOnlyNo = L10nKey(rawValue: "shell.camera.leap_getcamera_read_only_no")
        public static let mode = L10nKey(rawValue: "shell.camera.mode")
        public static let noCameraStateYetApply = L10nKey(rawValue: "shell.camera.no_camera_state_yet_apply")
        public static let offsetsAreInYourAvatar = L10nKey(rawValue: "shell.camera.offsets_are_in_your_avatar")
        public static let position = L10nKey(rawValue: "shell.camera.position")
        public static let presetEditor = L10nKey(rawValue: "shell.camera.preset_editor")
        public static let presetName = L10nKey(rawValue: "shell.camera.preset_name")
        public static let replace = L10nKey(rawValue: "shell.camera.replace")
        public static let resetRestoresRearViewAs = L10nKey(rawValue: "shell.camera.reset_restores_rear_view_as")
        public static let resetToDefaults = L10nKey(rawValue: "shell.camera.reset_to_defaults")
        public static let saveACustomPreset = L10nKey(rawValue: "shell.camera.save_a_custom_preset")
        public static let saveApply = L10nKey(rawValue: "shell.camera.save_apply")
        public static let savePreset = L10nKey(rawValue: "shell.camera.save_preset")
        public static let savingUnderABuiltIn = L10nKey(rawValue: "shell.camera.saving_under_a_built_in")
        public static let tapAPresetToEdit = L10nKey(rawValue: "shell.camera.tap_a_preset_to_edit")
        public static let theOfficialViewerSLlagent = L10nKey(rawValue: "shell.camera.the_official_viewer_s_llagent")
        public static let unsavedEditsSavePersistsThem = L10nKey(rawValue: "shell.camera.unsaved_edits_save_persists_them")
        public static let zoom = L10nKey(rawValue: "shell.camera.zoom")
        public static let allKeys: [L10nKey] = [cameraMode, cameraPresets, cameraReadOutLeapGetcamera, copyActivePresetIntoThe, currentPose, discardEdits, editing, fieldOfView, focus, fov, leapGetcameraReadOnlyNo, mode, noCameraStateYetApply, offsetsAreInYourAvatar, position, presetEditor, presetName, replace, resetRestoresRearViewAs, resetToDefaults, saveACustomPreset, saveApply, savePreset, savingUnderABuiltIn, tapAPresetToEdit, theOfficialViewerSLlagent, unsavedEditsSavePersistsThem, zoom]
    }

    public enum Chat {
        public static let applyChannel = L10nKey(rawValue: "shell.chat.apply_channel")
        public static let channelA11y = L10nKey(rawValue: "shell.chat.channel_a11y")
        public static let channelNumberPlaceholder = L10nKey(rawValue: "shell.chat.channel_number_placeholder")
        public static let channelShort = L10nKey(rawValue: "shell.chat.channel_short")
        public static let channelValidationEmpty = L10nKey(rawValue: "shell.chat.channel_validation_empty")
        public static let channelValidationInvalid = L10nKey(rawValue: "shell.chat.channel_validation_invalid")
        public static let channelValidationOutOfRange = L10nKey(rawValue: "shell.chat.channel_validation_out_of_range")
        public static let chatChannelTitle = L10nKey(rawValue: "shell.chat.chat_channel_title")
        public static let chatCommandsGtpGthFlr = L10nKey(rawValue: "shell.chat.chat_commands_gtp_gth_flr")
        public static let chatRangeA11y = L10nKey(rawValue: "shell.chat.chat_range_a11y")
        public static let chatRangeCycleHint = L10nKey(rawValue: "shell.chat.chat_range_cycle_hint")
        public static let customChannel = L10nKey(rawValue: "shell.chat.custom_channel")
        public static let emotePrefixA11y = L10nKey(rawValue: "shell.chat.emote_prefix_a11y")
        public static let filterByResidentChannelOr = L10nKey(rawValue: "shell.chat.filter_by_resident_channel_or")
        public static let fullChat = L10nKey(rawValue: "shell.chat.full_chat")
        public static let localMessageA11y = L10nKey(rawValue: "shell.chat.local_message_a11y")
        public static let localMessageHint = L10nKey(rawValue: "shell.chat.local_message_hint")
        public static let logsA11y = L10nKey(rawValue: "shell.chat.logs_a11y")
        public static let logsButton = L10nKey(rawValue: "shell.chat.logs_button")
        public static let mentionNameA11y = L10nKey(rawValue: "shell.chat.mention_name_a11y")
        public static let mentionedYou = L10nKey(rawValue: "shell.chat.mentioned_you")
        public static let mentionedYouA11y = L10nKey(rawValue: "shell.chat.mentioned_you_a11y")
        public static let modeRangeA11y = L10nKey(rawValue: "shell.chat.mode_range_a11y")
        public static let nearbyChat = L10nKey(rawValue: "shell.chat.nearby_chat")
        public static let nearbyEmptyState = L10nKey(rawValue: "shell.chat.nearby_empty_state")
        public static let objectBadge = L10nKey(rawValue: "shell.chat.object_badge")
        public static let openProfileForNameA11y = L10nKey(rawValue: "shell.chat.open_profile_for_name_a11y")
        public static let outcomeCommandRan = L10nKey(rawValue: "shell.chat.outcome_command_ran")
        public static let outcomeMacroRan = L10nKey(rawValue: "shell.chat.outcome_macro_ran")
        public static let outcomeNotConnected = L10nKey(rawValue: "shell.chat.outcome_not_connected")
        public static let placeholderNearby = L10nKey(rawValue: "shell.chat.placeholder_nearby")
        public static let placeholderOnChannel = L10nKey(rawValue: "shell.chat.placeholder_on_channel")
        public static let quickChannels = L10nKey(rawValue: "shell.chat.quick_channels")
        public static let reattach = L10nKey(rawValue: "shell.chat.reattach")
        public static let recordLocalChatImsGroup = L10nKey(rawValue: "shell.chat.record_local_chat_ims_group")
        public static let residentFallback = L10nKey(rawValue: "shell.chat.resident_fallback")
        public static let savedPrivatelyOnThisDevice = L10nKey(rawValue: "shell.chat.saved_privately_on_this_device")
        public static let saySomething = L10nKey(rawValue: "shell.chat.say_something")
        public static let sectionPicker = L10nKey(rawValue: "shell.chat.section_picker")
        public static let segmentGroups = L10nKey(rawValue: "shell.chat.segment_groups")
        public static let segmentLocal = L10nKey(rawValue: "shell.chat.segment_local")
        public static let segmentMessages = L10nKey(rawValue: "shell.chat.segment_messages")
        public static let sendLocalChatA11y = L10nKey(rawValue: "shell.chat.send_local_chat_a11y")
        public static let sendLocalMessageA11y = L10nKey(rawValue: "shell.chat.send_local_message_a11y")
        public static let allKeys: [L10nKey] = [applyChannel, channelA11y, channelNumberPlaceholder, channelShort, channelValidationEmpty, channelValidationInvalid, channelValidationOutOfRange, chatChannelTitle, chatCommandsGtpGthFlr, chatRangeA11y, chatRangeCycleHint, customChannel, emotePrefixA11y, filterByResidentChannelOr, fullChat, localMessageA11y, localMessageHint, logsA11y, logsButton, mentionNameA11y, mentionedYou, mentionedYouA11y, modeRangeA11y, nearbyChat, nearbyEmptyState, objectBadge, openProfileForNameA11y, outcomeCommandRan, outcomeMacroRan, outcomeNotConnected, placeholderNearby, placeholderOnChannel, quickChannels, reattach, recordLocalChatImsGroup, residentFallback, savedPrivatelyOnThisDevice, saySomething, sectionPicker, segmentGroups, segmentLocal, segmentMessages, sendLocalChatA11y, sendLocalMessageA11y]
    }

    public enum Common {
        public static let active = L10nKey(rawValue: "shell.common.active")
        public static let add = L10nKey(rawValue: "shell.common.add")
        public static let apply = L10nKey(rawValue: "shell.common.apply")
        public static let copy = L10nKey(rawValue: "shell.common.copy")
        public static let create = L10nKey(rawValue: "shell.common.create")
        public static let delete = L10nKey(rawValue: "shell.common.delete")
        public static let details = L10nKey(rawValue: "shell.common.details")
        public static let disabled = L10nKey(rawValue: "shell.common.disabled")
        public static let done = L10nKey(rawValue: "shell.common.done")
        public static let down = L10nKey(rawValue: "shell.common.down")
        public static let duration = L10nKey(rawValue: "shell.common.duration")
        public static let edit = L10nKey(rawValue: "shell.common.edit")
        public static let enabled = L10nKey(rawValue: "shell.common.enabled")
        public static let format = L10nKey(rawValue: "shell.common.format")
        public static let go = L10nKey(rawValue: "shell.common.go")
        public static let ignore = L10nKey(rawValue: "shell.common.ignore")
        public static let later = L10nKey(rawValue: "shell.common.later")
        public static let name = L10nKey(rawValue: "shell.common.name")
        public static let none = L10nKey(rawValue: "shell.common.none")
        public static let notNow = L10nKey(rawValue: "shell.common.not_now")
        public static let offTitle = L10nKey(rawValue: "shell.common.off_title")
        public static let onTitle = L10nKey(rawValue: "shell.common.on_title")
        public static let play = L10nKey(rawValue: "shell.common.play")
        public static let refresh = L10nKey(rawValue: "shell.common.refresh")
        public static let remove = L10nKey(rawValue: "shell.common.remove")
        public static let reset = L10nKey(rawValue: "shell.common.reset")
        public static let share = L10nKey(rawValue: "shell.common.share")
        public static let size = L10nKey(rawValue: "shell.common.size")
        public static let status = L10nKey(rawValue: "shell.common.status")
        public static let stop = L10nKey(rawValue: "shell.common.stop")
        public static let submit = L10nKey(rawValue: "shell.common.submit")
        public static let `switch` = L10nKey(rawValue: "shell.common.switch")
        public static let title = L10nKey(rawValue: "shell.common.title")
        public static let up = L10nKey(rawValue: "shell.common.up")
        public static let allKeys: [L10nKey] = [active, add, apply, copy, create, delete, details, disabled, done, down, duration, edit, enabled, format, go, ignore, later, name, none, notNow, offTitle, onTitle, play, refresh, remove, reset, share, size, status, stop, submit, `switch`, title, up]
    }

    public enum Connected {
        public static let accessibility = L10nKey(rawValue: "shell.connected.accessibility")
        public static let appearance = L10nKey(rawValue: "shell.connected.appearance")
        public static let assetStreaming = L10nKey(rawValue: "shell.connected.asset_streaming")
        public static let automationLua = L10nKey(rawValue: "shell.connected.automation_lua")
        public static let bugReports = L10nKey(rawValue: "shell.connected.bug_reports")
        public static let camera = L10nKey(rawValue: "shell.connected.camera")
        public static let chatLogs = L10nKey(rawValue: "shell.connected.chat_logs")
        public static let controls = L10nKey(rawValue: "shell.connected.controls")
        public static let director = L10nKey(rawValue: "shell.connected.director")
        public static let dockedLayout = L10nKey(rawValue: "shell.connected.docked_layout")
        public static let externalTeleportConfirm = L10nKey(rawValue: "shell.connected.external_teleport_confirm")
        public static let gestures = L10nKey(rawValue: "shell.connected.gestures")
        public static let gridHostValue = L10nKey(rawValue: "shell.connected.grid_host_value")
        public static let lindenBalance = L10nKey(rawValue: "shell.connected.linden_balance")
        public static let lindenBalanceUnknown = L10nKey(rawValue: "shell.connected.linden_balance_unknown")
        public static let localRegion = L10nKey(rawValue: "shell.connected.local_region")
        public static let logOut = L10nKey(rawValue: "shell.connected.log_out")
        public static let loggedInAs = L10nKey(rawValue: "shell.connected.logged_in_as")
        public static let messageRules = L10nKey(rawValue: "shell.connected.message_rules")
        public static let minimap = L10nKey(rawValue: "shell.connected.minimap")
        public static let motionSmoothing = L10nKey(rawValue: "shell.connected.motion_smoothing")
        public static let openGraphicsSettings = L10nKey(rawValue: "shell.connected.open_graphics_settings")
        public static let privacy = L10nKey(rawValue: "shell.connected.privacy")
        public static let quickPrefs = L10nKey(rawValue: "shell.connected.quick_prefs")
        public static let reducedMetalFallback = L10nKey(rawValue: "shell.connected.reduced_metal_fallback")
        public static let regionValue = L10nKey(rawValue: "shell.connected.region_value")
        public static let savedAccounts = L10nKey(rawValue: "shell.connected.saved_accounts")
        public static let sessionValue = L10nKey(rawValue: "shell.connected.session_value")
        public static let shadowDetail = L10nKey(rawValue: "shell.connected.shadow_detail")
        public static let teleportSlurlTitle = L10nKey(rawValue: "shell.connected.teleport_slurl_title")
        public static let textMode = L10nKey(rawValue: "shell.connected.text_mode")
        public static let updates = L10nKey(rawValue: "shell.connected.updates")
        public static let voiceCallsAreNotWired = L10nKey(rawValue: "shell.connected.voice_calls_are_not_wired")
        public static let voiceModeration = L10nKey(rawValue: "shell.connected.voice_moderation")
        public static let worldPlaceholderA11y = L10nKey(rawValue: "shell.connected.world_placeholder_a11y")
        public static let allKeys: [L10nKey] = [accessibility, appearance, assetStreaming, automationLua, bugReports, camera, chatLogs, controls, director, dockedLayout, externalTeleportConfirm, gestures, gridHostValue, lindenBalance, lindenBalanceUnknown, localRegion, logOut, loggedInAs, messageRules, minimap, motionSmoothing, openGraphicsSettings, privacy, quickPrefs, reducedMetalFallback, regionValue, savedAccounts, sessionValue, shadowDetail, teleportSlurlTitle, textMode, updates, voiceCallsAreNotWired, voiceModeration, worldPlaceholderA11y]
    }

    public enum Contacts {
        public static let addContact = L10nKey(rawValue: "shell.contacts.add_contact")
        public static let addLocalNoteForNameA11y = L10nKey(rawValue: "shell.contacts.add_local_note_for_name_a11y")
        public static let detailsSection = L10nKey(rawValue: "shell.contacts.details_section")
        public static let editContact = L10nKey(rawValue: "shell.contacts.edit_contact")
        public static let editLocalContactNameA11y = L10nKey(rawValue: "shell.contacts.edit_local_contact_name_a11y")
        public static let editNameA11y = L10nKey(rawValue: "shell.contacts.edit_name_a11y")
        public static let emptySubtitle = L10nKey(rawValue: "shell.contacts.empty_subtitle")
        public static let gridFriendsSection = L10nKey(rawValue: "shell.contacts.grid_friends_section")
        public static let localStorageFooter = L10nKey(rawValue: "shell.contacts.local_storage_footer")
        public static let messageAction = L10nKey(rawValue: "shell.contacts.message_action")
        public static let messageNameA11y = L10nKey(rawValue: "shell.contacts.message_name_a11y")
        public static let newContact = L10nKey(rawValue: "shell.contacts.new_contact")
        public static let noSavedContacts = L10nKey(rawValue: "shell.contacts.no_saved_contacts")
        public static let notesOptional = L10nKey(rawValue: "shell.contacts.notes_optional")
        public static let notesOptionalA11y = L10nKey(rawValue: "shell.contacts.notes_optional_a11y")
        public static let offlineStatus = L10nKey(rawValue: "shell.contacts.offline_status")
        public static let onDeviceContactsSection = L10nKey(rawValue: "shell.contacts.on_device_contacts_section")
        public static let onlineStatus = L10nKey(rawValue: "shell.contacts.online_status")
        public static let openProfileForNameA11y = L10nKey(rawValue: "shell.contacts.open_profile_for_name_a11y")
        public static let openSlurlForNameA11y = L10nKey(rawValue: "shell.contacts.open_slurl_for_name_a11y")
        public static let residentName = L10nKey(rawValue: "shell.contacts.resident_name")
        public static let residentSection = L10nKey(rawValue: "shell.contacts.resident_section")
        public static let residentUuidOptional = L10nKey(rawValue: "shell.contacts.resident_uuid_optional")
        public static let residentUuidOptionalA11y = L10nKey(rawValue: "shell.contacts.resident_uuid_optional_a11y")
        public static let searchPrompt = L10nKey(rawValue: "shell.contacts.search_prompt")
        public static let slurlLinkOptional = L10nKey(rawValue: "shell.contacts.slurl_link_optional")
        public static let slurlLinkOptionalA11y = L10nKey(rawValue: "shell.contacts.slurl_link_optional_a11y")
        public static let allKeys: [L10nKey] = [
            addContact,
            addLocalNoteForNameA11y,
            detailsSection,
            editContact,
            editLocalContactNameA11y,
            editNameA11y,
            emptySubtitle,
            gridFriendsSection,
            localStorageFooter,
            messageAction,
            messageNameA11y,
            newContact,
            noSavedContacts,
            notesOptional,
            notesOptionalA11y,
            offlineStatus,
            onDeviceContactsSection,
            onlineStatus,
            openProfileForNameA11y,
            openSlurlForNameA11y,
            residentName,
            residentSection,
            residentUuidOptional,
            residentUuidOptionalA11y,
            searchPrompt,
            slurlLinkOptional,
            slurlLinkOptionalA11y,
        ]
    }

    public enum Controls {
        public static let bindEsc = L10nKey(rawValue: "shell.controls.bind_esc")
        public static let bindTab = L10nKey(rawValue: "shell.controls.bind_tab")
        public static let bindingAlreadyInUse = L10nKey(rawValue: "shell.controls.binding_already_in_use")
        public static let clearBinding = L10nKey(rawValue: "shell.controls.clear_binding")
        public static let controlStyle = L10nKey(rawValue: "shell.controls.control_style")
        public static let controllerMapping = L10nKey(rawValue: "shell.controls.controller_mapping")
        public static let gamepadCaptureHasNoEsc = L10nKey(rawValue: "shell.controls.gamepad_capture_has_no_esc")
        public static let joystickDirection = L10nKey(rawValue: "shell.controls.joystick_direction")
        public static let keyBindings = L10nKey(rawValue: "shell.controls.key_bindings")
        public static let keyBindingsAreCapturedOn = L10nKey(rawValue: "shell.controls.key_bindings_are_captured_on")
        public static let keyboardController = L10nKey(rawValue: "shell.controls.keyboard_controller")
        public static let overwrite = L10nKey(rawValue: "shell.controls.overwrite")
        public static let pressEscToCancelOr = L10nKey(rawValue: "shell.controls.press_esc_to_cancel_or")
        public static let resetControlsToViewerDefaults = L10nKey(rawValue: "shell.controls.reset_controls_to_viewer_defaults")
        public static let sensitivityAxes = L10nKey(rawValue: "shell.controls.sensitivity_axes")
        public static let theTouchJoystickIsThe = L10nKey(rawValue: "shell.controls.the_touch_joystick_is_the")
        public static let touchJoystick = L10nKey(rawValue: "shell.controls.touch_joystick")
        public static let visualControllerMapping = L10nKey(rawValue: "shell.controls.visual_controller_mapping")
        public static let allKeys: [L10nKey] = [bindEsc, bindTab, bindingAlreadyInUse, clearBinding, controlStyle, controllerMapping, gamepadCaptureHasNoEsc, joystickDirection, keyBindings, keyBindingsAreCapturedOn, keyboardController, overwrite, pressEscToCancelOr, resetControlsToViewerDefaults, sensitivityAxes, theTouchJoystickIsThe, touchJoystick, visualControllerMapping]
    }

    public enum Crash {
        public static let collectorNotConfiguredGuidance = L10nKey(rawValue: "shell.crash.collector_not_configured_guidance")
        public static let copyMarkdown = L10nKey(rawValue: "shell.crash.copy_markdown")
        public static let couldnTOpenGithubThe = L10nKey(rawValue: "shell.crash.couldn_t_open_github_the")
        public static let linkpointCrashedDuringYourPrevious = L10nKey(rawValue: "shell.crash.linkpoint_crashed_during_your_previous")
        public static let longStackTraceWillBe = L10nKey(rawValue: "shell.crash.long_stack_trace_will_be")
        public static let sendBugReport = L10nKey(rawValue: "shell.crash.send_bug_report")
        public static let upload = L10nKey(rawValue: "shell.crash.upload")
        public static let whatWereYouDoingWhen = L10nKey(rawValue: "shell.crash.what_were_you_doing_when")
        public static let allKeys: [L10nKey] = [collectorNotConfiguredGuidance, copyMarkdown, couldnTOpenGithubThe, linkpointCrashedDuringYourPrevious, longStackTraceWillBe, sendBugReport, upload, whatWereYouDoingWhen]
    }

    public enum Design {
        public static let autoReply = L10nKey(rawValue: "shell.design.auto_reply")
        public static let logOut = L10nKey(rawValue: "shell.design.log_out")
        public static let myProfile = L10nKey(rawValue: "shell.design.my_profile")
        public static let switchAltAccount = L10nKey(rawValue: "shell.design.switch_alt_account")
        public static let tpBack = L10nKey(rawValue: "shell.design.tp_back")
        public static let tpForward = L10nKey(rawValue: "shell.design.tp_forward")
        public static let allKeys: [L10nKey] = [autoReply, logOut, myProfile, switchAltAccount, tpBack, tpForward]
    }

    public enum Diagnostics {
        public static let automaticSending = L10nKey(rawValue: "shell.diagnostics.automatic_sending")
        public static let clearAll = L10nKey(rawValue: "shell.diagnostics.clear_all")
        public static let clearAllConfirmMessage = L10nKey(rawValue: "shell.diagnostics.clear_all_confirm_message")
        public static let clearAllConfirmTitle = L10nKey(rawValue: "shell.diagnostics.clear_all_confirm_title")
        public static let copiedMarkdownNotice = L10nKey(rawValue: "shell.diagnostics.copied_markdown_notice")
        public static let copySummary = L10nKey(rawValue: "shell.diagnostics.copy_summary")
        public static let endpointOverrideEmptyDefault = L10nKey(rawValue: "shell.diagnostics.endpoint_override_empty_default")
        public static let exportActions = L10nKey(rawValue: "shell.diagnostics.export_actions")
        public static let noReportsQueued = L10nKey(rawValue: "shell.diagnostics.no_reports_queued")
        public static let queuedReports = L10nKey(rawValue: "shell.diagnostics.queued_reports")
        public static let reportAProblemManually = L10nKey(rawValue: "shell.diagnostics.report_a_problem_manually")
        public static let saveLocalSnapshot = L10nKey(rawValue: "shell.diagnostics.save_local_snapshot")
        public static let sendNow = L10nKey(rawValue: "shell.diagnostics.send_now")
        public static let sentToGithub = L10nKey(rawValue: "shell.diagnostics.sent_to_github")
        public static let sessionDiagnostics = L10nKey(rawValue: "shell.diagnostics.session_diagnostics")
        public static let shareSummary = L10nKey(rawValue: "shell.diagnostics.share_summary")
        public static let summaryCopied = L10nKey(rawValue: "shell.diagnostics.summary_copied")
        public static let allKeys: [L10nKey] = [automaticSending, clearAll, clearAllConfirmMessage, clearAllConfirmTitle, copiedMarkdownNotice, copySummary, endpointOverrideEmptyDefault, exportActions, noReportsQueued, queuedReports, reportAProblemManually, saveLocalSnapshot, sendNow, sentToGithub, sessionDiagnostics, shareSummary, summaryCopied]
    }

    public enum Director {
        public static let capture = L10nKey(rawValue: "shell.director.capture")
        public static let captureKeyframe = L10nKey(rawValue: "shell.director.capture_keyframe")
        public static let catmullRom = L10nKey(rawValue: "shell.director.catmull_rom")
        public static let clearLock = L10nKey(rawValue: "shell.director.clear_lock")
        public static let curve = L10nKey(rawValue: "shell.director.curve")
        public static let deleteKeyframe = L10nKey(rawValue: "shell.director.delete_keyframe")
        public static let easeFirstLastSegment = L10nKey(rawValue: "shell.director.ease_first_last_segment")
        public static let evenSpeed = L10nKey(rawValue: "shell.director.even_speed")
        public static let focusDistanceM = L10nKey(rawValue: "shell.director.focus_distance_m")
        public static let framesPerSecond = L10nKey(rawValue: "shell.director.frames_per_second")
        public static let goToStart = L10nKey(rawValue: "shell.director.go_to_start")
        public static let hold = L10nKey(rawValue: "shell.director.hold")
        public static let holdHereUntilResume = L10nKey(rawValue: "shell.director.hold_here_until_resume")
        public static let isolationIsStoredForRound = L10nKey(rawValue: "shell.director.isolation_is_stored_for_round")
        public static let keyColor = L10nKey(rawValue: "shell.director.key_color")
        public static let keyframe = L10nKey(rawValue: "shell.director.keyframe")
        public static let loop = L10nKey(rawValue: "shell.director.loop")
        public static let newTrack = L10nKey(rawValue: "shell.director.new_track")
        public static let newTrackName = L10nKey(rawValue: "shell.director.new_track_name")
        public static let noKeyframesYetCaptureThe = L10nKey(rawValue: "shell.director.no_keyframes_yet_capture_the")
        public static let noLockSettingALock = L10nKey(rawValue: "shell.director.no_lock_setting_a_lock")
        public static let noTrackLoadedStartA = L10nKey(rawValue: "shell.director.no_track_loaded_start_a")
        public static let pictureFormat = L10nKey(rawValue: "shell.director.picture_format")
        public static let playback = L10nKey(rawValue: "shell.director.playback")
        public static let playbackNeedsASessionLog = L10nKey(rawValue: "shell.director.playback_needs_a_session_log")
        public static let recorder = L10nKey(rawValue: "shell.director.recorder")
        public static let redo = L10nKey(rawValue: "shell.director.redo")
        public static let resume = L10nKey(rawValue: "shell.director.resume")
        public static let savedTracks = L10nKey(rawValue: "shell.director.saved_tracks")
        public static let segmentDuration = L10nKey(rawValue: "shell.director.segment_duration")
        public static let straight = L10nKey(rawValue: "shell.director.straight")
        public static let tapAKeyframeChipOn = L10nKey(rawValue: "shell.director.tap_a_keyframe_chip_on")
        public static let timeline = L10nKey(rawValue: "shell.director.timeline")
        public static let totalDuration = L10nKey(rawValue: "shell.director.total_duration")
        public static let track = L10nKey(rawValue: "shell.director.track")
        public static let trackSettings = L10nKey(rawValue: "shell.director.track_settings")
        public static let undo = L10nKey(rawValue: "shell.director.undo")
        public static let v100Steps = L10nKey(rawValue: "shell.director.v_100_steps")
        public static let viewAngle = L10nKey(rawValue: "shell.director.view_angle")
        public static let allKeys: [L10nKey] = [capture, captureKeyframe, catmullRom, clearLock, curve, deleteKeyframe, easeFirstLastSegment, evenSpeed, focusDistanceM, framesPerSecond, goToStart, hold, holdHereUntilResume, isolationIsStoredForRound, keyColor, keyframe, loop, newTrack, newTrackName, noKeyframesYetCaptureThe, noLockSettingALock, noTrackLoadedStartA, pictureFormat, playback, playbackNeedsASessionLog, recorder, redo, resume, savedTracks, segmentDuration, straight, tapAKeyframeChipOn, timeline, totalDuration, track, trackSettings, undo, v100Steps, viewAngle]
    }

    public enum Docked {
        public static let acceptAttachment = L10nKey(rawValue: "shell.docked.accept_attachment")
        public static let accessMode = L10nKey(rawValue: "shell.docked.access_mode")
        public static let actions = L10nKey(rawValue: "shell.docked.actions")
        public static let activePreset = L10nKey(rawValue: "shell.docked.active_preset")
        public static let agent = L10nKey(rawValue: "shell.docked.agent")
        public static let areaFilter = L10nKey(rawValue: "shell.docked.area_filter")
        public static let areaFilterFooter = L10nKey(rawValue: "shell.docked.area_filter_footer")
        public static let areaFilterPlaceholder = L10nKey(rawValue: "shell.docked.area_filter_placeholder")
        public static let areaSearch = L10nKey(rawValue: "shell.docked.area_search")
        public static let avatar = L10nKey(rawValue: "shell.docked.avatar")
        public static let avatarPickFooter = L10nKey(rawValue: "shell.docked.avatar_pick_footer")
        public static let avatarPosition = L10nKey(rawValue: "shell.docked.avatar_position")
        public static let back = L10nKey(rawValue: "shell.docked.back")
        public static let blacklistPermanently = L10nKey(rawValue: "shell.docked.blacklist_permanently")
        public static let buyObjectUnavailable = L10nKey(rawValue: "shell.docked.buy_object_unavailable")
        public static let cameraPresets = L10nKey(rawValue: "shell.docked.camera_presets")
        public static let capabilities = L10nKey(rawValue: "shell.docked.capabilities")
        public static let captureLightingContext = L10nKey(rawValue: "shell.docked.capture_lighting_context")
        public static let captureSnapshot = L10nKey(rawValue: "shell.docked.capture_snapshot")
        public static let captureSnapshotEllipsis = L10nKey(rawValue: "shell.docked.capture_snapshot_ellipsis")
        public static let category = L10nKey(rawValue: "shell.docked.category")
        public static let chatMode = L10nKey(rawValue: "shell.docked.chat_mode")
        public static let compiledMetalMaterials = L10nKey(rawValue: "shell.docked.compiled_metal_materials")
        public static let connected = L10nKey(rawValue: "shell.docked.connected")
        public static let connection = L10nKey(rawValue: "shell.docked.connection")
        public static let consoleError = L10nKey(rawValue: "shell.docked.console_error")
        public static let consoleInput = L10nKey(rawValue: "shell.docked.console_input")
        public static let contents = L10nKey(rawValue: "shell.docked.contents")
        public static let coordX = L10nKey(rawValue: "shell.docked.coord_x")
        public static let coordY = L10nKey(rawValue: "shell.docked.coord_y")
        public static let coordZ = L10nKey(rawValue: "shell.docked.coord_z")
        public static let coordinates = L10nKey(rawValue: "shell.docked.coordinates")
        public static let copyAndWearUnavailable = L10nKey(rawValue: "shell.docked.copy_and_wear_unavailable")
        public static let copyItemUnavailable = L10nKey(rawValue: "shell.docked.copy_item_unavailable")
        public static let copyToInventoryUnavailable = L10nKey(rawValue: "shell.docked.copy_to_inventory_unavailable")
        public static let creator = L10nKey(rawValue: "shell.docked.creator")
        public static let currentLocationHeader = L10nKey(rawValue: "shell.docked.current_location_header")
        public static let currentParcelContext = L10nKey(rawValue: "shell.docked.current_parcel_context")
        public static let currentRegion = L10nKey(rawValue: "shell.docked.current_region")
        public static let customCameraPresets = L10nKey(rawValue: "shell.docked.custom_camera_presets")
        public static let decline = L10nKey(rawValue: "shell.docked.decline")
        public static let deleteInWorldObjectConfirm = L10nKey(rawValue: "shell.docked.delete_in_world_object_confirm")
        public static let deleteInWorldObjectTitle = L10nKey(rawValue: "shell.docked.delete_in_world_object_title")
        public static let deleteObject = L10nKey(rawValue: "shell.docked.delete_object")
        public static let derenderSession = L10nKey(rawValue: "shell.docked.derender_session")
        public static let description = L10nKey(rawValue: "shell.docked.description")
        public static let destinationSlurlA11y = L10nKey(rawValue: "shell.docked.destination_slurl_a11y")
        public static let deviceOnly = L10nKey(rawValue: "shell.docked.device_only")
        public static let directorTimeline = L10nKey(rawValue: "shell.docked.director_timeline")
        public static let directorTracks = L10nKey(rawValue: "shell.docked.director_tracks")
        public static let disconnected = L10nKey(rawValue: "shell.docked.disconnected")
        public static let dockedLayoutExperimentalTakesEffect = L10nKey(rawValue: "shell.docked.docked_layout_experimental_takes_effect")
        public static let editorAvailability = L10nKey(rawValue: "shell.docked.editor_availability")
        public static let eepEnvironmentStudio = L10nKey(rawValue: "shell.docked.eep_environment_studio")
        public static let enterConsoleCommand = L10nKey(rawValue: "shell.docked.enter_console_command")
        public static let environmentAndSnapshotTools = L10nKey(rawValue: "shell.docked.environment_and_snapshot_tools")
        public static let filamentPin = L10nKey(rawValue: "shell.docked.filament_pin")
        public static let filter = L10nKey(rawValue: "shell.docked.filter")
        public static let filterAll = L10nKey(rawValue: "shell.docked.filter_all")
        public static let filterAnimesh = L10nKey(rawValue: "shell.docked.filter_animesh")
        public static let filterAvatars = L10nKey(rawValue: "shell.docked.filter_avatars")
        public static let filterNearbyObjectsA11y = L10nKey(rawValue: "shell.docked.filter_nearby_objects_a11y")
        public static let filterObjects = L10nKey(rawValue: "shell.docked.filter_objects")
        public static let forSale = L10nKey(rawValue: "shell.docked.for_sale")
        public static let forSaleOnly = L10nKey(rawValue: "shell.docked.for_sale_only")
        public static let forward = L10nKey(rawValue: "shell.docked.forward")
        public static let grab = L10nKey(rawValue: "shell.docked.grab")
        public static let grabObjectA11y = L10nKey(rawValue: "shell.docked.grab_object_a11y")
        public static let grabbedName = L10nKey(rawValue: "shell.docked.grabbed_name")
        public static let grabbedObject = L10nKey(rawValue: "shell.docked.grabbed_object")
        public static let gridConsoleTitle = L10nKey(rawValue: "shell.docked.grid_console_title")
        public static let group = L10nKey(rawValue: "shell.docked.group")
        public static let groupChatLivesInThe = L10nKey(rawValue: "shell.docked.group_chat_lives_in_the")
        public static let groupNotice = L10nKey(rawValue: "shell.docked.group_notice")
        public static let groupNotices = L10nKey(rawValue: "shell.docked.group_notices")
        public static let groupNoticesCount = L10nKey(rawValue: "shell.docked.group_notices_count")
        public static let home = L10nKey(rawValue: "shell.docked.home")
        public static let inWorldObject = L10nKey(rawValue: "shell.docked.in_world_object")
        public static let inspect = L10nKey(rawValue: "shell.docked.inspect")
        public static let inspectAndBuy = L10nKey(rawValue: "shell.docked.inspect_and_buy")
        public static let kind = L10nKey(rawValue: "shell.docked.kind")
        public static let landmarksCount = L10nKey(rawValue: "shell.docked.landmarks_count")
        public static let layoutAppliesWhenZenIs = L10nKey(rawValue: "shell.docked.layout_applies_when_zen_is")
        public static let liveControls = L10nKey(rawValue: "shell.docked.live_controls")
        public static let loadedNearbyObjects = L10nKey(rawValue: "shell.docked.loaded_nearby_objects")
        public static let local = L10nKey(rawValue: "shell.docked.local")
        public static let localId = L10nKey(rawValue: "shell.docked.local_id")
        public static let localRegion = L10nKey(rawValue: "shell.docked.local_region")
        public static let localRegionFailed = L10nKey(rawValue: "shell.docked.local_region_failed")
        public static let localRegionHostingDevice = L10nKey(rawValue: "shell.docked.local_region_hosting_device")
        public static let localRegionHostingLan = L10nKey(rawValue: "shell.docked.local_region_hosting_lan")
        public static let localRegionStarting = L10nKey(rawValue: "shell.docked.local_region_starting")
        public static let localRegionStopped = L10nKey(rawValue: "shell.docked.local_region_stopped")
        public static let localSkyPreview = L10nKey(rawValue: "shell.docked.local_sky_preview")
        public static let mapMode = L10nKey(rawValue: "shell.docked.map_mode")
        public static let matchesCount = L10nKey(rawValue: "shell.docked.matches_count")
        public static let materialEditorTitle = L10nKey(rawValue: "shell.docked.material_editor_title")
        public static let materialEditorUnavailable = L10nKey(rawValue: "shell.docked.material_editor_unavailable")
        public static let materialPipeline = L10nKey(rawValue: "shell.docked.material_pipeline")
        public static let moreLegacy = L10nKey(rawValue: "shell.docked.more_legacy")
        public static let nearbyAvatars = L10nKey(rawValue: "shell.docked.nearby_avatars")
        public static let nearbyObjects = L10nKey(rawValue: "shell.docked.nearby_objects")
        public static let nearbyObjectsCount = L10nKey(rawValue: "shell.docked.nearby_objects_count")
        public static let nearbyObjectsFooter = L10nKey(rawValue: "shell.docked.nearby_objects_footer")
        public static let no = L10nKey(rawValue: "shell.docked.no")
        public static let noGroupNotices = L10nKey(rawValue: "shell.docked.no_group_notices")
        public static let noGroupNoticesYet = L10nKey(rawValue: "shell.docked.no_group_notices_yet")
        public static let noLandmarksLoaded = L10nKey(rawValue: "shell.docked.no_landmarks_loaded")
        public static let noMatchingObjects = L10nKey(rawValue: "shell.docked.no_matching_objects")
        public static let noNearbyObjects = L10nKey(rawValue: "shell.docked.no_nearby_objects")
        public static let noNearbyObjectsLoaded = L10nKey(rawValue: "shell.docked.no_nearby_objects_loaded")
        public static let noNearbyObjectsRefresh = L10nKey(rawValue: "shell.docked.no_nearby_objects_refresh")
        public static let noObjectsMatchFilter = L10nKey(rawValue: "shell.docked.no_objects_match_filter")
        public static let noViewerAlerts = L10nKey(rawValue: "shell.docked.no_viewer_alerts")
        public static let noViewerNotices = L10nKey(rawValue: "shell.docked.no_viewer_notices")
        public static let notConnected = L10nKey(rawValue: "shell.docked.not_connected")
        public static let noticesTitle = L10nKey(rawValue: "shell.docked.notices_title")
        public static let objectActionsFooter = L10nKey(rawValue: "shell.docked.object_actions_footer")
        public static let objectDetails = L10nKey(rawValue: "shell.docked.object_details")
        public static let objectKindSingle = L10nKey(rawValue: "shell.docked.object_kind_single")
        public static let objectUuid = L10nKey(rawValue: "shell.docked.object_uuid")
        public static let objectWithId = L10nKey(rawValue: "shell.docked.object_with_id")
        public static let onDeviceLocalRegion = L10nKey(rawValue: "shell.docked.on_device_local_region")
        public static let onDeviceLocalRegionFooter = L10nKey(rawValue: "shell.docked.on_device_local_region_footer")
        public static let openEepEnvironmentStudio = L10nKey(rawValue: "shell.docked.open_eep_environment_studio")
        public static let output = L10nKey(rawValue: "shell.docked.output")
        public static let overrideScope = L10nKey(rawValue: "shell.docked.override_scope")
        public static let owner = L10nKey(rawValue: "shell.docked.owner")
        public static let ownerWithName = L10nKey(rawValue: "shell.docked.owner_with_name")
        public static let panels = L10nKey(rawValue: "shell.docked.panels")
        public static let parcelAdminReadOnly = L10nKey(rawValue: "shell.docked.parcel_admin_read_only")
        public static let parcelAdministration = L10nKey(rawValue: "shell.docked.parcel_administration")
        public static let parcelDetails = L10nKey(rawValue: "shell.docked.parcel_details")
        public static let parcelProperties = L10nKey(rawValue: "shell.docked.parcel_properties")
        public static let parcelPropertiesDetail = L10nKey(rawValue: "shell.docked.parcel_properties_detail")
        public static let parcelTitle = L10nKey(rawValue: "shell.docked.parcel_title")
        public static let payLindenEllipsis = L10nKey(rawValue: "shell.docked.pay_linden_ellipsis")
        public static let payLindenPendingUuid = L10nKey(rawValue: "shell.docked.pay_linden_pending_uuid")
        public static let photoToolsAvailability = L10nKey(rawValue: "shell.docked.photo_tools_availability")
        public static let photoToolsPendingFooter = L10nKey(rawValue: "shell.docked.photo_tools_pending_footer")
        public static let photoToolsTitle = L10nKey(rawValue: "shell.docked.photo_tools_title")
        public static let photoToolsUnavailable = L10nKey(rawValue: "shell.docked.photo_tools_unavailable")
        public static let posePipeline = L10nKey(rawValue: "shell.docked.pose_pipeline")
        public static let poserJointChest = L10nKey(rawValue: "shell.docked.poser_joint_chest")
        public static let poserJointFootLeft = L10nKey(rawValue: "shell.docked.poser_joint_foot_left")
        public static let poserJointFootRight = L10nKey(rawValue: "shell.docked.poser_joint_foot_right")
        public static let poserJointHead = L10nKey(rawValue: "shell.docked.poser_joint_head")
        public static let poserJointHipLeft = L10nKey(rawValue: "shell.docked.poser_joint_hip_left")
        public static let poserJointHipRight = L10nKey(rawValue: "shell.docked.poser_joint_hip_right")
        public static let poserJointPelvis = L10nKey(rawValue: "shell.docked.poser_joint_pelvis")
        public static let poserJointSection = L10nKey(rawValue: "shell.docked.poser_joint_section")
        public static let poserJointShoulderLeft = L10nKey(rawValue: "shell.docked.poser_joint_shoulder_left")
        public static let poserJointShoulderRight = L10nKey(rawValue: "shell.docked.poser_joint_shoulder_right")
        public static let poserLocalPreviewBadge = L10nKey(rawValue: "shell.docked.poser_local_preview_badge")
        public static let poserLocalPreviewFooter = L10nKey(rawValue: "shell.docked.poser_local_preview_footer")
        public static let poserPitch = L10nKey(rawValue: "shell.docked.poser_pitch")
        public static let poserPresetHeroic = L10nKey(rawValue: "shell.docked.poser_preset_heroic")
        public static let poserPresetNeutral = L10nKey(rawValue: "shell.docked.poser_preset_neutral")
        public static let poserPresetPortrait = L10nKey(rawValue: "shell.docked.poser_preset_portrait")
        public static let poserPresetRelaxed = L10nKey(rawValue: "shell.docked.poser_preset_relaxed")
        public static let poserPresetWave = L10nKey(rawValue: "shell.docked.poser_preset_wave")
        public static let poserPresets = L10nKey(rawValue: "shell.docked.poser_presets")
        public static let poserResetAll = L10nKey(rawValue: "shell.docked.poser_reset_all")
        public static let poserResetAllDone = L10nKey(rawValue: "shell.docked.poser_reset_all_done")
        public static let poserResetJoint = L10nKey(rawValue: "shell.docked.poser_reset_joint")
        public static let poserRoll = L10nKey(rawValue: "shell.docked.poser_roll")
        public static let poserRotationSection = L10nKey(rawValue: "shell.docked.poser_rotation_section")
        public static let poserTitle = L10nKey(rawValue: "shell.docked.poser_title")
        public static let poserUnavailableFooter = L10nKey(rawValue: "shell.docked.poser_unavailable_footer")
        public static let poserYaw = L10nKey(rawValue: "shell.docked.poser_yaw")
        public static let profileTitle = L10nKey(rawValue: "shell.docked.profile_title")
        public static let profileUnavailableDetail = L10nKey(rawValue: "shell.docked.profile_unavailable_detail")
        public static let profileUnavailableTitle = L10nKey(rawValue: "shell.docked.profile_unavailable_title")
        public static let purchasePreview = L10nKey(rawValue: "shell.docked.purchase_preview")
        public static let quickActions = L10nKey(rawValue: "shell.docked.quick_actions")
        public static let recentHistoryCount = L10nKey(rawValue: "shell.docked.recent_history_count")
        public static let refresh = L10nKey(rawValue: "shell.docked.refresh")
        public static let refreshLandmarks = L10nKey(rawValue: "shell.docked.refresh_landmarks")
        public static let refreshLandmarksA11y = L10nKey(rawValue: "shell.docked.refresh_landmarks_a11y")
        public static let refreshNearbyObjects = L10nKey(rawValue: "shell.docked.refresh_nearby_objects")
        public static let refreshNearbyObjectsA11y = L10nKey(rawValue: "shell.docked.refresh_nearby_objects_a11y")
        public static let region = L10nKey(rawValue: "shell.docked.region")
        public static let regionHandle = L10nKey(rawValue: "shell.docked.region_handle")
        public static let regionOrSlurl = L10nKey(rawValue: "shell.docked.region_or_slurl")
        public static let release = L10nKey(rawValue: "shell.docked.release")
        public static let releaseObjectA11y = L10nKey(rawValue: "shell.docked.release_object_a11y")
        public static let releasedObject = L10nKey(rawValue: "shell.docked.released_object")
        public static let removeItemUnavailable = L10nKey(rawValue: "shell.docked.remove_item_unavailable")
        public static let removeTaskItemConfirm = L10nKey(rawValue: "shell.docked.remove_task_item_confirm")
        public static let removeTaskItemTitle = L10nKey(rawValue: "shell.docked.remove_task_item_title")
        public static let renderBackend = L10nKey(rawValue: "shell.docked.render_backend")
        public static let replacesTheSessionWindowS = L10nKey(rawValue: "shell.docked.replaces_the_session_window_s")
        public static let residentProfile = L10nKey(rawValue: "shell.docked.resident_profile")
        public static let run = L10nKey(rawValue: "shell.docked.run")
        public static let runCommandPrompt = L10nKey(rawValue: "shell.docked.run_command_prompt")
        public static let sale = L10nKey(rawValue: "shell.docked.sale")
        public static let saleTypeCopy = L10nKey(rawValue: "shell.docked.sale_type_copy")
        public static let selectResidentProfileHint = L10nKey(rawValue: "shell.docked.select_resident_profile_hint")
        public static let selfAvatarOnly = L10nKey(rawValue: "shell.docked.self_avatar_only")
        public static let session = L10nKey(rawValue: "shell.docked.session")
        public static let sessionTelemetry = L10nKey(rawValue: "shell.docked.session_telemetry")
        public static let shareOnLan = L10nKey(rawValue: "shell.docked.share_on_lan")
        public static let skinningDistance = L10nKey(rawValue: "shell.docked.skinning_distance")
        public static let stopAllAnimations = L10nKey(rawValue: "shell.docked.stop_all_animations")
        public static let stoppedAllAnimations = L10nKey(rawValue: "shell.docked.stopped_all_animations")
        public static let taskInventoryUnavailable = L10nKey(rawValue: "shell.docked.task_inventory_unavailable")
        public static let teleport = L10nKey(rawValue: "shell.docked.teleport")
        public static let teleportBackHistoryA11y = L10nKey(rawValue: "shell.docked.teleport_back_history_a11y")
        public static let teleportForwardHistoryA11y = L10nKey(rawValue: "shell.docked.teleport_forward_history_a11y")
        public static let teleportHomeA11y = L10nKey(rawValue: "shell.docked.teleport_home_a11y")
        public static let teleportHomeRequiresSession = L10nKey(rawValue: "shell.docked.teleport_home_requires_session")
        public static let teleportProgress = L10nKey(rawValue: "shell.docked.teleport_progress")
        public static let teleportProgressFooter = L10nKey(rawValue: "shell.docked.teleport_progress_footer")
        public static let teleportStatus = L10nKey(rawValue: "shell.docked.teleport_status")
        public static let teleportToDestinationA11y = L10nKey(rawValue: "shell.docked.teleport_to_destination_a11y")
        public static let teleportToLandmarkA11y = L10nKey(rawValue: "shell.docked.teleport_to_landmark_a11y")
        public static let teleportToNameA11y = L10nKey(rawValue: "shell.docked.teleport_to_name_a11y")
        public static let teleportToRegionHeader = L10nKey(rawValue: "shell.docked.teleport_to_region_header")
        public static let teleportingHome = L10nKey(rawValue: "shell.docked.teleporting_home")
        public static let teleportingTo = L10nKey(rawValue: "shell.docked.teleporting_to")
        public static let teleportingToCoords = L10nKey(rawValue: "shell.docked.teleporting_to_coords")
        public static let teleportingToHome = L10nKey(rawValue: "shell.docked.teleporting_to_home")
        public static let tileCapableGrid = L10nKey(rawValue: "shell.docked.tile_capable_grid")
        public static let touch = L10nKey(rawValue: "shell.docked.touch")
        public static let touchObjectA11y = L10nKey(rawValue: "shell.docked.touch_object_a11y")
        public static let touchedName = L10nKey(rawValue: "shell.docked.touched_name")
        public static let touchedObject = L10nKey(rawValue: "shell.docked.touched_object")
        public static let unavailable = L10nKey(rawValue: "shell.docked.unavailable")
        public static let unknown = L10nKey(rawValue: "shell.docked.unknown")
        public static let unknownRegion = L10nKey(rawValue: "shell.docked.unknown_region")
        public static let vectorGrid = L10nKey(rawValue: "shell.docked.vector_grid")
        public static let viewerNotices = L10nKey(rawValue: "shell.docked.viewer_notices")
        public static let viewerNoticesCount = L10nKey(rawValue: "shell.docked.viewer_notices_count")
        public static let voiceChannel = L10nKey(rawValue: "shell.docked.voice_channel")
        public static let voiceModerator = L10nKey(rawValue: "shell.docked.voice_moderator")
        public static let yes = L10nKey(rawValue: "shell.docked.yes")
        public static let yourBalance = L10nKey(rawValue: "shell.docked.your_balance")
        public static let allKeys: [L10nKey] = [acceptAttachment, accessMode, actions, activePreset, agent, areaFilter, areaFilterFooter, areaFilterPlaceholder, areaSearch, avatar, avatarPickFooter, avatarPosition, back, blacklistPermanently, buyObjectUnavailable, cameraPresets, capabilities, captureLightingContext, captureSnapshot, captureSnapshotEllipsis, category, chatMode, compiledMetalMaterials, connected, connection, consoleError, consoleInput, contents, coordX, coordY, coordZ, coordinates, copyAndWearUnavailable, copyItemUnavailable, copyToInventoryUnavailable, creator, currentLocationHeader, currentParcelContext, currentRegion, customCameraPresets, decline, deleteInWorldObjectConfirm, deleteInWorldObjectTitle, deleteObject, derenderSession, description, destinationSlurlA11y, deviceOnly, directorTimeline, directorTracks, disconnected, dockedLayoutExperimentalTakesEffect, editorAvailability, eepEnvironmentStudio, enterConsoleCommand, environmentAndSnapshotTools, filamentPin, filter, filterAll, filterAnimesh, filterAvatars, filterNearbyObjectsA11y, filterObjects, forSale, forSaleOnly, forward, grab, grabObjectA11y, grabbedName, grabbedObject, gridConsoleTitle, group, groupChatLivesInThe, groupNotice, groupNotices, groupNoticesCount, home, inWorldObject, inspect, inspectAndBuy, kind, landmarksCount, layoutAppliesWhenZenIs, liveControls, loadedNearbyObjects, local, localId, localRegion, localRegionFailed, localRegionHostingDevice, localRegionHostingLan, localRegionStarting, localRegionStopped, localSkyPreview, mapMode, matchesCount, materialEditorTitle, materialEditorUnavailable, materialPipeline, moreLegacy, nearbyAvatars, nearbyObjects, nearbyObjectsCount, nearbyObjectsFooter, no, noGroupNotices, noGroupNoticesYet, noLandmarksLoaded, noMatchingObjects, noNearbyObjects, noNearbyObjectsLoaded, noNearbyObjectsRefresh, noObjectsMatchFilter, noViewerAlerts, noViewerNotices, notConnected, noticesTitle, objectActionsFooter, objectDetails, objectKindSingle, objectUuid, objectWithId, onDeviceLocalRegion, onDeviceLocalRegionFooter, openEepEnvironmentStudio, output, overrideScope, owner, ownerWithName, panels, parcelAdminReadOnly, parcelAdministration, parcelDetails, parcelProperties, parcelPropertiesDetail, parcelTitle, payLindenEllipsis, payLindenPendingUuid, photoToolsAvailability, photoToolsPendingFooter, photoToolsTitle, photoToolsUnavailable, posePipeline, poserJointChest, poserJointFootLeft, poserJointFootRight, poserJointHead, poserJointHipLeft, poserJointHipRight, poserJointPelvis, poserJointSection, poserJointShoulderLeft, poserJointShoulderRight, poserLocalPreviewBadge, poserLocalPreviewFooter, poserPitch, poserPresetHeroic, poserPresetNeutral, poserPresetPortrait, poserPresetRelaxed, poserPresetWave, poserPresets, poserResetAll, poserResetAllDone, poserResetJoint, poserRoll, poserRotationSection, poserTitle, poserUnavailableFooter, poserYaw, profileTitle, profileUnavailableDetail, profileUnavailableTitle, purchasePreview, quickActions, recentHistoryCount, refresh, refreshLandmarks, refreshLandmarksA11y, refreshNearbyObjects, refreshNearbyObjectsA11y, region, regionHandle, regionOrSlurl, release, releaseObjectA11y, releasedObject, removeItemUnavailable, removeTaskItemConfirm, removeTaskItemTitle, renderBackend, replacesTheSessionWindowS, residentProfile, run, runCommandPrompt, sale, saleTypeCopy, selectResidentProfileHint, selfAvatarOnly, session, sessionTelemetry, shareOnLan, skinningDistance, stopAllAnimations, stoppedAllAnimations, taskInventoryUnavailable, teleport, teleportBackHistoryA11y, teleportForwardHistoryA11y, teleportHomeA11y, teleportHomeRequiresSession, teleportProgress, teleportProgressFooter, teleportStatus, teleportToDestinationA11y, teleportToLandmarkA11y, teleportToNameA11y, teleportToRegionHeader, teleportingHome, teleportingTo, teleportingToCoords, teleportingToHome, tileCapableGrid, touch, touchObjectA11y, touchedName, touchedObject, unavailable, unknown, unknownRegion, vectorGrid, viewerNotices, viewerNoticesCount, voiceChannel, voiceModerator, yes, yourBalance]
    }

    public enum Gamepad {
        public static let clearPad = L10nKey(rawValue: "shell.gamepad.clear_pad")
        public static let controllerDiagram = L10nKey(rawValue: "shell.gamepad.controller_diagram")
        public static let controllerPreset = L10nKey(rawValue: "shell.gamepad.controller_preset")
        public static let leftStickHorizontalAxis = L10nKey(rawValue: "shell.gamepad.left_stick_horizontal_axis")
        public static let liveCapturePressAPad = L10nKey(rawValue: "shell.gamepad.live_capture_press_a_pad")
        public static let liveController = L10nKey(rawValue: "shell.gamepad.live_controller")
        public static let restore = L10nKey(rawValue: "shell.gamepad.restore")
        public static let restoreSlStandard = L10nKey(rawValue: "shell.gamepad.restore_sl_standard")
        public static let theDiagramEditsTheSame = L10nKey(rawValue: "shell.gamepad.the_diagram_edits_the_same")
        public static let thisReplacesTheCurrentController = L10nKey(rawValue: "shell.gamepad.this_replaces_the_current_controller")
        public static let unbind = L10nKey(rawValue: "shell.gamepad.unbind")
        public static let unbound = L10nKey(rawValue: "shell.gamepad.unbound")
        public static let allKeys: [L10nKey] = [clearPad, controllerDiagram, controllerPreset, leftStickHorizontalAxis, liveCapturePressAPad, liveController, restore, restoreSlStandard, theDiagramEditsTheSame, thisReplacesTheCurrentController, unbind, unbound]
    }

    public enum Gestures {
        public static let gesturePlayNeedsTheAsset = L10nKey(rawValue: "shell.gestures.gesture_play_needs_the_asset")
        public static let noGesturesInTheLoaded = L10nKey(rawValue: "shell.gestures.no_gestures_in_the_loaded")
        public static let allKeys: [L10nKey] = [gesturePlayNeedsTheAsset, noGesturesInTheLoaded]
    }

    public enum Glow {
        public static let bloomFiresOnAnyPixel = L10nKey(rawValue: "shell.glow.bloom_fires_on_any_pixel")
        public static let glowBloom = L10nKey(rawValue: "shell.glow.glow_bloom")
        public static let graphics = L10nKey(rawValue: "shell.glow.graphics")
        public static let allKeys: [L10nKey] = [bloomFiresOnAnyPixel, glowBloom, graphics]
    }

    public enum Graphics {
        public static let adaptiveDisabledDetail = L10nKey(rawValue: "settings.graphics.adaptive.disabled_detail")
        public static let adaptiveEnabledDetail = L10nKey(rawValue: "settings.graphics.adaptive.enabled_detail")
        public static let adaptiveQuality = L10nKey(rawValue: "shell.graphics.adaptive_quality")
        public static let adaptiveQualityDeltafps = L10nKey(rawValue: "shell.graphics.adaptive_quality_deltafps")
        public static let animatedNorthernLightsCurtainsAcross = L10nKey(rawValue: "shell.graphics.animated_northern_lights_curtains_across")
        public static let atmosphericFogDensity = L10nKey(rawValue: "shell.graphics.atmospheric_fog_density")
        public static let auroraAtmosphereShaders = L10nKey(rawValue: "shell.graphics.aurora_atmosphere_shaders")
        public static let batterySaverCapsTheFrame = L10nKey(rawValue: "shell.graphics.battery_saver_caps_the_frame")
        public static let bloomGlowStrength = L10nKey(rawValue: "shell.graphics.bloom_glow_strength")
        public static let capsSimultaneousVisibleObjectsClosest = L10nKey(rawValue: "shell.graphics.caps_simultaneous_visible_objects_closest")
        public static let crepuscularRadialLightShaftsAround = L10nKey(rawValue: "shell.graphics.crepuscular_radial_light_shafts_around")
        public static let dynamicResolutionScaling = L10nKey(rawValue: "shell.graphics.dynamic_resolution_scaling")
        public static let general = L10nKey(rawValue: "shell.graphics.general")
        public static let godRayIntensity = L10nKey(rawValue: "shell.graphics.god_ray_intensity")
        public static let hapticFeedback = L10nKey(rawValue: "shell.graphics.haptic_feedback")
        public static let maxRenderedObjects = L10nKey(rawValue: "shell.graphics.max_rendered_objects")
        public static let meshAvatars = L10nKey(rawValue: "shell.graphics.mesh_avatars")
        public static let nightTwilightSkyAurora = L10nKey(rawValue: "shell.graphics.night_twilight_sky_aurora")
        public static let objectMeshDetailLodFactor = L10nKey(rawValue: "shell.graphics.object_mesh_detail_lod_factor")
        public static let performanceVsQuality = L10nKey(rawValue: "shell.graphics.performance_vs_quality")
        public static let powerEfficiencyAdaptiveVSync = L10nKey(rawValue: "shell.graphics.power_efficiency_adaptive_v_sync")
        public static let predictiveTexturePreloading = L10nKey(rawValue: "shell.graphics.predictive_texture_preloading")
        public static let presetNameEGClubbing = L10nKey(rawValue: "shell.graphics.preset_name_e_g_clubbing")
        public static let progressiveAvatarLoadIn = L10nKey(rawValue: "shell.graphics.progressive_avatar_load_in")
        public static let qualityAndSpeedLowTo = L10nKey(rawValue: "shell.graphics.quality_and_speed_low_to")
        public static let resetGraphicsToRecommendedMid = L10nKey(rawValue: "shell.graphics.reset_graphics_to_recommended_mid")
        public static let saveCustomGraphicsProfilesE = L10nKey(rawValue: "shell.graphics.save_custom_graphics_profiles_e")
        public static let savedGraphicsPresets = L10nKey(rawValue: "shell.graphics.saved_graphics_presets")
        public static let scalesHeightAwareAtmosphericHaze = L10nKey(rawValue: "shell.graphics.scales_height_aware_atmospheric_haze")
        public static let skyAuroraIntensity = L10nKey(rawValue: "shell.graphics.sky_aurora_intensity")
        public static let storeYourCurrentDrawDistance = L10nKey(rawValue: "shell.graphics.store_your_current_draw_distance")
        public static let streamsYourAvatarNearbyResidents = L10nKey(rawValue: "shell.graphics.streams_your_avatar_nearby_residents")
        public static let sunMoonGodRays = L10nKey(rawValue: "shell.graphics.sun_moon_god_rays")
        public static let switchBetweenFullMetalFilament = L10nKey(rawValue: "shell.graphics.switch_between_full_metal_filament")
        public static let v3dRenderEngine = L10nKey(rawValue: "shell.graphics.v_3d_render_engine")
        public static let v3dRenderEngine2 = L10nKey(rawValue: "shell.graphics.v_3d_render_engine_2")
        public static let vSyncFramePacing = L10nKey(rawValue: "shell.graphics.v_sync_frame_pacing")
        public static let vSyncMode = L10nKey(rawValue: "shell.graphics.v_sync_mode")
        public static let visibilityHorizonForPrimsMeshes = L10nKey(rawValue: "shell.graphics.visibility_horizon_for_prims_meshes")
        public static let allKeys: [L10nKey] = [adaptiveDisabledDetail, adaptiveEnabledDetail, adaptiveQuality, adaptiveQualityDeltafps, animatedNorthernLightsCurtainsAcross, atmosphericFogDensity, auroraAtmosphereShaders, batterySaverCapsTheFrame, bloomGlowStrength, capsSimultaneousVisibleObjectsClosest, crepuscularRadialLightShaftsAround, dynamicResolutionScaling, general, godRayIntensity, hapticFeedback, maxRenderedObjects, meshAvatars, nightTwilightSkyAurora, objectMeshDetailLodFactor, performanceVsQuality, powerEfficiencyAdaptiveVSync, predictiveTexturePreloading, presetNameEGClubbing, progressiveAvatarLoadIn, qualityAndSpeedLowTo, resetGraphicsToRecommendedMid, saveCustomGraphicsProfilesE, savedGraphicsPresets, scalesHeightAwareAtmosphericHaze, skyAuroraIntensity, storeYourCurrentDrawDistance, streamsYourAvatarNearbyResidents, sunMoonGodRays, switchBetweenFullMetalFilament, v3dRenderEngine, v3dRenderEngine2, vSyncFramePacing, vSyncMode, visibilityHorizonForPrimsMeshes]
    }

    public enum Groups {
        public static let addEventIcs = L10nKey(rawValue: "shell.groups.add_event_ics")
        public static let confirmPayFee = L10nKey(rawValue: "shell.groups.confirm_pay_fee")
        public static let declined = L10nKey(rawValue: "shell.groups.declined")
        public static let exportIcs = L10nKey(rawValue: "shell.groups.export_ics")
        public static let groupChatInvitation = L10nKey(rawValue: "shell.groups.group_chat_invitation")
        public static let groupSessionJoinedMessagesSent = L10nKey(rawValue: "shell.groups.group_session_joined_messages_sent")
        public static let join = L10nKey(rawValue: "shell.groups.join")
        public static let leave = L10nKey(rawValue: "shell.groups.leave")
        public static let live = L10nKey(rawValue: "shell.groups.live")
        public static let noGroupsYetJoinA = L10nKey(rawValue: "shell.groups.no_groups_yet_join_a")
        public static let paidInviteBalanceAfterLabel = L10nKey(rawValue: "shell.groups.paid_invite_balance_after_label")
        public static let paidInviteCurrentBalanceLabel = L10nKey(rawValue: "shell.groups.paid_invite_current_balance_label")
        public static let paidInviteFeeLabel = L10nKey(rawValue: "shell.groups.paid_invite_fee_label")
        public static let paidInviteGroupLabel = L10nKey(rawValue: "shell.groups.paid_invite_group_label")
        public static let paidInviteHeading = L10nKey(rawValue: "shell.groups.paid_invite_heading")
        public static let paidInviteInviterLabel = L10nKey(rawValue: "shell.groups.paid_invite_inviter_label")
        public static let paidInviteMessageLabel = L10nKey(rawValue: "shell.groups.paid_invite_message_label")
        public static let paidInviteTitle = L10nKey(rawValue: "shell.groups.paid_invite_title")
        public static let saveAttachment = L10nKey(rawValue: "shell.groups.save_attachment")
        public static let savedToInventory = L10nKey(rawValue: "shell.groups.saved_to_inventory")
        public static let sessionInvitations = L10nKey(rawValue: "shell.groups.session_invitations")
        public static let snoozeFor1Hour = L10nKey(rawValue: "shell.groups.snooze_for_1_hour")
        public static let snoozeFor8Hours = L10nKey(rawValue: "shell.groups.snooze_for_8_hours")
        public static let snoozeUntilITurnIt = L10nKey(rawValue: "shell.groups.snooze_until_i_turn_it")
        public static let turnSnoozeOff = L10nKey(rawValue: "shell.groups.turn_snooze_off")
        public static let allKeys: [L10nKey] = [addEventIcs, confirmPayFee, declined, exportIcs, groupChatInvitation, groupSessionJoinedMessagesSent, join, leave, live, noGroupsYetJoinA, paidInviteBalanceAfterLabel, paidInviteCurrentBalanceLabel, paidInviteFeeLabel, paidInviteGroupLabel, paidInviteHeading, paidInviteInviterLabel, paidInviteMessageLabel, paidInviteTitle, saveAttachment, savedToInventory, sessionInvitations, snoozeFor1Hour, snoozeFor8Hours, snoozeUntilITurnIt, turnSnoozeOff]
    }

    public enum Help {
        public static let aboutSection = L10nKey(rawValue: "shell.help.about_section")
        public static let copySystemInfo = L10nKey(rawValue: "shell.help.copy_system_info")
        public static let diagnosticsAndReportsSection = L10nKey(rawValue: "shell.help.diagnostics_and_reports_section")
        public static let disclosureSection = L10nKey(rawValue: "shell.help.disclosure_section")
        public static let gridLabel = L10nKey(rawValue: "shell.help.grid_label")
        public static let notConnected = L10nKey(rawValue: "shell.help.not_connected")
        public static let openBugReports = L10nKey(rawValue: "shell.help.open_bug_reports")
        public static let openDiagnostics = L10nKey(rawValue: "shell.help.open_diagnostics")
        public static let openGithubRepository = L10nKey(rawValue: "shell.help.open_github_repository")
        public static let regionLabel = L10nKey(rawValue: "shell.help.region_label")
        public static let rendererLabel = L10nKey(rawValue: "shell.help.renderer_label")
        public static let reportIssueOnGithub = L10nKey(rawValue: "shell.help.report_issue_on_github")
        public static let shareSystemInfo = L10nKey(rawValue: "shell.help.share_system_info")
        public static let supportLinksSection = L10nKey(rawValue: "shell.help.support_links_section")
        public static let systemInfoCopied = L10nKey(rawValue: "shell.help.system_info_copied")
        public static let title = L10nKey(rawValue: "shell.help.title")
        public static let versionLabel = L10nKey(rawValue: "shell.help.version_label")
        public static let allKeys: [L10nKey] = [aboutSection, copySystemInfo, diagnosticsAndReportsSection, disclosureSection, gridLabel, notConnected, openBugReports, openDiagnostics, openGithubRepository, regionLabel, rendererLabel, reportIssueOnGithub, shareSystemInfo, supportLinksSection, systemInfoCopied, title, versionLabel]
    }

    public enum Inventory {
        public static let alpha = L10nKey(rawValue: "shell.inventory.alpha")
        public static let confirmToStartTeleportingTo = L10nKey(rawValue: "shell.inventory.confirm_to_start_teleporting_to")
        public static let deletePermanently = L10nKey(rawValue: "shell.inventory.delete_permanently")
        public static let deletePermanently2 = L10nKey(rawValue: "shell.inventory.delete_permanently_2")
        public static let editNotecard = L10nKey(rawValue: "shell.inventory.edit_notecard")
        public static let embeddedSlurlDestinations = L10nKey(rawValue: "shell.inventory.embedded_slurl_destinations")
        public static let filterDestinationFolders = L10nKey(rawValue: "shell.inventory.filter_destination_folders")
        public static let folderName = L10nKey(rawValue: "shell.inventory.folder_name")
        public static let moveToFolder = L10nKey(rawValue: "shell.inventory.move_to_folder")
        public static let moveToTrash = L10nKey(rawValue: "shell.inventory.move_to_trash")
        public static let newFolder = L10nKey(rawValue: "shell.inventory.new_folder")
        public static let newName = L10nKey(rawValue: "shell.inventory.new_name")
        public static let noMatchingDestinationFolders = L10nKey(rawValue: "shell.inventory.no_matching_destination_folders")
        public static let notecardTitle = L10nKey(rawValue: "shell.inventory.notecard_title")
        public static let playGesture = L10nKey(rawValue: "shell.inventory.play_gesture")
        public static let protectedSystemFoldersCannotBe = L10nKey(rawValue: "shell.inventory.protected_system_folders_cannot_be")
        public static let readNotecard = L10nKey(rawValue: "shell.inventory.read_notecard")
        public static let rename = L10nKey(rawValue: "shell.inventory.rename")
        public static let rezzesBoxCopiesContentsInto = L10nKey(rawValue: "shell.inventory.rezzes_box_copies_contents_into")
        public static let searchLoadedFoldersItems = L10nKey(rawValue: "shell.inventory.search_loaded_folders_items")
        public static let teleportToLandmark = L10nKey(rawValue: "shell.inventory.teleport_to_landmark")
        public static let thisLandmarkHasNoDestination = L10nKey(rawValue: "shell.inventory.this_landmark_has_no_destination")
        public static let unpackBoxRezCopyContents = L10nKey(rawValue: "shell.inventory.unpack_box_rez_copy_contents")
        public static let allKeys: [L10nKey] = [alpha, confirmToStartTeleportingTo, deletePermanently, deletePermanently2, editNotecard, embeddedSlurlDestinations, filterDestinationFolders, folderName, moveToFolder, moveToTrash, newFolder, newName, noMatchingDestinationFolders, notecardTitle, playGesture, protectedSystemFoldersCannotBe, readNotecard, rename, rezzesBoxCopiesContentsInto, searchLoadedFoldersItems, teleportToLandmark, thisLandmarkHasNoDestination, unpackBoxRezCopyContents]
    }

    public enum InventoryExt {
        public static let activateGesture = L10nKey(rawValue: "shell.inventory_ext.activate_gesture")
        public static let addAction = L10nKey(rawValue: "shell.inventory_ext.add_action")
        public static let attachAction = L10nKey(rawValue: "shell.inventory_ext.attach_action")
        public static let attachItemTitle = L10nKey(rawValue: "shell.inventory_ext.attach_item_title")
        public static let attachModePicker = L10nKey(rawValue: "shell.inventory_ext.attach_mode_picker")
        public static let bodyPointsSection = L10nKey(rawValue: "shell.inventory_ext.body_points_section")
        public static let cancelDeepSearch = L10nKey(rawValue: "shell.inventory_ext.cancel_deep_search")
        public static let chipAnimation = L10nKey(rawValue: "shell.inventory_ext.chip_animation")
        public static let chipClothing = L10nKey(rawValue: "shell.inventory_ext.chip_clothing")
        public static let chipGesture = L10nKey(rawValue: "shell.inventory_ext.chip_gesture")
        public static let chipLandmark = L10nKey(rawValue: "shell.inventory_ext.chip_landmark")
        public static let chipNotecard = L10nKey(rawValue: "shell.inventory_ext.chip_notecard")
        public static let chipObject = L10nKey(rawValue: "shell.inventory_ext.chip_object")
        public static let chipScript = L10nKey(rawValue: "shell.inventory_ext.chip_script")
        public static let chipSound = L10nKey(rawValue: "shell.inventory_ext.chip_sound")
        public static let chipTexture = L10nKey(rawValue: "shell.inventory_ext.chip_texture")
        public static let deactivateGesture = L10nKey(rawValue: "shell.inventory_ext.deactivate_gesture")
        public static let deletePermanentlyMessage = L10nKey(rawValue: "shell.inventory_ext.delete_permanently_message")
        public static let deletePermanentlyTitle = L10nKey(rawValue: "shell.inventory_ext.delete_permanently_title")
        public static let deleteSelectedA11y = L10nKey(rawValue: "shell.inventory_ext.delete_selected_a11y")
        public static let deleteSelectedManyMessage = L10nKey(rawValue: "shell.inventory_ext.delete_selected_many_message")
        public static let deleteSelectedOneMessage = L10nKey(rawValue: "shell.inventory_ext.delete_selected_one_message")
        public static let deleteSelectedTitle = L10nKey(rawValue: "shell.inventory_ext.delete_selected_title")
        public static let deliveryCheckSection = L10nKey(rawValue: "shell.inventory_ext.delivery_check_section")
        public static let detachAction = L10nKey(rawValue: "shell.inventory_ext.detach_action")
        public static let doneSelectingA11y = L10nKey(rawValue: "shell.inventory_ext.done_selecting_a11y")
        public static let emptyTrashAction = L10nKey(rawValue: "shell.inventory_ext.empty_trash_action")
        public static let emptyTrashEllipsis = L10nKey(rawValue: "shell.inventory_ext.empty_trash_ellipsis")
        public static let emptyTrashMessage = L10nKey(rawValue: "shell.inventory_ext.empty_trash_message")
        public static let emptyTrashTitle = L10nKey(rawValue: "shell.inventory_ext.empty_trash_title")
        public static let filterA11y = L10nKey(rawValue: "shell.inventory_ext.filter_a11y")
        public static let friendOnlineSubtitle = L10nKey(rawValue: "shell.inventory_ext.friend_online_subtitle")
        public static let friendSubtitle = L10nKey(rawValue: "shell.inventory_ext.friend_subtitle")
        public static let giveDeniedInTrash = L10nKey(rawValue: "shell.inventory_ext.give_denied_in_trash")
        public static let giveDeniedInvalidRecipient = L10nKey(rawValue: "shell.inventory_ext.give_denied_invalid_recipient")
        public static let giveDeniedIsLink = L10nKey(rawValue: "shell.inventory_ext.give_denied_is_link")
        public static let giveDeniedNoTransfer = L10nKey(rawValue: "shell.inventory_ext.give_denied_no_transfer")
        public static let giveDeniedNotConnected = L10nKey(rawValue: "shell.inventory_ext.give_denied_not_connected")
        public static let giveDeniedSelf = L10nKey(rawValue: "shell.inventory_ext.give_denied_self")
        public static let giveItemAction = L10nKey(rawValue: "shell.inventory_ext.give_item_action")
        public static let giveNoCopyConfirm = L10nKey(rawValue: "shell.inventory_ext.give_no_copy_confirm")
        public static let giveNoCopyMessage = L10nKey(rawValue: "shell.inventory_ext.give_no_copy_message")
        public static let giveNoCopyTitle = L10nKey(rawValue: "shell.inventory_ext.give_no_copy_title")
        public static let giveReadyToOffer = L10nKey(rawValue: "shell.inventory_ext.give_ready_to_offer")
        public static let giveToRecipientAction = L10nKey(rawValue: "shell.inventory_ext.give_to_recipient_action")
        public static let giveToResidentEllipsis = L10nKey(rawValue: "shell.inventory_ext.give_to_resident_ellipsis")
        public static let giveToResidentTitle = L10nKey(rawValue: "shell.inventory_ext.give_to_resident_title")
        public static let hudPointsSection = L10nKey(rawValue: "shell.inventory_ext.hud_points_section")
        public static let insideFolder = L10nKey(rawValue: "shell.inventory_ext.inside_folder")
        public static let inventoryMode = L10nKey(rawValue: "shell.inventory_ext.inventory_mode")
        public static let inventoryRootFallback = L10nKey(rawValue: "shell.inventory_ext.inventory_root_fallback")
        public static let itemSection = L10nKey(rawValue: "shell.inventory_ext.item_section")
        public static let modeAll = L10nKey(rawValue: "shell.inventory_ext.mode_all")
        public static let modeHeader = L10nKey(rawValue: "shell.inventory_ext.mode_header")
        public static let modeRecent = L10nKey(rawValue: "shell.inventory_ext.mode_recent")
        public static let moveAction = L10nKey(rawValue: "shell.inventory_ext.move_action")
        public static let moveSelectedA11y = L10nKey(rawValue: "shell.inventory_ext.move_selected_a11y")
        public static let moveToTrashManyMessage = L10nKey(rawValue: "shell.inventory_ext.move_to_trash_many_message")
        public static let moveToTrashOneMessage = L10nKey(rawValue: "shell.inventory_ext.move_to_trash_one_message")
        public static let moveToTrashTitle = L10nKey(rawValue: "shell.inventory_ext.move_to_trash_title")
        public static let nearbySubtitle = L10nKey(rawValue: "shell.inventory_ext.nearby_subtitle")
        public static let noRecipientsAvailable = L10nKey(rawValue: "shell.inventory_ext.no_recipients_available")
        public static let notecardEmpty = L10nKey(rawValue: "shell.inventory_ext.notecard_empty")
        public static let refreshFolder = L10nKey(rawValue: "shell.inventory_ext.refresh_folder")
        public static let replaceAction = L10nKey(rawValue: "shell.inventory_ext.replace_action")
        public static let searchUnloadedMany = L10nKey(rawValue: "shell.inventory_ext.search_unloaded_many")
        public static let searchUnloadedOne = L10nKey(rawValue: "shell.inventory_ext.search_unloaded_one")
        public static let searchingUnloadedFolders = L10nKey(rawValue: "shell.inventory_ext.searching_unloaded_folders")
        public static let searchingUnloadedFoldersValue = L10nKey(rawValue: "shell.inventory_ext.searching_unloaded_folders_value")
        public static let searchingUnloadedProgress = L10nKey(rawValue: "shell.inventory_ext.searching_unloaded_progress")
        public static let selectAction = L10nKey(rawValue: "shell.inventory_ext.select_action")
        public static let selectAllAction = L10nKey(rawValue: "shell.inventory_ext.select_all_action")
        public static let selectItemsA11y = L10nKey(rawValue: "shell.inventory_ext.select_items_a11y")
        public static let selectRecipientSection = L10nKey(rawValue: "shell.inventory_ext.select_recipient_section")
        public static let selectedCount = L10nKey(rawValue: "shell.inventory_ext.selected_count")
        public static let shareNoCopyMessage = L10nKey(rawValue: "shell.inventory_ext.share_no_copy_message")
        public static let shareNoCopyTitle = L10nKey(rawValue: "shell.inventory_ext.share_no_copy_title")
        public static let shareSelectedManyTitle = L10nKey(rawValue: "shell.inventory_ext.share_selected_many_title")
        public static let shareSelectedOneTitle = L10nKey(rawValue: "shell.inventory_ext.share_selected_one_title")
        public static let sortAZ = L10nKey(rawValue: "shell.inventory_ext.sort_az")
        public static let sortAZA11y = L10nKey(rawValue: "shell.inventory_ext.sort_az_a11y")
        public static let sortNewest = L10nKey(rawValue: "shell.inventory_ext.sort_newest")
        public static let sortNewestA11y = L10nKey(rawValue: "shell.inventory_ext.sort_newest_a11y")
        public static let takeOffAction = L10nKey(rawValue: "shell.inventory_ext.take_off_action")
        public static let teleportDestinationLabel = L10nKey(rawValue: "shell.inventory_ext.teleport_destination_label")
        public static let teleportToLandmarkTitle = L10nKey(rawValue: "shell.inventory_ext.teleport_to_landmark_title")
        public static let thisResidentFallback = L10nKey(rawValue: "shell.inventory_ext.this_resident_fallback")
        public static let trashAction = L10nKey(rawValue: "shell.inventory_ext.trash_action")
        public static let trashSelectedA11y = L10nKey(rawValue: "shell.inventory_ext.trash_selected_a11y")
        public static let unloadedNotInRecentMany = L10nKey(rawValue: "shell.inventory_ext.unloaded_not_in_recent_many")
        public static let unloadedNotInRecentOne = L10nKey(rawValue: "shell.inventory_ext.unloaded_not_in_recent_one")
        public static let wearAction = L10nKey(rawValue: "shell.inventory_ext.wear_action")
        public static let window24Hours = L10nKey(rawValue: "shell.inventory_ext.window_24_hours")
        public static let window30Days = L10nKey(rawValue: "shell.inventory_ext.window_30_days")
        public static let window7Days = L10nKey(rawValue: "shell.inventory_ext.window_7_days")
        public static let windowSinceLogin = L10nKey(rawValue: "shell.inventory_ext.window_since_login")
        public static let allKeys: [L10nKey] = [activateGesture, addAction, attachAction, attachItemTitle, attachModePicker, bodyPointsSection, cancelDeepSearch, chipAnimation, chipClothing, chipGesture, chipLandmark, chipNotecard, chipObject, chipScript, chipSound, chipTexture, deactivateGesture, deletePermanentlyMessage, deletePermanentlyTitle, deleteSelectedA11y, deleteSelectedManyMessage, deleteSelectedOneMessage, deleteSelectedTitle, deliveryCheckSection, detachAction, doneSelectingA11y, emptyTrashAction, emptyTrashEllipsis, emptyTrashMessage, emptyTrashTitle, filterA11y, friendOnlineSubtitle, friendSubtitle, giveDeniedInTrash, giveDeniedInvalidRecipient, giveDeniedIsLink, giveDeniedNoTransfer, giveDeniedNotConnected, giveDeniedSelf, giveItemAction, giveNoCopyConfirm, giveNoCopyMessage, giveNoCopyTitle, giveReadyToOffer, giveToRecipientAction, giveToResidentEllipsis, giveToResidentTitle, hudPointsSection, insideFolder, inventoryMode, inventoryRootFallback, itemSection, modeAll, modeHeader, modeRecent, moveAction, moveSelectedA11y, moveToTrashManyMessage, moveToTrashOneMessage, moveToTrashTitle, nearbySubtitle, noRecipientsAvailable, notecardEmpty, refreshFolder, replaceAction, searchUnloadedMany, searchUnloadedOne, searchingUnloadedFolders, searchingUnloadedFoldersValue, searchingUnloadedProgress, selectAction, selectAllAction, selectItemsA11y, selectRecipientSection, selectedCount, shareNoCopyMessage, shareNoCopyTitle, shareSelectedManyTitle, shareSelectedOneTitle, sortAZ, sortAZA11y, sortNewest, sortNewestA11y, takeOffAction, teleportDestinationLabel, teleportToLandmarkTitle, thisResidentFallback, trashAction, trashSelectedA11y, unloadedNotInRecentMany, unloadedNotInRecentOne, wearAction, window24Hours, window30Days, window7Days, windowSinceLogin]
    }

    public enum Language {
        public static let applyAccessibility = L10nKey(rawValue: "shell.language.apply_accessibility")
        public static let applySaved = L10nKey(rawValue: "shell.language.apply_saved")
        public static let gridToldNow = L10nKey(rawValue: "shell.language.grid_told_now")
        public static let gridToldOnConnect = L10nKey(rawValue: "shell.language.grid_told_on_connect")
        public static let notAvailable = L10nKey(rawValue: "shell.language.not_available")
        public static let purgePending = L10nKey(rawValue: "shell.language.purge_pending")
        public static let pushFailed = L10nKey(rawValue: "shell.language.push_failed")
        public static let pushNoCap = L10nKey(rawValue: "shell.language.push_no_cap")
        public static let pushNoSession = L10nKey(rawValue: "shell.language.push_no_session")
        public static let pushPushed = L10nKey(rawValue: "shell.language.push_pushed")
        public static let pushSending = L10nKey(rawValue: "shell.language.push_sending")
        public static let saveFailed = L10nKey(rawValue: "shell.language.save_failed")
        public static let savedChoiceHint = L10nKey(rawValue: "shell.language.saved_choice_hint")
        public static let shareExplainer = L10nKey(rawValue: "shell.language.share_explainer")
        public static let shareWithScripts = L10nKey(rawValue: "shell.language.share_with_scripts")
        public static let systemDefault = L10nKey(rawValue: "shell.language.system_default")
        public static let title = L10nKey(rawValue: "shell.language.title")
        public static let usingLanguage = L10nKey(rawValue: "shell.language.using_language")
        public static let allKeys: [L10nKey] = [applyAccessibility, applySaved, gridToldNow, gridToldOnConnect, notAvailable, purgePending, pushFailed, pushNoCap, pushNoSession, pushPushed, pushSending, saveFailed, savedChoiceHint, shareExplainer, shareWithScripts, systemDefault, title, usingLanguage]
    }

    public enum LocalRegion {
        public static let aCompactSingleRegionOpensim = L10nKey(rawValue: "shell.local_region.a_compact_single_region_opensim")
        public static let access = L10nKey(rawValue: "shell.local_region.access")
        public static let addThisLoginUrlAs = L10nKey(rawValue: "shell.local_region.add_this_login_url_as")
        public static let deviceOnly = L10nKey(rawValue: "shell.local_region.device_only")
        public static let hosting = L10nKey(rawValue: "shell.local_region.hosting")
        public static let hostingRunsOnlyWhileThe = L10nKey(rawValue: "shell.local_region.hosting_runs_only_while_the")
        public static let onDeviceHostingArrivesIn = L10nKey(rawValue: "shell.local_region.on_device_hosting_arrives_in")
        public static let runLocalRegion = L10nKey(rawValue: "shell.local_region.run_local_region")
        public static let shareOnWiFiLan = L10nKey(rawValue: "shell.local_region.share_on_wi_fi_lan")
        public static let theShareAddressAppearsAfter = L10nKey(rawValue: "shell.local_region.the_share_address_appears_after")
        public static let yourLocalRegion = L10nKey(rawValue: "shell.local_region.your_local_region")
        public static let allKeys: [L10nKey] = [aCompactSingleRegionOpensim, access, addThisLoginUrlAs, deviceOnly, hosting, hostingRunsOnlyWhileThe, onDeviceHostingArrivesIn, runLocalRegion, shareOnWiFiLan, theShareAddressAppearsAfter, yourLocalRegion]
    }

    public enum Lod {
        public static let aDebugOverlayNotA = L10nKey(rawValue: "shell.lod.a_debug_overlay_not_a")
        public static let avatarLodFactor = L10nKey(rawValue: "shell.lod.avatar_lod_factor")
        public static let avatarLodIsNotModelled = L10nKey(rawValue: "shell.lod.avatar_lod_is_not_modelled")
        public static let distanceCullOnlyFrustumCulling = L10nKey(rawValue: "shell.lod.distance_cull_only_frustum_culling")
        public static let drawnByDetail = L10nKey(rawValue: "shell.lod.drawn_by_detail")
        public static let lodDebug = L10nKey(rawValue: "shell.lod.lod_debug")
        public static let lodFactor = L10nKey(rawValue: "shell.lod.lod_factor")
        public static let meshLod = L10nKey(rawValue: "shell.lod.mesh_lod")
        public static let noSelection = L10nKey(rawValue: "shell.lod.no_selection")
        public static let notAttachedToALive = L10nKey(rawValue: "shell.lod.not_attached_to_a_live")
        public static let raisesHowLongObjectsHold = L10nKey(rawValue: "shell.lod.raises_how_long_objects_hold")
        public static let reset = L10nKey(rawValue: "shell.lod.reset")
        public static let settings4030NoQualityPreset = L10nKey(rawValue: "shell.lod.settings_4030_no_quality_preset")
        public static let showLodDebug = L10nKey(rawValue: "shell.lod.show_lod_debug")
        public static let theOverlayIsShownHere = L10nKey(rawValue: "shell.lod.the_overlay_is_shown_here")
        public static let allKeys: [L10nKey] = [aDebugOverlayNotA, avatarLodFactor, avatarLodIsNotModelled, distanceCullOnlyFrustumCulling, drawnByDetail, lodDebug, lodFactor, meshLod, noSelection, notAttachedToALive, raisesHowLongObjectsHold, reset, settings4030NoQualityPreset, showLodDebug, theOverlayIsShownHere]
    }

    public enum Login {
        public static let authenticatorCode = L10nKey(rawValue: "shell.login.authenticator_code")
        public static let createAccount = L10nKey(rawValue: "shell.login.create_account")
        public static let customProfile = L10nKey(rawValue: "shell.login.custom_profile")
        public static let customRegionOrSlurl = L10nKey(rawValue: "shell.login.custom_region_or_slurl")
        public static let customStartLabel = L10nKey(rawValue: "shell.login.custom_start_label")
        public static let deleteCustomGridHint = L10nKey(rawValue: "shell.login.delete_custom_grid_hint")
        public static let destinationValue = L10nKey(rawValue: "shell.login.destination_value")
        public static let enterAValidRegionName = L10nKey(rawValue: "shell.login.enter_a_valid_region_name")
        public static let forgotPassword = L10nKey(rawValue: "shell.login.forgot_password")
        public static let grid = L10nKey(rawValue: "shell.login.grid")
        public static let home = L10nKey(rawValue: "shell.login.home")
        public static let iAgreeToTheTerms = L10nKey(rawValue: "shell.login.i_agree_to_the_terms")
        public static let lastLocation = L10nKey(rawValue: "shell.login.last_location")
        public static let logIn = L10nKey(rawValue: "shell.login.log_in")
        public static let loggingIn = L10nKey(rawValue: "shell.login.logging_in")
        public static let mismatchedGridHostWarning = L10nKey(rawValue: "shell.login.mismatched_grid_host_warning")
        public static let passwordsAreSentOnlyTo = L10nKey(rawValue: "shell.login.passwords_are_sent_only_to")
        public static let readTosGrid = L10nKey(rawValue: "shell.login.read_tos_grid")
        public static let readTosWebsite = L10nKey(rawValue: "shell.login.read_tos_website")
        public static let regionRegionXYZ = L10nKey(rawValue: "shell.login.region_region_x_y_z")
        public static let rememberMyNameOnThis = L10nKey(rawValue: "shell.login.remember_my_name_on_this")
        public static let savedAccounts = L10nKey(rawValue: "shell.login.saved_accounts")
        public static let sendBugReportSaved = L10nKey(rawValue: "shell.login.send_bug_report_saved")
        public static let startAt = L10nKey(rawValue: "shell.login.start_at")
        public static let switchToMatchedGrid = L10nKey(rawValue: "shell.login.switch_to_matched_grid")
        public static let unrecognizedGridHostWarning = L10nKey(rawValue: "shell.login.unrecognized_grid_host_warning")
        public static let verifyAndLogIn = L10nKey(rawValue: "shell.login.verify_and_log_in")
        public static let viewerVersion = L10nKey(rawValue: "shell.login.viewer_version")
        public static let allKeys: [L10nKey] = [authenticatorCode, createAccount, customProfile, customRegionOrSlurl, customStartLabel, deleteCustomGridHint, destinationValue, enterAValidRegionName, forgotPassword, grid, home, iAgreeToTheTerms, lastLocation, logIn, loggingIn, mismatchedGridHostWarning, passwordsAreSentOnlyTo, readTosGrid, readTosWebsite, regionRegionXYZ, rememberMyNameOnThis, savedAccounts, sendBugReportSaved, startAt, switchToMatchedGrid, unrecognizedGridHostWarning, verifyAndLogIn, viewerVersion]
    }

    public enum Macro {
        public static let allowLslCommandsOnSummary = L10nKey(rawValue: "shell.macro.allow_lsl_commands_on_summary")
        public static let allowLslCommandsTitle = L10nKey(rawValue: "shell.macro.allow_lsl_commands_title")
        public static let automationScript = L10nKey(rawValue: "shell.macro.automation_script")
        public static let automationScriptEditorA11y = L10nKey(rawValue: "shell.macro.automation_script_editor_a11y")
        public static let automationScriptHeader = L10nKey(rawValue: "shell.macro.automation_script_header")
        public static let callbackRuleLine = L10nKey(rawValue: "shell.macro.callback_rule_line")
        public static let callbacks = L10nKey(rawValue: "shell.macro.callbacks")
        public static let callbacksHeader = L10nKey(rawValue: "shell.macro.callbacks_header")
        public static let clearOutput = L10nKey(rawValue: "shell.macro.clear_output")
        public static let commandPlaceholder = L10nKey(rawValue: "shell.macro.command_placeholder")
        public static let commandPrefix = L10nKey(rawValue: "shell.macro.command_prefix")
        public static let consoleTitle = L10nKey(rawValue: "shell.macro.console_title")
        public static let enforcementNoRlvaGateExists = L10nKey(rawValue: "shell.macro.enforcement_no_rlva_gate_exists")
        public static let errorFormat = L10nKey(rawValue: "shell.macro.error_format")
        public static let lslCommandPrefixA11y = L10nKey(rawValue: "shell.macro.lsl_command_prefix_a11y")
        public static let lslPrefix = L10nKey(rawValue: "shell.macro.lsl_prefix")
        public static let maxStepsPerRun = L10nKey(rawValue: "shell.macro.max_steps_per_run")
        public static let noOnChatOnIm = L10nKey(rawValue: "shell.macro.no_on_chat_on_im")
        public static let noSavedScriptNote = L10nKey(rawValue: "shell.macro.no_saved_script_note")
        public static let nothingRunYetPrintLines = L10nKey(rawValue: "shell.macro.nothing_run_yet_print_lines")
        public static let offIsTheSafeDefault = L10nKey(rawValue: "shell.macro.off_is_the_safe_default")
        public static let oneCommand = L10nKey(rawValue: "shell.macro.one_command")
        public static let oneCommandDescription = L10nKey(rawValue: "shell.macro.one_command_description")
        public static let oneCommandHeader = L10nKey(rawValue: "shell.macro.one_command_header")
        public static let output = L10nKey(rawValue: "shell.macro.output")
        public static let outputHeader = L10nKey(rawValue: "shell.macro.output_header")
        public static let ranAtLoginBanner = L10nKey(rawValue: "shell.macro.ran_at_login_banner")
        public static let refreshCallbacksA11y = L10nKey(rawValue: "shell.macro.refresh_callbacks_a11y")
        public static let refreshCallbacksHint = L10nKey(rawValue: "shell.macro.refresh_callbacks_hint")
        public static let registeredBy = L10nKey(rawValue: "shell.macro.registered_by")
        public static let run = L10nKey(rawValue: "shell.macro.run")
        public static let runScript = L10nKey(rawValue: "shell.macro.run_script")
        public static let runSingleCommandA11y = L10nKey(rawValue: "shell.macro.run_single_command_a11y")
        public static let runSingleCommandHint = L10nKey(rawValue: "shell.macro.run_single_command_hint")
        public static let runningEllipsis = L10nKey(rawValue: "shell.macro.running_ellipsis")
        public static let runningScriptBanner = L10nKey(rawValue: "shell.macro.running_script_banner")
        public static let runningScriptEllipsis = L10nKey(rawValue: "shell.macro.running_script_ellipsis")
        public static let runsOnceAsTheAutomation = L10nKey(rawValue: "shell.macro.runs_once_as_the_automation")
        public static let saveFailedNote = L10nKey(rawValue: "shell.macro.save_failed_note")
        public static let saveScript = L10nKey(rawValue: "shell.macro.save_script")
        public static let saveSettings = L10nKey(rawValue: "shell.macro.save_settings")
        public static let savedNote = L10nKey(rawValue: "shell.macro.saved_note")
        public static let scriptFileName = L10nKey(rawValue: "shell.macro.script_file_name")
        public static let scriptFileNameA11y = L10nKey(rawValue: "shell.macro.script_file_name_a11y")
        public static let settingsFileCoreFormat = L10nKey(rawValue: "shell.macro.settings_file_core_format")
        public static let settingsHeader = L10nKey(rawValue: "shell.macro.settings_header")
        public static let singleMacroCommandA11y = L10nKey(rawValue: "shell.macro.single_macro_command_a11y")
        public static let summaryBanner = L10nKey(rawValue: "shell.macro.summary_banner")
        public static let summaryStatus = L10nKey(rawValue: "shell.macro.summary_status")
        public static let allKeys: [L10nKey] = [allowLslCommandsOnSummary, allowLslCommandsTitle, automationScript, automationScriptEditorA11y, automationScriptHeader, callbackRuleLine, callbacks, callbacksHeader, clearOutput, commandPlaceholder, commandPrefix, consoleTitle, enforcementNoRlvaGateExists, errorFormat, lslCommandPrefixA11y, lslPrefix, maxStepsPerRun, noOnChatOnIm, noSavedScriptNote, nothingRunYetPrintLines, offIsTheSafeDefault, oneCommand, oneCommandDescription, oneCommandHeader, output, outputHeader, ranAtLoginBanner, refreshCallbacksA11y, refreshCallbacksHint, registeredBy, run, runScript, runSingleCommandA11y, runSingleCommandHint, runningEllipsis, runningScriptBanner, runningScriptEllipsis, runsOnceAsTheAutomation, saveFailedNote, saveScript, saveSettings, savedNote, scriptFileName, scriptFileNameA11y, settingsFileCoreFormat, settingsHeader, singleMacroCommandA11y, summaryBanner, summaryStatus]
    }

    public enum Minimap {
        public static let clearWaypoint = L10nKey(rawValue: "shell.minimap.clear_waypoint")
        public static let goToRegionOrSlurl = L10nKey(rawValue: "shell.minimap.go_to_region_or_slurl")
        public static let markers = L10nKey(rawValue: "shell.minimap.markers")
        public static let mutedAvatarDotsArriveWith = L10nKey(rawValue: "shell.minimap.muted_avatar_dots_arrive_with")
        public static let noOtherAvatarsInThis = L10nKey(rawValue: "shell.minimap.no_other_avatars_in_this")
        public static let noWaypointPromoteAPing = L10nKey(rawValue: "shell.minimap.no_waypoint_promote_a_ping")
        public static let notConnected = L10nKey(rawValue: "shell.minimap.not_connected")
        public static let rangeRings = L10nKey(rawValue: "shell.minimap.range_rings")
        public static let region12812830Or = L10nKey(rawValue: "shell.minimap.region_128_128_30_or")
        public static let rotate = L10nKey(rawValue: "shell.minimap.rotate")
        public static let rotateArrivesWithThe3d = L10nKey(rawValue: "shell.minimap.rotate_arrives_with_the_3d")
        public static let selected = L10nKey(rawValue: "shell.minimap.selected")
        public static let teleportToASlurlDestination = L10nKey(rawValue: "shell.minimap.teleport_to_a_slurl_destination")
        public static let teleportToWaypoint = L10nKey(rawValue: "shell.minimap.teleport_to_waypoint")
        public static let teleportToWaypointArrivesWith = L10nKey(rawValue: "shell.minimap.teleport_to_waypoint_arrives_with")
        public static let theMinimapIsLiveOnly = L10nKey(rawValue: "shell.minimap.the_minimap_is_live_only")
        public static let you = L10nKey(rawValue: "shell.minimap.you")
        public static let allKeys: [L10nKey] = [clearWaypoint, goToRegionOrSlurl, markers, mutedAvatarDotsArriveWith, noOtherAvatarsInThis, noWaypointPromoteAPing, notConnected, rangeRings, region12812830Or, rotate, rotateArrivesWithThe3d, selected, teleportToASlurlDestination, teleportToWaypoint, teleportToWaypointArrivesWith, theMinimapIsLiveOnly, you]
    }

    public enum More {
        public static let myProfileBioPicksClassifieds = L10nKey(rawValue: "shell.more.my_profile_bio_picks_classifieds")
        public static let allKeys: [L10nKey] = [myProfileBioPicksClassifieds]
    }

    public enum Motion {
        public static let advancesAFreshlyReceivedPosition = L10nKey(rawValue: "shell.motion.advances_a_freshly_received_position")
        public static let frameTick = L10nKey(rawValue: "shell.motion.frame_tick")
        public static let howLongToExtrapolateObject = L10nKey(rawValue: "shell.motion.how_long_to_extrapolate_object")
        public static let howLongToExtrapolateObject2 = L10nKey(rawValue: "shell.motion.how_long_to_extrapolate_object_2")
        public static let interpolationPhaseOut = L10nKey(rawValue: "shell.motion.interpolation_phase_out")
        public static let interpolationTime = L10nKey(rawValue: "shell.motion.interpolation_time")
        public static let motionSmoothing = L10nKey(rawValue: "shell.motion.motion_smoothing")
        public static let oneMotionTickPerRendered = L10nKey(rawValue: "shell.motion.one_motion_tick_per_rendered")
        public static let ownAvatarIsNeverPredicted = L10nKey(rawValue: "shell.motion.own_avatar_is_never_predicted")
        public static let pingInterpolate = L10nKey(rawValue: "shell.motion.ping_interpolate")
        public static let regionCrossingInterpolationTime = L10nKey(rawValue: "shell.motion.region_crossing_interpolation_time")
        public static let renderLoop = L10nKey(rawValue: "shell.motion.render_loop")
        public static let secondsToPhaseOutInterpolated = L10nKey(rawValue: "shell.motion.seconds_to_phase_out_interpolated")
        public static let velocityInterpolate = L10nKey(rawValue: "shell.motion.velocity_interpolate")
        public static let allKeys: [L10nKey] = [advancesAFreshlyReceivedPosition, frameTick, howLongToExtrapolateObject, howLongToExtrapolateObject2, interpolationPhaseOut, interpolationTime, motionSmoothing, oneMotionTickPerRendered, ownAvatarIsNeverPredicted, pingInterpolate, regionCrossingInterpolationTime, renderLoop, secondsToPhaseOutInterpolated, velocityInterpolate]
    }

    public enum Notifications {
        public static let blockedUnsafeLink = L10nKey(rawValue: "shell.notifications.blocked_unsafe_link")
        public static let clearRead = L10nKey(rawValue: "shell.notifications.clear_read")
        public static let deny = L10nKey(rawValue: "shell.notifications.deny")
        public static let denyPermission = L10nKey(rawValue: "shell.notifications.deny_permission")
        public static let destinationHost = L10nKey(rawValue: "shell.notifications.destination_host")
        public static let dndSummary = L10nKey(rawValue: "shell.notifications.dnd_summary")
        public static let doNotDisturb = L10nKey(rawValue: "shell.notifications.do_not_disturb")
        public static let externalBrowserNotice = L10nKey(rawValue: "shell.notifications.external_browser_notice")
        public static let filterPicker = L10nKey(rawValue: "shell.notifications.filter_picker")
        public static let grant = L10nKey(rawValue: "shell.notifications.grant")
        public static let iosBackgroundPowerStatus = L10nKey(rawValue: "shell.notifications.ios_background_power_status")
        public static let iosNotificationSettings = L10nKey(rawValue: "shell.notifications.ios_notification_settings")
        public static let iosNotificationSettingsHint = L10nKey(rawValue: "shell.notifications.ios_notification_settings_hint")
        public static let markRead = L10nKey(rawValue: "shell.notifications.mark_read")
        public static let notificationCategories = L10nKey(rawValue: "shell.notifications.notification_categories")
        public static let objectField = L10nKey(rawValue: "shell.notifications.object_field")
        public static let openLink = L10nKey(rawValue: "shell.notifications.open_link")
        public static let ownerField = L10nKey(rawValue: "shell.notifications.owner_field")
        public static let requestedField = L10nKey(rawValue: "shell.notifications.requested_field")
        public static let scriptedObject = L10nKey(rawValue: "shell.notifications.scripted_object")
        public static let securityWarningTitle = L10nKey(rawValue: "shell.notifications.security_warning_title")
        public static let systemNotifications = L10nKey(rawValue: "shell.notifications.system_notifications")
        public static let systemNotificationsBody = L10nKey(rawValue: "shell.notifications.system_notifications_body")
        public static let title = L10nKey(rawValue: "shell.notifications.title")
        public static let unknownOwner = L10nKey(rawValue: "shell.notifications.unknown_owner")
        public static let unreadA11y = L10nKey(rawValue: "shell.notifications.unread_a11y")
        public static let webLinkRequestTitle = L10nKey(rawValue: "shell.notifications.web_link_request_title")
        public static let allKeys: [L10nKey] = [blockedUnsafeLink, clearRead, deny, denyPermission, destinationHost, dndSummary, doNotDisturb, externalBrowserNotice, filterPicker, grant, iosBackgroundPowerStatus, iosNotificationSettings, iosNotificationSettingsHint, markRead, notificationCategories, objectField, openLink, ownerField, requestedField, scriptedObject, securityWarningTitle, systemNotifications, systemNotificationsBody, title, unknownOwner, unreadA11y, webLinkRequestTitle]
    }

    public enum Omnifilter {
        public static let aChatReplaceHasNo = L10nKey(rawValue: "shell.omnifilter.a_chat_replace_has_no")
        public static let aaCaseSensitive = L10nKey(rawValue: "shell.omnifilter.aa_case_sensitive")
        public static let action = L10nKey(rawValue: "shell.omnifilter.action")
        public static let actionButtonReply = L10nKey(rawValue: "shell.omnifilter.action_button_reply")
        public static let actionChatReplace = L10nKey(rawValue: "shell.omnifilter.action_chat_replace")
        public static let actionTextReply = L10nKey(rawValue: "shell.omnifilter.action_text_reply")
        public static let addRule = L10nKey(rawValue: "shell.omnifilter.add_rule")
        public static let addSet = L10nKey(rawValue: "shell.omnifilter.add_set")
        public static let answersTheDialogButtonWith = L10nKey(rawValue: "shell.omnifilter.answers_the_dialog_button_with")
        public static let blockedAndMessageRulesTitle = L10nKey(rawValue: "shell.omnifilter.blocked_and_message_rules_title")
        public static let buttonLabelEGIgnore = L10nKey(rawValue: "shell.omnifilter.button_label_e_g_ignore")
        public static let chatCommandsCmdline = L10nKey(rawValue: "shell.omnifilter.chat_commands_cmdline")
        public static let clearFilterLogMessage = L10nKey(rawValue: "shell.omnifilter.clear_filter_log_message")
        public static let clearFilterLogTitle = L10nKey(rawValue: "shell.omnifilter.clear_filter_log_title")
        public static let clearLog = L10nKey(rawValue: "shell.omnifilter.clear_log")
        public static let cmdline = L10nKey(rawValue: "shell.omnifilter.cmdline")
        public static let content = L10nKey(rawValue: "shell.omnifilter.content")
        public static let contentCaseSensitiveA11y = L10nKey(rawValue: "shell.omnifilter.content_case_sensitive_a11y")
        public static let contentMatch = L10nKey(rawValue: "shell.omnifilter.content_match")
        public static let contentPatternA11y = L10nKey(rawValue: "shell.omnifilter.content_pattern_a11y")
        public static let defaultAlwaysExistsAndCannot = L10nKey(rawValue: "shell.omnifilter.default_always_exists_and_cannot")
        public static let deleteRuleButton = L10nKey(rawValue: "shell.omnifilter.delete_rule_button")
        public static let deleteRuleConfirm = L10nKey(rawValue: "shell.omnifilter.delete_rule_confirm")
        public static let deleteRuleConfirmA11y = L10nKey(rawValue: "shell.omnifilter.delete_rule_confirm_a11y")
        public static let deleteRuleMessage = L10nKey(rawValue: "shell.omnifilter.delete_rule_message")
        public static let deleteRuleTitle = L10nKey(rawValue: "shell.omnifilter.delete_rule_title")
        public static let deleteSetButton = L10nKey(rawValue: "shell.omnifilter.delete_set_button")
        public static let deleteSetConfirm = L10nKey(rawValue: "shell.omnifilter.delete_set_confirm")
        public static let deleteSetConfirmA11y = L10nKey(rawValue: "shell.omnifilter.delete_set_confirm_a11y")
        public static let deleteSetMessage = L10nKey(rawValue: "shell.omnifilter.delete_set_message")
        public static let deleteSetTitle = L10nKey(rawValue: "shell.omnifilter.delete_set_title")
        public static let dialogButtonLabelA11y = L10nKey(rawValue: "shell.omnifilter.dialog_button_label_a11y")
        public static let editRule = L10nKey(rawValue: "shell.omnifilter.edit_rule")
        public static let editRuleHeader = L10nKey(rawValue: "shell.omnifilter.edit_rule_header")
        public static let editsMessageRuleHint = L10nKey(rawValue: "shell.omnifilter.edits_message_rule_hint")
        public static let emptyReplacementDropsTheMessage = L10nKey(rawValue: "shell.omnifilter.empty_replacement_drops_the_message")
        public static let emptySubmitsBlankNotIgnore = L10nKey(rawValue: "shell.omnifilter.empty_submits_blank_not_ignore")
        public static let enableRuleA11y = L10nKey(rawValue: "shell.omnifilter.enable_rule_a11y")
        public static let entriesHeader = L10nKey(rawValue: "shell.omnifilter.entries_header")
        public static let entriesNewestLast200Max = L10nKey(rawValue: "shell.omnifilter.entries_newest_last_200_max")
        public static let everyRuleActionIsLogged = L10nKey(rawValue: "shell.omnifilter.every_rule_action_is_logged")
        public static let exportRuleSetButton = L10nKey(rawValue: "shell.omnifilter.export_rule_set_button")
        public static let exportedNotecardA11y = L10nKey(rawValue: "shell.omnifilter.exported_notecard_a11y")
        public static let importAsRuleSetNamed = L10nKey(rawValue: "shell.omnifilter.import_as_rule_set_named")
        public static let importExport = L10nKey(rawValue: "shell.omnifilter.import_export")
        public static let importExportHeader = L10nKey(rawValue: "shell.omnifilter.import_export_header")
        public static let importNotecard = L10nKey(rawValue: "shell.omnifilter.import_notecard")
        public static let importRuleSetNameA11y = L10nKey(rawValue: "shell.omnifilter.import_rule_set_name_a11y")
        public static let messageRulesOmnifilter = L10nKey(rawValue: "shell.omnifilter.message_rules_omnifilter")
        public static let messageRulesTitle = L10nKey(rawValue: "shell.omnifilter.message_rules_title")
        public static let moveRuleDownA11y = L10nKey(rawValue: "shell.omnifilter.move_rule_down_a11y")
        public static let moveRuleUpA11y = L10nKey(rawValue: "shell.omnifilter.move_rule_up_a11y")
        public static let nameRuleSetToImport = L10nKey(rawValue: "shell.omnifilter.name_rule_set_to_import")
        public static let newRuleSetNameA11y = L10nKey(rawValue: "shell.omnifilter.new_rule_set_name_a11y")
        public static let noFilterActionsYetThis = L10nKey(rawValue: "shell.omnifilter.no_filter_actions_yet_this")
        public static let noRuleSetNamed = L10nKey(rawValue: "shell.omnifilter.no_rule_set_named")
        public static let noRulesInThisSet = L10nKey(rawValue: "shell.omnifilter.no_rules_in_this_set")
        public static let noTypeCheckedMeansAny = L10nKey(rawValue: "shell.omnifilter.no_type_checked_means_any")
        public static let notInV1 = L10nKey(rawValue: "shell.omnifilter.not_in_v1")
        public static let notInV1Header = L10nKey(rawValue: "shell.omnifilter.not_in_v1_header")
        public static let notecardTextToImportA11y = L10nKey(rawValue: "shell.omnifilter.notecard_text_to_import_a11y")
        public static let offEveryMessageIsDelivered = L10nKey(rawValue: "shell.omnifilter.off_every_message_is_delivered")
        public static let offTheComposerSkipsThe = L10nKey(rawValue: "shell.omnifilter.off_the_composer_skips_the")
        public static let omnifilter = L10nKey(rawValue: "shell.omnifilter.omnifilter")
        public static let ownerMustBeAUuid = L10nKey(rawValue: "shell.omnifilter.owner_must_be_a_uuid")
        public static let ownerUuidA11y = L10nKey(rawValue: "shell.omnifilter.owner_uuid_a11y")
        public static let ownerUuidEmptyAny = L10nKey(rawValue: "shell.omnifilter.owner_uuid_empty_any")
        public static let refreshFilterLogA11y = L10nKey(rawValue: "shell.omnifilter.refresh_filter_log_a11y")
        public static let regexMatchesAnywhereInThe = L10nKey(rawValue: "shell.omnifilter.regex_matches_anywhere_in_the")
        public static let regexMatchesTheWholeSender = L10nKey(rawValue: "shell.omnifilter.regex_matches_the_whole_sender")
        public static let regionExactA11y = L10nKey(rawValue: "shell.omnifilter.region_exact_a11y")
        public static let regionExactEmptyAny = L10nKey(rawValue: "shell.omnifilter.region_exact_empty_any")
        public static let renamedWord = L10nKey(rawValue: "shell.omnifilter.renamed_word")
        public static let renamingAWordIsA = L10nKey(rawValue: "shell.omnifilter.renaming_a_word_is_a")
        public static let replacementTextA11y = L10nKey(rawValue: "shell.omnifilter.replacement_text_a11y")
        public static let replacementTextEmptyDropsThe = L10nKey(rawValue: "shell.omnifilter.replacement_text_empty_drops_the")
        public static let replyDelay = L10nKey(rawValue: "shell.omnifilter.reply_delay")
        public static let replyTextEmptySubmitsBlank = L10nKey(rawValue: "shell.omnifilter.reply_text_empty_submits_blank")
        public static let rezplatMediaMusicZoffsetTrkpos = L10nKey(rawValue: "shell.omnifilter.rezplat_media_music_zoffset_trkpos")
        public static let ruleNameA11y = L10nKey(rawValue: "shell.omnifilter.rule_name_a11y")
        public static let ruleSet = L10nKey(rawValue: "shell.omnifilter.rule_set")
        public static let ruleSetAlreadyExists = L10nKey(rawValue: "shell.omnifilter.rule_set_already_exists")
        public static let ruleSetHeader = L10nKey(rawValue: "shell.omnifilter.rule_set_header")
        public static let ruleSetNeedsName = L10nKey(rawValue: "shell.omnifilter.rule_set_needs_name")
        public static let ruleSetsTravelAsInventory = L10nKey(rawValue: "shell.omnifilter.rule_sets_travel_as_inventory")
        public static let rules = L10nKey(rawValue: "shell.omnifilter.rules")
        public static let rulesRunOnIncomingChat = L10nKey(rawValue: "shell.omnifilter.rules_run_on_incoming_chat")
        public static let rulesShipOffAnAuto = L10nKey(rawValue: "shell.omnifilter.rules_ship_off_an_auto")
        public static let saveRule = L10nKey(rawValue: "shell.omnifilter.save_rule")
        public static let section = L10nKey(rawValue: "shell.omnifilter.section")
        public static let sectionA11y = L10nKey(rawValue: "shell.omnifilter.section_a11y")
        public static let sender = L10nKey(rawValue: "shell.omnifilter.sender")
        public static let senderCaseSensitiveA11y = L10nKey(rawValue: "shell.omnifilter.sender_case_sensitive_a11y")
        public static let senderMatch = L10nKey(rawValue: "shell.omnifilter.sender_match")
        public static let senderPatternA11y = L10nKey(rawValue: "shell.omnifilter.sender_pattern_a11y")
        public static let shareNotecardText = L10nKey(rawValue: "shell.omnifilter.share_notecard_text")
        public static let shipsOnInM2This = L10nKey(rawValue: "shell.omnifilter.ships_on_in_m2_this")
        public static let tabChatCommands = L10nKey(rawValue: "shell.omnifilter.tab_chat_commands")
        public static let tabFilterLog = L10nKey(rawValue: "shell.omnifilter.tab_filter_log")
        public static let tabRules = L10nKey(rawValue: "shell.omnifilter.tab_rules")
        public static let textBoxReplyA11y = L10nKey(rawValue: "shell.omnifilter.text_box_reply_a11y")
        public static let theChatBarIsA = L10nKey(rawValue: "shell.omnifilter.the_chat_bar_is_a")
        public static let theListIsThePriority = L10nKey(rawValue: "shell.omnifilter.the_list_is_the_priority")
        public static let theOwnerNeedleMatchesThe = L10nKey(rawValue: "shell.omnifilter.the_owner_needle_matches_the")
        public static let thisRuleCanTeleportYou = L10nKey(rawValue: "shell.omnifilter.this_rule_can_teleport_you")
        public static let thisRuleMatchesEverything = L10nKey(rawValue: "shell.omnifilter.this_rule_matches_everything")
        public static let wordsHeader = L10nKey(rawValue: "shell.omnifilter.words_header")
        public static let wordsShippedDefaultsFirestorm7 = L10nKey(rawValue: "shell.omnifilter.words_shipped_defaults_firestorm_7")
        public static let allKeys: [L10nKey] = [aChatReplaceHasNo, aaCaseSensitive, action, actionButtonReply, actionChatReplace, actionTextReply, addRule, addSet, answersTheDialogButtonWith, blockedAndMessageRulesTitle, buttonLabelEGIgnore, chatCommandsCmdline, clearFilterLogMessage, clearFilterLogTitle, clearLog, cmdline, content, contentCaseSensitiveA11y, contentMatch, contentPatternA11y, defaultAlwaysExistsAndCannot, deleteRuleButton, deleteRuleConfirm, deleteRuleConfirmA11y, deleteRuleMessage, deleteRuleTitle, deleteSetButton, deleteSetConfirm, deleteSetConfirmA11y, deleteSetMessage, deleteSetTitle, dialogButtonLabelA11y, editRule, editRuleHeader, editsMessageRuleHint, emptyReplacementDropsTheMessage, emptySubmitsBlankNotIgnore, enableRuleA11y, entriesHeader, entriesNewestLast200Max, everyRuleActionIsLogged, exportRuleSetButton, exportedNotecardA11y, importAsRuleSetNamed, importExport, importExportHeader, importNotecard, importRuleSetNameA11y, messageRulesOmnifilter, messageRulesTitle, moveRuleDownA11y, moveRuleUpA11y, nameRuleSetToImport, newRuleSetNameA11y, noFilterActionsYetThis, noRuleSetNamed, noRulesInThisSet, noTypeCheckedMeansAny, notInV1, notInV1Header, notecardTextToImportA11y, offEveryMessageIsDelivered, offTheComposerSkipsThe, omnifilter, ownerMustBeAUuid, ownerUuidA11y, ownerUuidEmptyAny, refreshFilterLogA11y, regexMatchesAnywhereInThe, regexMatchesTheWholeSender, regionExactA11y, regionExactEmptyAny, renamedWord, renamingAWordIsA, replacementTextA11y, replacementTextEmptyDropsThe, replyDelay, replyTextEmptySubmitsBlank, rezplatMediaMusicZoffsetTrkpos, ruleNameA11y, ruleSet, ruleSetAlreadyExists, ruleSetHeader, ruleSetNeedsName, ruleSetsTravelAsInventory, rules, rulesRunOnIncomingChat, rulesShipOffAnAuto, saveRule, section, sectionA11y, sender, senderCaseSensitiveA11y, senderMatch, senderPatternA11y, shareNotecardText, shipsOnInM2This, tabChatCommands, tabFilterLog, tabRules, textBoxReplyA11y, theChatBarIsA, theListIsThePriority, theOwnerNeedleMatchesThe, thisRuleCanTeleportYou, thisRuleMatchesEverything, wordsHeader, wordsShippedDefaultsFirestorm7]
    }

    public enum Outfits {
        public static let addDescription = L10nKey(rawValue: "shell.outfits.add_description")
        public static let attachment = L10nKey(rawValue: "shell.outfits.attachment")
        public static let attachmentsCount = L10nKey(rawValue: "shell.outfits.attachments_count")
        public static let bodyShape = L10nKey(rawValue: "shell.outfits.body_shape")
        public static let bom = L10nKey(rawValue: "shell.outfits.bom")
        public static let currentlyWornCount = L10nKey(rawValue: "shell.outfits.currently_worn_count")
        public static let deleteFailed = L10nKey(rawValue: "shell.outfits.delete_failed")
        public static let deleteMessage = L10nKey(rawValue: "shell.outfits.delete_message")
        public static let deleteOutfit = L10nKey(rawValue: "shell.outfits.delete_outfit")
        public static let deletePermanently = L10nKey(rawValue: "shell.outfits.delete_permanently")
        public static let deletedOutfit = L10nKey(rawValue: "shell.outfits.deleted_outfit")
        public static let detach = L10nKey(rawValue: "shell.outfits.detach")
        public static let edit = L10nKey(rawValue: "shell.outfits.edit")
        public static let editBodyShape = L10nKey(rawValue: "shell.outfits.edit_body_shape")
        public static let editShapeA11y = L10nKey(rawValue: "shell.outfits.edit_shape_a11y")
        public static let folderEmpty = L10nKey(rawValue: "shell.outfits.folder_empty")
        public static let manageFolder = L10nKey(rawValue: "shell.outfits.manage_folder")
        public static let moveToTrash = L10nKey(rawValue: "shell.outfits.move_to_trash")
        public static let moveToTrashFailed = L10nKey(rawValue: "shell.outfits.move_to_trash_failed")
        public static let movedToTrash = L10nKey(rawValue: "shell.outfits.moved_to_trash")
        public static let myOutfitsCount = L10nKey(rawValue: "shell.outfits.my_outfits_count")
        public static let noAdditionalAttachments = L10nKey(rawValue: "shell.outfits.no_additional_attachments")
        public static let noSavedOutfits = L10nKey(rawValue: "shell.outfits.no_saved_outfits")
        public static let noWornWearables = L10nKey(rawValue: "shell.outfits.no_worn_wearables")
        public static let outfitName = L10nKey(rawValue: "shell.outfits.outfit_name")
        public static let refreshOutfits = L10nKey(rawValue: "shell.outfits.refresh_outfits")
        public static let removeFromSlot = L10nKey(rawValue: "shell.outfits.remove_from_slot")
        public static let rename = L10nKey(rawValue: "shell.outfits.rename")
        public static let renameFailed = L10nKey(rawValue: "shell.outfits.rename_failed")
        public static let renameOutfit = L10nKey(rawValue: "shell.outfits.rename_outfit")
        public static let renamePrompt = L10nKey(rawValue: "shell.outfits.rename_prompt")
        public static let renamedOutfit = L10nKey(rawValue: "shell.outfits.renamed_outfit")
        public static let replaceDescription = L10nKey(rawValue: "shell.outfits.replace_description")
        public static let required = L10nKey(rawValue: "shell.outfits.required")
        public static let requiredBodyPartNote = L10nKey(rawValue: "shell.outfits.required_body_part_note")
        public static let saveCurrentOutfit = L10nKey(rawValue: "shell.outfits.save_current_outfit")
        public static let saveOutfitMessage = L10nKey(rawValue: "shell.outfits.save_outfit_message")
        public static let syncInProgress = L10nKey(rawValue: "shell.outfits.sync_in_progress")
        public static let takeOff = L10nKey(rawValue: "shell.outfits.take_off")
        public static let takeOffSlotA11y = L10nKey(rawValue: "shell.outfits.take_off_slot_a11y")
        public static let title = L10nKey(rawValue: "shell.outfits.title")
        public static let updatingOutfit = L10nKey(rawValue: "shell.outfits.updating_outfit")
        public static let allKeys: [L10nKey] = [addDescription, attachment, attachmentsCount, bodyShape, bom, currentlyWornCount, deleteFailed, deleteMessage, deleteOutfit, deletePermanently, deletedOutfit, detach, edit, editBodyShape, editShapeA11y, folderEmpty, manageFolder, moveToTrash, moveToTrashFailed, movedToTrash, myOutfitsCount, noAdditionalAttachments, noSavedOutfits, noWornWearables, outfitName, refreshOutfits, removeFromSlot, rename, renameFailed, renameOutfit, renamePrompt, renamedOutfit, replaceDescription, required, requiredBodyPartNote, saveCurrentOutfit, saveOutfitMessage, syncInProgress, takeOff, takeOffSlotA11y, title, updatingOutfit]
    }

    public enum Payment {
        public static let currentBalance = L10nKey(rawValue: "shell.payment.current_balance")
        public static let customLAmount = L10nKey(rawValue: "shell.payment.custom_l_amount")
        public static let loadingPayPrices = L10nKey(rawValue: "shell.payment.loading_pay_prices")
        public static let noPaymentsYetThisSession = L10nKey(rawValue: "shell.payment.no_payments_yet_this_session")
        public static let objectLoadFailed = L10nKey(rawValue: "payment.object.load_failed")
        public static let owner = L10nKey(rawValue: "shell.payment.owner")
        public static let paymentNoteOptional = L10nKey(rawValue: "shell.payment.payment_note_optional")
        public static let pleaseConfirmExactPaymentDetails = L10nKey(rawValue: "shell.payment.please_confirm_exact_payment_details")
        public static let thisObjectHasHiddenAll = L10nKey(rawValue: "shell.payment.this_object_has_hidden_all")
        public static let transferDisabled = L10nKey(rawValue: "payment.transfer.disabled")
        public static let yourBalance = L10nKey(rawValue: "shell.payment.your_balance")
        public static let allKeys: [L10nKey] = [currentBalance, customLAmount, loadingPayPrices, noPaymentsYetThisSession, objectLoadFailed, owner, paymentNoteOptional, pleaseConfirmExactPaymentDetails, thisObjectHasHiddenAll, transferDisabled, yourBalance]
    }

    public enum Presence {
        public static let autoDeclineTeleportsWhenBusy = L10nKey(rawValue: "shell.presence.auto_decline_teleports_when_busy")
        public static let autoReplyMessages = L10nKey(rawValue: "shell.presence.auto_reply_messages")
        public static let automaticallyRefusesIncomingTeleportOffers = L10nKey(rawValue: "shell.presence.automatically_refuses_incoming_teleport_offers")
        public static let awayAndBusyTriggerSimulator = L10nKey(rawValue: "shell.presence.away_and_busy_trigger_simulator")
        public static let awayAutoReply = L10nKey(rawValue: "shell.presence.away_auto_reply")
        public static let busyAutoReply = L10nKey(rawValue: "shell.presence.busy_auto_reply")
        public static let currentStatus = L10nKey(rawValue: "shell.presence.current_status")
        public static let presenceStatus = L10nKey(rawValue: "shell.presence.presence_status")
        public static let allKeys: [L10nKey] = [autoDeclineTeleportsWhenBusy, autoReplyMessages, automaticallyRefusesIncomingTeleportOffers, awayAndBusyTriggerSimulator, awayAutoReply, busyAutoReply, currentStatus, presenceStatus]
    }

    public enum QuickPrefs {
        public static let alwaysRun = L10nKey(rawValue: "shell.quick_prefs.always_run")
        public static let batterySaver30Fps = L10nKey(rawValue: "shell.quick_prefs.battery_saver_30_fps")
        public static let cameraPresets = L10nKey(rawValue: "shell.quick_prefs.camera_presets")
        public static let flightMode = L10nKey(rawValue: "shell.quick_prefs.flight_mode")
        public static let glowBloom = L10nKey(rawValue: "shell.quick_prefs.glow_bloom")
        public static let maxAvatarComplexity = L10nKey(rawValue: "shell.quick_prefs.max_avatar_complexity")
        public static let movementControls = L10nKey(rawValue: "shell.quick_prefs.movement_controls")
        public static let presence = L10nKey(rawValue: "shell.quick_prefs.presence")
        public static let reset000m = L10nKey(rawValue: "shell.quick_prefs.reset_0_00m")
        public static let skyChoiceIsSavedFor = L10nKey(rawValue: "shell.quick_prefs.sky_choice_is_saved_for")
        public static let skyLighting = L10nKey(rawValue: "shell.quick_prefs.sky_lighting")
        public static let statusOnlyAutoReplyTexts = L10nKey(rawValue: "shell.quick_prefs.status_only_auto_reply_texts")
        public static let thisPresetIsRecordedFor = L10nKey(rawValue: "shell.quick_prefs.this_preset_is_recorded_for")
        public static let allKeys: [L10nKey] = [alwaysRun, batterySaver30Fps, cameraPresets, flightMode, glowBloom, maxAvatarComplexity, movementControls, presence, reset000m, skyChoiceIsSavedFor, skyLighting, statusOnlyAutoReplyTexts, thisPresetIsRecordedFor]
    }

    public enum Radar {
        public static let follow = L10nKey(rawValue: "shell.radar.follow")
        public static let followUnavailableId = L10nKey(rawValue: "shell.radar.follow_unavailable_id")
        public static let following = L10nKey(rawValue: "shell.radar.following")
        public static let followingDistance = L10nKey(rawValue: "shell.radar.following_distance")
        public static let followingName = L10nKey(rawValue: "shell.radar.following_name")
        public static let friend = L10nKey(rawValue: "shell.radar.friend")
        public static let imEnterMessage = L10nKey(rawValue: "shell.radar.im_enter_message")
        public static let imSendFailed = L10nKey(rawValue: "shell.radar.im_send_failed")
        public static let imUnavailableId = L10nKey(rawValue: "shell.radar.im_unavailable_id")
        public static let instantMessage = L10nKey(rawValue: "shell.radar.instant_message")
        public static let lookAt = L10nKey(rawValue: "shell.radar.look_at")
        public static let lookingAt = L10nKey(rawValue: "shell.radar.looking_at")
        public static let mapBackdrop = L10nKey(rawValue: "shell.radar.map_backdrop")
        public static let mapBackdropA11y = L10nKey(rawValue: "shell.radar.map_backdrop_a11y")
        public static let messagePlaceholder = L10nKey(rawValue: "shell.radar.message_placeholder")
        public static let mute = L10nKey(rawValue: "shell.radar.mute")
        public static let muteUnavailableId = L10nKey(rawValue: "shell.radar.mute_unavailable_id")
        public static let nearbyResidentsCount = L10nKey(rawValue: "shell.radar.nearby_residents_count")
        public static let noOtherResidentsNearby = L10nKey(rawValue: "shell.radar.no_other_residents_nearby")
        public static let notConnectedRadarHint = L10nKey(rawValue: "shell.radar.not_connected_radar_hint")
        public static let notConnectedSession = L10nKey(rawValue: "shell.radar.not_connected_session")
        public static let notNearbyToFollow = L10nKey(rawValue: "shell.radar.not_nearby_to_follow")
        public static let party = L10nKey(rawValue: "shell.radar.party")
        public static let payLinden = L10nKey(rawValue: "shell.radar.pay_linden")
        public static let profileUnavailableId = L10nKey(rawValue: "shell.radar.profile_unavailable_id")
        public static let regionCoords = L10nKey(rawValue: "shell.radar.region_coords")
        public static let regionRadarNotConnected = L10nKey(rawValue: "shell.radar.region_radar_not_connected")
        public static let sendIm = L10nKey(rawValue: "shell.radar.send_im")
        public static let sentImTo = L10nKey(rawValue: "shell.radar.sent_im_to")
        public static let stop = L10nKey(rawValue: "shell.radar.stop")
        public static let stopAutopilotA11y = L10nKey(rawValue: "shell.radar.stop_autopilot_a11y")
        public static let stopFollowing = L10nKey(rawValue: "shell.radar.stop_following")
        public static let stoppedFollowing = L10nKey(rawValue: "shell.radar.stopped_following")
        public static let teleportSessionEnded = L10nKey(rawValue: "shell.radar.teleport_session_ended")
        public static let teleportToAvatar = L10nKey(rawValue: "shell.radar.teleport_to_avatar")
        public static let viewProfile = L10nKey(rawValue: "shell.radar.view_profile")
        public static let walkTo = L10nKey(rawValue: "shell.radar.walk_to")
        public static let walkingTo = L10nKey(rawValue: "shell.radar.walking_to")
        public static let walkingToLabel = L10nKey(rawValue: "shell.radar.walking_to_label")
        public static let allKeys: [L10nKey] = [follow, followUnavailableId, following, followingDistance, followingName, friend, imEnterMessage, imSendFailed, imUnavailableId, instantMessage, lookAt, lookingAt, mapBackdrop, mapBackdropA11y, messagePlaceholder, mute, muteUnavailableId, nearbyResidentsCount, noOtherResidentsNearby, notConnectedRadarHint, notConnectedSession, notNearbyToFollow, party, payLinden, profileUnavailableId, regionCoords, regionRadarNotConnected, sendIm, sentImTo, stop, stopAutopilotA11y, stopFollowing, stoppedFollowing, teleportSessionEnded, teleportToAvatar, viewProfile, walkTo, walkingTo, walkingToLabel]
    }

    public enum Recording {
        public static let donTIncludeMeIn = L10nKey(rawValue: "shell.recording.don_t_include_me_in")
        public static let allKeys: [L10nKey] = [donTIncludeMeIn]
    }

    public enum Rlva {
        public static let activeRestrictions = L10nKey(rawValue: "shell.rlva.active_restrictions")
        public static let activeRestrictionsByObject = L10nKey(rawValue: "shell.rlva.active_restrictions_by_object")
        public static let allowed = L10nKey(rawValue: "shell.rlva.allowed")
        public static let auditTitle = L10nKey(rawValue: "shell.rlva.audit_title")
        public static let capabilityGates = L10nKey(rawValue: "shell.rlva.capability_gates")
        public static let closeAuditA11y = L10nKey(rawValue: "shell.rlva.close_audit_a11y")
        public static let issuingObjects = L10nKey(rawValue: "shell.rlva.issuing_objects")
        public static let noActiveRestrictions = L10nKey(rawValue: "shell.rlva.no_active_restrictions")
        public static let overview = L10nKey(rawValue: "shell.rlva.overview")
        public static let restricted = L10nKey(rawValue: "shell.rlva.restricted")
        public static let rlvaStatus = L10nKey(rawValue: "shell.rlva.rlva_status")
        public static let visionSphere = L10nKey(rawValue: "shell.rlva.vision_sphere")
        public static let allKeys: [L10nKey] = [activeRestrictions, activeRestrictionsByObject, allowed, auditTitle, capabilityGates, closeAuditA11y, issuingObjects, noActiveRestrictions, overview, restricted, rlvaStatus, visionSphere]
    }

    public enum SavedAccounts {
        public static let signInWithRememberChecked = L10nKey(rawValue: "shell.saved_accounts.sign_in_with_remember_checked")
        public static let switchingOpensTheLoginForm = L10nKey(rawValue: "shell.saved_accounts.switching_opens_the_login_form")
        public static let allKeys: [L10nKey] = [signInWithRememberChecked, switchingOpensTheLoginForm]
    }

    public enum ScriptDialog {
        public static let yourReply = L10nKey(rawValue: "shell.script_dialog.your_reply")
        public static let allKeys: [L10nKey] = [yourReply]
    }

    public enum ShapeStudio {
        public static let categorySlidersA11y = L10nKey(rawValue: "shell.shape_studio.category_sliders_a11y")
        public static let closeShapeStudioA11y = L10nKey(rawValue: "shell.shape_studio.close_shape_studio_a11y")
        public static let descriptionOptionalPlaceholder = L10nKey(rawValue: "shell.shape_studio.description_optional_placeholder")
        public static let discardChanges = L10nKey(rawValue: "shell.shape_studio.discard_changes")
        public static let dismissAppearanceStatusA11y = L10nKey(rawValue: "shell.shape_studio.dismiss_appearance_status_a11y")
        public static let loadingWornShape = L10nKey(rawValue: "shell.shape_studio.loading_worn_shape")
        public static let noModifyBanner = L10nKey(rawValue: "shell.shape_studio.no_modify_banner")
        public static let reset = L10nKey(rawValue: "shell.shape_studio.reset")
        public static let resetSlidersA11y = L10nKey(rawValue: "shell.shape_studio.reset_sliders_a11y")
        public static let retryAppearanceSyncA11y = L10nKey(rawValue: "shell.shape_studio.retry_appearance_sync_a11y")
        public static let saveAndContinue = L10nKey(rawValue: "shell.shape_studio.save_and_continue")
        public static let saveAsCopyA11y = L10nKey(rawValue: "shell.shape_studio.save_as_copy_a11y")
        public static let saveAsEllipsis = L10nKey(rawValue: "shell.shape_studio.save_as_ellipsis")
        public static let saveAsMessage = L10nKey(rawValue: "shell.shape_studio.save_as_message")
        public static let saveAsNew = L10nKey(rawValue: "shell.shape_studio.save_as_new")
        public static let saveAsNewShapeA11y = L10nKey(rawValue: "shell.shape_studio.save_as_new_shape_a11y")
        public static let saveChangesA11y = L10nKey(rawValue: "shell.shape_studio.save_changes_a11y")
        public static let saveCopy = L10nKey(rawValue: "shell.shape_studio.save_copy")
        public static let saveShapeAsTitle = L10nKey(rawValue: "shell.shape_studio.save_shape_as_title")
        public static let shapeNamePlaceholder = L10nKey(rawValue: "shell.shape_studio.shape_name_placeholder")
        public static let syncingAppearanceA11y = L10nKey(rawValue: "shell.shape_studio.syncing_appearance_a11y")
        public static let title = L10nKey(rawValue: "shell.shape_studio.title")
        public static let unsavedChangesMessage = L10nKey(rawValue: "shell.shape_studio.unsaved_changes_message")
        public static let unsavedChangesTitle = L10nKey(rawValue: "shell.shape_studio.unsaved_changes_title")
        public static let allKeys: [L10nKey] = [categorySlidersA11y, closeShapeStudioA11y, descriptionOptionalPlaceholder, discardChanges, dismissAppearanceStatusA11y, loadingWornShape, noModifyBanner, reset, resetSlidersA11y, retryAppearanceSyncA11y, saveAndContinue, saveAsCopyA11y, saveAsEllipsis, saveAsMessage, saveAsNew, saveAsNewShapeA11y, saveChangesA11y, saveCopy, saveShapeAsTitle, shapeNamePlaceholder, syncingAppearanceA11y, title, unsavedChangesMessage, unsavedChangesTitle]
    }

    public enum Sound {
        public static let ambientVolume = L10nKey(rawValue: "shell.sound.ambient_volume")
        public static let disconnected = L10nKey(rawValue: "shell.sound.disconnected")
        public static let effectsVolume = L10nKey(rawValue: "shell.sound.effects_volume")
        public static let headTrackedSpatialAudio = L10nKey(rawValue: "shell.sound.head_tracked_spatial_audio")
        public static let live = L10nKey(rawValue: "shell.sound.live")
        public static let masterAudio = L10nKey(rawValue: "shell.sound.master_audio")
        public static let masterVolume = L10nKey(rawValue: "shell.sound.master_volume")
        public static let microphone = L10nKey(rawValue: "shell.sound.microphone")
        public static let muteAllAudio = L10nKey(rawValue: "shell.sound.mute_all_audio")
        public static let muted = L10nKey(rawValue: "shell.sound.muted")
        public static let openVoiceMixer = L10nKey(rawValue: "shell.sound.open_voice_mixer")
        public static let parcelMediaStream = L10nKey(rawValue: "shell.sound.parcel_media_stream")
        public static let parcelMediaUnavailable = L10nKey(rawValue: "shell.sound.parcel_media_unavailable")
        public static let parcelMusicStream = L10nKey(rawValue: "shell.sound.parcel_music_stream")
        public static let spatialAudioSection = L10nKey(rawValue: "shell.sound.spatial_audio_section")
        public static let spatialEarsAtCamera = L10nKey(rawValue: "shell.sound.spatial_ears_at_camera")
        public static let spatialRoute = L10nKey(rawValue: "shell.sound.spatial_route")
        public static let streamStatus = L10nKey(rawValue: "shell.sound.stream_status")
        public static let uiInteractionSounds = L10nKey(rawValue: "shell.sound.ui_interaction_sounds")
        public static let uiSounds = L10nKey(rawValue: "shell.sound.ui_sounds")
        public static let uiVolume = L10nKey(rawValue: "shell.sound.ui_volume")
        public static let unavailable = L10nKey(rawValue: "shell.sound.unavailable")
        public static let voiceProcessingFooter = L10nKey(rawValue: "shell.sound.voice_processing_footer")
        public static let voiceSection = L10nKey(rawValue: "shell.sound.voice_section")
        public static let voiceVolume = L10nKey(rawValue: "shell.sound.voice_volume")
        public static let allKeys: [L10nKey] = [ambientVolume, disconnected, effectsVolume, headTrackedSpatialAudio, live, masterAudio, masterVolume, microphone, muteAllAudio, muted, openVoiceMixer, parcelMediaStream, parcelMediaUnavailable, parcelMusicStream, spatialAudioSection, spatialEarsAtCamera, spatialRoute, streamStatus, uiInteractionSounds, uiSounds, uiVolume, unavailable, voiceProcessingFooter, voiceSection, voiceVolume]
    }

    public enum SpotShadow {
        public static let shadowDetail = L10nKey(rawValue: "shell.spot_shadow.shadow_detail")
        public static let shadowMaps = L10nKey(rawValue: "shell.spot_shadow.shadow_maps")
        public static let slotChangesSnapTheViewer = L10nKey(rawValue: "shell.spot_shadow.slot_changes_snap_the_viewer")
        public static let spotShadowMapsInUse = L10nKey(rawValue: "shell.spot_shadow.spot_shadow_maps_in_use")
        public static let sunShadowsApplyAtThe = L10nKey(rawValue: "shell.spot_shadow.sun_shadows_apply_at_the")
        public static let theViewerSRendershadowdetail0 = L10nKey(rawValue: "shell.spot_shadow.the_viewer_s_rendershadowdetail_0")
        public static let allKeys: [L10nKey] = [shadowDetail, shadowMaps, slotChangesSnapTheViewer, spotShadowMapsInUse, sunShadowsApplyAtThe, theViewerSRendershadowdetail0]
    }

    public enum Streaming {
        public static let aDisplayedBudgetNotAn = L10nKey(rawValue: "shell.streaming.a_displayed_budget_not_an")
        public static let assetFetchingOffTextMode = L10nKey(rawValue: "shell.streaming.asset_fetching_off_text_mode")
        public static let assetStreaming = L10nKey(rawValue: "shell.streaming.asset_streaming")
        public static let budgetUnavailable = L10nKey(rawValue: "streaming.budget.unavailable")
        public static let bytesDownloadedThisSession = L10nKey(rawValue: "shell.streaming.bytes_downloaded_this_session")
        public static let cache5010TheStoreIs = L10nKey(rawValue: "shell.streaming.cache_5010_the_store_is")
        public static let capabilities = L10nKey(rawValue: "shell.streaming.capabilities")
        public static let capabilitiesTickDetail = L10nKey(rawValue: "streaming.capabilities.tick_detail")
        public static let capabilitiesTickPrefix = L10nKey(rawValue: "streaming.capabilities.tick_prefix")
        public static let contractOnlyInM2Drag = L10nKey(rawValue: "shell.streaming.contract_only_in_m2_drag")
        public static let diskCacheCapacity = L10nKey(rawValue: "shell.streaming.disk_cache_capacity")
        public static let displayedBudget = L10nKey(rawValue: "shell.streaming.displayed_budget")
        public static let frameBudget = L10nKey(rawValue: "shell.streaming.frame_budget")
        public static let highestPriorityWaiting = L10nKey(rawValue: "shell.streaming.highest_priority_waiting")
        public static let m3TheStreamingPillStreaming = L10nKey(rawValue: "shell.streaming.m3_the_streaming_pill_streaming")
        public static let materialsPending = L10nKey(rawValue: "shell.streaming.materials_pending")
        public static let maximumBandwidth = L10nKey(rawValue: "shell.streaming.maximum_bandwidth")
        public static let maximumBandwidthStaysDisabledThe = L10nKey(rawValue: "shell.streaming.maximum_bandwidth_stays_disabled_the")
        public static let meshesPending = L10nKey(rawValue: "shell.streaming.meshes_pending")
        public static let network = L10nKey(rawValue: "shell.streaming.network")
        public static let onDemandFetch = L10nKey(rawValue: "shell.streaming.on_demand_fetch")
        public static let onDemandFetchJumpsThe = L10nKey(rawValue: "shell.streaming.on_demand_fetch_jumps_the")
        public static let onDemandInFlight = L10nKey(rawValue: "shell.streaming.on_demand_in_flight")
        public static let onDemandUnavailable = L10nKey(rawValue: "streaming.ondemand.unavailable")
        public static let priorityQueueLiveReprioritizationOn = L10nKey(rawValue: "shell.streaming.priority_queue_live_reprioritization_on")
        public static let sculptsPending = L10nKey(rawValue: "shell.streaming.sculpts_pending")
        public static let settings4030NetworkUnchangedIn = L10nKey(rawValue: "shell.streaming.settings_4030_network_unchanged_in")
        public static let streamingCapabilities = L10nKey(rawValue: "shell.streaming.streaming_capabilities")
        public static let texturesPending = L10nKey(rawValue: "shell.streaming.textures_pending")
        public static let allKeys: [L10nKey] = [aDisplayedBudgetNotAn, assetFetchingOffTextMode, assetStreaming, budgetUnavailable, bytesDownloadedThisSession, cache5010TheStoreIs, capabilities, capabilitiesTickDetail, capabilitiesTickPrefix, contractOnlyInM2Drag, diskCacheCapacity, displayedBudget, frameBudget, highestPriorityWaiting, m3TheStreamingPillStreaming, materialsPending, maximumBandwidth, maximumBandwidthStaysDisabledThe, meshesPending, network, onDemandFetch, onDemandFetchJumpsThe, onDemandInFlight, onDemandUnavailable, priorityQueueLiveReprioritizationOn, sculptsPending, settings4030NetworkUnchangedIn, streamingCapabilities, texturesPending]
    }

    public enum Teleport {
        public static let elapsed = L10nKey(rawValue: "shell.teleport.elapsed")
        public static let notConnectedRetryWillFail = L10nKey(rawValue: "shell.teleport.not_connected_retry_will_fail")
        public static let region = L10nKey(rawValue: "shell.teleport.region")
        public static let retryTeleport = L10nKey(rawValue: "shell.teleport.retry_teleport")
        public static let allKeys: [L10nKey] = [elapsed, notConnectedRetryWillFail, region, retryTeleport]
    }

    public enum TextMode {
        public static let animations = L10nKey(rawValue: "shell.text_mode.animations")
        public static let animesh = L10nKey(rawValue: "shell.text_mode.animesh")
        public static let avatar = L10nKey(rawValue: "shell.text_mode.avatar")
        public static let createLandmarkHere = L10nKey(rawValue: "shell.text_mode.create_landmark_here")
        public static let descriptionOptional = L10nKey(rawValue: "shell.text_mode.description_optional")
        public static let grab = L10nKey(rawValue: "shell.text_mode.grab")
        public static let landmarkName = L10nKey(rawValue: "shell.text_mode.landmark_name")
        public static let landmarks = L10nKey(rawValue: "shell.text_mode.landmarks")
        public static let moveGrabbedObject = L10nKey(rawValue: "shell.text_mode.move_grabbed_object")
        public static let noAnimationsInTheLoaded = L10nKey(rawValue: "shell.text_mode.no_animations_in_the_loaded")
        public static let noLandmarksInTheLandmarks = L10nKey(rawValue: "shell.text_mode.no_landmarks_in_the_landmarks")
        public static let noObjectsInTheRegion = L10nKey(rawValue: "shell.text_mode.no_objects_in_the_region")
        public static let objectsHaveNoNamesHere = L10nKey(rawValue: "shell.text_mode.objects_have_no_names_here")
        public static let pay = L10nKey(rawValue: "shell.text_mode.pay")
        public static let radegastSWorldMenuVerbs = L10nKey(rawValue: "shell.text_mode.radegast_s_world_menu_verbs")
        public static let radegastStyleTextClientEverything = L10nKey(rawValue: "shell.text_mode.radegast_style_text_client_everything")
        public static let release = L10nKey(rawValue: "shell.text_mode.release")
        public static let selectAnObjectAboveAfter = L10nKey(rawValue: "shell.text_mode.select_an_object_above_after")
        public static let sitOnGround = L10nKey(rawValue: "shell.text_mode.sit_on_ground")
        public static let skipSceneAssetDownloads = L10nKey(rawValue: "shell.text_mode.skip_scene_asset_downloads")
        public static let standUp = L10nKey(rawValue: "shell.text_mode.stand_up")
        public static let stopAllAnimations = L10nKey(rawValue: "shell.text_mode.stop_all_animations")
        public static let takesEffectAtOnceNo = L10nKey(rawValue: "shell.text_mode.takes_effect_at_once_no")
        public static let touch = L10nKey(rawValue: "shell.text_mode.touch")
        public static let world = L10nKey(rawValue: "shell.text_mode.world")
        public static let allKeys: [L10nKey] = [animations, animesh, avatar, createLandmarkHere, descriptionOptional, grab, landmarkName, landmarks, moveGrabbedObject, noAnimationsInTheLoaded, noLandmarksInTheLandmarks, noObjectsInTheRegion, objectsHaveNoNamesHere, pay, radegastSWorldMenuVerbs, radegastStyleTextClientEverything, release, selectAnObjectAboveAfter, sitOnGround, skipSceneAssetDownloads, standUp, stopAllAnimations, takesEffectAtOnceNo, touch, world]
    }

    public enum Updates {
        public static let checkForUpdates = L10nKey(rawValue: "shell.updates.check_for_updates")
        public static let checkingForUpdates = L10nKey(rawValue: "shell.updates.checking_for_updates")
        public static let openAppStore = L10nKey(rawValue: "shell.updates.open_app_store")
        public static let skipThisVersion = L10nKey(rawValue: "shell.updates.skip_this_version")
        public static let updateNow = L10nKey(rawValue: "shell.updates.update_now")
        public static let allKeys: [L10nKey] = [checkForUpdates, checkingForUpdates, openAppStore, skipThisVersion, updateNow]
    }

    public enum Upload {
        public static let alphaMode = L10nKey(rawValue: "shell.upload.alpha_mode")
        public static let applyUnitScale = L10nKey(rawValue: "shell.upload.apply_unit_scale")
        public static let baseColor = L10nKey(rawValue: "shell.upload.base_color")
        public static let bitDepth = L10nKey(rawValue: "shell.upload.bit_depth")
        public static let channels = L10nKey(rawValue: "shell.upload.channels")
        public static let characters = L10nKey(rawValue: "shell.upload.characters")
        public static let conversion = L10nKey(rawValue: "shell.upload.conversion")
        public static let convertToYUp = L10nKey(rawValue: "shell.upload.convert_to_y_up")
        public static let convertedFromCollada = L10nKey(rawValue: "shell.upload.converted_from_collada")
        public static let copyUuid = L10nKey(rawValue: "shell.upload.copy_uuid")
        public static let description = L10nKey(rawValue: "shell.upload.description")
        public static let destinationFolder = L10nKey(rawValue: "shell.upload.destination_folder")
        public static let dimensions = L10nKey(rawValue: "shell.upload.dimensions")
        public static let dimensionsAreNotPowerOf = L10nKey(rawValue: "shell.upload.dimensions_are_not_power_of")
        public static let file = L10nKey(rawValue: "shell.upload.file")
        public static let frames = L10nKey(rawValue: "shell.upload.frames")
        public static let geometry = L10nKey(rawValue: "shell.upload.geometry")
        public static let gltfBinary = L10nKey(rawValue: "shell.upload.gltf_binary")
        public static let joints = L10nKey(rawValue: "shell.upload.joints")
        public static let kind = L10nKey(rawValue: "shell.upload.kind")
        public static let lines = L10nKey(rawValue: "shell.upload.lines")
        public static let llmeshPayload = L10nKey(rawValue: "shell.upload.llmesh_payload")
        public static let materials = L10nKey(rawValue: "shell.upload.materials")
        public static let metallic = L10nKey(rawValue: "shell.upload.metallic")
        public static let modify = L10nKey(rawValue: "shell.upload.modify")
        public static let nameIsLimitedTo63 = L10nKey(rawValue: "shell.upload.name_is_limited_to_63")
        public static let nextOwnerPermissions = L10nKey(rawValue: "shell.upload.next_owner_permissions")
        public static let pickPhoto = L10nKey(rawValue: "shell.upload.pick_photo")
        public static let preFlight = L10nKey(rawValue: "shell.upload.pre_flight")
        public static let priority = L10nKey(rawValue: "shell.upload.priority")
        public static let roughness = L10nKey(rawValue: "shell.upload.roughness")
        public static let sampleRate = L10nKey(rawValue: "shell.upload.sample_rate")
        public static let saveGlb = L10nKey(rawValue: "shell.upload.save_glb")
        public static let sourceAxisUnit = L10nKey(rawValue: "shell.upload.source_axis_unit")
        public static let tapConvertDaeGltf2 = L10nKey(rawValue: "shell.upload.tap_convert_dae_gltf_2")
        public static let transfer = L10nKey(rawValue: "shell.upload.transfer")
        public static let uploadReceipts = L10nKey(rawValue: "shell.upload.upload_receipts")
        public static let useCurrentFolder = L10nKey(rawValue: "shell.upload.use_current_folder")
        public static let allKeys: [L10nKey] = [alphaMode, applyUnitScale, baseColor, bitDepth, channels, characters, conversion, convertToYUp, convertedFromCollada, copyUuid, description, destinationFolder, dimensions, dimensionsAreNotPowerOf, file, frames, geometry, gltfBinary, joints, kind, lines, llmeshPayload, materials, metallic, modify, nameIsLimitedTo63, nextOwnerPermissions, pickPhoto, preFlight, priority, roughness, sampleRate, saveGlb, sourceAxisUnit, tapConvertDaeGltf2, transfer, uploadReceipts, useCurrentFolder]
    }

    public enum Voice {
        public static let moderationOptions = L10nKey(rawValue: "shell.voice.moderation_options")
        public static let muteAllVoices = L10nKey(rawValue: "shell.voice.mute_all_voices")
        public static let muteForMeOnly = L10nKey(rawValue: "shell.voice.mute_for_me_only")
        public static let muteVoice = L10nKey(rawValue: "shell.voice.mute_voice")
        public static let nearbyVoice = L10nKey(rawValue: "shell.voice.nearby_voice")
        public static let noOneIsInVoice = L10nKey(rawValue: "shell.voice.no_one_is_in_voice")
        public static let unmuteAllVoices = L10nKey(rawValue: "shell.voice.unmute_all_voices")
        public static let unmuteForMe = L10nKey(rawValue: "shell.voice.unmute_for_me")
        public static let unmuteVoice = L10nKey(rawValue: "shell.voice.unmute_voice")
        public static let viewerDefaultsOnOnVery = L10nKey(rawValue: "shell.voice.viewer_defaults_on_on_very")
        public static let voiceCallsAreNotWired = L10nKey(rawValue: "shell.voice.voice_calls_are_not_wired")
        public static let voiceProcessing = L10nKey(rawValue: "shell.voice.voice_processing")
        public static let allKeys: [L10nKey] = [moderationOptions, muteAllVoices, muteForMeOnly, muteVoice, nearbyVoice, noOneIsInVoice, unmuteAllVoices, unmuteForMe, unmuteVoice, viewerDefaultsOnOnVery, voiceCallsAreNotWired, voiceProcessing]
    }

    public enum World {
        public static let cam = L10nKey(rawValue: "shell.world.cam")
        public static let fly = L10nKey(rawValue: "shell.world.fly")
        public static let allKeys: [L10nKey] = [cam, fly]
    }

    public enum WorldControls {
        public static let active = L10nKey(rawValue: "shell.world_controls.active")
        public static let axisForwardBack = L10nKey(rawValue: "shell.world_controls.axis_forward_back")
        public static let axisLookPitch = L10nKey(rawValue: "shell.world_controls.axis_look_pitch")
        public static let axisLookYaw = L10nKey(rawValue: "shell.world_controls.axis_look_yaw")
        public static let axisStrafe = L10nKey(rawValue: "shell.world_controls.axis_strafe")
        public static let axisTurnYaw = L10nKey(rawValue: "shell.world_controls.axis_turn_yaw")
        public static let axisUpDown = L10nKey(rawValue: "shell.world_controls.axis_up_down")
        public static let axisZoom = L10nKey(rawValue: "shell.world_controls.axis_zoom")
        public static let controlStyle = L10nKey(rawValue: "shell.world_controls.control_style")
        public static let controllerInputStatus = L10nKey(rawValue: "shell.world_controls.controller_input_status")
        public static let gameControllers = L10nKey(rawValue: "shell.world_controls.game_controllers")
        public static let hardwareInput = L10nKey(rawValue: "shell.world_controls.hardware_input")
        public static let idle = L10nKey(rawValue: "shell.world_controls.idle")
        public static let liveMovementAxes = L10nKey(rawValue: "shell.world_controls.live_movement_axes")
        public static let noneConnected = L10nKey(rawValue: "shell.world_controls.none_connected")
        public static let off = L10nKey(rawValue: "shell.world_controls.off")
        public static let on = L10nKey(rawValue: "shell.world_controls.on")
        public static let run = L10nKey(rawValue: "shell.world_controls.run")
        public static let runDetent = L10nKey(rawValue: "shell.world_controls.run_detent")
        public static let runToggleHint = L10nKey(rawValue: "shell.world_controls.run_toggle_hint")
        public static let stagingSubtitle = L10nKey(rawValue: "shell.world_controls.staging_subtitle")
        public static let stagingTitle = L10nKey(rawValue: "shell.world_controls.staging_title")
        public static let allKeys: [L10nKey] = [active, axisForwardBack, axisLookPitch, axisLookYaw, axisStrafe, axisTurnYaw, axisUpDown, axisZoom, controlStyle, controllerInputStatus, gameControllers, hardwareInput, idle, liveMovementAxes, noneConnected, off, on, run, runDetent, runToggleHint, stagingSubtitle, stagingTitle]
    }

    public enum WorldMap {
        public static let agentsOnline = L10nKey(rawValue: "shell.world_map.agents_online")
        public static let categoryA11y = L10nKey(rawValue: "shell.world_map.category_a11y")
        public static let categoryAll = L10nKey(rawValue: "shell.world_map.category_all")
        public static let center = L10nKey(rawValue: "shell.world_map.center")
        public static let centerA11y = L10nKey(rawValue: "shell.world_map.center_a11y")
        public static let createLandmarkA11y = L10nKey(rawValue: "shell.world_map.create_landmark_a11y")
        public static let createLandmarkFailed = L10nKey(rawValue: "shell.world_map.create_landmark_failed")
        public static let createLandmarkHere = L10nKey(rawValue: "shell.world_map.create_landmark_here")
        public static let createdLandmark = L10nKey(rawValue: "shell.world_map.created_landmark")
        public static let currentLocation = L10nKey(rawValue: "shell.world_map.current_location")
        public static let descriptionOptional = L10nKey(rawValue: "shell.world_map.description_optional")
        public static let destinationGuideUnavailableDetail = L10nKey(rawValue: "shell.world_map.destination_guide_unavailable_detail")
        public static let destinationGuideUnavailableTitle = L10nKey(rawValue: "shell.world_map.destination_guide_unavailable_title")
        public static let directory = L10nKey(rawValue: "shell.world_map.directory")
        public static let directoryA11y = L10nKey(rawValue: "shell.world_map.directory_a11y")
        public static let go = L10nKey(rawValue: "shell.world_map.go")
        public static let gridCoords = L10nKey(rawValue: "shell.world_map.grid_coords")
        public static let landmarkDescriptionA11y = L10nKey(rawValue: "shell.world_map.landmark_description_a11y")
        public static let landmarkNameA11y = L10nKey(rawValue: "shell.world_map.landmark_name_a11y")
        public static let landmarkNamePlaceholder = L10nKey(rawValue: "shell.world_map.landmark_name_placeholder")
        public static let mapSummaryBase = L10nKey(rawValue: "shell.world_map.map_summary_base")
        public static let mapSummaryOffline = L10nKey(rawValue: "shell.world_map.map_summary_offline")
        public static let mapSummaryOnline = L10nKey(rawValue: "shell.world_map.map_summary_online")
        public static let mapSummaryRegion = L10nKey(rawValue: "shell.world_map.map_summary_region")
        public static let modeDestinations = L10nKey(rawValue: "shell.world_map.mode_destinations")
        public static let modeHistory = L10nKey(rawValue: "shell.world_map.mode_history")
        public static let modeLandmarks = L10nKey(rawValue: "shell.world_map.mode_landmarks")
        public static let modeMinimap = L10nKey(rawValue: "shell.world_map.mode_minimap")
        public static let modeViewA11y = L10nKey(rawValue: "shell.world_map.mode_view_a11y")
        public static let modeWorldMap = L10nKey(rawValue: "shell.world_map.mode_world_map")
        public static let noLandmarksHint = L10nKey(rawValue: "shell.world_map.no_landmarks_hint")
        public static let noLandmarksSaved = L10nKey(rawValue: "shell.world_map.no_landmarks_saved")
        public static let noTeleportHistory = L10nKey(rawValue: "shell.world_map.no_teleport_history")
        public static let noTeleportHistoryHint = L10nKey(rawValue: "shell.world_map.no_teleport_history_hint")
        public static let offlineWater = L10nKey(rawValue: "shell.world_map.offline_water")
        public static let quickNavigation = L10nKey(rawValue: "shell.world_map.quick_navigation")
        public static let savedLandmarksCount = L10nKey(rawValue: "shell.world_map.saved_landmarks_count")
        public static let search = L10nKey(rawValue: "shell.world_map.search")
        public static let searchA11y = L10nKey(rawValue: "shell.world_map.search_a11y")
        public static let slurlA11y = L10nKey(rawValue: "shell.world_map.slurl_a11y")
        public static let slurlPlaceholder = L10nKey(rawValue: "shell.world_map.slurl_placeholder")
        public static let teleportBackA11y = L10nKey(rawValue: "shell.world_map.teleport_back_a11y")
        public static let teleportBackShortA11y = L10nKey(rawValue: "shell.world_map.teleport_back_short_a11y")
        public static let teleportForwardA11y = L10nKey(rawValue: "shell.world_map.teleport_forward_a11y")
        public static let teleportForwardShortA11y = L10nKey(rawValue: "shell.world_map.teleport_forward_short_a11y")
        public static let teleportToRegionCoordsA11y = L10nKey(rawValue: "shell.world_map.teleport_to_region_coords_a11y")
        public static let visitedLocations = L10nKey(rawValue: "shell.world_map.visited_locations")
        public static let zoomInA11y = L10nKey(rawValue: "shell.world_map.zoom_in_a11y")
        public static let zoomOutA11y = L10nKey(rawValue: "shell.world_map.zoom_out_a11y")
        public static let allKeys: [L10nKey] = [agentsOnline, categoryA11y, categoryAll, center, centerA11y, createLandmarkA11y, createLandmarkFailed, createLandmarkHere, createdLandmark, currentLocation, descriptionOptional, destinationGuideUnavailableDetail, destinationGuideUnavailableTitle, directory, directoryA11y, go, gridCoords, landmarkDescriptionA11y, landmarkNameA11y, landmarkNamePlaceholder, mapSummaryBase, mapSummaryOffline, mapSummaryOnline, mapSummaryRegion, modeDestinations, modeHistory, modeLandmarks, modeMinimap, modeViewA11y, modeWorldMap, noLandmarksHint, noLandmarksSaved, noTeleportHistory, noTeleportHistoryHint, offlineWater, quickNavigation, savedLandmarksCount, search, searchA11y, slurlA11y, slurlPlaceholder, teleportBackA11y, teleportBackShortA11y, teleportForwardA11y, teleportForwardShortA11y, teleportToRegionCoordsA11y, visitedLocations, zoomInA11y, zoomOutA11y]
    }

    public static var allKeys: [L10nKey] { [Accessibility.allKeys, Account.allKeys, Ao.allKeys, AppShell.allKeys, Appearance.allKeys, AssetBlacklist.allKeys, Cache.allKeys, Calendar.allKeys, Camera.allKeys, Chat.allKeys, Common.allKeys, Connected.allKeys, Contacts.allKeys, Controls.allKeys, Crash.allKeys, Design.allKeys, Diagnostics.allKeys, Director.allKeys, Docked.allKeys, Gamepad.allKeys, Gestures.allKeys, Glow.allKeys, Graphics.allKeys, Groups.allKeys, Inventory.allKeys, InventoryExt.allKeys, Language.allKeys, LocalRegion.allKeys, Lod.allKeys, Login.allKeys, Macro.allKeys, Minimap.allKeys, More.allKeys, Motion.allKeys, Notifications.allKeys, Omnifilter.allKeys, Outfits.allKeys, Payment.allKeys, Presence.allKeys, QuickPrefs.allKeys, Radar.allKeys, Recording.allKeys, Rlva.allKeys, SavedAccounts.allKeys, ScriptDialog.allKeys, ShapeStudio.allKeys, Sound.allKeys, SpotShadow.allKeys, Streaming.allKeys, Teleport.allKeys, TextMode.allKeys, Updates.allKeys, Upload.allKeys, Voice.allKeys, World.allKeys, WorldControls.allKeys, WorldMap.allKeys].flatMap { $0 } }
}

public extension String {
    /// Substitutes `{var}` placeholders using `values` in a single pass.
    /// Supports all placeholder keys in `Localizable.xcstrings` (`{name}`, `{reason}`,
    /// `{destination}`, `{status}`, `{state}`, `{amount}`, `{target}`, and shell placeholders).
    /// Unknown placeholders remain literal, and substituted values are never re-scanned.
    func substitutingPlaceholders(_ values: [String: String]) -> String {
        guard !values.isEmpty, contains("{") else { return self }
        var result = ""
        result.reserveCapacity(count)
        var index = startIndex
        while index < endIndex {
            if self[index] == "{",
               let close = self[self.index(after: index)...].firstIndex(of: "}") {
                let nameStart = self.index(after: index)
                let token = String(self[nameStart ..< close])
                if !token.isEmpty,
                   token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
                   let replacement = values[token] {
                    result.append(replacement)
                    index = self.index(after: close)
                    continue
                }
            }
            result.append(self[index])
            index = self.index(after: index)
        }
        return result
    }
}
