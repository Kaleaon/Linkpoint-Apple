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
        let resolved = String(localized: resource)
        if resolved == key.rawValue {
            // Bundle lookup missed (SwiftPM test runner has no
            // compiled catalog in Bundle.main): fall back to
            // AppLocalization, which parses the copied raw
            // catalog under SwiftPM. In the app this never
            // triggers for a catalogued key.
            return AppLocalization.string(
                key.rawValue, locale: locale, bundle: bundle
            )
        }
        return resolved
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
        public static let forward = L10nKey(rawValue: "common.forward")
        public static let goBack = L10nKey(rawValue: "common.go_back")
        public static let loading = L10nKey(rawValue: "common.loading")
        public static let minimize = L10nKey(rawValue: "common.minimize")
        public static let moreOptions = L10nKey(rawValue: "common.more_options")
        public static let off = L10nKey(rawValue: "common.off")
        public static let on = L10nKey(rawValue: "common.on")
        public static let retry = L10nKey(rawValue: "common.retry")
        public static let save = L10nKey(rawValue: "common.save")
        public static let search = L10nKey(rawValue: "common.search")
        public static let redo = L10nKey(rawValue: "common.redo")
        public static let send = L10nKey(rawValue: "common.send")
        public static let undo = L10nKey(rawValue: "common.undo")
        public static let view = L10nKey(rawValue: "common.view")
        public static let stateCollapsed = L10nKey(rawValue: "common.state_collapsed")
        public static let stateExpanded = L10nKey(rawValue: "common.state_expanded")
        public static let allKeys: [L10nKey] = [accept, back, cancel, clear, close, decline, dismiss, forward, goBack, loading, minimize, moreOptions, off, on, redo, retry, save, search, send, undo, stateCollapsed, stateExpanded]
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
        public static let severityInfo = L10nKey(rawValue: "gridconsole.severity_info")
        public static let severityWarn = L10nKey(rawValue: "gridconsole.severity_warn")
        public static let severityError = L10nKey(rawValue: "gridconsole.severity_error")
        public static let allKeys: [L10nKey] = [clearLogs, copyLogs, downloadLogs, filterLogs, filterPlaceholder, severityInfo, severityWarn, severityError]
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
        public static let undoApplied = L10nKey(rawValue: "inventory.undo_applied")
        public static let redoApplied = L10nKey(rawValue: "inventory.redo_applied")
        public static let undoTargetMissing = L10nKey(rawValue: "inventory.undo_target_missing")
        public static let redoTargetMissing = L10nKey(rawValue: "inventory.redo_target_missing")
        public static let undoActionRename = L10nKey(rawValue: "inventory.undo_action_rename")
        public static let undoActionMove = L10nKey(rawValue: "inventory.undo_action_move")
        public static let undoActionTrash = L10nKey(rawValue: "inventory.undo_action_trash")
        public static let allKeys: [L10nKey] = [byAssetType, clearSearch, filterPlaceholder, landmarksUnknown, offerReceived, retryFetch, skeletonRebuild, toggleSelection, undoApplied, redoApplied, undoTargetMissing, redoTargetMissing, undoActionRename, undoActionMove, undoActionTrash]
    }

    public enum InventoryProperties {
        public static let action = L10nKey(rawValue: "inventory.properties.action")
        public static let actionA11y = L10nKey(rawValue: "inventory.properties.action_a11y")
        public static let title = L10nKey(rawValue: "inventory.properties.title")
        public static let copiedUuid = L10nKey(rawValue: "inventory.properties.copied_uuid")
        public static let sectionDetails = L10nKey(rawValue: "inventory.properties.section_details")
        public static let sectionPeople = L10nKey(rawValue: "inventory.properties.section_people")
        public static let sectionPermissions = L10nKey(rawValue: "inventory.properties.section_permissions")
        public static let sectionSale = L10nKey(rawValue: "inventory.properties.section_sale")
        public static let sectionIdentifiers = L10nKey(rawValue: "inventory.properties.section_identifiers")
        public static let name = L10nKey(rawValue: "inventory.properties.name")
        public static let description = L10nKey(rawValue: "inventory.properties.description")
        public static let descriptionPlaceholder = L10nKey(rawValue: "inventory.properties.description_placeholder")
        public static let assetType = L10nKey(rawValue: "inventory.properties.asset_type")
        public static let location = L10nKey(rawValue: "inventory.properties.location")
        public static let acquired = L10nKey(rawValue: "inventory.properties.acquired")
        public static let linkBadge = L10nKey(rawValue: "inventory.properties.link_badge")
        public static let creator = L10nKey(rawValue: "inventory.properties.creator")
        public static let owner = L10nKey(rawValue: "inventory.properties.owner")
        public static let group = L10nKey(rawValue: "inventory.properties.group")
        public static let groupNone = L10nKey(rawValue: "inventory.properties.group_none")
        public static let groupOwned = L10nKey(rawValue: "inventory.properties.group_owned")
        public static let redactedName = L10nKey(rawValue: "inventory.properties.redacted_name")
        public static let unknownValue = L10nKey(rawValue: "inventory.properties.unknown_value")
        public static let openProfileA11y = L10nKey(rawValue: "inventory.properties.open_profile_a11y")
        public static let ownerPermissions = L10nKey(rawValue: "inventory.properties.owner_permissions")
        public static let basePermissions = L10nKey(rawValue: "inventory.properties.base_permissions")
        public static let permModify = L10nKey(rawValue: "inventory.properties.perm_modify")
        public static let permCopy = L10nKey(rawValue: "inventory.properties.perm_copy")
        public static let permTransfer = L10nKey(rawValue: "inventory.properties.perm_transfer")
        public static let permNone = L10nKey(rawValue: "inventory.properties.perm_none")
        public static let shareWithGroup = L10nKey(rawValue: "inventory.properties.share_with_group")
        public static let allowEveryoneCopy = L10nKey(rawValue: "inventory.properties.allow_everyone_copy")
        public static let nextOwnerHeading = L10nKey(rawValue: "inventory.properties.next_owner_heading")
        public static let saleType = L10nKey(rawValue: "inventory.properties.sale_type")
        public static let saleNotForSale = L10nKey(rawValue: "inventory.properties.sale_not_for_sale")
        public static let saleOriginal = L10nKey(rawValue: "inventory.properties.sale_original")
        public static let saleCopy = L10nKey(rawValue: "inventory.properties.sale_copy")
        public static let saleContents = L10nKey(rawValue: "inventory.properties.sale_contents")
        public static let salePrice = L10nKey(rawValue: "inventory.properties.sale_price")
        public static let itemUuid = L10nKey(rawValue: "inventory.properties.item_uuid")
        public static let assetUuid = L10nKey(rawValue: "inventory.properties.asset_uuid")
        public static let copyItemUuid = L10nKey(rawValue: "inventory.properties.copy_item_uuid")
        public static let copyAssetUuid = L10nKey(rawValue: "inventory.properties.copy_asset_uuid")
        public static let readonlyOffline = L10nKey(rawValue: "inventory.properties.readonly_offline")
        public static let readonlyLink = L10nKey(rawValue: "inventory.properties.readonly_link")
        public static let readonlyNoModify = L10nKey(rawValue: "inventory.properties.readonly_no_modify")
        public static let readonlyNoAis = L10nKey(rawValue: "inventory.properties.readonly_no_ais")
        public static let readonlyUnsupported = L10nKey(rawValue: "inventory.properties.readonly_unsupported")
        public static let saveChanges = L10nKey(rawValue: "inventory.properties.save_changes")
        public static let saving = L10nKey(rawValue: "inventory.properties.saving")
        public static let savedNotice = L10nKey(rawValue: "inventory.properties.saved_notice")
        public static let errorInvalid = L10nKey(rawValue: "inventory.properties.error_invalid")
        public static let errorSaveFailed = L10nKey(rawValue: "inventory.properties.error_save_failed")
        public static let errorUnsupportedPerms = L10nKey(rawValue: "inventory.properties.error_unsupported_perms")
        public static let allKeys: [L10nKey] = [
            action, actionA11y, title, copiedUuid, sectionDetails, sectionPeople,
            sectionPermissions, sectionSale, sectionIdentifiers, name, description,
            descriptionPlaceholder, assetType, location, acquired, linkBadge, creator,
            owner, group, groupNone, groupOwned, redactedName, unknownValue,
            openProfileA11y, ownerPermissions, basePermissions, permModify, permCopy,
            permTransfer, permNone, shareWithGroup, allowEveryoneCopy, nextOwnerHeading,
            saleType, saleNotForSale, saleOriginal, saleCopy, saleContents, salePrice,
            itemUuid, assetUuid, copyItemUuid, copyAssetUuid, readonlyOffline,
            readonlyLink, readonlyNoModify, readonlyNoAis, readonlyUnsupported,
            saveChanges, saving, savedNotice, errorInvalid, errorSaveFailed,
            errorUnsupportedPerms,
        ]
    }

    public enum HopItinerary {
        public static let hudCompleted = L10nKey(rawValue: "hop_itinerary.hud_completed")
        public static let hudEmpty = L10nKey(rawValue: "hop_itinerary.hud_empty")
        public static let hudRetryDeferred = L10nKey(rawValue: "hop_itinerary.hud_retry_deferred")
        public static let hudPausedBadge = L10nKey(rawValue: "hop_itinerary.hud_paused_badge")
        public static let hudNextStop = L10nKey(rawValue: "hop_itinerary.hud_next_stop")
        public static let hudRetryAction = L10nKey(rawValue: "hop_itinerary.hud_retry_action")
        public static let hudSkip = L10nKey(rawValue: "hop_itinerary.hud_skip")
        public static let hudPause = L10nKey(rawValue: "hop_itinerary.hud_pause")
        public static let hudResume = L10nKey(rawValue: "hop_itinerary.hud_resume")
        public static let hudExit = L10nKey(rawValue: "hop_itinerary.hud_exit")
        public static let hudExpandCd = L10nKey(rawValue: "hop_itinerary.hud_expand_cd")
        public static let hudCollapseCd = L10nKey(rawValue: "hop_itinerary.hud_collapse_cd")
        public static let hudDeferredSummary = L10nKey(rawValue: "hop_itinerary.hud_deferred_summary")
        public static let crossGridTitle = L10nKey(rawValue: "hop_itinerary.cross_grid_title")
        public static let crossGridBody = L10nKey(rawValue: "hop_itinerary.cross_grid_body")
        public static let crossGridConfirm = L10nKey(rawValue: "hop_itinerary.cross_grid_confirm")
        public static let allKeys: [L10nKey] = [hudCompleted, hudEmpty, hudRetryDeferred, hudPausedBadge, hudNextStop, hudRetryAction, hudSkip, hudPause, hudResume, hudExit, hudExpandCd, hudCollapseCd, hudDeferredSummary, crossGridTitle, crossGridBody, crossGridConfirm]
    }

    public enum Login {
        public static let addCustomGrid = L10nKey(rawValue: "login.add_custom_grid")
        public static let allowInsecureHttp = L10nKey(rawValue: "login.allow_insecure_http")
        public static let allowInsecureTls = L10nKey(rawValue: "login.allow_insecure_tls")
        public static let authenticatorCode = L10nKey(rawValue: "login.authenticator_code")
        public static let avatarName = L10nKey(rawValue: "login.avatar_name")
        public static let avatarNameExample = L10nKey(rawValue: "login.avatar_name_example")
        public static let cancelAddingGrid = L10nKey(rawValue: "login.cancel_adding_grid")
        public static let deleteCustomGrid = L10nKey(rawValue: "login.delete_custom_grid")
        public static let editCustomGrid = L10nKey(rawValue: "login.edit_custom_grid")
        public static let fetchGridInfo = L10nKey(rawValue: "login.fetch_grid_info")
        public static let fetchingGridInfo = L10nKey(rawValue: "login.fetching_grid_info")
        public static let gridInfoLoaded = L10nKey(rawValue: "login.grid_info_loaded")
        public static let gridName = L10nKey(rawValue: "login.grid_name")
        public static let gridNamePlaceholder = L10nKey(rawValue: "login.grid_name_placeholder")
        public static let insecureHttpConfirm = L10nKey(rawValue: "login.insecure_http.confirm")
        public static let insecureHttpMessage = L10nKey(rawValue: "login.insecure_http.message")
        public static let insecureHttpTitle = L10nKey(rawValue: "login.insecure_http.title")
        public static let loginUri = L10nKey(rawValue: "login.login_uri")
        public static let loginUriPlaceholder = L10nKey(rawValue: "login.login_uri_placeholder")
        public static let openSettings = L10nKey(rawValue: "login.open_settings")
        public static let password = L10nKey(rawValue: "login.password")
        public static let refreshCustomGrid = L10nKey(rawValue: "login.refresh_custom_grid")
        public static let refreshingGridInfo = L10nKey(rawValue: "login.refreshing_grid_info")
        public static let removeProfile = L10nKey(rawValue: "login.remove_profile")
        public static let saveCustomGrid = L10nKey(rawValue: "login.save_custom_grid")
        public static let saveProfile = L10nKey(rawValue: "login.save_profile")
        public static let savedProfile = L10nKey(rawValue: "login.saved_profile")
        public static let selectSavedProfile = L10nKey(rawValue: "login.select_saved_profile")
        public static let toggleLogoAnimation = L10nKey(rawValue: "login.toggle_logo_animation")
        public static let allKeys: [L10nKey] = [addCustomGrid, allowInsecureHttp, allowInsecureTls, authenticatorCode, avatarName, avatarNameExample, cancelAddingGrid, deleteCustomGrid, editCustomGrid, fetchGridInfo, fetchingGridInfo, gridInfoLoaded, gridName, gridNamePlaceholder, insecureHttpConfirm, insecureHttpMessage, insecureHttpTitle, loginUri, loginUriPlaceholder, openSettings, password, refreshCustomGrid, refreshingGridInfo, removeProfile, saveCustomGrid, saveProfile, savedProfile, selectSavedProfile, toggleLogoAnimation]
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
        public static let oarImportOpenFailed = L10nKey(rawValue: "offlinegrid.oar_import_open_failed")
        public static let lastName = L10nKey(rawValue: "offlinegrid.last_name")
        public static let localPassword = L10nKey(rawValue: "offlinegrid.local_password")
        public static let retryReconnection = L10nKey(rawValue: "offlinegrid.retry_reconnection")
        public static let saveAccount = L10nKey(rawValue: "offlinegrid.save_account")
        public static let toggleGridStatus = L10nKey(rawValue: "offlinegrid.toggle_grid_status")
        public static let typePlaceholder = L10nKey(rawValue: "offlinegrid.type_placeholder")
        public static let uploadToSl = L10nKey(rawValue: "offlinegrid.upload_to_sl")
        public static let allKeys: [L10nKey] = [accountSetup, addAsset, assetTitle, assetTitlePlaceholder, assetType, cancelModal, cancelRecovery, clearCache, firstName, importOar, lastName, oarImportOpenFailed, localPassword, retryReconnection, saveAccount, toggleGridStatus, typePlaceholder, uploadToSl]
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
        public static let accessGatesDenyAgeSummary = L10nKey(rawValue: "parcel.access_gates.deny_age_summary")
        public static let accessGatesDenyAgeTitle = L10nKey(rawValue: "parcel.access_gates.deny_age_title")
        public static let accessGatesDenyAnonymousSummary = L10nKey(rawValue: "parcel.access_gates.deny_anonymous_summary")
        public static let accessGatesDenyAnonymousTitle = L10nKey(rawValue: "parcel.access_gates.deny_anonymous_title")
        public static let accessGatesSectionTitle = L10nKey(rawValue: "parcel.access_gates.section_title")
        public static let addEntry = L10nKey(rawValue: "parcel.add_entry")
        public static let createLandmark = L10nKey(rawValue: "parcel.create_landmark")
        public static let description = L10nKey(rawValue: "parcel.description")
        public static let editDiscardAndLoadNewParcel = L10nKey(rawValue: "parcel.edit.discard_and_load_new_parcel")
        public static let editKeepEditing = L10nKey(rawValue: "parcel.edit.keep_editing")
        public static let editKeepMyEdits = L10nKey(rawValue: "parcel.edit.keep_my_edits")
        public static let editReloadServerValues = L10nKey(rawValue: "parcel.edit.reload_server_values")
        public static let editServerChanged = L10nKey(rawValue: "parcel.edit.server_changed")
        public static let editUnsavedEdits = L10nKey(rawValue: "parcel.edit.unsaved_edits")
        public static let parcelFallback = L10nKey(rawValue: "parcel.fallback")
        public static let parcelFallbackWithId = L10nKey(rawValue: "parcel.fallback_with_id")
        public static let parcelCapacity = L10nKey(rawValue: "parcel.parcel_capacity")
        public static let parcelFlags = L10nKey(rawValue: "parcel.parcel_flags")
        public static let parcelOwner = L10nKey(rawValue: "parcel.parcel_owner")
        public static let permissions = L10nKey(rawValue: "parcel.permissions")
        public static let primCapacity = L10nKey(rawValue: "parcel.prim_capacity")
        public static let privacyObscureCapUnsupported = L10nKey(rawValue: "parcel.privacy.obscure_cap_unsupported")
        public static let privacyObscureMediaSummary = L10nKey(rawValue: "parcel.privacy.obscure_media_summary")
        public static let privacyObscureMediaTitle = L10nKey(rawValue: "parcel.privacy.obscure_media_title")
        public static let privacyObscureMusicSummary = L10nKey(rawValue: "parcel.privacy.obscure_music_summary")
        public static let privacyObscureMusicTitle = L10nKey(rawValue: "parcel.privacy.obscure_music_title")
        public static let privacySectionTitle = L10nKey(rawValue: "parcel.privacy.section_title")
        public static let privacySoundLocalSummary = L10nKey(rawValue: "parcel.privacy.sound_local_summary")
        public static let privacySoundLocalTitle = L10nKey(rawValue: "parcel.privacy.sound_local_title")
        public static let privacyVoiceRequiresAllow = L10nKey(rawValue: "parcel.privacy.voice_requires_allow")
        public static let privacyVoiceRestrictSummary = L10nKey(rawValue: "parcel.privacy.voice_restrict_summary")
        public static let privacyVoiceRestrictTitle = L10nKey(rawValue: "parcel.privacy.voice_restrict_title")
        public static let regionInfo = L10nKey(rawValue: "parcel.region_info")
        public static let reloadMedia = L10nKey(rawValue: "parcel.reload_media")
        public static let returnPrims = L10nKey(rawValue: "parcel.return_prims")
        public static let sectionFlags = L10nKey(rawValue: "parcel.section.flags")
        public static let cancelSale = L10nKey(rawValue: "parcel.cancel_sale")
        public static let cancelSaleUnavailable = L10nKey(rawValue: "parcel.cancel_sale_unavailable")
        public static let editLandSale = L10nKey(rawValue: "parcel.edit_land_sale")
        public static let sellLand = L10nKey(rawValue: "parcel.sell_land")
        public static let sellLandBackToEdit = L10nKey(rawValue: "parcel.sell_land.back_to_edit")
        public static let sellLandBuyerAnyone = L10nKey(rawValue: "parcel.sell_land.buyer_anyone")
        public static let sellLandBuyerLabel = L10nKey(rawValue: "parcel.sell_land.buyer_label")
        public static let sellLandBuyerPlaceholder = L10nKey(rawValue: "parcel.sell_land.buyer_placeholder")
        public static let sellLandCancelConfirmed = L10nKey(rawValue: "parcel.sell_land.cancel_confirmed")
        public static let sellLandCancelTitle = L10nKey(rawValue: "parcel.sell_land.cancel_title")
        public static let sellLandCancelWarning = L10nKey(rawValue: "parcel.sell_land.cancel_warning")
        public static let sellLandConfirmButton = L10nKey(rawValue: "parcel.sell_land.confirm_button")
        public static let sellLandConfirmCancelButton = L10nKey(rawValue: "parcel.sell_land.confirm_cancel_button")
        public static let sellLandConfirmWarning = L10nKey(rawValue: "parcel.sell_land.confirm_warning")
        public static let sellLandConfirmed = L10nKey(rawValue: "parcel.sell_land.confirmed")
        public static let sellLandDismissBlocked = L10nKey(rawValue: "parcel.sell_land.dismiss_blocked")
        public static let sellLandIncludeObjects = L10nKey(rawValue: "parcel.sell_land.include_objects")
        public static let sellLandInvalidBuyer = L10nKey(rawValue: "parcel.sell_land.invalid_buyer")
        public static let sellLandInvalidPrice = L10nKey(rawValue: "parcel.sell_land.invalid_price")
        public static let sellLandObjectsNo = L10nKey(rawValue: "parcel.sell_land.objects_no")
        public static let sellLandObjectsYes = L10nKey(rawValue: "parcel.sell_land.objects_yes")
        public static let sellLandPriceLabel = L10nKey(rawValue: "parcel.sell_land.price_label")
        public static let sellLandReviewButton = L10nKey(rawValue: "parcel.sell_land.review_button")
        public static let sellLandSubmitting = L10nKey(rawValue: "parcel.sell_land.submitting")
        public static let sellLandTitle = L10nKey(rawValue: "parcel.sell_land.title")
        public static let sellLandUnavailable = L10nKey(rawValue: "parcel.sell_land_unavailable")
        public static let teleportHere = L10nKey(rawValue: "parcel.teleport_here")
        public static let experiencesAlreadyInList = L10nKey(rawValue: "parcel.experiences.already_in_list")
        public static let experiencesChipAllowed = L10nKey(rawValue: "parcel.experiences.chip_allowed")
        public static let experiencesChipBlocked = L10nKey(rawValue: "parcel.experiences.chip_blocked")
        public static let experiencesChipKey = L10nKey(rawValue: "parcel.experiences.chip_key")
        public static let experiencesEmptyAllowed = L10nKey(rawValue: "parcel.experiences.empty_allowed")
        public static let experiencesEmptyBlocked = L10nKey(rawValue: "parcel.experiences.empty_blocked")
        public static let experiencesEmptyKey = L10nKey(rawValue: "parcel.experiences.empty_key")
        public static let experiencesEstateHelperAllowed = L10nKey(rawValue: "parcel.experiences.estate_helper_allowed")
        public static let experiencesEstateHelperBlocked = L10nKey(rawValue: "parcel.experiences.estate_helper_blocked")
        public static let experiencesEstateHelperKey = L10nKey(rawValue: "parcel.experiences.estate_helper_key")
        public static let experiencesInvalidUuid = L10nKey(rawValue: "parcel.experiences.invalid_uuid")
        public static let experiencesLoading = L10nKey(rawValue: "parcel.experiences.loading")
        public static let experiencesParcelHelperAllowed = L10nKey(rawValue: "parcel.experiences.parcel_helper_allowed")
        public static let experiencesParcelHelperBlocked = L10nKey(rawValue: "parcel.experiences.parcel_helper_blocked")
        public static let experiencesReadOnlyNotice = L10nKey(rawValue: "parcel.experiences.read_only_notice")
        public static let experiencesTab = L10nKey(rawValue: "parcel.experiences.tab")
        public static let experiencesUnsupportedBody = L10nKey(rawValue: "parcel.experiences.unsupported_body")
        public static let experiencesUnsupportedTitle = L10nKey(rawValue: "parcel.experiences.unsupported_title")
        public static let adminBanRequested = L10nKey(rawValue: "settings_parcel_admin_ban_requested")
        public static let adminBanRequestedNamed = L10nKey(rawValue: "settings_parcel_admin_ban_requested_named")
        public static let adminAllowedRequestedNamed = L10nKey(rawValue: "settings_parcel_admin_allowed_requested_named")
        public static let statusBarLocationHidden = L10nKey(rawValue: "parcel.status_bar.location_hidden")
        public static let statusBarOpenInfoHint = L10nKey(rawValue: "parcel.status_bar.open_info_hint")
        public static let statusBarLocationHiddenHint = L10nKey(rawValue: "parcel.status_bar.location_hidden_hint")
        public static let statusBarRestrictionsTitle = L10nKey(rawValue: "parcel.status_bar.restrictions_title")
        public static let statusBarCopySlurl = L10nKey(rawValue: "parcel.status_bar.copy_slurl")
        public static let statusBarCopyWebSlurl = L10nKey(rawValue: "parcel.status_bar.copy_web_slurl")
        public static let statusBarSlurlCopied = L10nKey(rawValue: "parcel.status_bar.slurl_copied")
        public static let statusBarSlurlCopiedAnnouncement = L10nKey(rawValue: "parcel.status_bar.slurl_copied_announcement")
        public static let statusBarCopySlurlA11y = L10nKey(rawValue: "parcel.status_bar.copy_slurl_a11y")
        public static let statusBarOpenInfoA11y = L10nKey(rawValue: "parcel.status_bar.open_info_a11y")
        public static let statusBarRestrictionNoFly = L10nKey(rawValue: "parcel.status_bar.restriction.no_fly")
        public static let statusBarRestrictionNoFlyDesc = L10nKey(rawValue: "parcel.status_bar.restriction.no_fly_desc")
        public static let statusBarRestrictionNoBuild = L10nKey(rawValue: "parcel.status_bar.restriction.no_build")
        public static let statusBarRestrictionNoBuildDesc = L10nKey(rawValue: "parcel.status_bar.restriction.no_build_desc")
        public static let statusBarRestrictionNoScripts = L10nKey(rawValue: "parcel.status_bar.restriction.no_scripts")
        public static let statusBarRestrictionNoScriptsDesc = L10nKey(rawValue: "parcel.status_bar.restriction.no_scripts_desc")
        public static let statusBarRestrictionNoPush = L10nKey(rawValue: "parcel.status_bar.restriction.no_push")
        public static let statusBarRestrictionNoPushDesc = L10nKey(rawValue: "parcel.status_bar.restriction.no_push_desc")
        public static let statusBarRestrictionDamage = L10nKey(rawValue: "parcel.status_bar.restriction.damage")
        public static let statusBarRestrictionDamageDesc = L10nKey(rawValue: "parcel.status_bar.restriction.damage_desc")
        public static let statusBarRestrictionNoVoice = L10nKey(rawValue: "parcel.status_bar.restriction.no_voice")
        public static let statusBarRestrictionNoVoiceDesc = L10nKey(rawValue: "parcel.status_bar.restriction.no_voice_desc")
        public static let statusBarRestrictionHiddenAvatars = L10nKey(rawValue: "parcel.status_bar.restriction.hidden_avatars")
        public static let statusBarRestrictionHiddenAvatarsDesc = L10nKey(rawValue: "parcel.status_bar.restriction.hidden_avatars_desc")
        public static let subdivideLand = L10nKey(rawValue: "parcel.subdivide_land")
        public static let subdivideLandUnavailable = L10nKey(rawValue: "parcel.subdivide_land_unavailable")
        public static let joinLand = L10nKey(rawValue: "parcel.join_land")
        public static let joinLandUnavailable = L10nKey(rawValue: "parcel.join_land_unavailable")
        public static let gridSelectorMapHeader = L10nKey(rawValue: "parcel.grid_selector.map_header")
        public static let gridSelectorWaitingOverlay = L10nKey(rawValue: "parcel.grid_selector.waiting_overlay")
        public static let gridSelectorDragHint = L10nKey(rawValue: "parcel.grid_selector.drag_hint")
        public static let gridSelectorBoundsHeader = L10nKey(rawValue: "parcel.grid_selector.bounds_header")
        public static let gridSelectorAreaLabel = L10nKey(rawValue: "parcel.grid_selector.area_label")
        public static let gridSelectorWestLabel = L10nKey(rawValue: "parcel.grid_selector.west_label")
        public static let gridSelectorSouthLabel = L10nKey(rawValue: "parcel.grid_selector.south_label")
        public static let gridSelectorEastLabel = L10nKey(rawValue: "parcel.grid_selector.east_label")
        public static let gridSelectorNorthLabel = L10nKey(rawValue: "parcel.grid_selector.north_label")
        public static let gridSelectorDecreaseEdge = L10nKey(rawValue: "parcel.grid_selector.decrease_edge")
        public static let gridSelectorIncreaseEdge = L10nKey(rawValue: "parcel.grid_selector.increase_edge")
        public static let gridSelectorInvalidDivide = L10nKey(rawValue: "parcel.grid_selector.invalid_divide")
        public static let gridSelectorInvalidJoin = L10nKey(rawValue: "parcel.grid_selector.invalid_join")
        public static let gridSelectorMapAccessibilityLabel = L10nKey(rawValue: "parcel.grid_selector.map_accessibility_label")
        public static let allKeys: [L10nKey] = [accessGatesDenyAgeSummary, accessGatesDenyAgeTitle, accessGatesDenyAnonymousSummary, accessGatesDenyAnonymousTitle, accessGatesSectionTitle, addEntry, cancelSale, cancelSaleUnavailable, createLandmark, description, editDiscardAndLoadNewParcel, editKeepEditing, editKeepMyEdits, editLandSale, editReloadServerValues, editServerChanged, editUnsavedEdits, parcelCapacity, parcelFlags, parcelOwner, permissions, primCapacity, privacyObscureCapUnsupported, privacyObscureMediaSummary, privacyObscureMediaTitle, privacyObscureMusicSummary, privacyObscureMusicTitle, privacySectionTitle, privacySoundLocalSummary, privacySoundLocalTitle, privacyVoiceRequiresAllow, privacyVoiceRestrictSummary, privacyVoiceRestrictTitle, regionInfo, reloadMedia, returnPrims, sectionFlags, sellLand, sellLandBackToEdit, sellLandBuyerAnyone, sellLandBuyerLabel, sellLandBuyerPlaceholder, sellLandCancelConfirmed, sellLandCancelTitle, sellLandCancelWarning, sellLandConfirmButton, sellLandConfirmCancelButton, sellLandConfirmWarning, sellLandConfirmed, sellLandDismissBlocked, sellLandIncludeObjects, sellLandInvalidBuyer, sellLandInvalidPrice, sellLandObjectsNo, sellLandObjectsYes, sellLandPriceLabel, sellLandReviewButton, sellLandSubmitting, sellLandTitle, sellLandUnavailable, teleportHere, experiencesAlreadyInList, experiencesChipAllowed, experiencesChipBlocked, experiencesChipKey, experiencesEmptyAllowed, experiencesEmptyBlocked, experiencesEmptyKey, experiencesEstateHelperAllowed, experiencesEstateHelperBlocked, experiencesEstateHelperKey, experiencesInvalidUuid, experiencesLoading, experiencesParcelHelperAllowed, experiencesParcelHelperBlocked, experiencesReadOnlyNotice, experiencesTab, experiencesUnsupportedBody, experiencesUnsupportedTitle, adminBanRequested, adminBanRequestedNamed, adminAllowedRequestedNamed, parcelFallback, parcelFallbackWithId, statusBarLocationHidden, statusBarOpenInfoHint, statusBarLocationHiddenHint, statusBarRestrictionsTitle, statusBarCopySlurl, statusBarCopyWebSlurl, statusBarSlurlCopied, statusBarSlurlCopiedAnnouncement, statusBarCopySlurlA11y, statusBarOpenInfoA11y, statusBarRestrictionNoFly, statusBarRestrictionNoFlyDesc, statusBarRestrictionNoBuild, statusBarRestrictionNoBuildDesc, statusBarRestrictionNoScripts, statusBarRestrictionNoScriptsDesc, statusBarRestrictionNoPush, statusBarRestrictionNoPushDesc, statusBarRestrictionDamage, statusBarRestrictionDamageDesc, statusBarRestrictionNoVoice, statusBarRestrictionNoVoiceDesc, statusBarRestrictionHiddenAvatars, statusBarRestrictionHiddenAvatarsDesc, subdivideLand, subdivideLandUnavailable, joinLand, joinLandUnavailable, gridSelectorMapHeader, gridSelectorWaitingOverlay, gridSelectorDragHint, gridSelectorBoundsHeader, gridSelectorAreaLabel, gridSelectorWestLabel, gridSelectorSouthLabel, gridSelectorEastLabel, gridSelectorNorthLabel, gridSelectorDecreaseEdge, gridSelectorIncreaseEdge, gridSelectorInvalidDivide, gridSelectorInvalidJoin, gridSelectorMapAccessibilityLabel]
    }

    public enum Profile {
        public static let addClassified = L10nKey(rawValue: "profile.add_classified")
        public static let addPick = L10nKey(rawValue: "profile.add_pick")
        public static let autoRenew = L10nKey(rawValue: "profile.auto_renew")
        public static let category = L10nKey(rawValue: "profile.category")
        public static let chooseTexture = L10nKey(rawValue: "profile.choose_texture")
        public static let chooseTextureFor = L10nKey(rawValue: "profile.choose_texture_for")
        public static let classified = L10nKey(rawValue: "profile.classified")
        public static let classifiedDefaultTitle = L10nKey(rawValue: "profile.classified_default_title")
        public static let classifiedFeeConfirmTitle = L10nKey(rawValue: "profile.classified_fee_confirm_title")
        public static let classifiedFeeIncreaseMessage = L10nKey(rawValue: "profile.classified_fee_increase_message")
        public static let classifiedFeeNewMessage = L10nKey(rawValue: "profile.classified_fee_new_message")
        public static let classifiedPayAndPublish = L10nKey(rawValue: "profile.classified_pay_and_publish")
        public static let classifiedRowHint = L10nKey(rawValue: "profile.classified_row_hint")
        public static let classifiedsCount = L10nKey(rawValue: "profile.classifieds_count")
        public static let clearPhoto = L10nKey(rawValue: "profile.clear_photo")
        public static let coordinates = L10nKey(rawValue: "profile.coordinates")
        public static let deleteClassified = L10nKey(rawValue: "profile.delete_classified")
        public static let deleteClassifiedConfirmMessage = L10nKey(rawValue: "profile.delete_classified_confirm_message")
        public static let deletePick = L10nKey(rawValue: "profile.delete_pick")
        public static let deletePickConfirmMessage = L10nKey(rawValue: "profile.delete_pick_confirm_message")
        public static let editClassified = L10nKey(rawValue: "profile.edit_classified")
        public static let editPick = L10nKey(rawValue: "profile.edit_pick")
        public static let firstLife = L10nKey(rawValue: "profile.first_life")
        public static let gridProfileUnavailable = L10nKey(rawValue: "profile.grid_profile_unavailable")
        public static let locationActions = L10nKey(rawValue: "profile.location_actions")
        public static let maturity = L10nKey(rawValue: "profile.maturity")
        public static let mutedSuffix = L10nKey(rawValue: "profile.muted_suffix")
        public static let noClassifieds = L10nKey(rawValue: "profile.no_classifieds")
        public static let noPicks = L10nKey(rawValue: "profile.no_picks")
        public static let notes = L10nKey(rawValue: "profile.notes")
        public static let offerTeleport = L10nKey(rawValue: "profile.offer_teleport")
        public static let openWebProfile = L10nKey(rawValue: "profile.open_web_profile")
        public static let photos = L10nKey(rawValue: "profile.photos")
        public static let pick = L10nKey(rawValue: "profile.pick")
        public static let pickRowHint = L10nKey(rawValue: "profile.pick_row_hint")
        public static let price = L10nKey(rawValue: "profile.price")
        public static let region = L10nKey(rawValue: "profile.region")
        public static let resident = L10nKey(rawValue: "profile.resident")
        public static let residentUuidClipLabel = L10nKey(rawValue: "profile.resident_uuid_clip_label")
        public static let saveNotes = L10nKey(rawValue: "profile.save_notes")
        public static let sendIm = L10nKey(rawValue: "profile.send_im")
        public static let showOnMap = L10nKey(rawValue: "profile.show_on_map")
        public static let showOnWorldMapA11y = L10nKey(rawValue: "profile.show_on_world_map_a11y")
        public static let teleportToA11y = L10nKey(rawValue: "profile.teleport_to_a11y")
        public static let webProfile = L10nKey(rawValue: "profile.web_profile")
        public static let yourAccount = L10nKey(rawValue: "profile.your_account")
        public static let allKeys: [L10nKey] = [addClassified, addPick, autoRenew, category, chooseTexture, chooseTextureFor, classified, classifiedDefaultTitle, classifiedFeeConfirmTitle, classifiedFeeIncreaseMessage, classifiedFeeNewMessage, classifiedPayAndPublish, classifiedRowHint, classifiedsCount, clearPhoto, coordinates, deleteClassified, deleteClassifiedConfirmMessage, deletePick, deletePickConfirmMessage, editClassified, editPick, firstLife, gridProfileUnavailable, locationActions, maturity, mutedSuffix, noClassifieds, noPicks, notes, offerTeleport, openWebProfile, photos, pick, pickRowHint, price, region, resident, residentUuidClipLabel, saveNotes, sendIm, showOnMap, showOnWorldMapA11y, teleportToA11y, webProfile, yourAccount]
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
        public static let disconnectAcknowledge = L10nKey(rawValue: "session.disconnect.acknowledge")
        public static let disconnectDetailInRegion = L10nKey(rawValue: "session.disconnect.detail_in_region")
        public static let disconnectKickedTitle = L10nKey(rawValue: "session.disconnect.kicked_title")
        public static let disconnectReconnect = L10nKey(rawValue: "session.disconnect.reconnect")
        public static let disconnectReconnectToRegion = L10nKey(rawValue: "session.disconnect.reconnect_to_region")
        public static let disconnectViewChat = L10nKey(rawValue: "session.disconnect.view_chat")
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
        public static let allKeys: [L10nKey] = [capsUnreachable, circuitNoAnswer, disconnectAcknowledge, disconnectDetailInRegion, disconnectKickedTitle, disconnectReconnect, disconnectReconnectToRegion, disconnectViewChat, disconnectedBySimulator, disconnectedNoResponse, recoveryDismiss, recoveryFailed, recoveryReconnecting, recoveryRecovered, recoveryRetry, recoveryWaitingBackground, recoveryWaitingNetwork, teleportArrived, teleportArriving, teleportArrivingProgress, teleportContacting, teleportContinuing, teleportDestination, teleportFailed, teleportRegionCrossFailed, teleportResolving, teleportRetrying, teleportStarted, teleportTeleporting, teleportWithinRegion]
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
        public static let chatPlayTypingAnimationSummaryOff = L10nKey(rawValue: "settings.chat_play_typing_animation_summary_off")
        public static let chatPlayTypingAnimationSummaryOn = L10nKey(rawValue: "settings.chat_play_typing_animation_summary_on")
        public static let chatPlayTypingAnimationTitle = L10nKey(rawValue: "settings.chat_play_typing_animation_title")
        public static let chatSendImTypingIndicatorsSummaryOff = L10nKey(rawValue: "settings.chat_send_im_typing_indicators_summary_off")
        public static let chatSendImTypingIndicatorsSummaryOn = L10nKey(rawValue: "settings.chat_send_im_typing_indicators_summary_on")
        public static let chatSendImTypingIndicatorsTitle = L10nKey(rawValue: "settings.chat_send_im_typing_indicators_title")
        public static let chatSendLocalTypingIndicatorsSummaryOff = L10nKey(rawValue: "settings.chat_send_local_typing_indicators_summary_off")
        public static let chatSendLocalTypingIndicatorsSummaryOn = L10nKey(rawValue: "settings.chat_send_local_typing_indicators_summary_on")
        public static let chatSendLocalTypingIndicatorsTitle = L10nKey(rawValue: "settings.chat_send_local_typing_indicators_title")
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
        public static let estateTerrainErrorReadSelectedFile = L10nKey(rawValue: "settings_estate_admin_terrain_error_read_selected_file")
        public static let estateTerrainErrorWriteSelectedFile = L10nKey(rawValue: "settings_estate_admin_terrain_error_write_selected_file")
        public static let estateTerrainXferDownloadInitTimeout = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_download_init_timeout")
        public static let estateTerrainXferDownloadPacketTimeout = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_download_packet_timeout")
        public static let estateTerrainXferDownloadSizeExceeded = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_download_size_exceeded")
        public static let estateTerrainXferDownloadSizeExceededBytes = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_download_size_exceeded_bytes")
        public static let estateTerrainXferInvalidFileSize = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_invalid_file_size")
        public static let estateTerrainXferSessionDisconnected = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_session_disconnected")
        public static let estateTerrainXferSimulatorAbortedDownload = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_simulator_aborted_download")
        public static let estateTerrainXferSimulatorAbortedUpload = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_simulator_aborted_upload")
        public static let estateTerrainXferTruncatedHeaderPacket = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_truncated_header_packet")
        public static let estateTerrainXferUploadPacketStalled = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_upload_packet_stalled")
        public static let estateTerrainXferUploadTimeout = L10nKey(rawValue: "settings_estate_admin_terrain_xfer_upload_timeout")
        public static let allKeys: [L10nKey] = [chatPlayTypingAnimationSummaryOff, chatPlayTypingAnimationSummaryOn, chatPlayTypingAnimationTitle, chatSendImTypingIndicatorsSummaryOff, chatSendImTypingIndicatorsSummaryOn, chatSendImTypingIndicatorsTitle, chatSendLocalTypingIndicatorsSummaryOff, chatSendLocalTypingIndicatorsSummaryOn, chatSendLocalTypingIndicatorsTitle, advancedTechnical, audioMusicStream, autoplayMedia, autoresponseAway, autoresponseState, avatarComplexity, bandwidthLimit, batterySaver, browsePacks, cacheAndStorage, cacheCapacityMeter, cacheLocation, cacheSizeLimit, chatAndIm, chatChannelCommands, chatLogs, clearAll, clearCacheOnExit, clearHistory, colourPack, colourPalette, compactDensity, connectionDiagnostics, disconnect, diskCache, drawDistance, frameRateCap, graphicsAndPerformance, graphicsQuality, keepImLogs, keepLandmark, largeTypeContrast, layoutPack, mapTiles, markRead, masterVolume, maturityRating, meshCache, muteBlockList, navLayout, networkAndStorage, openCacheManager, openChat, openMedia, openMuteList, playStream, previewAll, privacyAndSafety, purgeDiskCache, rebuildNow, recent, reconnectGrid, releaseNotes, reportBug, restrainedLove, runProbe, savePreferences, scriptedPermissions, scripts, sendTyping, sessionInfo, shadowsLighting, sharedMedia, showAsOnline, simCircuit, simpleFriendly, soundAndVoice, soundCache, systemMatch, tcpTls, telemetryVerbosity, textureCache, timestampsChat, translateChat, voiceIndicator, estateTerrainErrorReadSelectedFile, estateTerrainErrorWriteSelectedFile, estateTerrainXferDownloadInitTimeout, estateTerrainXferDownloadPacketTimeout, estateTerrainXferDownloadSizeExceeded, estateTerrainXferDownloadSizeExceededBytes, estateTerrainXferInvalidFileSize, estateTerrainXferSessionDisconnected, estateTerrainXferSimulatorAbortedDownload, estateTerrainXferSimulatorAbortedUpload, estateTerrainXferTruncatedHeaderPacket, estateTerrainXferUploadPacketStalled, estateTerrainXferUploadTimeout]
    }

    public enum Teleport {
        public static let clearHistory = L10nKey(rawValue: "teleport.clear_history")
        public static let clearInput = L10nKey(rawValue: "teleport.clear_input")
        public static let copySlurl = L10nKey(rawValue: "teleport.copy_slurl")
        public static let enterSlurl = L10nKey(rawValue: "teleport.enter_slurl")
        public static let offerReceived = L10nKey(rawValue: "teleport.offer_received")
        public static let openKeypad = L10nKey(rawValue: "teleport.open_keypad")
        public static let pasteSlurl = L10nKey(rawValue: "teleport.paste_slurl")
        public static let recoveryClientOfflineReason = L10nKey(rawValue: "teleport.recovery.client_offline.reason")
        public static let recoveryClientOfflineTitle = L10nKey(rawValue: "teleport.recovery.client_offline.title")
        public static let recoveryRegionFullReason = L10nKey(rawValue: "teleport.recovery.region_full.reason")
        public static let recoveryRegionFullTitle = L10nKey(rawValue: "teleport.recovery.region_full.title")
        public static let recoveryRegionOfflineReason = L10nKey(rawValue: "teleport.recovery.region_offline.reason")
        public static let recoveryRegionOfflineTitle = L10nKey(rawValue: "teleport.recovery.region_offline.title")
        public static let recoveryRegionUnreachableReason = L10nKey(rawValue: "teleport.recovery.region_unreachable.reason")
        public static let recoveryRegionUnreachableTitle = L10nKey(rawValue: "teleport.recovery.region_unreachable.title")
        public static let recoveryTransferTimeoutReason = L10nKey(rawValue: "teleport.recovery.transfer_timeout.reason")
        public static let recoveryTransferTimeoutTitle = L10nKey(rawValue: "teleport.recovery.transfer_timeout.title")
        public static let regionHealthFull = L10nKey(rawValue: "teleport.region.health.full")
        public static let regionHealthOffline = L10nKey(rawValue: "teleport.region.health.offline")
        public static let regionHealthOnline = L10nKey(rawValue: "teleport.region.health.online")
        public static let regionHealthUnknown = L10nKey(rawValue: "teleport.region.health.unknown")
        public static let setHome = L10nKey(rawValue: "teleport.set_home")
        public static let slurlInput = L10nKey(rawValue: "teleport.slurl_input")
        public static let teleportHome = L10nKey(rawValue: "teleport.teleport_home")
        public static let teleportToSlurl = L10nKey(rawValue: "teleport.teleport_to_slurl")
        public static let allKeys: [L10nKey] = [clearHistory, clearInput, copySlurl, enterSlurl, offerReceived, openKeypad, pasteSlurl, recoveryClientOfflineReason, recoveryClientOfflineTitle, recoveryRegionFullReason, recoveryRegionFullTitle, recoveryRegionOfflineReason, recoveryRegionOfflineTitle, recoveryRegionUnreachableReason, recoveryRegionUnreachableTitle, recoveryTransferTimeoutReason, recoveryTransferTimeoutTitle, regionHealthFull, regionHealthOffline, regionHealthOnline, regionHealthUnknown, setHome, slurlInput, teleportHome, teleportToSlurl]
    }

    public enum Transactions {
        public static let buyLinden = L10nKey(rawValue: "transactions.buy_linden")
        public static let exportLedger = L10nKey(rawValue: "transactions.export_ledger")
        public static let paymentReceived = L10nKey(rawValue: "transactions.payment_received")
        public static let searchPlaceholder = L10nKey(rawValue: "transactions.search_placeholder")
        public static let searchTransactions = L10nKey(rawValue: "transactions.search_transactions")
        public static let sendLinden = L10nKey(rawValue: "transactions.send_linden")
        public static let viewReceipt = L10nKey(rawValue: "transactions.view_receipt")
        public static let receiptAmount = L10nKey(rawValue: "transactions.receipt_amount")
        public static let receiptBalanceAfter = L10nKey(rawValue: "transactions.receipt_balance_after")
        public static let receiptClipLabel = L10nKey(rawValue: "transactions.receipt_clip_label")
        public static let receiptCounterparty = L10nKey(rawValue: "transactions.receipt_counterparty")
        public static let receiptDetails = L10nKey(rawValue: "transactions.receipt_details")
        public static let receiptStatus = L10nKey(rawValue: "transactions.receipt_status")
        public static let receiptTimestamp = L10nKey(rawValue: "transactions.receipt_timestamp")
        public static let receiptTransactionId = L10nKey(rawValue: "transactions.receipt_transaction_id")
        public static let allKeys: [L10nKey] = [buyLinden, exportLedger, paymentReceived, searchPlaceholder, searchTransactions, sendLinden, viewReceipt, receiptAmount, receiptBalanceAfter, receiptClipLabel, receiptCounterparty, receiptDetails, receiptStatus, receiptTimestamp, receiptTransactionId]
    }

    public enum World {
        public static let actionSitBlockedRlva = L10nKey(rawValue: "world_action_sit_blocked_rlva")
        public static let actionSitBlockedRlvaMax = L10nKey(rawValue: "world_action_sit_blocked_rlva_max")
        public static let actionStandBlockedRlva = L10nKey(rawValue: "world_action_stand_blocked_rlva")
        public static let actionTextureRefresh = L10nKey(rawValue: "world_action_texture_refresh")
        public static let actionStatusNoTexturesToRefresh = L10nKey(rawValue: "world_action_status_no_textures_to_refresh")
        public static let actionStatusTexturesRefreshed = L10nKey(rawValue: "world_action_status_textures_refreshed")
        public static let poseStandTitle = L10nKey(rawValue: "world_pose_stand_title")
        public static let poseStandOn = L10nKey(rawValue: "world_pose_stand_on")
        public static let poseStandOff = L10nKey(rawValue: "world_pose_stand_off")
        public static let poseStandAoPaused = L10nKey(rawValue: "world_pose_stand_ao_paused")
        public static let poseStandAutoStand = L10nKey(rawValue: "world_pose_stand_auto_stand")
        public static let poseStandHudAoHint = L10nKey(rawValue: "world_pose_stand_hud_ao_hint")
        public static let poseStandStanceTPose = L10nKey(rawValue: "world_pose_stand_stance_t_pose")
        public static let poseStandStanceArmsDownward = L10nKey(rawValue: "world_pose_stand_stance_arms_downward")
        public static let poseStandStanceArmsForward = L10nKey(rawValue: "world_pose_stand_stance_arms_forward")
        public static let poseStandStanceArmsStraight = L10nKey(rawValue: "world_pose_stand_stance_arms_straight")
        public static let poseStandStanceArmsUpward = L10nKey(rawValue: "world_pose_stand_stance_arms_upward")
        public static let poseStandStanceNeutralStand = L10nKey(rawValue: "world_pose_stand_stance_neutral_stand")
        public static let poseStandStanceNeutralSit = L10nKey(rawValue: "world_pose_stand_stance_neutral_sit")
        public static let actionArcLabel = L10nKey(rawValue: "world_action_arc_label")
        public static let actionArcLabelJellydoll = L10nKey(rawValue: "world_action_arc_label_jellydoll")
        public static let griefGuardDetailAttachmentBurst = L10nKey(rawValue: "world_grief_guard_detail_attachment_burst")
        public static let griefGuardDetailCrasherArc = L10nKey(rawValue: "world_grief_guard_detail_crasher_arc")
        public static let griefGuardDetailParticleFlood = L10nKey(rawValue: "world_grief_guard_detail_particle_flood")
        public static let griefGuardDetailParticleFloodBudget = L10nKey(rawValue: "world_grief_guard_detail_particle_flood_budget")
        public static let griefGuardDetailSoundSpam = L10nKey(rawValue: "world_grief_guard_detail_sound_spam")
        public static let griefGuardDetailWindowSeconds = L10nKey(rawValue: "world_grief_guard_detail_window_seconds")
        public static let actionRenderOverrideAlwaysRender = L10nKey(rawValue: "world_action_render_override_always_render")
        public static let actionRenderOverrideAuto = L10nKey(rawValue: "world_action_render_override_auto")
        public static let actionRenderOverrideJellydoll = L10nKey(rawValue: "world_action_render_override_jellydoll")
        public static let parcelFlagAllowFly = L10nKey(rawValue: "world_parcel_flag_allow_fly")
        public static let parcelFlagAllowTerraform = L10nKey(rawValue: "world_parcel_flag_allow_terraform")
        public static let parcelFlagCreateObjects = L10nKey(rawValue: "world_parcel_flag_create_objects")
        public static let parcelFlagCreateGroupObjects = L10nKey(rawValue: "world_parcel_flag_create_group_objects")
        public static let parcelFlagAllowAllObjectEntry = L10nKey(rawValue: "world_parcel_flag_allow_all_object_entry")
        public static let parcelFlagAllowGroupObjectEntry = L10nKey(rawValue: "world_parcel_flag_allow_group_object_entry")
        public static let parcelFlagAllowOtherScripts = L10nKey(rawValue: "world_parcel_flag_allow_other_scripts")
        public static let parcelFlagAllowGroupScripts = L10nKey(rawValue: "world_parcel_flag_allow_group_scripts")
        public static let parcelFlagAllowLandmark = L10nKey(rawValue: "world_parcel_flag_allow_landmark")
        public static let parcelFlagAllowVoiceChat = L10nKey(rawValue: "world_parcel_flag_allow_voice_chat")
        public static let parcelFlagRestrictPushobject = L10nKey(rawValue: "world_parcel_flag_restrict_pushobject")
        public static let parcelFlagAllowDamage = L10nKey(rawValue: "world_parcel_flag_allow_damage")
        public static let parcelFlagUseAccessList = L10nKey(rawValue: "world_parcel_flag_use_access_list")
        public static let parcelFlagUseBanList = L10nKey(rawValue: "world_parcel_flag_use_ban_list")
        public static let parcelMediaNoMediaOn = L10nKey(rawValue: "world_screen_parcel_media_no_media_on")
        public static let parcelMediaNoneAvailable = L10nKey(rawValue: "world_screen_parcel_media_none_available")
        public static let parcelMediaOpening = L10nKey(rawValue: "world_screen_parcel_media_opening")
        public static let parcelMediaPlaying = L10nKey(rawValue: "world_screen_parcel_media_playing")
        public static let parcelMediaStopped = L10nKey(rawValue: "world_screen_parcel_media_stopped")
        public static let parcelMediaUnableOpen = L10nKey(rawValue: "world_screen_parcel_media_unable_open")
        public static let mapItemTypeTelehub = L10nKey(rawValue: "world_map_item_type_telehub")
        public static let mapItemTypeGeneralEvent = L10nKey(rawValue: "world_map_item_type_general_event")
        public static let mapItemTypeModerateEvent = L10nKey(rawValue: "world_map_item_type_moderate_event")
        public static let mapItemTypeAdultEvent = L10nKey(rawValue: "world_map_item_type_adult_event")
        public static let mapItemTypePopularPlace = L10nKey(rawValue: "world_map_item_type_popular_place")
        public static let mapItemTypeInfohub = L10nKey(rawValue: "world_map_item_type_infohub")
        public static let mapItemTypeLandForSale = L10nKey(rawValue: "world_map_item_type_land_for_sale")
        public static let mapItemTypeAdultLandForSale = L10nKey(rawValue: "world_map_item_type_adult_land_for_sale")
        public static let mapItemTypeResidents = L10nKey(rawValue: "world_map_item_type_residents")
        public static let mapItemTypeClassified = L10nKey(rawValue: "world_map_item_type_classified")
        public static let mapItemTypeUnknown = L10nKey(rawValue: "world_map_item_type_unknown")
        public static let aoSubtitleNoOverride = L10nKey(rawValue: "world_ao_subtitle_no_override")
        public static let mapCenterBadgeYou = L10nKey(rawValue: "world_map_center_badge_you")
        public static let mapGridDescription = L10nKey(rawValue: "world_map_grid_description")
        public static let mapTileCurrentRegion = L10nKey(rawValue: "world_map_tile_current_region")
        public static let mapTileNamed = L10nKey(rawValue: "world_map_tile_named")
        public static let mapTileOfflineWater = L10nKey(rawValue: "world_map_tile_offline_water")
        public static let mapTileUnnamed = L10nKey(rawValue: "world_map_tile_unnamed")
        public static let mapSimFlagAllowLandmark = L10nKey(rawValue: "world_map_sim_flag_allow_landmark")
        public static let mapSimFlagAllowSetHome = L10nKey(rawValue: "world_map_sim_flag_allow_set_home")
        public static let mapSimFlagDamage = L10nKey(rawValue: "world_map_sim_flag_damage")
        public static let mapSimFlagDirectTp = L10nKey(rawValue: "world_map_sim_flag_direct_tp")
        public static let mapSimFlagFixedSun = L10nKey(rawValue: "world_map_sim_flag_fixed_sun")
        public static let mapSimFlagNoCollisions = L10nKey(rawValue: "world_map_sim_flag_no_collisions")
        public static let mapSimFlagNoFly = L10nKey(rawValue: "world_map_sim_flag_no_fly")
        public static let mapSimFlagNoPhysics = L10nKey(rawValue: "world_map_sim_flag_no_physics")
        public static let mapSimFlagNoPush = L10nKey(rawValue: "world_map_sim_flag_no_push")
        public static let mapSimFlagNoScripts = L10nKey(rawValue: "world_map_sim_flag_no_scripts")
        public static let mapSimFlagSandbox = L10nKey(rawValue: "world_map_sim_flag_sandbox")
        public static let mapSimFlagVoice = L10nKey(rawValue: "world_map_sim_flag_voice")
        public static let mapSimRatingAdult = L10nKey(rawValue: "world_map_sim_rating_adult")
        public static let mapSimRatingGeneral = L10nKey(rawValue: "world_map_sim_rating_general")
        public static let mapSimRatingModerate = L10nKey(rawValue: "world_map_sim_rating_moderate")
        public static let mapSimRatingUnknown = L10nKey(rawValue: "world_map_sim_rating_unknown")
        public static let mapSimStatusOffline = L10nKey(rawValue: "world_map_sim_status_offline")
        public static let mapSimStatusWater = L10nKey(rawValue: "world_map_sim_status_water")
        public static let objectBuyDeliveryContentsDefault = L10nKey(rawValue: "world_object_buy_delivery_contents_default")
        public static let objectBuyDeliveryContentsNamed = L10nKey(rawValue: "world_object_buy_delivery_contents_named")
        public static let objectBuyDeliveryOriginal = L10nKey(rawValue: "world_object_buy_delivery_original")
        public static let objectBuyDeliveryReceivedItems = L10nKey(rawValue: "world_object_buy_delivery_received_items")
        public static let quickPrefsAlwaysShowFriendsSummary = L10nKey(rawValue: "world_quick_prefs_always_show_friends_summary")
        public static let quickPrefsAlwaysShowFriendsSummaryUnlimited = L10nKey(rawValue: "world_quick_prefs_always_show_friends_summary_unlimited")
        public static let quickPrefsAlwaysShowFriendsTitle = L10nKey(rawValue: "world_quick_prefs_always_show_friends_title")
        public static let quickPrefsPrivacyShieldRecordingSummary = L10nKey(rawValue: "world_quick_prefs_privacy_shield_recording_summary")
        public static let quickPrefsPrivacyShieldSummary = L10nKey(rawValue: "world_quick_prefs_privacy_shield_summary")
        public static let quickPrefsPrivacyShieldTitle = L10nKey(rawValue: "world_quick_prefs_privacy_shield_title")
        public static let quickPrefsSkyPresetGoldenHour = L10nKey(rawValue: "world_quick_prefs_sky_preset_golden_hour")
        public static let quickPrefsSkyPresetMidday = L10nKey(rawValue: "world_quick_prefs_sky_preset_midday")
        public static let quickPrefsSkyPresetMidnight = L10nKey(rawValue: "world_quick_prefs_sky_preset_midnight")
        public static let quickPrefsSkyPresetPortrait = L10nKey(rawValue: "world_quick_prefs_sky_preset_portrait")
        public static let quickPrefsSkyPresetRegion = L10nKey(rawValue: "world_quick_prefs_sky_preset_region")
        public static let quickPrefsSkyPresetSunrise = L10nKey(rawValue: "world_quick_prefs_sky_preset_sunrise")
        public static let quickPrefsSkyPresetSunset = L10nKey(rawValue: "world_quick_prefs_sky_preset_sunset")
        public static let screenBannerSittingOn = L10nKey(rawValue: "world_screen_banner_sitting_on")
        public static let screenBannerTouchBlockedRlva = L10nKey(rawValue: "world_screen_banner_touch_blocked_rlva")
        public static let screenBannerTouchBlockedRlvaSimple = L10nKey(rawValue: "world_screen_banner_touch_blocked_rlva_simple")
        public static let screenBannerTouchedFace = L10nKey(rawValue: "world_screen_banner_touched_face")
        public static let screenBannerUnableToSitOn = L10nKey(rawValue: "world_screen_banner_unable_to_sit_on")
        public static let screenBannerUnableToTouch = L10nKey(rawValue: "world_screen_banner_unable_to_touch")
        public static let chatChannelLabel = L10nKey(rawValue: "world_chat_channel_label")
        public static let chatInputDescriptionCd = L10nKey(rawValue: "world_chat_input_description_cd")
        public static let chatErrorInvalidExpression = L10nKey(rawValue: "world_chat_error_invalid_expression")
        public static let chatErrorCalcDivisionByZero = L10nKey(rawValue: "world_chat_error_calc_division_by_zero")
        public static let chatErrorCalcExpectedNumber = L10nKey(rawValue: "world_chat_error_calc_expected_number")
        public static let chatErrorCalcExpressionTooDeeplyNested = L10nKey(rawValue: "world_chat_error_calc_expression_too_deeply_nested")
        public static let chatErrorCalcInvalidNumber = L10nKey(rawValue: "world_chat_error_calc_invalid_number")
        public static let chatErrorCalcMissingClosingParenthesis = L10nKey(rawValue: "world_chat_error_calc_missing_closing_parenthesis")
        public static let chatErrorCalcResultNotFinite = L10nKey(rawValue: "world_chat_error_calc_result_not_finite")
        public static let chatErrorCalcUnexpectedCharacter = L10nKey(rawValue: "world_chat_error_calc_unexpected_character")
        public static let chatErrorCalcUnexpectedEnd = L10nKey(rawValue: "world_chat_error_calc_unexpected_end")
        public static let chatErrorInvalidSlashCommand = L10nKey(rawValue: "world_chat_error_invalid_slash_command")
        public static let chatErrorUsageCalc = L10nKey(rawValue: "world_chat_error_usage_calc")
        public static let chatErrorUsageCao = L10nKey(rawValue: "world_chat_error_usage_cao")
        public static let chatErrorUsageClrchat = L10nKey(rawValue: "world_chat_error_usage_clrchat")
        public static let chatErrorUsageDd = L10nKey(rawValue: "world_chat_error_usage_dd")
        public static let chatErrorUsageFlr = L10nKey(rawValue: "world_chat_error_usage_flr")
        public static let chatErrorUsageFollow = L10nKey(rawValue: "world_chat_error_usage_follow")
        public static let chatErrorUsageGth = L10nKey(rawValue: "world_chat_error_usage_gth")
        public static let chatErrorUsageGtp = L10nKey(rawValue: "world_chat_error_usage_gtp")
        public static let chatErrorUsageLookat = L10nKey(rawValue: "world_chat_error_usage_lookat")
        public static let chatErrorUsageMapto = L10nKey(rawValue: "world_chat_error_usage_mapto")
        public static let chatErrorUsageMessageAfterChannel = L10nKey(rawValue: "world_chat_error_usage_message_after_channel")
        public static let chatErrorUsageMessageCommand = L10nKey(rawValue: "world_chat_error_usage_message_command")
        public static let chatErrorUsageTp = L10nKey(rawValue: "world_chat_error_usage_tp")
        public static let chatErrorUsageTp2 = L10nKey(rawValue: "world_chat_error_usage_tp2")
        public static let chatErrorUsageTp2cam = L10nKey(rawValue: "world_chat_error_usage_tp2cam")
        public static let chatErrorUsageTph = L10nKey(rawValue: "world_chat_error_usage_tph")
        public static let gesturesActivateCd = L10nKey(rawValue: "world_gestures_activate_cd")
        public static let gesturesActiveSection = L10nKey(rawValue: "world_gestures_active_section")
        public static let gesturesBulkActivate = L10nKey(rawValue: "world_gestures_bulk_activate")
        public static let gesturesBulkDeactivate = L10nKey(rawValue: "world_gestures_bulk_deactivate")
        public static let gesturesBulkDeselectAll = L10nKey(rawValue: "world_gestures_bulk_deselect_all")
        public static let gesturesBulkSelectAll = L10nKey(rawValue: "world_gestures_bulk_select_all")
        public static let gesturesClearSearchCd = L10nKey(rawValue: "world_gestures_clear_search_cd")
        public static let gesturesDeactivateCd = L10nKey(rawValue: "world_gestures_deactivate_cd")
        public static let gesturesDisabledBanner = L10nKey(rawValue: "world_gestures_disabled_banner")
        public static let gesturesDoneSelecting = L10nKey(rawValue: "world_gestures_done_selecting")
        public static let gesturesEnabledLabel = L10nKey(rawValue: "world_gestures_enabled_label")
        public static let gesturesFallbackName = L10nKey(rawValue: "world_gestures_fallback_name")
        public static let gesturesFilterActiveOnly = L10nKey(rawValue: "world_gestures_filter_active_only")
        public static let gesturesFilterAll = L10nKey(rawValue: "world_gestures_filter_all")
        public static let gesturesHotkeyBadgeCd = L10nKey(rawValue: "world_gestures_hotkey_badge_cd")
        public static let gesturesInactiveGesture = L10nKey(rawValue: "world_gestures_inactive_gesture")
        public static let gesturesInventorySection = L10nKey(rawValue: "world_gestures_inventory_section")
        public static let gesturesLoadingAsset = L10nKey(rawValue: "world_gestures_loading_asset")
        public static let gesturesNoActiveGesturesYetActivate = L10nKey(rawValue: "world_gestures_no_active_gestures_yet_activate")
        public static let gesturesNoSearchMatches = L10nKey(rawValue: "world_gestures_no_search_matches")
        public static let gesturesOpenManager = L10nKey(rawValue: "world_gestures_open_manager")
        public static let gesturesOpenYourGesturesFolderIn = L10nKey(rawValue: "world_gestures_open_your_gestures_folder_in")
        public static let gesturesPlayCd = L10nKey(rawValue: "world_gestures_play_cd")
        public static let gesturesSearchPlaceholder = L10nKey(rawValue: "world_gestures_search_placeholder")
        public static let gesturesSelectAction = L10nKey(rawValue: "world_gestures_select_action")
        public static let gesturesSelectItemCd = L10nKey(rawValue: "world_gestures_select_item_cd")
        public static let gesturesSortActiveFirst = L10nKey(rawValue: "world_gestures_sort_active_first")
        public static let gesturesSortAz = L10nKey(rawValue: "world_gestures_sort_az")
        public static let gesturesSortChip = L10nKey(rawValue: "world_gestures_sort_chip")
        public static let gesturesTitle = L10nKey(rawValue: "world_gestures_title")
        public static let gesturesTriggerPrefix = L10nKey(rawValue: "world_gestures_trigger_prefix")
        public static let clearTarget = L10nKey(rawValue: "world.clear_target")
        public static let closeHud = L10nKey(rawValue: "world.close_hud")
        public static let closeNavMenu = L10nKey(rawValue: "world.close_nav_menu")
        public static let closePanel = L10nKey(rawValue: "world.close_panel")
        public static let closeTargetPicker = L10nKey(rawValue: "world.close_target_picker")
        public static let donePickingHuds = L10nKey(rawValue: "world.done_picking_huds")
        public static let flyDown = L10nKey(rawValue: "world.fly_down")
        public static let flyUp = L10nKey(rawValue: "world.fly_up")
        public static let hideTouchControls = L10nKey(rawValue: "world.hide_touch_controls")
        public static let hudBringToFront = L10nKey(rawValue: "world.hud_bring_to_front")
        public static let hudBringToFrontNamed = L10nKey(rawValue: "world.hud_bring_to_front_named")
        public static let hudLoupeActivatedNotice = L10nKey(rawValue: "world.hud_loupe_activated_notice")
        public static let hudLoupeCancelCd = L10nKey(rawValue: "world.hud_loupe_cancel_cd")
        public static let hudLoupeMode = L10nKey(rawValue: "world.hud_loupe_mode")
        public static let hudLoupeModeActive = L10nKey(rawValue: "world.hud_loupe_mode_active")
        public static let hudLoupeOverlayCd = L10nKey(rawValue: "world.hud_loupe_overlay_cd")
        public static let hudLoupePinMacro = L10nKey(rawValue: "world.hud_loupe_pin_macro")
        public static let hudLoupeReleaseToPin = L10nKey(rawValue: "world.hud_loupe_release_to_pin")
        public static let hudLoupeReleaseToTap = L10nKey(rawValue: "world.hud_loupe_release_to_tap")
        public static let hudLoupeZoomBadge = L10nKey(rawValue: "world.hud_loupe_zoom_badge")
        public static let hudMacroDeleteAction = L10nKey(rawValue: "world.hud_macro_delete_action")
        public static let hudMacroDeleteConfirmTitle = L10nKey(rawValue: "world.hud_macro_delete_confirm_title")
        public static let hudMacroNamePlaceholder = L10nKey(rawValue: "world.hud_macro_name_placeholder")
        public static let hudMacroNotFoundNotice = L10nKey(rawValue: "world.hud_macro_not_found_notice")
        public static let hudMacroNotWornNotice = L10nKey(rawValue: "world.hud_macro_not_worn_notice")
        public static let hudMacroPrimNotFoundNotice = L10nKey(rawValue: "world.hud_macro_prim_not_found_notice")
        public static let hudMacroRecordCd = L10nKey(rawValue: "world.hud_macro_record_cd")
        public static let hudMacroRecordHint = L10nKey(rawValue: "world.hud_macro_record_hint")
        public static let hudMacroRlvaBlockedNotice = L10nKey(rawValue: "world.hud_macro_rlva_blocked_notice")
        public static let hudMacroSaveConfirm = L10nKey(rawValue: "world.hud_macro_save_confirm")
        public static let hudMacroSaveFailedNotice = L10nKey(rawValue: "world.hud_macro_save_failed_notice")
        public static let hudMacroSaveSubtitle = L10nKey(rawValue: "world.hud_macro_save_subtitle")
        public static let hudMacroSaveTitle = L10nKey(rawValue: "world.hud_macro_save_title")
        public static let hudMacroSavedNotice = L10nKey(rawValue: "world.hud_macro_saved_notice")
        public static let hudMacroStripCollapseCd = L10nKey(rawValue: "world.hud_macro_strip_collapse_cd")
        public static let hudMacroStripHide = L10nKey(rawValue: "world.hud_macro_strip_hide")
        public static let hudMacroStripShow = L10nKey(rawValue: "world.hud_macro_strip_show")
        public static let hudMacroTriggeredNotice = L10nKey(rawValue: "world.hud_macro_triggered_notice")
        public static let hudRecordMacro = L10nKey(rawValue: "world.hud_record_macro")
        public static let hudRecordMacroActive = L10nKey(rawValue: "world.hud_record_macro_active")
        public static let hudFrontBadge = L10nKey(rawValue: "world.hud_front_badge")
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
        public static let buildRezStudioPlanParseEmptyFile = L10nKey(rawValue: "world_build_rez_studio_plan_parse_empty_file")
        public static let buildRezStudioPlanParseInvalidJson = L10nKey(rawValue: "world_build_rez_studio_plan_parse_invalid_json")
        public static let buildRezStudioPlanParseUnsupportedVersion = L10nKey(rawValue: "world_build_rez_studio_plan_parse_unsupported_version")
        public static let buildRezStudioPlanParseRootIndexOutOfRange = L10nKey(rawValue: "world_build_rez_studio_plan_parse_root_index_out_of_range")
        public static let buildRezStudioPlanParseInvalidLocalTextureId = L10nKey(rawValue: "world_build_rez_studio_plan_parse_invalid_local_texture_id")
        public static let buildRezStudioPlanInterruptedBeforeTextureUpload = L10nKey(rawValue: "world_build_rez_studio_plan_interrupted_before_texture_upload")
        public static let buildRezStudioPlanInterruptedAfterPrims = L10nKey(rawValue: "world_build_rez_studio_plan_interrupted_after_prims")
        public static let buildRezStudioPlanInterruptedAwaitingObjectUpdate = L10nKey(rawValue: "world_build_rez_studio_plan_interrupted_awaiting_object_update")
        public static let buildRezStudioPlanInterruptedAfterPrim = L10nKey(rawValue: "world_build_rez_studio_plan_interrupted_after_prim")
        public static let buildRezStudioPlanInterruptedBeforeLinking = L10nKey(rawValue: "world_build_rez_studio_plan_interrupted_before_linking")
        public static let buildRezStudioPlanInterruptedConnectionLost = L10nKey(rawValue: "world_build_rez_studio_plan_interrupted_connection_lost")
        public static let buildRezStudioPlanFailedBlockedBySession = L10nKey(rawValue: "world_build_rez_studio_plan_failed_blocked_by_session")
        public static let buildRezStudioPlanFailedMissingAssetPayload = L10nKey(rawValue: "world_build_rez_studio_plan_failed_missing_asset_payload")
        public static let buildRezStudioPlanFailedObjectUpdateTimeout = L10nKey(rawValue: "world_build_rez_studio_plan_failed_object_update_timeout")
        public static let buildRezStudioPlanFailedUnexpected = L10nKey(rawValue: "world_build_rez_studio_plan_failed_unexpected")
        public static let allKeys: [L10nKey] = [griefGuardDetailAttachmentBurst, griefGuardDetailCrasherArc, griefGuardDetailParticleFlood, griefGuardDetailParticleFloodBudget, griefGuardDetailSoundSpam, griefGuardDetailWindowSeconds, mapSimFlagAllowLandmark, mapSimFlagAllowSetHome, mapSimFlagDamage, mapSimFlagDirectTp, mapSimFlagFixedSun, mapSimFlagNoCollisions, mapSimFlagNoFly, mapSimFlagNoPhysics, mapSimFlagNoPush, mapSimFlagNoScripts, mapSimFlagSandbox, mapSimFlagVoice, mapSimRatingAdult, mapSimRatingGeneral, mapSimRatingModerate, mapSimRatingUnknown, mapSimStatusOffline, mapSimStatusWater, quickPrefsAlwaysShowFriendsSummary, quickPrefsAlwaysShowFriendsSummaryUnlimited, quickPrefsAlwaysShowFriendsTitle, quickPrefsPrivacyShieldRecordingSummary, quickPrefsPrivacyShieldSummary, quickPrefsPrivacyShieldTitle, quickPrefsSkyPresetGoldenHour, quickPrefsSkyPresetMidday, quickPrefsSkyPresetMidnight, quickPrefsSkyPresetPortrait, quickPrefsSkyPresetRegion, quickPrefsSkyPresetSunrise, quickPrefsSkyPresetSunset, objectBuyDeliveryContentsDefault, objectBuyDeliveryContentsNamed, objectBuyDeliveryOriginal, objectBuyDeliveryReceivedItems, actionArcLabel, actionArcLabelJellydoll, actionRenderOverrideAlwaysRender, actionRenderOverrideAuto, actionRenderOverrideJellydoll, actionSitBlockedRlva, actionSitBlockedRlvaMax, actionStandBlockedRlva, screenBannerSittingOn, screenBannerTouchBlockedRlva, screenBannerTouchBlockedRlvaSimple, screenBannerTouchedFace, screenBannerUnableToSitOn, screenBannerUnableToTouch, chatChannelLabel, chatInputDescriptionCd, chatErrorInvalidExpression, chatErrorCalcDivisionByZero, chatErrorCalcExpectedNumber, chatErrorCalcExpressionTooDeeplyNested, chatErrorCalcInvalidNumber, chatErrorCalcMissingClosingParenthesis, chatErrorCalcResultNotFinite, chatErrorCalcUnexpectedCharacter, chatErrorCalcUnexpectedEnd, chatErrorInvalidSlashCommand, chatErrorUsageCalc, chatErrorUsageCao, chatErrorUsageClrchat, chatErrorUsageDd, chatErrorUsageFlr, chatErrorUsageFollow, chatErrorUsageGth, chatErrorUsageGtp, chatErrorUsageLookat, chatErrorUsageMapto, chatErrorUsageMessageAfterChannel, chatErrorUsageMessageCommand, chatErrorUsageTp, chatErrorUsageTp2, chatErrorUsageTp2cam, chatErrorUsageTph, gesturesActivateCd, gesturesActiveSection, gesturesBulkActivate, gesturesBulkDeactivate, gesturesBulkDeselectAll, gesturesBulkSelectAll, gesturesClearSearchCd, gesturesDeactivateCd, gesturesDisabledBanner, gesturesDoneSelecting, gesturesEnabledLabel, gesturesFallbackName, gesturesFilterActiveOnly, gesturesFilterAll, gesturesHotkeyBadgeCd, gesturesInactiveGesture, gesturesInventorySection, gesturesLoadingAsset, gesturesNoActiveGesturesYetActivate, gesturesNoSearchMatches, gesturesOpenManager, gesturesOpenYourGesturesFolderIn, gesturesPlayCd, gesturesSearchPlaceholder, gesturesSelectAction, gesturesSelectItemCd, gesturesSortActiveFirst, gesturesSortAz, gesturesSortChip, gesturesTitle, gesturesTriggerPrefix, clearTarget, closeHud, closeNavMenu, closePanel, closeTargetPicker, donePickingHuds, flyDown, flyUp, hideTouchControls, hudBringToFront, hudBringToFrontNamed, hudFrontBadge, hudLoupeActivatedNotice, hudLoupeCancelCd, hudLoupeMode, hudLoupeModeActive, hudLoupeOverlayCd, hudLoupePinMacro, hudLoupeReleaseToPin, hudLoupeReleaseToTap, hudLoupeZoomBadge, hudMacroDeleteAction, hudMacroDeleteConfirmTitle, hudMacroNamePlaceholder, hudMacroNotFoundNotice, hudMacroNotWornNotice, hudMacroPrimNotFoundNotice, hudMacroRecordCd, hudMacroRecordHint, hudMacroRlvaBlockedNotice, hudMacroSaveConfirm, hudMacroSaveFailedNotice, hudMacroSaveSubtitle, hudMacroSaveTitle, hudMacroSavedNotice, hudMacroStripCollapseCd, hudMacroStripHide, hudMacroStripShow, hudMacroTriggeredNotice, hudRecordMacro, hudRecordMacroActive, moveBackward, moveForward, moveLeft, moveRight, openHudPicker, openNavMenu, openTargetPicker, orbitDown, orbitLeft, orbitRight, orbitUp, payAmount, pieMenuHint, resetView, showTouchControls, takeSnapshot, toggleCameraHud, toggleMode, toggleRun, viewportIosOnly, viewportUnavailable, parcelFlagAllowFly, parcelFlagAllowTerraform, parcelFlagCreateObjects, parcelFlagCreateGroupObjects, parcelFlagAllowAllObjectEntry, parcelFlagAllowGroupObjectEntry, parcelFlagAllowOtherScripts, parcelFlagAllowGroupScripts, parcelFlagAllowLandmark, parcelFlagAllowVoiceChat, parcelFlagRestrictPushobject, parcelFlagAllowDamage, parcelFlagUseAccessList, parcelFlagUseBanList, parcelMediaNoMediaOn, parcelMediaNoneAvailable, parcelMediaOpening, parcelMediaPlaying, parcelMediaStopped, parcelMediaUnableOpen, mapItemTypeTelehub, mapItemTypeGeneralEvent, mapItemTypeModerateEvent, mapItemTypeAdultEvent, mapItemTypePopularPlace, mapItemTypeInfohub, mapItemTypeLandForSale, mapItemTypeAdultLandForSale, mapItemTypeResidents, mapItemTypeClassified, mapItemTypeUnknown, mapCenterBadgeYou, aoSubtitleNoOverride, mapGridDescription, mapTileCurrentRegion, mapTileNamed, mapTileOfflineWater, mapTileUnnamed, actionTextureRefresh, actionStatusNoTexturesToRefresh, actionStatusTexturesRefreshed, poseStandTitle, poseStandOn, poseStandOff, poseStandAoPaused, poseStandAutoStand, poseStandHudAoHint, poseStandStanceTPose, poseStandStanceArmsDownward, poseStandStanceArmsForward, poseStandStanceArmsStraight, poseStandStanceArmsUpward, poseStandStanceNeutralStand, poseStandStanceNeutralSit, buildRezStudioPlanParseEmptyFile, buildRezStudioPlanParseInvalidJson, buildRezStudioPlanParseUnsupportedVersion, buildRezStudioPlanParseRootIndexOutOfRange, buildRezStudioPlanParseInvalidLocalTextureId, buildRezStudioPlanInterruptedBeforeTextureUpload, buildRezStudioPlanInterruptedAfterPrims, buildRezStudioPlanInterruptedAwaitingObjectUpdate, buildRezStudioPlanInterruptedAfterPrim, buildRezStudioPlanInterruptedBeforeLinking, buildRezStudioPlanInterruptedConnectionLost, buildRezStudioPlanFailedBlockedBySession, buildRezStudioPlanFailedMissingAssetPayload, buildRezStudioPlanFailedObjectUpdateTimeout, buildRezStudioPlanFailedUnexpected]
    }

    public enum Shell {}

    /// All 395 core keys from `Localizable.xcstrings`.
    public static var coreKeys: [L10nKey] { [Camera.allKeys, Chat.allKeys, Chrome.allKeys, Common.allKeys, Diagnostics.allKeys, Friends.allKeys, Gesture.allKeys, GridConsole.allKeys, Group.allKeys, Groups.allKeys, Inventory.allKeys, HopItinerary.allKeys, Login.allKeys, Map.allKeys, MuteList.allKeys, Notices.allKeys, Objects.allKeys, OfflineGrid.allKeys, Outfits.allKeys, Parcel.allKeys, Profile.allKeys, Screen.allKeys, Search.allKeys, Session.allKeys, Settings.allKeys, Teleport.allKeys, Transactions.allKeys, World.allKeys].flatMap { $0 } }

    /// All shell-owned `shell.*` keys from `Localizable.xcstrings`.
    public static var shellKeys: [L10nKey] { Shell.allKeys }

    /// All typed keys exposed by `LocalizedStrings` (core + shell).
    public static var allKeys: [L10nKey] { coreKeys + shellKeys }

    /// All 18 core keys that contain `{var}` placeholders.
    public static let placeholderKeys: [L10nKey] = [Camera.presetNotFound, Chat.inviteFailed, Chat.inviteRefused, Chat.sessionClosedReason, Friends.isOnline, Gesture.playFailed, Group.inviteFailed, Group.inviteRefused, Groups.memberJoined, Inventory.offerReceived, Session.capsUnreachable, Session.teleportFailed, Session.teleportRegionCrossFailed, Session.teleportResolving, Settings.autoresponseState, Teleport.offerReceived, World.payAmount, World.pieMenuHint]
}

extension LocalizedStrings.Shell {
    public enum Accessibility {
        public static let colourblindDeutan = L10nKey(rawValue: "shell.accessibility.colourblind_deutan")
        public static let colourblindOff = L10nKey(rawValue: "shell.accessibility.colourblind_off")
        public static let colourblindPreset = L10nKey(rawValue: "shell.accessibility.colourblind_preset")
        public static let colourblindProtan = L10nKey(rawValue: "shell.accessibility.colourblind_protan")
        public static let colourblindTritan = L10nKey(rawValue: "shell.accessibility.colourblind_tritan")
        public static let comfortFieldOfView = L10nKey(rawValue: "shell.accessibility.comfort_field_of_view")
        public static let conflict = L10nKey(rawValue: "shell.accessibility.conflict")
        public static let fovStatusAlreadyStandard = L10nKey(rawValue: "shell.accessibility.fov_status_already_standard")
        public static let fovStatusApplied = L10nKey(rawValue: "shell.accessibility.fov_status_applied")
        public static let fovStatusNoAccount = L10nKey(rawValue: "shell.accessibility.fov_status_no_account")
        public static let fovStatusSaveFailed = L10nKey(rawValue: "shell.accessibility.fov_status_save_failed")
        public static let fovStatusSavedOffline = L10nKey(rawValue: "shell.accessibility.fov_status_saved_offline")
        public static let highContrast = L10nKey(rawValue: "shell.accessibility.high_contrast")
        public static let highContrastThemeArrivesWith = L10nKey(rawValue: "shell.accessibility.high_contrast_theme_arrives_with")
        public static let hold = L10nKey(rawValue: "shell.accessibility.hold")
        public static let holdOnly = L10nKey(rawValue: "shell.accessibility.hold_only")
        public static let holdOrToggle = L10nKey(rawValue: "shell.accessibility.hold_or_toggle")
        public static let inputRemapping = L10nKey(rawValue: "shell.accessibility.input_remapping")
        public static let inputRemappingControlsNote = L10nKey(rawValue: "shell.accessibility.input_remapping_controls_note")
        public static let keyboardAvatarMode = L10nKey(rawValue: "shell.accessibility.keyboard_avatar_mode")
        public static let keyboardTableWithAHold = L10nKey(rawValue: "shell.accessibility.keyboard_table_with_a_hold")
        public static let liveCaptions = L10nKey(rawValue: "shell.accessibility.live_captions")
        public static let liveCaptionsAppleNote = L10nKey(rawValue: "shell.accessibility.live_captions_apple_note")
        public static let liveCaptionsUnavailableTheVoice = L10nKey(rawValue: "shell.accessibility.live_captions_unavailable_the_voice")
        public static let onUiTransitionsBecomeCrossfades = L10nKey(rawValue: "shell.accessibility.on_ui_transitions_become_crossfades")
        public static let oneOkabeItoCueMapping = L10nKey(rawValue: "shell.accessibility.one_okabe_ito_cue_mapping")
        public static let openLiveCaptionsSettings = L10nKey(rawValue: "shell.accessibility.open_live_captions_settings")
        public static let openLiveCaptionsSettingsHint = L10nKey(rawValue: "shell.accessibility.open_live_captions_settings_hint")
        public static let rebindingAKeyNeedsThe = L10nKey(rawValue: "shell.accessibility.rebinding_a_key_needs_the")
        public static let reduceMotion = L10nKey(rawValue: "shell.accessibility.reduce_motion")
        public static let remapKeysAndButtons = L10nKey(rawValue: "shell.accessibility.remap_keys_and_buttons")
        public static let remapKeysAndButtonsA11y = L10nKey(rawValue: "shell.accessibility.remap_keys_and_buttons_a11y")
        public static let resetFovToStandard = L10nKey(rawValue: "shell.accessibility.reset_fov_to_standard")
        public static let resetFovToStandardA11y = L10nKey(rawValue: "shell.accessibility.reset_fov_to_standard_a11y")
        public static let resetToStandard60On = L10nKey(rawValue: "shell.accessibility.reset_to_standard_60_on")
        public static let savedForThisAccountIn = L10nKey(rawValue: "shell.accessibility.saved_for_this_account_in")
        public static let savedForThisAccountThe = L10nKey(rawValue: "shell.accessibility.saved_for_this_account_the")
        public static let screenReader = L10nKey(rawValue: "shell.accessibility.screen_reader")
        public static let screenReaderVoiceoverReadsNative = L10nKey(rawValue: "shell.accessibility.screen_reader_voiceover_reads_native")
        public static let standardIsTheOfficial60 = L10nKey(rawValue: "shell.accessibility.standard_is_the_official_60")
        public static let stateCollapsed = L10nKey(rawValue: "shell.accessibility.state_collapsed")
        public static let stateExpanded = L10nKey(rawValue: "shell.accessibility.state_expanded")
        public static let statusSaveFailed = L10nKey(rawValue: "shell.accessibility.status_save_failed")
        public static let statusSaved = L10nKey(rawValue: "shell.accessibility.status_saved")
        public static let swapExchangeTheTwoBindings = L10nKey(rawValue: "shell.accessibility.swap_exchange_the_two_bindings")
        public static let textScaleExtraLarge = L10nKey(rawValue: "shell.accessibility.text_scale_extra_large")
        public static let textScaleLarge = L10nKey(rawValue: "shell.accessibility.text_scale_large")
        public static let textScaleSystem = L10nKey(rawValue: "shell.accessibility.text_scale_system")
        public static let textSize = L10nKey(rawValue: "shell.accessibility.text_size")
        public static let toggle = L10nKey(rawValue: "shell.accessibility.toggle")
        public static let allKeys: [L10nKey] = [colourblindDeutan, colourblindOff, colourblindPreset, colourblindProtan, colourblindTritan, comfortFieldOfView, conflict, fovStatusAlreadyStandard, fovStatusApplied, fovStatusNoAccount, fovStatusSaveFailed, fovStatusSavedOffline, highContrast, highContrastThemeArrivesWith, hold, holdOnly, holdOrToggle, inputRemapping, inputRemappingControlsNote, keyboardAvatarMode, keyboardTableWithAHold, liveCaptions, liveCaptionsAppleNote, liveCaptionsUnavailableTheVoice, onUiTransitionsBecomeCrossfades, oneOkabeItoCueMapping, openLiveCaptionsSettings, openLiveCaptionsSettingsHint, rebindingAKeyNeedsThe, reduceMotion, remapKeysAndButtons, remapKeysAndButtonsA11y, resetFovToStandard, resetFovToStandardA11y, resetToStandard60On, savedForThisAccountIn, savedForThisAccountThe, screenReader, screenReaderVoiceoverReadsNative, standardIsTheOfficial60, stateCollapsed, stateExpanded, statusSaveFailed, statusSaved, swapExchangeTheTwoBindings, textScaleExtraLarge, textScaleLarge, textScaleSystem, textSize, toggle]
    }

    public enum Account {
        public static let accountCreationCouldnTLoad = L10nKey(rawValue: "shell.account.account_creation_couldn_t_load")
        public static let thisPageCouldnTLoad = L10nKey(rawValue: "shell.account.this_page_couldn_t_load")
        public static let allKeys: [L10nKey] = [accountCreationCouldnTLoad, thisPageCouldnTLoad]
    }

    public enum Ao {
        public static let addByUuid = L10nKey(rawValue: "shell.ao.add_by_uuid")
        public static let animationName = L10nKey(rawValue: "shell.ao.animation_name")
        public static let animationOverrider = L10nKey(rawValue: "shell.ao.animation_overrider")
        public static let animationSlots = L10nKey(rawValue: "shell.ao.animation_slots")
        public static let aoSets = L10nKey(rawValue: "shell.ao.ao_sets")
        public static let assetUuid = L10nKey(rawValue: "shell.ao.asset_uuid")
        public static let connectToBrowseInventoryHint = L10nKey(rawValue: "shell.ao.connect_to_browse_inventory_hint")
        public static let cycle = L10nKey(rawValue: "shell.ao.cycle")
        public static let cycleIntervalLabel = L10nKey(rawValue: "shell.ao.cycle_interval_label")
        public static let deleteSet = L10nKey(rawValue: "shell.ao.delete_set")
        public static let enableClientSideAo = L10nKey(rawValue: "shell.ao.enable_client_side_ao")
        public static let importZhaoNotecard = L10nKey(rawValue: "shell.ao.import_zhao_notecard")
        public static let importZhaoNotecardHelp = L10nKey(rawValue: "shell.ao.import_zhao_notecard_help")
        public static let importZhaoNotecardTitle = L10nKey(rawValue: "shell.ao.import_zhao_notecard_title")
        public static let importingZhaoNotecard = L10nKey(rawValue: "shell.ao.importing_zhao_notecard")
        public static let mouselookStandDisableSummary = L10nKey(rawValue: "shell.ao.mouselook_stand_disable_summary")
        public static let mouselookStandDisableTitle = L10nKey(rawValue: "shell.ao.mouselook_stand_disable_title")
        public static let moveDown = L10nKey(rawValue: "shell.ao.move_down")
        public static let moveUp = L10nKey(rawValue: "shell.ao.move_up")
        public static let newSetName = L10nKey(rawValue: "shell.ao.new_set_name")
        public static let nextAnim = L10nKey(rawValue: "shell.ao.next_anim")
        public static let nextStand = L10nKey(rawValue: "shell.ao.next_stand")
        public static let notConnectedTheAoApplies = L10nKey(rawValue: "shell.ao.not_connected_the_ao_applies")
        public static let nowPlaying = L10nKey(rawValue: "shell.ao.now_playing")
        public static let overrideFurnitureSits = L10nKey(rawValue: "shell.ao.override_furniture_sits")
        public static let pickFromInventory = L10nKey(rawValue: "shell.ao.pick_from_inventory")
        public static let pickFromInventoryHelp = L10nKey(rawValue: "shell.ao.pick_from_inventory_help")
        public static let pickFromInventoryTitle = L10nKey(rawValue: "shell.ao.pick_from_inventory_title")
        public static let playAnim = L10nKey(rawValue: "shell.ao.play_anim")
        public static let playingNow = L10nKey(rawValue: "shell.ao.playing_now")
        public static let prevAnim = L10nKey(rawValue: "shell.ao.prev_anim")
        public static let renameSet = L10nKey(rawValue: "shell.ao.rename_set")
        public static let renameSetSave = L10nKey(rawValue: "shell.ao.rename_set_save")
        public static let renameSetTitle = L10nKey(rawValue: "shell.ao.rename_set_title")
        public static let resetToViewerDefaults = L10nKey(rawValue: "shell.ao.reset_to_viewer_defaults")
        public static let set = L10nKey(rawValue: "shell.ao.set")
        public static let shuffle = L10nKey(rawValue: "shell.ao.shuffle")
        public static let shuffleStands = L10nKey(rawValue: "shell.ao.shuffle_stands")
        public static let sitModeAlways = L10nKey(rawValue: "shell.ao.sit_mode_always")
        public static let sitModeAlwaysSummary = L10nKey(rawValue: "shell.ao.sit_mode_always_summary")
        public static let sitModeOff = L10nKey(rawValue: "shell.ao.sit_mode_off")
        public static let sitModeOffSummary = L10nKey(rawValue: "shell.ao.sit_mode_off_summary")
        public static let sitModeSmart = L10nKey(rawValue: "shell.ao.sit_mode_smart")
        public static let sitModeSmartSummary = L10nKey(rawValue: "shell.ao.sit_mode_smart_summary")
        public static let slot = L10nKey(rawValue: "shell.ao.slot")
        public static let standCycling = L10nKey(rawValue: "shell.ao.stand_cycling")
        public static let thisIsTheD261Client = L10nKey(rawValue: "shell.ao.this_is_the_d261_client")
        public static let yieldHudSummary = L10nKey(rawValue: "shell.ao.yield_hud_summary")
        public static let yieldHudTitle = L10nKey(rawValue: "shell.ao.yield_hud_title")
        public static let zhaoNotecardMissingAsset = L10nKey(rawValue: "shell.ao.zhao_notecard_missing_asset")
        public static let allKeys: [L10nKey] = [addByUuid, animationName, animationOverrider, animationSlots, aoSets, assetUuid, connectToBrowseInventoryHint, cycle, cycleIntervalLabel, deleteSet, enableClientSideAo, importZhaoNotecard, importZhaoNotecardHelp, importZhaoNotecardTitle, importingZhaoNotecard, mouselookStandDisableSummary, mouselookStandDisableTitle, moveDown, moveUp, newSetName, nextAnim, nextStand, notConnectedTheAoApplies, nowPlaying, overrideFurnitureSits, pickFromInventory, pickFromInventoryHelp, pickFromInventoryTitle, playAnim, playingNow, prevAnim, renameSet, renameSetSave, renameSetTitle, resetToViewerDefaults, set, shuffle, shuffleStands, sitModeAlways, sitModeAlwaysSummary, sitModeOff, sitModeOffSummary, sitModeSmart, sitModeSmartSummary, slot, standCycling, thisIsTheD261Client, yieldHudSummary, yieldHudTitle, zhaoNotecardMissingAsset]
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
        public static let crossGridTeleportBlocked = L10nKey(rawValue: "shell.app_shell.cross_grid_teleport_blocked")
        public static let crossGridTeleportMessage = L10nKey(rawValue: "shell.app_shell.cross_grid_teleport_message")
        public static let crossGridTeleportTitle = L10nKey(rawValue: "shell.app_shell.cross_grid_teleport_title")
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
        public static let menuHideShowWornHuds = L10nKey(rawValue: "shell.app_shell.menu_hide_show_worn_huds")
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
        public static let switchGridAndLogOutAction = L10nKey(rawValue: "shell.app_shell.switch_grid_and_log_out_action")
        public static let teleportAction = L10nKey(rawValue: "shell.app_shell.teleport_action")
        public static let teleportHome = L10nKey(rawValue: "shell.app_shell.teleport_home")
        public static let teleportToSlurlTitle = L10nKey(rawValue: "shell.app_shell.teleport_to_slurl_title")
        public static let updates = L10nKey(rawValue: "shell.app_shell.updates")
        public static let soundVoiceMedia = L10nKey(rawValue: "shell.app_shell.sound_voice_media")
        public static let voiceModeration = L10nKey(rawValue: "shell.app_shell.voice_moderation")
        public static let paymentSecurity = L10nKey(rawValue: "shell.app_shell.payment_security")
        public static let spendGuardrails = L10nKey(rawValue: "shell.app_shell.spend_guardrails")
        public static let presenceAutoReply = L10nKey(rawValue: "shell.app_shell.presence_auto_reply")
        public static let helpAndAbout = L10nKey(rawValue: "shell.app_shell.help_and_about")
        public static let developerSettings = L10nKey(rawValue: "shell.app_shell.developer_settings")
        public static let appearanceSubtitle = L10nKey(rawValue: "shell.app_shell.appearance_subtitle")
        public static let dockedLayoutSubtitle = L10nKey(rawValue: "shell.app_shell.docked_layout_subtitle")
        public static let languageSubtitle = L10nKey(rawValue: "shell.app_shell.language_subtitle")
        public static let accessibilitySubtitle = L10nKey(rawValue: "shell.app_shell.accessibility_subtitle")
        public static let notificationsSubtitle = L10nKey(rawValue: "shell.app_shell.notifications_subtitle")
        public static let connectionBackgroundSubtitle = L10nKey(rawValue: "shell.app_shell.connection_background_subtitle")
        public static let graphicsSubtitle = L10nKey(rawValue: "shell.app_shell.graphics_subtitle")
        public static let quickPrefsSubtitle = L10nKey(rawValue: "shell.app_shell.quick_prefs_subtitle")
        public static let assetStreamingSubtitle = L10nKey(rawValue: "shell.app_shell.asset_streaming_subtitle")
        public static let controlsSubtitle = L10nKey(rawValue: "shell.app_shell.controls_subtitle")
        public static let soundSubtitle = L10nKey(rawValue: "shell.app_shell.sound_subtitle")
        public static let voiceModerationSubtitle = L10nKey(rawValue: "shell.app_shell.voice_moderation_subtitle")
        public static let privacySubtitle = L10nKey(rawValue: "shell.app_shell.privacy_subtitle")
        public static let paymentSecuritySubtitle = L10nKey(rawValue: "shell.app_shell.payment_security_subtitle")
        public static let spendGuardrailsSubtitle = L10nKey(rawValue: "shell.app_shell.spend_guardrails_subtitle")
        public static let messageRulesSubtitle = L10nKey(rawValue: "shell.app_shell.message_rules_subtitle")
        public static let savedAccountsSubtitle = L10nKey(rawValue: "shell.app_shell.saved_accounts_subtitle")
        public static let presenceAutoReplySubtitle = L10nKey(rawValue: "shell.app_shell.presence_auto_reply_subtitle")
        public static let cacheSubtitle = L10nKey(rawValue: "shell.app_shell.cache_subtitle")
        public static let diagnosticsSubtitle = L10nKey(rawValue: "shell.app_shell.diagnostics_subtitle")
        public static let bugReportsSubtitle = L10nKey(rawValue: "shell.app_shell.bug_reports_subtitle")
        public static let helpAndAboutSubtitle = L10nKey(rawValue: "shell.app_shell.help_and_about_subtitle")
        public static let updatesSubtitle = L10nKey(rawValue: "shell.app_shell.updates_subtitle")
        public static let developerSettingsSubtitle = L10nKey(rawValue: "shell.app_shell.developer_settings_subtitle")
        public static let backupAndRestore = L10nKey(rawValue: "shell.app_shell.backup_and_restore")
        public static let backupAndRestoreSubtitle = L10nKey(rawValue: "shell.app_shell.backup_and_restore_subtitle")
        public static let chooseObject = L10nKey(rawValue: "shell.app_shell.choose_object")
        public static let desktopWindowSignInPrompt = L10nKey(rawValue: "shell.app_shell.desktop_window_sign_in_prompt")
        public static let eepPresetLabel = L10nKey(rawValue: "shell.app_shell.eep_preset_label")
        public static let menuBuildStudio = L10nKey(rawValue: "shell.app_shell.menu_build_studio")
        public static let menuCameraPan = L10nKey(rawValue: "shell.app_shell.menu_camera_pan")
        public static let menuCycleCameraMode = L10nKey(rawValue: "shell.app_shell.menu_cycle_camera_mode")
        public static let menuFollowMode = L10nKey(rawValue: "shell.app_shell.menu_follow_mode")
        public static let menuFreeOrbit = L10nKey(rawValue: "shell.app_shell.menu_free_orbit")
        public static let menuFriendsAndPeople = L10nKey(rawValue: "shell.app_shell.menu_friends_and_people")
        public static let menuMouselook = L10nKey(rawValue: "shell.app_shell.menu_mouselook")
        public static let menuParcelInfo = L10nKey(rawValue: "shell.app_shell.menu_parcel_info")
        public static let menuSnapCamera = L10nKey(rawValue: "shell.app_shell.menu_snap_camera")
        public static let menuStandUp = L10nKey(rawValue: "shell.app_shell.menu_stand_up")
        public static let menuTakeSnapshot = L10nKey(rawValue: "shell.app_shell.menu_take_snapshot")
        public static let menuThemeAndLayout = L10nKey(rawValue: "shell.app_shell.menu_theme_and_layout")
        public static let quickTouchOnPinch = L10nKey(rawValue: "shell.app_shell.quick_touch_on_pinch")
        public static let allKeys: [L10nKey] = [accessibility, animationOverrider, appearance, assetStreaming, authenticatorCodePlaceholder, bugReports, cache, chatLogs, controls, crossGridTeleportBlocked, crossGridTeleportMessage, crossGridTeleportTitle, diagnostics, director, doNotDisturb, dockedLayout, externalTeleportConfirmBody, externalTeleportGridHost, gestures, glowBloom, graphics, language, lindenBalanceUnknown, lindenBalanceValue, localRegion, lod, logOut, markAllRead, markRead, menuHideShowHud, menuHideShowWornHuds, menuLocalChat, menuToggleVoiceMute, menuWorld, messageRules, motionSmoothing, notAvailableYetTitle, notificationsCountHeader, notificationsFilter, notificationsLiveProtocolsNotice, notificationsTitle, passwordPlaceholder, privacy, quickPrefs, savedAccounts, sectionAccountCommerce, sectionAccountSystem, sectionAppearanceInterface, sectionChatPrivacy, sectionCommunicationPrivacy, sectionConnectionBackground, sectionControlsVoicePrivacy, sectionControlsWorld, sectionGraphicsRendering, sectionLayoutSession, sectionSystemDiagnostics, sectionToolsAutomation, sectionWorldAvatar, settingsAndToolsTitle, shadowDetail, switchGridAndLogOutAction, teleportAction, teleportHome, teleportToSlurlTitle, updates, chooseObject, desktopWindowSignInPrompt, eepPresetLabel, menuBuildStudio, menuCameraPan, menuCycleCameraMode, menuFollowMode, menuFreeOrbit, menuFriendsAndPeople, menuMouselook, menuParcelInfo, menuSnapCamera, menuStandUp, menuTakeSnapshot, menuThemeAndLayout, quickTouchOnPinch, soundVoiceMedia, voiceModeration, paymentSecurity, spendGuardrails, presenceAutoReply, helpAndAbout, developerSettings, appearanceSubtitle, dockedLayoutSubtitle, languageSubtitle, accessibilitySubtitle, notificationsSubtitle, connectionBackgroundSubtitle, graphicsSubtitle, quickPrefsSubtitle, assetStreamingSubtitle, controlsSubtitle, soundSubtitle, voiceModerationSubtitle, privacySubtitle, paymentSecuritySubtitle, spendGuardrailsSubtitle, messageRulesSubtitle, savedAccountsSubtitle, presenceAutoReplySubtitle, cacheSubtitle, diagnosticsSubtitle, bugReportsSubtitle, helpAndAboutSubtitle, updatesSubtitle, developerSettingsSubtitle, backupAndRestore, backupAndRestoreSubtitle]
    }

    public enum Appearance {
        public static let actionExportJson = L10nKey(rawValue: "shell.appearance.action_export_json")
        public static let actionImportJson = L10nKey(rawValue: "shell.appearance.action_import_json")
        public static let actionReset = L10nKey(rawValue: "shell.appearance.action_reset")
        public static let actionSave = L10nKey(rawValue: "shell.appearance.action_save")
        public static let actionShareLink = L10nKey(rawValue: "shell.appearance.action_share_link")
        public static let canonicalBadge = L10nKey(rawValue: "shell.appearance.canonical_badge")
        public static let colorSwatchA11yLabel = L10nKey(rawValue: "shell.appearance.color_swatch_a11y_label")
        public static let colorSwatchHint = L10nKey(rawValue: "shell.appearance.color_swatch_hint")
        public static let colorTokensSection = L10nKey(rawValue: "shell.appearance.color_tokens_section")
        public static let colorTokensSubtitle = L10nKey(rawValue: "shell.appearance.color_tokens_subtitle")
        public static let discardChanges = L10nKey(rawValue: "shell.appearance.discard_changes")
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
        public static let unsavedChangesMessage = L10nKey(rawValue: "shell.appearance.unsaved_changes_message")
        public static let unsavedChangesTitle = L10nKey(rawValue: "shell.appearance.unsaved_changes_title")
        public static let paletteTaglineAll = L10nKey(rawValue: "settings_settings_theme_style_tagline_all")
        public static let paletteTaglineTerminalNeon = L10nKey(rawValue: "settings_settings_theme_style_tagline_terminal_neon")
        public static let paletteTaglineConsoleAmber = L10nKey(rawValue: "settings_settings_theme_style_tagline_console_amber")
        public static let paletteTaglineMetalJewel = L10nKey(rawValue: "settings_settings_theme_style_tagline_metal_jewel")
        public static let paletteTaglineDaylight = L10nKey(rawValue: "settings_settings_theme_style_tagline_daylight")
        public static let modeLight = L10nKey(rawValue: "settings_appearance_mode_light")
        public static let modeDark = L10nKey(rawValue: "settings_appearance_mode_dark")
        public static let crtOn = L10nKey(rawValue: "settings_appearance_crt_on")
        public static let crtOff = L10nKey(rawValue: "settings_appearance_crt_off")
        public static let badgeCrtOn = L10nKey(rawValue: "settings_appearance_badge_crt_on")
        public static let badgeCrtOff = L10nKey(rawValue: "settings_appearance_badge_crt_off")
        public static let badgeCrtPaused = L10nKey(rawValue: "settings_appearance_badge_crt_paused")
        public static let badgeGlassOn = L10nKey(rawValue: "settings_appearance_badge_glass_on")
        public static let badgeGlassOff = L10nKey(rawValue: "settings_appearance_badge_glass_off")
        public static let badgeGlassPaused = L10nKey(rawValue: "settings_appearance_badge_glass_paused")
        public static let effectsPausedNote = L10nKey(rawValue: "settings_appearance_effects_paused_note")
        public static let paletteLightCd = L10nKey(rawValue: "settings_appearance_palette_light_cd")
        public static let paletteDarkCd = L10nKey(rawValue: "settings_appearance_palette_dark_cd")
        public static let allKeys: [L10nKey] = [actionExportJson, actionImportJson, actionReset, actionSave, actionShareLink, canonicalBadge, colorSwatchA11yLabel, colorSwatchHint, colorTokensSection, colorTokensSubtitle, discardChanges, dismissErrorLabel, errorExportFailed, errorImportFailed, errorImportTooLarge, errorImportUnreadable, lowContrastPairItem, lowContrastSubtitle, lowContrastTitle, optionalBadge, statusExported, statusImported, statusReset, statusSaved, structuralGeometryAndNavigationChrome, tabCustomize, tabLayouts, tabPalettes, theLayoutPackChangesGeometry, themeNameCounter, themeNameHint, themeNameLabel, themeNamePlaceholder, themeStudioTitle, unsavedChangesMessage, unsavedChangesTitle, paletteTaglineAll, paletteTaglineTerminalNeon, paletteTaglineConsoleAmber, paletteTaglineMetalJewel, paletteTaglineDaylight, modeLight, modeDark, crtOn, crtOff, badgeCrtOn, badgeCrtOff, badgeCrtPaused, badgeGlassOn, badgeGlassOff, badgeGlassPaused, effectsPausedNote, paletteLightCd, paletteDarkCd]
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
        public static let channelMuteForA11y = L10nKey(rawValue: "shell.asset_blacklist.channel_mute_for_a11y")
        public static let mutedChannelsHeader = L10nKey(rawValue: "shell.asset_blacklist.muted_channels_header")
        public static let allKeys: [L10nKey] = [all, allTypes, chatAndContentOmnifilter, clearTemporary, derenderEntry, derenderedCount, derenderedEmptyDescription, muteEntry, muteSyncUnavailable, noDerenderedAssets, permanent, restore, restoreSessionTemporaryConfirm, scope, searchPrompt, session, sessionDerendersFooter, temporary, title, channelMuteForA11y, mutedChannelsHeader]
    }

    public enum Automation {
        public static let actionLabel = L10nKey(rawValue: "shell.automation.action_label")
        public static let addAtLeastOneStep = L10nKey(rawValue: "shell.automation.add_at_least_one_step")
        public static let addStepHeader = L10nKey(rawValue: "shell.automation.add_step_header")
        public static let addStepToRoutine = L10nKey(rawValue: "shell.automation.add_step_to_routine")
        public static let aoSetLabel = L10nKey(rawValue: "shell.automation.ao_set_label")
        public static let aoSetPlaceholder = L10nKey(rawValue: "shell.automation.ao_set_placeholder")
        public static let hudMacroLabel = L10nKey(rawValue: "shell.automation.hud_macro_label")
        public static let hudMacroPlaceholder = L10nKey(rawValue: "shell.automation.hud_macro_placeholder")
        public static let appliesDefaultParameters = L10nKey(rawValue: "shell.automation.applies_default_parameters")
        public static let batterySaverLabel = L10nKey(rawValue: "shell.automation.battery_saver_label")
        public static let builtInRoutinesHeader = L10nKey(rawValue: "shell.automation.built_in_routines_header")
        public static let cameraLabel = L10nKey(rawValue: "shell.automation.camera_label")
        public static let cooldownHint = L10nKey(rawValue: "shell.automation.cooldown_hint")
        public static let cooldownSeconds = L10nKey(rawValue: "shell.automation.cooldown_seconds")
        public static let createAutoRuleA11y = L10nKey(rawValue: "shell.automation.create_auto_rule_a11y")
        public static let createCustomRoutineA11y = L10nKey(rawValue: "shell.automation.create_custom_routine_a11y")
        public static let customRoutineDefaultName = L10nKey(rawValue: "automation_custom_routine_default_name")
        public static let customRoutinesHeader = L10nKey(rawValue: "shell.automation.custom_routines_header")
        public static let debounceCooldownSummary = L10nKey(rawValue: "shell.automation.debounce_cooldown_summary")
        public static let debounceHint = L10nKey(rawValue: "shell.automation.debounce_hint")
        public static let debounceSeconds = L10nKey(rawValue: "shell.automation.debounce_seconds")
        public static let deleteNamed = L10nKey(rawValue: "shell.automation.delete_named")
        public static let deleteRoutineA11y = L10nKey(rawValue: "shell.automation.delete_routine_a11y")
        public static let deleteRoutineMessage = L10nKey(rawValue: "shell.automation.delete_routine_message")
        public static let deleteRoutineTitle = L10nKey(rawValue: "shell.automation.delete_routine_title")
        public static let deleteRuleA11y = L10nKey(rawValue: "shell.automation.delete_rule_a11y")
        public static let deleteRuleTitle = L10nKey(rawValue: "shell.automation.delete_rule_title")
        public static let dismissBannerA11y = L10nKey(rawValue: "shell.automation.dismiss_banner_a11y")
        public static let done = L10nKey(rawValue: "shell.automation.done")
        public static let drawDistance = L10nKey(rawValue: "shell.automation.draw_distance")
        public static let edit = L10nKey(rawValue: "shell.automation.edit")
        public static let editAutoRuleTitle = L10nKey(rawValue: "shell.automation.edit_auto_rule_title")
        public static let editRoutineA11y = L10nKey(rawValue: "shell.automation.edit_routine_a11y")
        public static let editRoutineTitle = L10nKey(rawValue: "shell.automation.edit_routine_title")
        public static let editRuleA11y = L10nKey(rawValue: "shell.automation.edit_rule_a11y")
        public static let enableAutoRuleA11y = L10nKey(rawValue: "shell.automation.enable_auto_rule_a11y")
        public static let enabledLabel = L10nKey(rawValue: "shell.automation.enabled_label")
        public static let engageKillSwitchA11y = L10nKey(rawValue: "shell.automation.engage_kill_switch_a11y")
        public static let graphicsHigh = L10nKey(rawValue: "shell.automation.graphics_high")
        public static let graphicsLow = L10nKey(rawValue: "shell.automation.graphics_low")
        public static let graphicsMedium = L10nKey(rawValue: "shell.automation.graphics_medium")
        public static let iconLabel = L10nKey(rawValue: "shell.automation.icon_label")
        public static let killSwitch = L10nKey(rawValue: "shell.automation.kill_switch")
        public static let killSwitchActive = L10nKey(rawValue: "shell.automation.kill_switch_active")
        public static let killSwitchBannerMessage = L10nKey(rawValue: "shell.automation.kill_switch_banner_message")
        public static let landmarkPlaceholder = L10nKey(rawValue: "shell.automation.landmark_placeholder")
        public static let lowPowerOff = L10nKey(rawValue: "shell.automation.low_power_off")
        public static let lowPowerOn = L10nKey(rawValue: "shell.automation.low_power_on")
        public static let missingRoutine = L10nKey(rawValue: "shell.automation.missing_routine")
        public static let moveRoutineDownA11y = L10nKey(rawValue: "shell.automation.move_routine_down_a11y")
        public static let moveRoutineUpA11y = L10nKey(rawValue: "shell.automation.move_routine_up_a11y")
        public static let navigationTitle = L10nKey(rawValue: "shell.automation.navigation_title")
        public static let new = L10nKey(rawValue: "shell.automation.new")
        public static let newAutoRuleTitle = L10nKey(rawValue: "shell.automation.new_auto_rule_title")
        public static let newRoutineTitle = L10nKey(rawValue: "shell.automation.new_routine_title")
        public static let noAutoRulesMessage = L10nKey(rawValue: "shell.automation.no_auto_rules_message")
        public static let noAutoRulesTitle = L10nKey(rawValue: "shell.automation.no_auto_rules_title")
        public static let noCustomRoutinesMessage = L10nKey(rawValue: "shell.automation.no_custom_routines_message")
        public static let noCustomRoutinesTitle = L10nKey(rawValue: "shell.automation.no_custom_routines_title")
        public static let orderedStepsHeader = L10nKey(rawValue: "shell.automation.ordered_steps_header")
        public static let outfitPlaceholder = L10nKey(rawValue: "shell.automation.outfit_placeholder")
        public static let parcelMatchPlaceholder = L10nKey(rawValue: "shell.automation.parcel_match_placeholder")
        public static let presenceAway = L10nKey(rawValue: "shell.automation.presence_away")
        public static let presenceBusy = L10nKey(rawValue: "shell.automation.presence_busy")
        public static let presenceOnline = L10nKey(rawValue: "shell.automation.presence_online")
        public static let presetLabel = L10nKey(rawValue: "shell.automation.preset_label")
        public static let quickRoutineStatusBlockedTool = L10nKey(rawValue: "shell.automation.quick_routine_status_blocked_tool")
        public static let quickRoutineStatusCompleted = L10nKey(rawValue: "shell.automation.quick_routine_status_completed")
        public static let quickRoutineStatusHaltedByKillSwitch = L10nKey(rawValue: "shell.automation.quick_routine_status_halted_by_kill_switch")
        public static let quickRoutineStatusStoppedByUser = L10nKey(rawValue: "shell.automation.quick_routine_status_stopped_by_user")
        public static let quickRoutineTriggerSourceNfc = L10nKey(rawValue: "shell.automation.quick_routine_trigger_source_nfc")
        public static let quickRoutineTriggerSourceUri = L10nKey(rawValue: "shell.automation.quick_routine_trigger_source_uri")
        public static let regionMatchPlaceholder = L10nKey(rawValue: "shell.automation.region_match_placeholder")
        public static let reset = L10nKey(rawValue: "shell.automation.reset")
        public static let resetKillSwitchA11y = L10nKey(rawValue: "shell.automation.reset_kill_switch_a11y")
        public static let routineDetailsHeader = L10nKey(rawValue: "shell.automation.routine_details_header")
        public static let routineLabel = L10nKey(rawValue: "shell.automation.routine_label")
        public static let routineNamePlaceholder = L10nKey(rawValue: "shell.automation.routine_name_placeholder")
        public static let ruleHeader = L10nKey(rawValue: "shell.automation.rule_header")
        public static let ruleNamePlaceholder = L10nKey(rawValue: "shell.automation.rule_name_placeholder")
        public static let run = L10nKey(rawValue: "shell.automation.run")
        public static let runRoutineA11y = L10nKey(rawValue: "shell.automation.run_routine_a11y")
        public static let runRoutineHeader = L10nKey(rawValue: "shell.automation.run_routine_header")
        public static let runningRoutine = L10nKey(rawValue: "shell.automation.running_routine")
        public static let runsRoutine = L10nKey(rawValue: "shell.automation.runs_routine")
        public static let safetyTimersHeader = L10nKey(rawValue: "shell.automation.safety_timers_header")
        public static let skyPresetLabel = L10nKey(rawValue: "shell.automation.sky_preset_label")
        public static let statusLabel = L10nKey(rawValue: "shell.automation.status_label")
        public static let stepCountOne = L10nKey(rawValue: "shell.automation.step_count_one")
        public static let stepCountOther = L10nKey(rawValue: "shell.automation.step_count_other")
        public static let stop = L10nKey(rawValue: "shell.automation.stop")
        public static let stopAutomaticRoutineA11y = L10nKey(rawValue: "shell.automation.stop_automatic_routine_a11y")
        public static let stopRoutineA11y = L10nKey(rawValue: "shell.automation.stop_routine_a11y")
        public static let studioSection = L10nKey(rawValue: "shell.automation.studio_section")
        public static let tabAutoRules = L10nKey(rawValue: "shell.automation.tab_auto_rules")
        public static let tabRoutines = L10nKey(rawValue: "shell.automation.tab_routines")
        public static let tabsA11y = L10nKey(rawValue: "shell.automation.tabs_a11y")
        public static let teleportLoopGuardWarning = L10nKey(rawValue: "shell.automation.teleport_loop_guard_warning")
        public static let thermalState = L10nKey(rawValue: "shell.automation.thermal_state")
        public static let triggerAny = L10nKey(rawValue: "shell.automation.trigger_any")
        public static let triggerLabel = L10nKey(rawValue: "shell.automation.trigger_label")
        public static let undo = L10nKey(rawValue: "shell.automation.undo")
        public static let undoChangesFromA11y = L10nKey(rawValue: "shell.automation.undo_changes_from_a11y")
        public static let weatherLabel = L10nKey(rawValue: "shell.automation.weather_label")
        public static let whenHeader = L10nKey(rawValue: "shell.automation.when_header")
        public static let allKeys: [L10nKey] = [actionLabel, addAtLeastOneStep, addStepHeader, addStepToRoutine, aoSetLabel, aoSetPlaceholder, hudMacroLabel, hudMacroPlaceholder, appliesDefaultParameters, batterySaverLabel, builtInRoutinesHeader, cameraLabel, cooldownHint, cooldownSeconds, createAutoRuleA11y, createCustomRoutineA11y, customRoutineDefaultName, customRoutinesHeader, debounceCooldownSummary, debounceHint, debounceSeconds, deleteNamed, deleteRoutineA11y, deleteRoutineMessage, deleteRoutineTitle, deleteRuleA11y, deleteRuleTitle, dismissBannerA11y, done, drawDistance, edit, editAutoRuleTitle, editRoutineA11y, editRoutineTitle, editRuleA11y, enableAutoRuleA11y, enabledLabel, engageKillSwitchA11y, graphicsHigh, graphicsLow, graphicsMedium, iconLabel, killSwitch, killSwitchActive, killSwitchBannerMessage, landmarkPlaceholder, lowPowerOff, lowPowerOn, missingRoutine, moveRoutineDownA11y, moveRoutineUpA11y, navigationTitle, new, newAutoRuleTitle, newRoutineTitle, noAutoRulesMessage, noAutoRulesTitle, noCustomRoutinesMessage, noCustomRoutinesTitle, orderedStepsHeader, outfitPlaceholder, parcelMatchPlaceholder, presenceAway, presenceBusy, presenceOnline, presetLabel, quickRoutineStatusBlockedTool, quickRoutineStatusCompleted, quickRoutineStatusHaltedByKillSwitch, quickRoutineStatusStoppedByUser, quickRoutineTriggerSourceNfc, quickRoutineTriggerSourceUri, regionMatchPlaceholder, reset, resetKillSwitchA11y, routineDetailsHeader, routineLabel, routineNamePlaceholder, ruleHeader, ruleNamePlaceholder, run, runRoutineA11y, runRoutineHeader, runningRoutine, runsRoutine, safetyTimersHeader, skyPresetLabel, statusLabel, stepCountOne, stepCountOther, stop, stopAutomaticRoutineA11y, stopRoutineA11y, studioSection, tabAutoRules, tabRoutines, tabsA11y, teleportLoopGuardWarning, thermalState, triggerAny, triggerLabel, undo, undoChangesFromA11y, weatherLabel, whenHeader]
    }

    public enum BugReport {
        public static let crashAnnouncement = L10nKey(rawValue: "shell.bug_report.crash_announcement")
        public static let detailStackTrace = L10nKey(rawValue: "shell.bug_report.detail_stack_trace")
        public static let diagnosticTestMessage = L10nKey(rawValue: "shell.bug_report.diagnostic_test_message")
        public static let diagnosticTestTitle = L10nKey(rawValue: "shell.bug_report.diagnostic_test_title")
        public static let manualGeneral = L10nKey(rawValue: "shell.bug_report.manual_general")
        public static let manualNotesTitle = L10nKey(rawValue: "shell.bug_report.manual_notes_title")
        public static let savedNotesTitle = L10nKey(rawValue: "shell.bug_report.saved_notes_title")
        public static let savedTitleFallback = L10nKey(rawValue: "shell.bug_report.saved_title_fallback")
        public static let uploadAllSent = L10nKey(rawValue: "shell.bug_report.upload_all_sent")
        public static let uploadAuthRejectedMany = L10nKey(rawValue: "shell.bug_report.upload_auth_rejected_many")
        public static let uploadConfigureEndpoint = L10nKey(rawValue: "shell.bug_report.upload_configure_endpoint")
        public static let uploadFailedMany = L10nKey(rawValue: "shell.bug_report.upload_failed_many")
        public static let uploadIngestKeyMissingMany = L10nKey(rawValue: "shell.bug_report.upload_ingest_key_missing_many")
        public static let uploadSentMany = L10nKey(rawValue: "shell.bug_report.upload_sent_many")
        public static let uploadSentSomeQueued = L10nKey(rawValue: "shell.bug_report.upload_sent_some_queued")
        public static let allKeys: [L10nKey] = [crashAnnouncement, detailStackTrace, diagnosticTestMessage, diagnosticTestTitle, manualGeneral, manualNotesTitle, savedNotesTitle, savedTitleFallback, uploadAllSent, uploadAuthRejectedMany, uploadConfigureEndpoint, uploadFailedMany, uploadIngestKeyMissingMany, uploadSentMany, uploadSentSomeQueued]
    }

    public enum BuildStudio {
        public static let absoluteWorldGrid = L10nKey(rawValue: "shell.build_studio.absolute_world_grid")
        public static let alignAxisA11y = L10nKey(rawValue: "shell.build_studio.align_axis_a11y")
        public static let alignCenter = L10nKey(rawValue: "shell.build_studio.align_center")
        public static let alignMax = L10nKey(rawValue: "shell.build_studio.align_max")
        public static let alignMin = L10nKey(rawValue: "shell.build_studio.align_min")
        public static let alignObjects = L10nKey(rawValue: "shell.build_studio.align_objects")
        public static let alignPack = L10nKey(rawValue: "shell.build_studio.align_pack")
        public static let alignPackMode = L10nKey(rawValue: "shell.build_studio.align_pack_mode")
        public static let alignSelectTwoHint = L10nKey(rawValue: "shell.build_studio.align_select_two_hint")
        public static let ambiance = L10nKey(rawValue: "shell.build_studio.ambiance")
        public static let animatedMesh = L10nKey(rawValue: "shell.build_studio.animated_mesh")
        public static let applyFeatures = L10nKey(rawValue: "shell.build_studio.apply_features")
        public static let applyFlags = L10nKey(rawValue: "shell.build_studio.apply_flags")
        public static let applyGeneral = L10nKey(rawValue: "shell.build_studio.apply_general")
        public static let applyShape = L10nKey(rawValue: "shell.build_studio.apply_shape")
        public static let applyTransform = L10nKey(rawValue: "shell.build_studio.apply_transform")
        public static let buildingBlockType = L10nKey(rawValue: "shell.build_studio.building_block_type")
        public static let bumpiness = L10nKey(rawValue: "shell.build_studio.bumpiness")
        public static let clearProjection = L10nKey(rawValue: "shell.build_studio.clear_projection")
        public static let clearReference = L10nKey(rawValue: "shell.build_studio.clear_reference")
        public static let clickAction = L10nKey(rawValue: "shell.build_studio.click_action")
        public static let clipDistance = L10nKey(rawValue: "shell.build_studio.clip_distance")
        public static let copyFeatures = L10nKey(rawValue: "shell.build_studio.copy_features")
        public static let copyToInventory = L10nKey(rawValue: "shell.build_studio.copy_to_inventory")
        public static let createNewPrim = L10nKey(rawValue: "shell.build_studio.create_new_prim")
        public static let createPrim = L10nKey(rawValue: "shell.build_studio.create_prim")
        public static let customPrimType = L10nKey(rawValue: "shell.build_studio.custom_prim_type")
        public static let cutoff = L10nKey(rawValue: "shell.build_studio.cutoff")
        public static let density = L10nKey(rawValue: "shell.build_studio.density")
        public static let drag = L10nKey(rawValue: "shell.build_studio.drag")
        public static let duplicate = L10nKey(rawValue: "shell.build_studio.duplicate")
        public static let editLinked = L10nKey(rawValue: "shell.build_studio.edit_linked")
        public static let editLinkedParts = L10nKey(rawValue: "shell.build_studio.edit_linked_parts")
        public static let everyoneCopy = L10nKey(rawValue: "shell.build_studio.everyone_copy")
        public static let everyoneMove = L10nKey(rawValue: "shell.build_studio.everyone_move")
        public static let faceColorTint = L10nKey(rawValue: "shell.build_studio.face_color_tint")
        public static let falloff = L10nKey(rawValue: "shell.build_studio.falloff")
        public static let featuresTitle = L10nKey(rawValue: "shell.build_studio.features_title")
        public static let flexiblePath = L10nKey(rawValue: "shell.build_studio.flexible_path")
        public static let focus = L10nKey(rawValue: "shell.build_studio.focus")
        public static let forceX = L10nKey(rawValue: "shell.build_studio.force_x")
        public static let forceY = L10nKey(rawValue: "shell.build_studio.force_y")
        public static let forceZ = L10nKey(rawValue: "shell.build_studio.force_z")
        public static let fov = L10nKey(rawValue: "shell.build_studio.fov")
        public static let friction = L10nKey(rawValue: "shell.build_studio.friction")
        public static let generalProperties = L10nKey(rawValue: "shell.build_studio.general_properties")
        public static let gizmoModeA11y = L10nKey(rawValue: "shell.build_studio.gizmo_mode_a11y")
        public static let goToCreateTab = L10nKey(rawValue: "shell.build_studio.go_to_create_tab")
        public static let gravity = L10nKey(rawValue: "shell.build_studio.gravity")
        public static let gridOptions = L10nKey(rawValue: "shell.build_studio.grid_options")
        public static let gridOptionsA11y = L10nKey(rawValue: "shell.build_studio.grid_options_a11y")
        public static let gridResolution = L10nKey(rawValue: "shell.build_studio.grid_resolution")
        public static let hollowShape = L10nKey(rawValue: "shell.build_studio.hollow_shape")
        public static let intensity = L10nKey(rawValue: "shell.build_studio.intensity")
        public static let lightColor = L10nKey(rawValue: "shell.build_studio.light_color")
        public static let linkCount = L10nKey(rawValue: "shell.build_studio.link_count")
        public static let linkedPartCounter = L10nKey(rawValue: "shell.build_studio.linked_part_counter")
        public static let linkedPartPicker = L10nKey(rawValue: "shell.build_studio.linked_part_picker")
        public static let linkedPartRoot = L10nKey(rawValue: "shell.build_studio.linked_part_root")
        public static let locked = L10nKey(rawValue: "shell.build_studio.locked")
        public static let mapping = L10nKey(rawValue: "shell.build_studio.mapping")
        public static let nextOwnerCopy = L10nKey(rawValue: "shell.build_studio.next_owner_copy")
        public static let nextOwnerModify = L10nKey(rawValue: "shell.build_studio.next_owner_modify")
        public static let nextOwnerTransfer = L10nKey(rawValue: "shell.build_studio.next_owner_transfer")
        public static let nextPart = L10nKey(rawValue: "shell.build_studio.next_part")
        public static let noContentsLoaded = L10nKey(rawValue: "shell.build_studio.no_contents_loaded")
        public static let noObjectSelected = L10nKey(rawValue: "shell.build_studio.no_object_selected")
        public static let noObjectSelectedHint = L10nKey(rawValue: "shell.build_studio.no_object_selected_hint")
        public static let objectContents = L10nKey(rawValue: "shell.build_studio.object_contents")
        public static let objectDescription = L10nKey(rawValue: "shell.build_studio.object_description")
        public static let objectDescriptionPrompt = L10nKey(rawValue: "shell.build_studio.object_description_prompt")
        public static let objectName = L10nKey(rawValue: "shell.build_studio.object_name")
        public static let objectNamePrompt = L10nKey(rawValue: "shell.build_studio.object_name_prompt")
        public static let objectVerbs = L10nKey(rawValue: "shell.build_studio.object_verbs")
        public static let paste = L10nKey(rawValue: "shell.build_studio.paste")
        public static let pasteFeatures = L10nKey(rawValue: "shell.build_studio.paste_features")
        public static let permissionsSection = L10nKey(rawValue: "shell.build_studio.permissions_section")
        public static let phantom = L10nKey(rawValue: "shell.build_studio.phantom")
        public static let physical = L10nKey(rawValue: "shell.build_studio.physical")
        public static let physicalMaterial = L10nKey(rawValue: "shell.build_studio.physical_material")
        public static let physicsProperties = L10nKey(rawValue: "shell.build_studio.physics_properties")
        public static let physicsShapeType = L10nKey(rawValue: "shell.build_studio.physics_shape_type")
        public static let pointLight = L10nKey(rawValue: "shell.build_studio.point_light")
        public static let previousPart = L10nKey(rawValue: "shell.build_studio.previous_part")
        public static let primShapeA11y = L10nKey(rawValue: "shell.build_studio.prim_shape_a11y")
        public static let primShapeParameters = L10nKey(rawValue: "shell.build_studio.prim_shape_parameters")
        public static let probeDynamic = L10nKey(rawValue: "shell.build_studio.probe_dynamic")
        public static let probeMirror = L10nKey(rawValue: "shell.build_studio.probe_mirror")
        public static let probeVolumeType = L10nKey(rawValue: "shell.build_studio.probe_volume_type")
        public static let propertiesAndFlags = L10nKey(rawValue: "shell.build_studio.properties_and_flags")
        public static let radius = L10nKey(rawValue: "shell.build_studio.radius")
        public static let referenceObjectNone = L10nKey(rawValue: "shell.build_studio.reference_object_none")
        public static let referenceObjectValue = L10nKey(rawValue: "shell.build_studio.reference_object_value")
        public static let reflectionProbe = L10nKey(rawValue: "shell.build_studio.reflection_probe")
        public static let resetGridDefaults = L10nKey(rawValue: "shell.build_studio.reset_grid_defaults")
        public static let restitution = L10nKey(rawValue: "shell.build_studio.restitution")
        public static let rezHere = L10nKey(rawValue: "shell.build_studio.rez_here")
        public static let rotationStep = L10nKey(rawValue: "shell.build_studio.rotation_step")
        public static let rulerAndGrid = L10nKey(rawValue: "shell.build_studio.ruler_and_grid")
        public static let rulerLocal = L10nKey(rawValue: "shell.build_studio.ruler_local")
        public static let rulerMode = L10nKey(rawValue: "shell.build_studio.ruler_mode")
        public static let rulerReference = L10nKey(rawValue: "shell.build_studio.ruler_reference")
        public static let rulerWorld = L10nKey(rawValue: "shell.build_studio.ruler_world")
        public static let saleAndClickAction = L10nKey(rawValue: "shell.build_studio.sale_and_click_action")
        public static let salePrice = L10nKey(rawValue: "shell.build_studio.sale_price")
        public static let saleType = L10nKey(rawValue: "shell.build_studio.sale_type")
        public static let scaleStep = L10nKey(rawValue: "shell.build_studio.scale_step")
        public static let shareWithGroup = L10nKey(rawValue: "shell.build_studio.share_with_group")
        public static let shininess = L10nKey(rawValue: "shell.build_studio.shininess")
        public static let snap = L10nKey(rawValue: "shell.build_studio.snap")
        public static let snapToGrid = L10nKey(rawValue: "shell.build_studio.snap_to_grid")
        public static let softness = L10nKey(rawValue: "shell.build_studio.softness")
        public static let subUnitSnapping = L10nKey(rawValue: "shell.build_studio.sub_unit_snapping")
        public static let tabA11y = L10nKey(rawValue: "shell.build_studio.tab_a11y")
        public static let take = L10nKey(rawValue: "shell.build_studio.take")
        public static let takeCopy = L10nKey(rawValue: "shell.build_studio.take_copy")
        public static let tapGround = L10nKey(rawValue: "shell.build_studio.tap_ground")
        public static let tapGroundToRez = L10nKey(rawValue: "shell.build_studio.tap_ground_to_rez")
        public static let temporary = L10nKey(rawValue: "shell.build_studio.temporary")
        public static let tension = L10nKey(rawValue: "shell.build_studio.tension")
        public static let toggleEditLinkedA11y = L10nKey(rawValue: "shell.build_studio.toggle_edit_linked_a11y")
        public static let toggleGridSnapA11y = L10nKey(rawValue: "shell.build_studio.toggle_grid_snap_a11y")
        public static let toggleMultiselectA11y = L10nKey(rawValue: "shell.build_studio.toggle_multiselect_a11y")
        public static let transform = L10nKey(rawValue: "shell.build_studio.transform")
        public static let transparency = L10nKey(rawValue: "shell.build_studio.transparency")
        public static let unlink = L10nKey(rawValue: "shell.build_studio.unlink")
        public static let useSelectedAsReference = L10nKey(rawValue: "shell.build_studio.use_selected_as_reference")
        public static let wind = L10nKey(rawValue: "shell.build_studio.wind")
        public static let blankTextureName = L10nKey(rawValue: "world_build_studio_blank_texture_name")
        public static let statusMultiSelectOn = L10nKey(rawValue: "world_build_studio_status_multi_select_on")
        public static let statusMultiSelectOff = L10nKey(rawValue: "world_build_studio_status_multi_select_off")
        public static let saleNone = L10nKey(rawValue: "inventory_properties_sale_none")
        public static let saleOriginal = L10nKey(rawValue: "inventory_properties_sale_original")
        public static let saleCopy = L10nKey(rawValue: "inventory_properties_sale_copy")
        public static let saleContents = L10nKey(rawValue: "inventory_properties_sale_contents")
        public static let oxpBackupSection = L10nKey(rawValue: "shell.build_studio.oxp_backup_section")
        public static let oxpExportAction = L10nKey(rawValue: "shell.build_studio.oxp_export_action")
        public static let oxpImportAction = L10nKey(rawValue: "shell.build_studio.oxp_import_action")
        public static let oxpExportTitle = L10nKey(rawValue: "shell.build_studio.oxp_export_title")
        public static let oxpImportTitle = L10nKey(rawValue: "shell.build_studio.oxp_import_title")
        public static let oxpExportablePrims = L10nKey(rawValue: "shell.build_studio.oxp_exportable_prims")
        public static let oxpExportableTextures = L10nKey(rawValue: "shell.build_studio.oxp_exportable_textures")
        public static let oxpBlockedItems = L10nKey(rawValue: "shell.build_studio.oxp_blocked_items")
        public static let oxpSkippedContentsNotice = L10nKey(rawValue: "shell.build_studio.oxp_skipped_contents_notice")
        public static let oxpConfirmExport = L10nKey(rawValue: "shell.build_studio.oxp_confirm_export")
        public static let oxpExportDisabledHint = L10nKey(rawValue: "shell.build_studio.oxp_export_disabled_hint")
        public static let oxpImportLinksets = L10nKey(rawValue: "shell.build_studio.oxp_import_linksets")
        public static let oxpImportPrims = L10nKey(rawValue: "shell.build_studio.oxp_import_prims")
        public static let oxpImportTextures = L10nKey(rawValue: "shell.build_studio.oxp_import_textures")
        public static let oxpImportEstimatedFee = L10nKey(rawValue: "shell.build_studio.oxp_import_estimated_fee")
        public static let oxpImportUseOriginalCoords = L10nKey(rawValue: "shell.build_studio.oxp_import_use_original_coords")
        public static let oxpImportConfirmCharge = L10nKey(rawValue: "shell.build_studio.oxp_import_confirm_charge")
        public static let oxpImportQuoting = L10nKey(rawValue: "shell.build_studio.oxp_import_quoting")
        public static let oxpRecoverySteps = L10nKey(rawValue: "shell.build_studio.oxp_recovery_steps")
        public static let allKeys: [L10nKey] = [absoluteWorldGrid, alignAxisA11y, alignCenter, alignMax, alignMin, alignObjects, alignPack, alignPackMode, alignSelectTwoHint, ambiance, animatedMesh, applyFeatures, applyFlags, applyGeneral, applyShape, applyTransform, buildingBlockType, bumpiness, clearProjection, clearReference, clickAction, clipDistance, copyFeatures, copyToInventory, createNewPrim, createPrim, customPrimType, cutoff, density, drag, duplicate, editLinked, editLinkedParts, everyoneCopy, everyoneMove, faceColorTint, falloff, featuresTitle, flexiblePath, focus, forceX, forceY, forceZ, fov, friction, generalProperties, gizmoModeA11y, goToCreateTab, gravity, gridOptions, gridOptionsA11y, gridResolution, hollowShape, intensity, lightColor, linkCount, linkedPartCounter, linkedPartPicker, linkedPartRoot, locked, mapping, nextOwnerCopy, nextOwnerModify, nextOwnerTransfer, nextPart, noContentsLoaded, noObjectSelected, noObjectSelectedHint, objectContents, objectDescription, objectDescriptionPrompt, objectName, objectNamePrompt, objectVerbs, paste, pasteFeatures, permissionsSection, phantom, physical, physicalMaterial, physicsProperties, physicsShapeType, pointLight, previousPart, primShapeA11y, primShapeParameters, probeDynamic, probeMirror, probeVolumeType, propertiesAndFlags, radius, referenceObjectNone, referenceObjectValue, reflectionProbe, resetGridDefaults, restitution, rezHere, rotationStep, rulerAndGrid, rulerLocal, rulerMode, rulerReference, rulerWorld, saleAndClickAction, salePrice, saleType, scaleStep, shareWithGroup, shininess, snap, snapToGrid, softness, subUnitSnapping, tabA11y, take, takeCopy, tapGround, tapGroundToRez, temporary, tension, toggleEditLinkedA11y, toggleGridSnapA11y, toggleMultiselectA11y, transform, transparency, unlink, useSelectedAsReference, wind, blankTextureName, statusMultiSelectOn, statusMultiSelectOff, saleNone, saleOriginal, saleCopy, saleContents, oxpBackupSection, oxpExportAction, oxpImportAction, oxpExportTitle, oxpImportTitle, oxpExportablePrims, oxpExportableTextures, oxpBlockedItems, oxpSkippedContentsNotice, oxpConfirmExport, oxpExportDisabledHint, oxpImportLinksets, oxpImportPrims, oxpImportTextures, oxpImportEstimatedFee, oxpImportUseOriginalCoords, oxpImportConfirmCharge, oxpImportQuoting, oxpRecoverySteps]
    }

    public enum BuyLandValidation {
        public static let balanceUnavailable = L10nKey(rawValue: "shell.buy_land.validation_balance_unavailable")
        public static let covenantNotAccepted = L10nKey(rawValue: "shell.buy_land.validation_covenant_not_accepted")
        public static let covenantNotLoaded = L10nKey(rawValue: "shell.buy_land.validation_covenant_not_loaded")
        public static let insufficientBalance = L10nKey(rawValue: "shell.buy_land.validation_insufficient_balance")
        public static let invalidPrice = L10nKey(rawValue: "shell.buy_land.validation_invalid_price")
        public static let missingGroupPower = L10nKey(rawValue: "shell.buy_land.validation_missing_group_power")
        public static let noEligibleGroup = L10nKey(rawValue: "shell.buy_land.validation_no_eligible_group")
        public static let notForSale = L10nKey(rawValue: "shell.buy_land.validation_not_for_sale")
        public static let restrictedBuyer = L10nKey(rawValue: "shell.buy_land.validation_restricted_buyer")
        public static let allKeys: [L10nKey] = [balanceUnavailable, covenantNotAccepted, covenantNotLoaded, insufficientBalance, invalidPrice, missingGroupPower, noEligibleGroup, notForSale, restrictedBuyer]
    }

    public enum Cache {
        public static let bgQueued = L10nKey(rawValue: "shell.cache.bg_queued")
        public static let bucketDisabled = L10nKey(rawValue: "shell.cache.bucket_disabled")
        public static let bucketHitsMisses = L10nKey(rawValue: "shell.cache.bucket_hits_misses")
        public static let bucketItems = L10nKey(rawValue: "shell.cache.bucket_items")
        public static let cache5010ThePersistentCache = L10nKey(rawValue: "shell.cache.cache_5010_the_persistent_cache")
        public static let cacheBuckets = L10nKey(rawValue: "shell.cache.cache_buckets")
        public static let cacheBudget = L10nKey(rawValue: "shell.cache.cache_budget")
        public static let clearAllCaches = L10nKey(rawValue: "shell.cache.clear_all_caches")
        public static let enableDiskCache = L10nKey(rawValue: "shell.cache.enable_disk_cache")
        public static let freeSpace = L10nKey(rawValue: "shell.cache.free_space")
        public static let localSoundsStreamingMediaTextures = L10nKey(rawValue: "shell.cache.local_sounds_streaming_media_textures")
        public static let maxTotal = L10nKey(rawValue: "shell.cache.max_total")
        public static let noteConfiguredCapExceedsCurrent = L10nKey(rawValue: "shell.cache.note_configured_cap_exceeds_current")
        public static let operationClearAllRunning = L10nKey(rawValue: "shell.cache.operation_clear_all_running")
        public static let operationClearAllSuccess = L10nKey(rawValue: "shell.cache.operation_clear_all_success")
        public static let operationClearRunning = L10nKey(rawValue: "shell.cache.operation_clear_running")
        public static let operationClearSuccess = L10nKey(rawValue: "shell.cache.operation_clear_success")
        public static let operationMoveRunningExternal = L10nKey(rawValue: "shell.cache.operation_move_running_external")
        public static let operationMoveRunningInternal = L10nKey(rawValue: "shell.cache.operation_move_running_internal")
        public static let operationPurgeRunning = L10nKey(rawValue: "shell.cache.operation_purge_running")
        public static let operationPurged = L10nKey(rawValue: "shell.cache.operation_purged")
        public static let operationRemoveRunning = L10nKey(rawValue: "shell.cache.operation_remove_running")
        public static let perAccountCacheInThe = L10nKey(rawValue: "shell.cache.per_account_cache_in_the")
        public static let sizeGb = L10nKey(rawValue: "shell.cache.size_gb")
        public static let sizeMb = L10nKey(rawValue: "shell.cache.size_mb")
        public static let used = L10nKey(rawValue: "shell.cache.used")
        public static let switchRootTargetExternal = L10nKey(rawValue: "settings_cache_switch_root_target_external")
        public static let switchRootTargetInternal = L10nKey(rawValue: "settings_cache_switch_root_target_internal")
        public static let v256MbTo100Gb = L10nKey(rawValue: "shell.cache.v_256_mb_to_100_gb")
        public static let allKeys: [L10nKey] = [bgQueued, bucketDisabled, bucketHitsMisses, bucketItems, cache5010ThePersistentCache, cacheBuckets, cacheBudget, clearAllCaches, enableDiskCache, freeSpace, localSoundsStreamingMediaTextures, maxTotal, noteConfiguredCapExceedsCurrent, operationClearAllRunning, operationClearAllSuccess, operationClearRunning, operationClearSuccess, operationMoveRunningExternal, operationMoveRunningInternal, operationPurgeRunning, operationPurged, operationRemoveRunning, perAccountCacheInThe, sizeGb, sizeMb, used, v256MbTo100Gb, switchRootTargetExternal, switchRootTargetInternal]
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
        public static let reminderCancelledUndoNotice = L10nKey(rawValue: "shell.calendar.reminder_cancelled_undo_notice")
        public static let reminderMinutesBefore = L10nKey(rawValue: "shell.calendar.reminder_minutes_before")
        public static let reminderNone = L10nKey(rawValue: "shell.calendar.reminder_none")
        public static let reminderNotificationFailed = L10nKey(rawValue: "shell.calendar.reminder_notification_failed")
        public static let reminderSavedNotificationsOff = L10nKey(rawValue: "shell.calendar.reminder_saved_notifications_off")
        public static let reminderScheduled = L10nKey(rawValue: "shell.calendar.reminder_scheduled")
        public static let reminderSelectLeadTimeHint = L10nKey(rawValue: "shell.calendar.reminder_select_lead_time_hint")
        public static let reminderSet = L10nKey(rawValue: "shell.calendar.reminder_set")
        public static let reminderSetA11y = L10nKey(rawValue: "shell.calendar.reminder_set_a11y")
        public static let saveEventChooserTitle = L10nKey(rawValue: "shell.calendar.save_event_chooser_title")
        public static let saveToCalendar = L10nKey(rawValue: "shell.calendar.save_to_calendar")
        public static let saveToCalendarA11y = L10nKey(rawValue: "shell.calendar.save_to_calendar_a11y")
        public static let savedUpcomingEvents = L10nKey(rawValue: "shell.calendar.saved_upcoming_events")
        public static let sltTimeLabel = L10nKey(rawValue: "shell.calendar.slt_time_label")
        public static let sltTimeZoneName = L10nKey(rawValue: "shell.calendar.slt_time_zone_name")
        public static let snooze10Min = L10nKey(rawValue: "shell.calendar.snooze_10_min")
        public static let starts = L10nKey(rawValue: "shell.calendar.starts")
        public static let teleportFailed = L10nKey(rawValue: "shell.calendar.teleport_failed")
        public static let teleportNow = L10nKey(rawValue: "shell.calendar.teleport_now")
        public static let teleportNowA11y = L10nKey(rawValue: "shell.calendar.teleport_now_a11y")
        public static let undoCancelReminder = L10nKey(rawValue: "shell.calendar.undo_cancel_reminder")
        public static let useCurrentRegionSlurl = L10nKey(rawValue: "shell.calendar.use_current_region_slurl")
        public static let useSltTimeZone = L10nKey(rawValue: "shell.calendar.use_slt_time_zone")
        public static let allKeys: [L10nKey] = [calendarSaveFallbackHint, calendarSaved, cancelReminder, cancelShort, chooseLeadTime, countdownEnded, countdownInProgress, countdownStartingNow, descriptionA11y, descriptionOptional, deviceLocalTimeZone, duration, enterTitleToExport, eventDetails, eventTitle, exportAndShare, exportFooter, exportSection, filename, hoursCount, hoursMinutes, leadTime15Min, leadTime1Hour, leadTime30Min, localTimeLabel, locationA11y, locationAndNotes, locationPlaceholder, minutesCount, noUpcomingEvents, notificationsDeniedNotice, oneHour, remindMe, remindMeA11y, reminder, reminderCancelledUndoNotice, reminderMinutesBefore, reminderNone, reminderNotificationFailed, reminderSavedNotificationsOff, reminderScheduled, reminderSelectLeadTimeHint, reminderSet, reminderSetA11y, saveEventChooserTitle, saveToCalendar, saveToCalendarA11y, savedUpcomingEvents, sltTimeLabel, sltTimeZoneName, snooze10Min, starts, teleportFailed, teleportNow, teleportNowA11y, undoCancelReminder, useCurrentRegionSlurl, useSltTimeZone]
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
        public static let announceIncomingSender = L10nKey(rawValue: "shell.chat.announce_incoming_sender")
        public static let announceNewConferenceMessagesLatest = L10nKey(rawValue: "shell.chat.announce_new_conference_messages_latest")
        public static let announceNewConferenceMessagesLatestIn = L10nKey(rawValue: "shell.chat.announce_new_conference_messages_latest_in")
        public static let announceNewGroupMessagesLatest = L10nKey(rawValue: "shell.chat.announce_new_group_messages_latest")
        public static let announceNewGroupMessagesLatestIn = L10nKey(rawValue: "shell.chat.announce_new_group_messages_latest_in")
        public static let announceNewMessagesLatest = L10nKey(rawValue: "shell.chat.announce_new_messages_latest")
        public static let announceRowAnnouncement = L10nKey(rawValue: "shell.chat.announce_row_announcement")
        public static let announceSenderHeader = L10nKey(rawValue: "shell.chat.announce_sender_header")
        public static let announceYouSender = L10nKey(rawValue: "shell.chat.announce_you_sender")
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
        public static let slashTeleportRegionNotStarted = L10nKey(rawValue: "shell.chat.slash_world_chat_error_teleport_region_not_started")
        public static let slashAutopilotStopped = L10nKey(rawValue: "shell.chat.slash_world_chat_status_autopilot_stopped")
        public static let slashFollowing = L10nKey(rawValue: "shell.chat.slash_world_chat_status_following")
        public static let slashHomeSet = L10nKey(rawValue: "shell.chat.slash_world_chat_status_home_set")
        public static let slashLandmarkCreatedNamed = L10nKey(rawValue: "shell.chat.slash_world_chat_status_landmark_created_named")
        public static let slashLookingAt = L10nKey(rawValue: "shell.chat.slash_world_chat_status_looking_at")
        public static let slashTeleportCoords = L10nKey(rawValue: "shell.chat.slash_world_chat_status_teleport_coords")
        public static let slashTeleportHome = L10nKey(rawValue: "shell.chat.slash_world_chat_status_teleport_home")
        public static let slashTeleportTarget = L10nKey(rawValue: "shell.chat.slash_world_chat_status_teleport_target")
        public static let historyNextA11y = L10nKey(rawValue: "shell.chat.history_next_a11y")
        public static let historyPreviousA11y = L10nKey(rawValue: "shell.chat.history_previous_a11y")
        public static let historyRecalling = L10nKey(rawValue: "shell.chat.history_recalling")
        public static let imInboxFilterClearA11y = L10nKey(rawValue: "shell.chat.im_inbox_filter_clear_a11y")
        public static let imInboxFilterEmpty = L10nKey(rawValue: "shell.chat.im_inbox_filter_empty")
        public static let imInboxFilterPlaceholder = L10nKey(rawValue: "shell.chat.im_inbox_filter_placeholder")
        public static let imInboxFilterReset = L10nKey(rawValue: "shell.chat.im_inbox_filter_reset")
        public static let inlineSearchClearA11y = L10nKey(rawValue: "shell.chat.inline_search_clear_a11y")
        public static let inlineSearchCloseA11y = L10nKey(rawValue: "shell.chat.inline_search_close_a11y")
        public static let inlineSearchMatchAnnouncement = L10nKey(rawValue: "shell.chat.inline_search_match_announcement")
        public static let inlineSearchNextA11y = L10nKey(rawValue: "shell.chat.inline_search_next_a11y")
        public static let inlineSearchNoMatches = L10nKey(rawValue: "shell.chat.inline_search_no_matches")
        public static let inlineSearchOlderLogs = L10nKey(rawValue: "shell.chat.inline_search_older_logs")
        public static let inlineSearchOpenA11y = L10nKey(rawValue: "shell.chat.inline_search_open_a11y")
        public static let inlineSearchPlaceholder = L10nKey(rawValue: "shell.chat.inline_search_placeholder")
        public static let inlineSearchPrevA11y = L10nKey(rawValue: "shell.chat.inline_search_prev_a11y")
        public static let recentLines = L10nKey(rawValue: "shell.chat.recent_lines")
        public static let recentLinesA11y = L10nKey(rawValue: "shell.chat.recent_lines_a11y")
        public static let allKeys: [L10nKey] = [applyChannel, channelA11y, channelNumberPlaceholder, channelShort, channelValidationEmpty, channelValidationInvalid, channelValidationOutOfRange, chatChannelTitle, chatCommandsGtpGthFlr, chatRangeA11y, chatRangeCycleHint, customChannel, emotePrefixA11y, filterByResidentChannelOr, fullChat, localMessageA11y, localMessageHint, logsA11y, logsButton, mentionNameA11y, mentionedYou, mentionedYouA11y, modeRangeA11y, nearbyChat, nearbyEmptyState, objectBadge, openProfileForNameA11y, outcomeCommandRan, outcomeMacroRan, outcomeNotConnected, placeholderNearby, placeholderOnChannel, quickChannels, reattach, recentLines, recentLinesA11y, recordLocalChatImsGroup, residentFallback, savedPrivatelyOnThisDevice, saySomething, sectionPicker, segmentGroups, segmentLocal, segmentMessages, sendLocalChatA11y, sendLocalMessageA11y, slashTeleportRegionNotStarted, slashAutopilotStopped, slashFollowing, slashHomeSet, slashLandmarkCreatedNamed, slashLookingAt, slashTeleportCoords, slashTeleportHome, slashTeleportTarget, historyNextA11y, historyPreviousA11y, historyRecalling, imInboxFilterClearA11y, imInboxFilterEmpty, imInboxFilterPlaceholder, imInboxFilterReset, inlineSearchClearA11y, inlineSearchCloseA11y, inlineSearchMatchAnnouncement, inlineSearchNextA11y, inlineSearchNoMatches, inlineSearchOlderLogs, inlineSearchOpenA11y, inlineSearchPlaceholder, inlineSearchPrevA11y, announceIncomingSender, announceRowAnnouncement, announceSenderHeader, announceYouSender, announceNewConferenceMessagesLatest, announceNewConferenceMessagesLatestIn, announceNewGroupMessagesLatest, announceNewGroupMessagesLatestIn, announceNewMessagesLatest]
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
        public static let addToContactSet = L10nKey(rawValue: "shell.contacts.add_to_contact_set")
        public static let clearAlias = L10nKey(rawValue: "shell.contacts.clear_alias")
        public static let createContactSet = L10nKey(rawValue: "shell.contacts.create_contact_set")
        public static let deleteContactNameA11y = L10nKey(rawValue: "shell.contacts.delete_contact_name_a11y")
        public static let deleteContactSet = L10nKey(rawValue: "shell.contacts.delete_contact_set")
        public static let deleteContactSetTitle = L10nKey(rawValue: "shell.contacts.delete_contact_set_title")
        public static let deleteSet = L10nKey(rawValue: "shell.contacts.delete_set")
        public static let detailsSection = L10nKey(rawValue: "shell.contacts.details_section")
        public static let editContact = L10nKey(rawValue: "shell.contacts.edit_contact")
        public static let editLocalContactNameA11y = L10nKey(rawValue: "shell.contacts.edit_local_contact_name_a11y")
        public static let editNameA11y = L10nKey(rawValue: "shell.contacts.edit_name_a11y")
        public static let editSet = L10nKey(rawValue: "shell.contacts.edit_set")
        public static let emptySubtitle = L10nKey(rawValue: "shell.contacts.empty_subtitle")
        public static let gridFriendsSection = L10nKey(rawValue: "shell.contacts.grid_friends_section")
        public static let localStorageFooter = L10nKey(rawValue: "shell.contacts.local_storage_footer")
        public static let messageAction = L10nKey(rawValue: "shell.contacts.message_action")
        public static let messageNameA11y = L10nKey(rawValue: "shell.contacts.message_name_a11y")
        public static let newContact = L10nKey(rawValue: "shell.contacts.new_contact")
        public static let newContactSet = L10nKey(rawValue: "shell.contacts.new_contact_set")
        public static let newSet = L10nKey(rawValue: "shell.contacts.new_set")
        public static let noSavedContacts = L10nKey(rawValue: "shell.contacts.no_saved_contacts")
        public static let notesOptional = L10nKey(rawValue: "shell.contacts.notes_optional")
        public static let notesOptionalA11y = L10nKey(rawValue: "shell.contacts.notes_optional_a11y")
        public static let offerTeleportOnlineCount = L10nKey(rawValue: "shell.contacts.offer_teleport_online_count")
        public static let offerTeleportOnlineTitle = L10nKey(rawValue: "shell.contacts.offer_teleport_online_title")
        public static let offlineStatus = L10nKey(rawValue: "shell.contacts.offline_status")
        public static let onDeviceContactsSection = L10nKey(rawValue: "shell.contacts.on_device_contacts_section")
        public static let onlineStatus = L10nKey(rawValue: "shell.contacts.online_status")
        public static let openProfileForNameA11y = L10nKey(rawValue: "shell.contacts.open_profile_for_name_a11y")
        public static let openSlurlForNameA11y = L10nKey(rawValue: "shell.contacts.open_slurl_for_name_a11y")
        public static let quickSelectContactSet = L10nKey(rawValue: "shell.contacts.quick_select_contact_set")
        public static let residentName = L10nKey(rawValue: "shell.contacts.resident_name")
        public static let residentSection = L10nKey(rawValue: "shell.contacts.resident_section")
        public static let residentUuidOptional = L10nKey(rawValue: "shell.contacts.resident_uuid_optional")
        public static let residentUuidOptionalA11y = L10nKey(rawValue: "shell.contacts.resident_uuid_optional_a11y")
        public static let searchPrompt = L10nKey(rawValue: "shell.contacts.search_prompt")
        public static let sendTeleportOffersCount = L10nKey(rawValue: "shell.contacts.send_teleport_offers_count")
        public static let teleportDefaultOfferMessage = L10nKey(rawValue: "social_teleport_default_offer_message")
        public static let teleportDefaultRequestMessage = L10nKey(rawValue: "social_teleport_default_request_message")
        public static let setsLabel = L10nKey(rawValue: "shell.contacts.sets_label")
        public static let slurlLinkOptional = L10nKey(rawValue: "shell.contacts.slurl_link_optional")
        public static let slurlLinkOptionalA11y = L10nKey(rawValue: "shell.contacts.slurl_link_optional_a11y")
        public static let allKeys: [L10nKey] = [
            addContact,
            addLocalNoteForNameA11y,
            addToContactSet,
            clearAlias,
            createContactSet,
            deleteContactNameA11y,
            deleteContactSet,
            deleteContactSetTitle,
            deleteSet,
            detailsSection,
            editContact,
            editLocalContactNameA11y,
            editNameA11y,
            editSet,
            emptySubtitle,
            gridFriendsSection,
            localStorageFooter,
            messageAction,
            messageNameA11y,
            newContact,
            newContactSet,
            newSet,
            noSavedContacts,
            notesOptional,
            notesOptionalA11y,
            offerTeleportOnlineCount,
            offerTeleportOnlineTitle,
            offlineStatus,
            onDeviceContactsSection,
            onlineStatus,
            openProfileForNameA11y,
            openSlurlForNameA11y,
            quickSelectContactSet,
            residentName,
            residentSection,
            residentUuidOptional,
            residentUuidOptionalA11y,
            searchPrompt,
            sendTeleportOffersCount,
            teleportDefaultOfferMessage,
            teleportDefaultRequestMessage,
            setsLabel,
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
        public static let doubleTapMovement = L10nKey(rawValue: "shell.controls.double_tap_movement")
        public static let doubleTapMovementFooter = L10nKey(rawValue: "shell.controls.double_tap_movement_footer")
        public static let doubleTapMovementHint = L10nKey(rawValue: "shell.controls.double_tap_movement_hint")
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
        public static let mouselookSelfVisibilityTitle = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_title")
        public static let mouselookSelfVisibilityHideAll = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_hide_all")
        public static let mouselookSelfVisibilityHideHeadOnly = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_hide_head_only")
        public static let mouselookSelfVisibilityShowAll = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_show_all")
        public static let mouselookSelfVisibilitySummaryHideAll = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_summary_hide_all")
        public static let mouselookSelfVisibilitySummaryHideHeadOnly = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_summary_hide_head_only")
        public static let mouselookSelfVisibilitySummaryShowAll = L10nKey(rawValue: "shell.controls.mouselook_self_visibility_summary_show_all")
        public static let showHudsInMouselookTitle = L10nKey(rawValue: "shell.controls.show_huds_in_mouselook_title")
        public static let showHudsInMouselookSummary = L10nKey(rawValue: "shell.controls.show_huds_in_mouselook_summary")
        public static let showHudsInMouselookHiddenNotice = L10nKey(rawValue: "shell.controls.show_huds_in_mouselook_hidden_notice")
        public static let allKeys: [L10nKey] = [bindEsc, bindTab, bindingAlreadyInUse, clearBinding, controlStyle, controllerMapping, doubleTapMovement, doubleTapMovementFooter, doubleTapMovementHint, gamepadCaptureHasNoEsc, joystickDirection, keyBindings, keyBindingsAreCapturedOn, keyboardController, overwrite, pressEscToCancelOr, resetControlsToViewerDefaults, sensitivityAxes, theTouchJoystickIsThe, touchJoystick, visualControllerMapping, mouselookSelfVisibilityTitle, mouselookSelfVisibilityHideAll, mouselookSelfVisibilityHideHeadOnly, mouselookSelfVisibilityShowAll, mouselookSelfVisibilitySummaryHideAll, mouselookSelfVisibilitySummaryHideHeadOnly, mouselookSelfVisibilitySummaryShowAll, showHudsInMouselookTitle, showHudsInMouselookSummary, showHudsInMouselookHiddenNotice]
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
        public static let copyJson = L10nKey(rawValue: "shell.diagnostics.copy_json")
        public static let copySummary = L10nKey(rawValue: "shell.diagnostics.copy_summary")
        public static let endpointOverrideEmptyDefault = L10nKey(rawValue: "shell.diagnostics.endpoint_override_empty_default")
        public static let exportActions = L10nKey(rawValue: "shell.diagnostics.export_actions")
        public static let jsonCopied = L10nKey(rawValue: "shell.diagnostics.json_copied")
        public static let noReportsQueued = L10nKey(rawValue: "shell.diagnostics.no_reports_queued")
        public static let openedGithubFingerprintCopied = L10nKey(rawValue: "shell.diagnostics.opened_github_fingerprint_copied")
        public static let openedGithubFingerprintMarkdown = L10nKey(rawValue: "shell.diagnostics.opened_github_fingerprint_markdown")
        public static let openedGithubPrefilled = L10nKey(rawValue: "shell.diagnostics.opened_github_prefilled")
        public static let openedGithubReportCopied = L10nKey(rawValue: "shell.diagnostics.opened_github_report_copied")
        public static let perfDrawLoadRow = L10nKey(rawValue: "shell.diagnostics.perf_draw_load_row")
        public static let perfMemoryRow = L10nKey(rawValue: "shell.diagnostics.perf_memory_row")
        public static let perfPacingRow = L10nKey(rawValue: "shell.diagnostics.perf_pacing_row")
        public static let perfPhasesRow = L10nKey(rawValue: "shell.diagnostics.perf_phases_row")
        public static let queuedReports = L10nKey(rawValue: "shell.diagnostics.queued_reports")
        public static let reportAProblemManually = L10nKey(rawValue: "shell.diagnostics.report_a_problem_manually")
        public static let saveLocalSnapshot = L10nKey(rawValue: "shell.diagnostics.save_local_snapshot")
        public static let sendNow = L10nKey(rawValue: "shell.diagnostics.send_now")
        public static let sentToGithub = L10nKey(rawValue: "shell.diagnostics.sent_to_github")
        public static let sessionDiagnostics = L10nKey(rawValue: "shell.diagnostics.session_diagnostics")
        public static let shareJson = L10nKey(rawValue: "shell.diagnostics.share_json")
        public static let shareSummary = L10nKey(rawValue: "shell.diagnostics.share_summary")
        public static let summaryCopied = L10nKey(rawValue: "shell.diagnostics.summary_copied")
        public static let sceneStatsSummary = L10nKey(rawValue: "shell.diagnostics.scene_stats_summary")
        public static let staleBadge = L10nKey(rawValue: "shell.diagnostics.stale_badge")
        public static let allKeys: [L10nKey] = [automaticSending, clearAll, clearAllConfirmMessage, clearAllConfirmTitle, copiedMarkdownNotice, copyJson, copySummary, endpointOverrideEmptyDefault, exportActions, jsonCopied, noReportsQueued, openedGithubFingerprintCopied, openedGithubFingerprintMarkdown, openedGithubPrefilled, openedGithubReportCopied, perfDrawLoadRow, perfMemoryRow, perfPacingRow, perfPhasesRow, queuedReports, reportAProblemManually, saveLocalSnapshot, sendNow, sentToGithub, sessionDiagnostics, shareJson, shareSummary, summaryCopied, sceneStatsSummary, staleBadge]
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
        public static let couldNotTakeCopyName = L10nKey(rawValue: "shell.docked.could_not_take_copy_name")
        public static let couldNotTakeName = L10nKey(rawValue: "shell.docked.could_not_take_name")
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
        public static let photoToolsDofAperture = L10nKey(rawValue: "shell.docked.photo_tools_dof_aperture")
        public static let photoToolsDofFocusDistance = L10nKey(rawValue: "shell.docked.photo_tools_dof_focus_distance")
        public static let photoToolsDofFocusLock = L10nKey(rawValue: "shell.docked.photo_tools_dof_focus_lock")
        public static let photoToolsDofFocusUnlock = L10nKey(rawValue: "shell.docked.photo_tools_dof_focus_unlock")
        public static let photoToolsDofFooter = L10nKey(rawValue: "shell.docked.photo_tools_dof_footer")
        public static let photoToolsDofLiveFocus = L10nKey(rawValue: "shell.docked.photo_tools_dof_live_focus")
        public static let photoToolsDofModeAuto = L10nKey(rawValue: "shell.docked.photo_tools_dof_mode_auto")
        public static let photoToolsDofModeLocked = L10nKey(rawValue: "shell.docked.photo_tools_dof_mode_locked")
        public static let photoToolsDofModeManual = L10nKey(rawValue: "shell.docked.photo_tools_dof_mode_manual")
        public static let photoToolsDofThermalNotice = L10nKey(rawValue: "shell.docked.photo_tools_dof_thermal_notice")
        public static let photoToolsDofTitle = L10nKey(rawValue: "shell.docked.photo_tools_dof_title")
        public static let photoToolsExposure = L10nKey(rawValue: "shell.docked.photo_tools_exposure")
        public static let photoToolsFreezeFrameSummary = L10nKey(rawValue: "shell.docked.photo_tools_freeze_frame_summary")
        public static let photoToolsFreezeFrameTitle = L10nKey(rawValue: "shell.docked.photo_tools_freeze_frame_title")
        public static let photoToolsGradingFooter = L10nKey(rawValue: "shell.docked.photo_tools_grading_footer")
        public static let photoToolsGradingReset = L10nKey(rawValue: "shell.docked.photo_tools_grading_reset")
        public static let photoToolsGradingSection = L10nKey(rawValue: "shell.docked.photo_tools_grading_section")
        public static let photoToolsOpticsFooter = L10nKey(rawValue: "shell.docked.photo_tools_optics_footer")
        public static let photoToolsOpticsReset = L10nKey(rawValue: "shell.docked.photo_tools_optics_reset")
        public static let photoToolsOpticsSection = L10nKey(rawValue: "shell.docked.photo_tools_optics_section")
        public static let photoToolsPendingFooter = L10nKey(rawValue: "shell.docked.photo_tools_pending_footer")
        public static let photoToolsStudioLightColorTemp = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_color_temp")
        public static let photoToolsStudioLightEnable = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_enable")
        public static let photoToolsStudioLightFooter = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_footer")
        public static let photoToolsStudioLightIntensity = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_intensity")
        public static let photoToolsStudioLightLocal = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_local")
        public static let photoToolsStudioLightSection = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_section")
        public static let photoToolsStudioLightSummary = L10nKey(rawValue: "shell.docked.photo_tools_studio_light_summary")
        public static let photoToolsSunFooter = L10nKey(rawValue: "shell.docked.photo_tools_sun_footer")
        public static let photoToolsSunRevert = L10nKey(rawValue: "shell.docked.photo_tools_sun_revert")
        public static let photoToolsSunSection = L10nKey(rawValue: "shell.docked.photo_tools_sun_section")
        public static let photoToolsTitle = L10nKey(rawValue: "shell.docked.photo_tools_title")
        public static let photoToolsToneMapper = L10nKey(rawValue: "shell.docked.photo_tools_tone_mapper")
        public static let photoToolsUnavailable = L10nKey(rawValue: "shell.docked.photo_tools_unavailable")
        public static let posePipeline = L10nKey(rawValue: "shell.docked.pose_pipeline")
        public static let poserCustomPresetNamePlaceholder = L10nKey(rawValue: "shell.docked.poser_custom_preset_name_placeholder")
        public static let poserCustomPresetSaved = L10nKey(rawValue: "shell.docked.poser_custom_preset_saved")
        public static let poserCustomPresetsSection = L10nKey(rawValue: "shell.docked.poser_custom_presets_section")
        public static let poserDeleteCustomPreset = L10nKey(rawValue: "shell.docked.poser_delete_custom_preset")
        public static let poserExportAnimButton = L10nKey(rawValue: "shell.docked.poser_export_anim_button")
        public static let poserExportAnimSuccess = L10nKey(rawValue: "shell.docked.poser_export_anim_success")
        public static let poserFaceCaptureActiveShapes = L10nKey(rawValue: "shell.docked.poser_face_capture_active_shapes")
        public static let poserFaceCaptureApplied = L10nKey(rawValue: "shell.docked.poser_face_capture_applied")
        public static let poserFaceCaptureButton = L10nKey(rawValue: "shell.docked.poser_face_capture_button")
        public static let poserFaceCaptureFreeze = L10nKey(rawValue: "shell.docked.poser_face_capture_freeze")
        public static let poserFaceCaptureIncludeHead = L10nKey(rawValue: "shell.docked.poser_face_capture_include_head")
        public static let poserFaceCaptureLiveStatus = L10nKey(rawValue: "shell.docked.poser_face_capture_live_status")
        public static let poserFaceCaptureMirrorCamera = L10nKey(rawValue: "shell.docked.poser_face_capture_mirror_camera")
        public static let poserFaceCapturePermissionDenied = L10nKey(rawValue: "shell.docked.poser_face_capture_permission_denied")
        public static let poserFaceCapturePhotoFallbackHint = L10nKey(rawValue: "shell.docked.poser_face_capture_photo_fallback_hint")
        public static let poserFaceCapturePickPhoto = L10nKey(rawValue: "shell.docked.poser_face_capture_pick_photo")
        public static let poserFaceCaptureResume = L10nKey(rawValue: "shell.docked.poser_face_capture_resume")
        public static let poserFaceCaptureSmoothing = L10nKey(rawValue: "shell.docked.poser_face_capture_smoothing")
        public static let poserFaceCaptureTitle = L10nKey(rawValue: "shell.docked.poser_face_capture_title")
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
        public static let poserLivePoseActive = L10nKey(rawValue: "shell.docked.poser_live_pose_active")
        public static let poserLivePublishBadge = L10nKey(rawValue: "shell.docked.poser_live_publish_badge")
        public static let poserLivePublishSection = L10nKey(rawValue: "shell.docked.poser_live_publish_section")
        public static let poserLocalPreviewBadge = L10nKey(rawValue: "shell.docked.poser_local_preview_badge")
        public static let poserLocalPreviewFooter = L10nKey(rawValue: "shell.docked.poser_local_preview_footer")
        public static let poserLoopToggle = L10nKey(rawValue: "shell.docked.poser_loop_toggle")
        public static let poserMirrorSymmetryToggle = L10nKey(rawValue: "shell.docked.poser_mirror_symmetry_toggle")
        public static let poserOffsetX = L10nKey(rawValue: "shell.docked.poser_offset_x")
        public static let poserOffsetY = L10nKey(rawValue: "shell.docked.poser_offset_y")
        public static let poserOffsetZ = L10nKey(rawValue: "shell.docked.poser_offset_z")
        public static let poserPitch = L10nKey(rawValue: "shell.docked.poser_pitch")
        public static let poserPoseNameLabel = L10nKey(rawValue: "shell.docked.poser_pose_name_label")
        public static let poserPoseNamePlaceholder = L10nKey(rawValue: "shell.docked.poser_pose_name_placeholder")
        public static let poserPositionSection = L10nKey(rawValue: "shell.docked.poser_position_section")
        public static let poserPresetHeroic = L10nKey(rawValue: "shell.docked.poser_preset_heroic")
        public static let poserPresetNeutral = L10nKey(rawValue: "shell.docked.poser_preset_neutral")
        public static let poserPresetPortrait = L10nKey(rawValue: "shell.docked.poser_preset_portrait")
        public static let poserPresetRelaxed = L10nKey(rawValue: "shell.docked.poser_preset_relaxed")
        public static let poserPresetWave = L10nKey(rawValue: "shell.docked.poser_preset_wave")
        public static let poserPresets = L10nKey(rawValue: "shell.docked.poser_presets")
        public static let poserPriorityLabel = L10nKey(rawValue: "shell.docked.poser_priority_label")
        public static let poserPublishConfirmButton = L10nKey(rawValue: "shell.docked.poser_publish_confirm_button")
        public static let poserPublishConfirmTitle = L10nKey(rawValue: "shell.docked.poser_publish_confirm_title")
        public static let poserPublishConfirmWarning = L10nKey(rawValue: "shell.docked.poser_publish_confirm_warning")
        public static let poserPublishDismissBlocked = L10nKey(rawValue: "shell.docked.poser_publish_dismiss_blocked")
        public static let poserPublishEmptyError = L10nKey(rawValue: "shell.docked.poser_publish_empty_error")
        public static let poserPublishFooter = L10nKey(rawValue: "shell.docked.poser_publish_footer")
        public static let poserPublishLiveButton = L10nKey(rawValue: "shell.docked.poser_publish_live_button")
        public static let poserPublishSuccess = L10nKey(rawValue: "shell.docked.poser_publish_success")
        public static let poserQuotingFee = L10nKey(rawValue: "shell.docked.poser_quoting_fee")
        public static let poserRedo = L10nKey(rawValue: "shell.docked.poser_redo")
        public static let poserResetAll = L10nKey(rawValue: "shell.docked.poser_reset_all")
        public static let poserResetAllDone = L10nKey(rawValue: "shell.docked.poser_reset_all_done")
        public static let poserResetJoint = L10nKey(rawValue: "shell.docked.poser_reset_joint")
        public static let poserRoll = L10nKey(rawValue: "shell.docked.poser_roll")
        public static let poserRotationSection = L10nKey(rawValue: "shell.docked.poser_rotation_section")
        public static let poserSaveCustomPresetButton = L10nKey(rawValue: "shell.docked.poser_save_custom_preset_button")
        public static let poserStopLivePose = L10nKey(rawValue: "shell.docked.poser_stop_live_pose")
        public static let poserStoppedLivePose = L10nKey(rawValue: "shell.docked.poser_stopped_live_pose")
        public static let poserStudioToolsSection = L10nKey(rawValue: "shell.docked.poser_studio_tools_section")
        public static let poserTabFace = L10nKey(rawValue: "shell.docked.poser_tab_face")
        public static let poserTabHands = L10nKey(rawValue: "shell.docked.poser_tab_hands")
        public static let poserTabHeadSpine = L10nKey(rawValue: "shell.docked.poser_tab_head_spine")
        public static let poserTabLeftArm = L10nKey(rawValue: "shell.docked.poser_tab_left_arm")
        public static let poserTabLegs = L10nKey(rawValue: "shell.docked.poser_tab_legs")
        public static let poserTabRightArm = L10nKey(rawValue: "shell.docked.poser_tab_right_arm")
        public static let poserTitle = L10nKey(rawValue: "shell.docked.poser_title")
        public static let poserUnavailableFooter = L10nKey(rawValue: "shell.docked.poser_unavailable_footer")
        public static let poserUndo = L10nKey(rawValue: "shell.docked.poser_undo")
        public static let poserUploadingPose = L10nKey(rawValue: "shell.docked.poser_uploading_pose")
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
        public static let snapshotQuickLookSubtitle = L10nKey(rawValue: "shell.docked.snapshot_quick_look_subtitle")
        public static let snapshotQuickLookTitle = L10nKey(rawValue: "shell.docked.snapshot_quick_look_title")
        public static let stopAllAnimations = L10nKey(rawValue: "shell.docked.stop_all_animations")
        public static let stoppedAllAnimations = L10nKey(rawValue: "shell.docked.stopped_all_animations")
        public static let takeObject = L10nKey(rawValue: "shell.docked.take_object")
        public static let takeObjectCopy = L10nKey(rawValue: "shell.docked.take_object_copy")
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
        public static let tookCopyName = L10nKey(rawValue: "shell.docked.took_copy_name")
        public static let tookName = L10nKey(rawValue: "shell.docked.took_name")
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
        public static let areaPermissions = L10nKey(rawValue: "shell.docked.area_permissions")
        public static let areaPermCopy = L10nKey(rawValue: "shell.docked.area_perm_copy")
        public static let areaPermModify = L10nKey(rawValue: "shell.docked.area_perm_modify")
        public static let areaPermTransfer = L10nKey(rawValue: "shell.docked.area_perm_transfer")
        public static let areaMinPrice = L10nKey(rawValue: "shell.docked.area_min_price")
        public static let areaMaxPrice = L10nKey(rawValue: "shell.docked.area_max_price")
        public static let areaMinDistance = L10nKey(rawValue: "shell.docked.area_min_distance")
        public static let areaMaxDistance = L10nKey(rawValue: "shell.docked.area_max_distance")
        public static let areaSortBy = L10nKey(rawValue: "shell.docked.area_sort_by")
        public static let areaSortDistance = L10nKey(rawValue: "shell.docked.area_sort_distance")
        public static let areaSortName = L10nKey(rawValue: "shell.docked.area_sort_name")
        public static let areaSortPrice = L10nKey(rawValue: "shell.docked.area_sort_price")
        public static let areaSortOwner = L10nKey(rawValue: "shell.docked.area_sort_owner")
        public static let areaRowActions = L10nKey(rawValue: "shell.docked.area_row_actions")
        public static let areaBuyAction = L10nKey(rawValue: "shell.docked.area_buy_action")
        public static let allKeys: [L10nKey] = [acceptAttachment, accessMode, actions, activePreset, agent, areaFilter, areaFilterFooter, areaFilterPlaceholder, areaSearch, avatar, avatarPickFooter, avatarPosition, back, blacklistPermanently, buyObjectUnavailable, cameraPresets, capabilities, captureLightingContext, captureSnapshot, captureSnapshotEllipsis, category, chatMode, compiledMetalMaterials, connected, connection, consoleError, consoleInput, contents, coordX, coordY, coordZ, coordinates, copyAndWearUnavailable, copyItemUnavailable, copyToInventoryUnavailable, couldNotTakeCopyName, couldNotTakeName, creator, currentLocationHeader, currentParcelContext, currentRegion, customCameraPresets, decline, deleteInWorldObjectConfirm, deleteInWorldObjectTitle, deleteObject, derenderSession, description, destinationSlurlA11y, deviceOnly, directorTimeline, directorTracks, disconnected, dockedLayoutExperimentalTakesEffect, editorAvailability, eepEnvironmentStudio, enterConsoleCommand, environmentAndSnapshotTools, filamentPin, filter, filterAll, filterAnimesh, filterAvatars, filterNearbyObjectsA11y, filterObjects, forSale, forSaleOnly, forward, grab, grabObjectA11y, grabbedName, grabbedObject, gridConsoleTitle, group, groupChatLivesInThe, groupNotice, groupNotices, groupNoticesCount, home, inWorldObject, inspect, inspectAndBuy, kind, landmarksCount, layoutAppliesWhenZenIs, liveControls, loadedNearbyObjects, local, localId, localRegion, localRegionFailed, localRegionHostingDevice, localRegionHostingLan, localRegionStarting, localRegionStopped, localSkyPreview, mapMode, matchesCount, materialEditorTitle, materialEditorUnavailable, materialPipeline, moreLegacy, nearbyAvatars, nearbyObjects, nearbyObjectsCount, nearbyObjectsFooter, no, noGroupNotices, noGroupNoticesYet, noLandmarksLoaded, noMatchingObjects, noNearbyObjects, noNearbyObjectsLoaded, noNearbyObjectsRefresh, noObjectsMatchFilter, noViewerAlerts, noViewerNotices, notConnected, noticesTitle, objectActionsFooter, objectDetails, objectKindSingle, objectUuid, objectWithId, onDeviceLocalRegion, onDeviceLocalRegionFooter, openEepEnvironmentStudio, output, overrideScope, owner, ownerWithName, panels, parcelAdminReadOnly, parcelAdministration, parcelDetails, parcelProperties, parcelPropertiesDetail, parcelTitle, payLindenEllipsis, payLindenPendingUuid, photoToolsAvailability, photoToolsDofAperture, photoToolsDofFocusDistance, photoToolsDofFocusLock, photoToolsDofFocusUnlock, photoToolsDofFooter, photoToolsDofLiveFocus, photoToolsDofModeAuto, photoToolsDofModeLocked, photoToolsDofModeManual, photoToolsDofThermalNotice, photoToolsDofTitle, photoToolsExposure, photoToolsFreezeFrameSummary, photoToolsFreezeFrameTitle, photoToolsGradingFooter, photoToolsGradingReset, photoToolsGradingSection, photoToolsOpticsFooter, photoToolsOpticsReset, photoToolsOpticsSection, photoToolsPendingFooter, photoToolsStudioLightColorTemp, photoToolsStudioLightEnable, photoToolsStudioLightFooter, photoToolsStudioLightIntensity, photoToolsStudioLightLocal, photoToolsStudioLightSection, photoToolsStudioLightSummary, photoToolsSunFooter, photoToolsSunRevert, photoToolsSunSection, photoToolsTitle, photoToolsToneMapper, photoToolsUnavailable, posePipeline, poserJointChest, poserCustomPresetNamePlaceholder, poserCustomPresetSaved, poserCustomPresetsSection, poserDeleteCustomPreset, poserExportAnimButton, poserExportAnimSuccess, poserFaceCaptureActiveShapes, poserFaceCaptureApplied, poserFaceCaptureButton, poserFaceCaptureFreeze, poserFaceCaptureIncludeHead, poserFaceCaptureLiveStatus, poserFaceCaptureMirrorCamera, poserFaceCapturePermissionDenied, poserFaceCapturePhotoFallbackHint, poserFaceCapturePickPhoto, poserFaceCaptureResume, poserFaceCaptureSmoothing, poserFaceCaptureTitle, poserMirrorSymmetryToggle, poserOffsetX, poserOffsetY, poserOffsetZ, poserPositionSection, poserRedo, poserSaveCustomPresetButton, poserStudioToolsSection, poserTabFace, poserTabHands, poserTabHeadSpine, poserTabLeftArm, poserTabLegs, poserTabRightArm, poserUndo, poserJointFootLeft, poserJointFootRight, poserJointHead, poserJointHipLeft, poserJointHipRight, poserJointPelvis, poserJointSection, poserJointShoulderLeft, poserJointShoulderRight, poserLivePoseActive, poserLivePublishBadge, poserLivePublishSection, poserLocalPreviewBadge, poserLocalPreviewFooter, poserLoopToggle, poserPitch, poserPoseNameLabel, poserPoseNamePlaceholder, poserPresetHeroic, poserPresetNeutral, poserPresetPortrait, poserPresetRelaxed, poserPresetWave, poserPresets, poserPriorityLabel, poserPublishConfirmButton, poserPublishConfirmTitle, poserPublishConfirmWarning, poserPublishDismissBlocked, poserPublishEmptyError, poserPublishFooter, poserPublishLiveButton, poserPublishSuccess, poserQuotingFee, poserResetAll, poserResetAllDone, poserResetJoint, poserRoll, poserRotationSection, poserStopLivePose, poserStoppedLivePose, poserTitle, poserUnavailableFooter, poserUploadingPose, poserYaw, profileTitle, profileUnavailableDetail, profileUnavailableTitle, purchasePreview, quickActions, recentHistoryCount, refresh, refreshLandmarks, refreshLandmarksA11y, refreshNearbyObjects, refreshNearbyObjectsA11y, region, regionHandle, regionOrSlurl, release, releaseObjectA11y, releasedObject, removeItemUnavailable, removeTaskItemConfirm, removeTaskItemTitle, renderBackend, replacesTheSessionWindowS, residentProfile, run, runCommandPrompt, sale, saleTypeCopy, selectResidentProfileHint, selfAvatarOnly, session, sessionTelemetry, shareOnLan, skinningDistance, snapshotQuickLookSubtitle, snapshotQuickLookTitle, stopAllAnimations, stoppedAllAnimations, takeObject, takeObjectCopy, taskInventoryUnavailable, teleport, teleportBackHistoryA11y, teleportForwardHistoryA11y, teleportHomeA11y, teleportHomeRequiresSession, teleportProgress, teleportProgressFooter, teleportStatus, teleportToDestinationA11y, teleportToLandmarkA11y, teleportToNameA11y, teleportToRegionHeader, teleportingHome, teleportingTo, teleportingToCoords, teleportingToHome, tileCapableGrid, tookCopyName, tookName, touch, touchObjectA11y, touchedName, touchedObject, unavailable, unknown, unknownRegion, vectorGrid, viewerNotices, viewerNoticesCount, voiceChannel, voiceModerator, yes, yourBalance, areaPermissions, areaPermCopy, areaPermModify, areaPermTransfer, areaMinPrice, areaMaxPrice, areaMinDistance, areaMaxDistance, areaSortBy, areaSortDistance, areaSortName, areaSortPrice, areaSortOwner, areaRowActions, areaBuyAction]
    }

    public enum Gamepad {
        public static let actionShortCrouchFlyDown = L10nKey(rawValue: "settings_controller_action_short_crouch_fly_down")
        public static let actionShortFocusChat = L10nKey(rawValue: "settings_controller_action_short_focus_chat")
        public static let actionShortInteractReticle = L10nKey(rawValue: "settings_controller_action_short_interact_reticle")
        public static let actionShortJumpFlyUp = L10nKey(rawValue: "settings_controller_action_short_jump_fly_up")
        public static let actionShortMoveBackward = L10nKey(rawValue: "settings_controller_action_short_move_backward")
        public static let actionShortMoveForward = L10nKey(rawValue: "settings_controller_action_short_move_forward")
        public static let actionShortOpenQuickMenu = L10nKey(rawValue: "settings_controller_action_short_open_quick_menu")
        public static let actionShortOrbitDown = L10nKey(rawValue: "settings_controller_action_short_orbit_down")
        public static let actionShortOrbitLeft = L10nKey(rawValue: "settings_controller_action_short_orbit_left")
        public static let actionShortOrbitRight = L10nKey(rawValue: "settings_controller_action_short_orbit_right")
        public static let actionShortOrbitUp = L10nKey(rawValue: "settings_controller_action_short_orbit_up")
        public static let actionShortPrimaryFire = L10nKey(rawValue: "settings_controller_action_short_primary_fire")
        public static let actionShortReleaseControls = L10nKey(rawValue: "settings_controller_action_short_release_controls")
        public static let actionShortResetCamera = L10nKey(rawValue: "settings_controller_action_short_reset_camera")
        public static let actionShortSitOnGround = L10nKey(rawValue: "settings_controller_action_short_sit_on_ground")
        public static let actionShortSitOrStand = L10nKey(rawValue: "settings_controller_action_short_sit_or_stand")
        public static let actionShortStrafeLeft = L10nKey(rawValue: "settings_controller_action_short_strafe_left")
        public static let actionShortStrafeRight = L10nKey(rawValue: "settings_controller_action_short_strafe_right")
        public static let actionShortToggleFly = L10nKey(rawValue: "settings_controller_action_short_toggle_fly")
        public static let actionShortToggleMasterMute = L10nKey(rawValue: "settings_controller_action_short_toggle_master_mute")
        public static let actionShortToggleMouselook = L10nKey(rawValue: "settings_controller_action_short_toggle_mouselook")
        public static let actionShortToggleRun = L10nKey(rawValue: "settings_controller_action_short_toggle_run")
        public static let actionShortToggleVoiceMute = L10nKey(rawValue: "settings_controller_action_short_toggle_voice_mute")
        public static let actionShortToggleZenHud = L10nKey(rawValue: "settings_controller_action_short_toggle_zen_hud")
        public static let actionShortTurnLeft = L10nKey(rawValue: "settings_controller_action_short_turn_left")
        public static let actionShortTurnRight = L10nKey(rawValue: "settings_controller_action_short_turn_right")
        public static let actionShortZoomIn = L10nKey(rawValue: "settings_controller_action_short_zoom_in")
        public static let actionShortZoomOut = L10nKey(rawValue: "settings_controller_action_short_zoom_out")
        public static let buttonA = L10nKey(rawValue: "settings_controller_button_a")
        public static let buttonASlHint = L10nKey(rawValue: "settings_controller_button_a_sl_hint")
        public static let buttonB = L10nKey(rawValue: "settings_controller_button_b")
        public static let buttonBSlHint = L10nKey(rawValue: "settings_controller_button_b_sl_hint")
        public static let buttonDpadDown = L10nKey(rawValue: "settings_controller_button_dpad_down")
        public static let buttonDpadDownSlHint = L10nKey(rawValue: "settings_controller_button_dpad_down_sl_hint")
        public static let buttonDpadLeft = L10nKey(rawValue: "settings_controller_button_dpad_left")
        public static let buttonDpadLeftSlHint = L10nKey(rawValue: "settings_controller_button_dpad_left_sl_hint")
        public static let buttonDpadRight = L10nKey(rawValue: "settings_controller_button_dpad_right")
        public static let buttonDpadRightSlHint = L10nKey(rawValue: "settings_controller_button_dpad_right_sl_hint")
        public static let buttonDpadUp = L10nKey(rawValue: "settings_controller_button_dpad_up")
        public static let buttonDpadUpSlHint = L10nKey(rawValue: "settings_controller_button_dpad_up_sl_hint")
        public static let buttonL1 = L10nKey(rawValue: "settings_controller_button_l1")
        public static let buttonL1SlHint = L10nKey(rawValue: "settings_controller_button_l1_sl_hint")
        public static let buttonL2 = L10nKey(rawValue: "settings_controller_button_l2")
        public static let buttonL2SlHint = L10nKey(rawValue: "settings_controller_button_l2_sl_hint")
        public static let buttonR1 = L10nKey(rawValue: "settings_controller_button_r1")
        public static let buttonR1SlHint = L10nKey(rawValue: "settings_controller_button_r1_sl_hint")
        public static let buttonR2 = L10nKey(rawValue: "settings_controller_button_r2")
        public static let buttonR2SlHint = L10nKey(rawValue: "settings_controller_button_r2_sl_hint")
        public static let buttonSelect = L10nKey(rawValue: "settings_controller_button_select")
        public static let buttonSelectSlHint = L10nKey(rawValue: "settings_controller_button_select_sl_hint")
        public static let buttonStart = L10nKey(rawValue: "settings_controller_button_start")
        public static let buttonStartSlHint = L10nKey(rawValue: "settings_controller_button_start_sl_hint")
        public static let buttonThumbl = L10nKey(rawValue: "settings_controller_button_thumbl")
        public static let buttonThumblSlHint = L10nKey(rawValue: "settings_controller_button_thumbl_sl_hint")
        public static let buttonThumbr = L10nKey(rawValue: "settings_controller_button_thumbr")
        public static let buttonThumbrSlHint = L10nKey(rawValue: "settings_controller_button_thumbr_sl_hint")
        public static let buttonX = L10nKey(rawValue: "settings_controller_button_x")
        public static let buttonXSlHint = L10nKey(rawValue: "settings_controller_button_x_sl_hint")
        public static let buttonY = L10nKey(rawValue: "settings_controller_button_y")
        public static let buttonYSlHint = L10nKey(rawValue: "settings_controller_button_y_sl_hint")
        public static let clearPad = L10nKey(rawValue: "shell.gamepad.clear_pad")
        public static let controllerDiagram = L10nKey(rawValue: "shell.gamepad.controller_diagram")
        public static let controllerPreset = L10nKey(rawValue: "shell.gamepad.controller_preset")
        public static let leftStickHorizontalAxis = L10nKey(rawValue: "shell.gamepad.left_stick_horizontal_axis")
        public static let leftStickMoveStrafe = L10nKey(rawValue: "settings_controller_left_stick_move_strafe")
        public static let leftStickMoveTurn = L10nKey(rawValue: "settings_controller_left_stick_move_turn")
        public static let liveCapturePressAPad = L10nKey(rawValue: "shell.gamepad.live_capture_press_a_pad")
        public static let liveController = L10nKey(rawValue: "shell.gamepad.live_controller")
        public static let mappingCurrentlyOwner = L10nKey(rawValue: "settings_controller_mapping_currently_owner")
        public static let mappingStatePressed = L10nKey(rawValue: "settings_controller_mapping_state_pressed")
        public static let mappingStatePulled = L10nKey(rawValue: "settings_controller_mapping_state_pulled")
        public static let restore = L10nKey(rawValue: "shell.gamepad.restore")
        public static let restoreSlStandard = L10nKey(rawValue: "shell.gamepad.restore_sl_standard")
        public static let rightStickCameraRotate = L10nKey(rawValue: "settings_controller_right_stick_camera_rotate")
        public static let rightStickCameraRotateInverted = L10nKey(rawValue: "settings_controller_right_stick_camera_rotate_inverted")
        public static let stickCentered = L10nKey(rawValue: "settings_controller_stick_centered")
        public static let stickDeflectionDown = L10nKey(rawValue: "settings_controller_stick_deflection_down")
        public static let stickDeflectionLeft = L10nKey(rawValue: "settings_controller_stick_deflection_left")
        public static let stickDeflectionRight = L10nKey(rawValue: "settings_controller_stick_deflection_right")
        public static let stickDeflectionUp = L10nKey(rawValue: "settings_controller_stick_deflection_up")
        public static let theDiagramEditsTheSame = L10nKey(rawValue: "shell.gamepad.the_diagram_edits_the_same")
        public static let thisReplacesTheCurrentController = L10nKey(rawValue: "shell.gamepad.this_replaces_the_current_controller")
        public static let unbind = L10nKey(rawValue: "shell.gamepad.unbind")
        public static let unbound = L10nKey(rawValue: "shell.gamepad.unbound")
        public static let allKeys: [L10nKey] = [actionShortCrouchFlyDown, actionShortFocusChat, actionShortInteractReticle, actionShortJumpFlyUp, actionShortMoveBackward, actionShortMoveForward, actionShortOpenQuickMenu, actionShortOrbitDown, actionShortOrbitLeft, actionShortOrbitRight, actionShortOrbitUp, actionShortPrimaryFire, actionShortReleaseControls, actionShortResetCamera, actionShortSitOnGround, actionShortSitOrStand, actionShortStrafeLeft, actionShortStrafeRight, actionShortToggleFly, actionShortToggleMasterMute, actionShortToggleMouselook, actionShortToggleRun, actionShortToggleVoiceMute, actionShortToggleZenHud, actionShortTurnLeft, actionShortTurnRight, actionShortZoomIn, actionShortZoomOut, leftStickMoveStrafe, leftStickMoveTurn, mappingCurrentlyOwner, rightStickCameraRotate, rightStickCameraRotateInverted, mappingStatePressed, mappingStatePulled, stickCentered, stickDeflectionDown, stickDeflectionLeft, stickDeflectionRight, stickDeflectionUp, buttonA, buttonASlHint, buttonB, buttonBSlHint, buttonDpadDown, buttonDpadDownSlHint, buttonDpadLeft, buttonDpadLeftSlHint, buttonDpadRight, buttonDpadRightSlHint, buttonDpadUp, buttonDpadUpSlHint, buttonL1, buttonL1SlHint, buttonL2, buttonL2SlHint, buttonR1, buttonR1SlHint, buttonR2, buttonR2SlHint, buttonSelect, buttonSelectSlHint, buttonStart, buttonStartSlHint, buttonThumbl, buttonThumblSlHint, buttonThumbr, buttonThumbrSlHint, buttonX, buttonXSlHint, buttonY, buttonYSlHint, clearPad, controllerDiagram, controllerPreset, leftStickHorizontalAxis, liveCapturePressAPad, liveController, restore, restoreSlStandard, theDiagramEditsTheSame, thisReplacesTheCurrentController, unbind, unbound]
    }

    public enum Gestures {
        public static let activeOnlyFilter = L10nKey(rawValue: "shell.gestures.active_only_filter")
        public static let createCapabilityMissing = L10nKey(rawValue: "shell.gestures.create_capability_missing")
        public static let editGesture = L10nKey(rawValue: "shell.gestures.edit_gesture")
        public static let editGestureA11y = L10nKey(rawValue: "shell.gestures.edit_gesture_a11y")
        public static let editorActiveToggle = L10nKey(rawValue: "shell.gestures.editor_active_toggle")
        public static let editorAddStep = L10nKey(rawValue: "shell.gestures.editor_add_step")
        public static let editorAnimationStop = L10nKey(rawValue: "shell.gestures.editor_animation_stop")
        public static let editorAssetIdLabel = L10nKey(rawValue: "shell.gestures.editor_asset_id_label")
        public static let editorAssetNameLabel = L10nKey(rawValue: "shell.gestures.editor_asset_name_label")
        public static let editorChatMessageLabel = L10nKey(rawValue: "shell.gestures.editor_chat_message_label")
        public static let editorDeleteStep = L10nKey(rawValue: "shell.gestures.editor_delete_step")
        public static let editorDescriptionLabel = L10nKey(rawValue: "shell.gestures.editor_description_label")
        public static let editorDetailsSection = L10nKey(rawValue: "shell.gestures.editor_details_section")
        public static let editorLoadingAsset = L10nKey(rawValue: "shell.gestures.editor_loading_asset")
        public static let editorMoveDown = L10nKey(rawValue: "shell.gestures.editor_move_down")
        public static let editorMoveUp = L10nKey(rawValue: "shell.gestures.editor_move_up")
        public static let editorNoSteps = L10nKey(rawValue: "shell.gestures.editor_no_steps")
        public static let editorPreview = L10nKey(rawValue: "shell.gestures.editor_preview")
        public static let editorReadOnlyNotice = L10nKey(rawValue: "shell.gestures.editor_read_only_notice")
        public static let editorReplaceWithLabel = L10nKey(rawValue: "shell.gestures.editor_replace_with_label")
        public static let editorSave = L10nKey(rawValue: "shell.gestures.editor_save")
        public static let editorShortcutClear = L10nKey(rawValue: "shell.gestures.editor_shortcut_clear")
        public static let editorShortcutConflictWarning = L10nKey(rawValue: "shell.gestures.editor_shortcut_conflict_warning")
        public static let editorShortcutKeyLabel = L10nKey(rawValue: "shell.gestures.editor_shortcut_key_label")
        public static let editorShortcutLabel = L10nKey(rawValue: "shell.gestures.editor_shortcut_label")
        public static let editorShortcutModifierLabel = L10nKey(rawValue: "shell.gestures.editor_shortcut_modifier_label")
        public static let editorShortcutNone = L10nKey(rawValue: "shell.gestures.editor_shortcut_none")
        public static let editorShortcutReservedWarning = L10nKey(rawValue: "shell.gestures.editor_shortcut_reserved_warning")
        public static let editorStepAnimation = L10nKey(rawValue: "shell.gestures.editor_step_animation")
        public static let editorStepChat = L10nKey(rawValue: "shell.gestures.editor_step_chat")
        public static let editorStepSound = L10nKey(rawValue: "shell.gestures.editor_step_sound")
        public static let editorStepWait = L10nKey(rawValue: "shell.gestures.editor_step_wait")
        public static let editorStepsSection = L10nKey(rawValue: "shell.gestures.editor_steps_section")
        public static let editorTriggerLabel = L10nKey(rawValue: "shell.gestures.editor_trigger_label")
        public static let editorWaitForAnimations = L10nKey(rawValue: "shell.gestures.editor_wait_for_animations")
        public static let editorWaitForTime = L10nKey(rawValue: "shell.gestures.editor_wait_for_time")
        public static let editorWaitSecondsLabel = L10nKey(rawValue: "shell.gestures.editor_wait_seconds_label")
        public static let gesturePlayNeedsTheAsset = L10nKey(rawValue: "shell.gestures.gesture_play_needs_the_asset")
        public static let newGesture = L10nKey(rawValue: "shell.gestures.new_gesture")
        public static let noGesturesInTheLoaded = L10nKey(rawValue: "shell.gestures.no_gestures_in_the_loaded")
        public static let noMatchingGestures = L10nKey(rawValue: "shell.gestures.no_matching_gestures")
        public static let saveCapabilityMissing = L10nKey(rawValue: "shell.gestures.save_capability_missing")
        public static let searchPrompt = L10nKey(rawValue: "shell.gestures.search_prompt")
        public static let toggleActiveA11y = L10nKey(rawValue: "shell.gestures.toggle_active_a11y")
        public static let allKeys: [L10nKey] = [
            activeOnlyFilter, createCapabilityMissing, editGesture, editGestureA11y,
            editorActiveToggle, editorAddStep, editorAnimationStop, editorAssetIdLabel,
            editorAssetNameLabel, editorChatMessageLabel, editorDeleteStep,
            editorDescriptionLabel, editorDetailsSection, editorLoadingAsset,
            editorMoveDown, editorMoveUp, editorNoSteps, editorPreview,
            editorReadOnlyNotice, editorReplaceWithLabel, editorSave,
            editorShortcutClear, editorShortcutConflictWarning,
            editorShortcutKeyLabel, editorShortcutLabel,
            editorShortcutModifierLabel, editorShortcutNone,
            editorShortcutReservedWarning, editorStepAnimation, editorStepChat,
            editorStepSound, editorStepWait, editorStepsSection,
            editorTriggerLabel, editorWaitForAnimations, editorWaitForTime,
            editorWaitSecondsLabel, gesturePlayNeedsTheAsset, newGesture,
            noGesturesInTheLoaded, noMatchingGestures, saveCapabilityMissing,
            searchPrompt, toggleActiveA11y,
        ]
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
        public static let floatingObjectText = L10nKey(rawValue: "shell.graphics.floating_object_text")
        public static let floatingObjectTextSummary = L10nKey(rawValue: "shell.graphics.floating_object_text_summary")
        public static let friendColorAmber = L10nKey(rawValue: "shell.graphics.friend_color_amber")
        public static let friendColorCyan = L10nKey(rawValue: "shell.graphics.friend_color_cyan")
        public static let friendColorGreen = L10nKey(rawValue: "shell.graphics.friend_color_green")
        public static let friendColorPink = L10nKey(rawValue: "shell.graphics.friend_color_pink")
        public static let friendColorViolet = L10nKey(rawValue: "shell.graphics.friend_color_violet")
        public static let friendHighlightColor = L10nKey(rawValue: "shell.graphics.friend_highlight_color")
        public static let general = L10nKey(rawValue: "shell.graphics.general")
        public static let godRayIntensity = L10nKey(rawValue: "shell.graphics.god_ray_intensity")
        public static let hapticFeedback = L10nKey(rawValue: "shell.graphics.haptic_feedback")
        public static let maxLabelDistance = L10nKey(rawValue: "shell.graphics.max_label_distance")
        public static let maxLabelDistanceSummary = L10nKey(rawValue: "shell.graphics.max_label_distance_summary")
        public static let maxRenderedObjects = L10nKey(rawValue: "shell.graphics.max_rendered_objects")
        public static let meshAvatars = L10nKey(rawValue: "shell.graphics.mesh_avatars")
        public static let nameTagModeNearby = L10nKey(rawValue: "shell.graphics.name_tag_mode_nearby")
        public static let nameTagModeOff = L10nKey(rawValue: "shell.graphics.name_tag_mode_off")
        public static let nameTagModeOn = L10nKey(rawValue: "shell.graphics.name_tag_mode_on")
        public static let nameTagVisibility = L10nKey(rawValue: "shell.graphics.name_tag_visibility")
        public static let nameTagsAndFloatingText = L10nKey(rawValue: "shell.graphics.name_tags_and_floating_text")
        public static let nameTagsFooter = L10nKey(rawValue: "settings.graphics.nametags.footer")
        public static let nameTagsFriendColor = L10nKey(rawValue: "settings.graphics.nametags.friend_color")
        public static let nameTagsFriendColorCyan = L10nKey(rawValue: "settings.graphics.nametags.friend_color.cyan")
        public static let nameTagsFriendColorGold = L10nKey(rawValue: "settings.graphics.nametags.friend_color.gold")
        public static let nameTagsFriendColorGreen = L10nKey(rawValue: "settings.graphics.nametags.friend_color.green")
        public static let nameTagsFriendColorLavender = L10nKey(rawValue: "settings.graphics.nametags.friend_color.lavender")
        public static let nameTagsMaxDistance = L10nKey(rawValue: "settings.graphics.nametags.max_distance")
        public static let nameTagsMode = L10nKey(rawValue: "settings.graphics.nametags.mode")
        public static let nameTagsModeAll = L10nKey(rawValue: "settings.graphics.nametags.mode.all")
        public static let nameTagsModeOff = L10nKey(rawValue: "settings.graphics.nametags.mode.off")
        public static let nameTagsModeOthers = L10nKey(rawValue: "settings.graphics.nametags.mode.others")
        public static let nameTagsSection = L10nKey(rawValue: "settings.graphics.nametags.section")
        public static let nameTagsShowDistance = L10nKey(rawValue: "settings.graphics.nametags.show_distance")
        public static let nameTagsShowHoverText = L10nKey(rawValue: "settings.graphics.nametags.show_hover_text")
        public static let nameTagsShowUsername = L10nKey(rawValue: "settings.graphics.nametags.show_username")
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
        public static let showDistance = L10nKey(rawValue: "shell.graphics.show_distance")
        public static let showDistanceSummary = L10nKey(rawValue: "shell.graphics.show_distance_summary")
        public static let showUsername = L10nKey(rawValue: "shell.graphics.show_username")
        public static let showUsernameSummary = L10nKey(rawValue: "shell.graphics.show_username_summary")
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
        public static let thermalAaSummary = L10nKey(rawValue: "shell.graphics.thermal_aa_summary")
        public static let thermalBackendLimit = L10nKey(rawValue: "shell.graphics.thermal_backend_limit")
        public static let thermalBadgeLimit = L10nKey(rawValue: "shell.graphics.thermal_badge_limit")
        public static let thermalBloomStrengthSummary = L10nKey(rawValue: "shell.graphics.thermal_bloom_strength_summary")
        public static let thermalDynamicResSummary = L10nKey(rawValue: "shell.graphics.thermal_dynamic_res_summary")
        public static let thermalGlowSummary = L10nKey(rawValue: "shell.graphics.thermal_glow_summary")
        public static let thermalGodRaysSummary = L10nKey(rawValue: "shell.graphics.thermal_god_rays_summary")
        public static let thermalOffscreenDisabled = L10nKey(rawValue: "shell.graphics.thermal_offscreen_disabled")
        public static let thermalPhototoolsPostfxNotice = L10nKey(rawValue: "shell.graphics.thermal_phototools_postfx_notice")
        public static let thermalPhototoolsQualityNote = L10nKey(rawValue: "shell.graphics.thermal_phototools_quality_note")
        public static let thermalPredictivePreloadSummary = L10nKey(rawValue: "shell.graphics.thermal_predictive_preload_summary")
        public static let thermalShadowProjectorsSummary = L10nKey(rawValue: "shell.graphics.thermal_shadow_projectors_summary")
        public static let thermalSkyAuroraSummary = L10nKey(rawValue: "shell.graphics.thermal_sky_aurora_summary")
        public static let thermalSsaoSummary = L10nKey(rawValue: "shell.graphics.thermal_ssao_summary")
        public static let thermalSsrSummary = L10nKey(rawValue: "shell.graphics.thermal_ssr_summary")
        public static let backendSunMoonSummaryFilament = L10nKey(rawValue: "shell.graphics.backend_sun_moon_summary_filament")
        public static let backendProjectorsSummaryFilament = L10nKey(rawValue: "shell.graphics.backend_projectors_summary_filament")
        public static let allKeys: [L10nKey] = [adaptiveDisabledDetail, adaptiveEnabledDetail, adaptiveQuality, adaptiveQualityDeltafps, animatedNorthernLightsCurtainsAcross, atmosphericFogDensity, auroraAtmosphereShaders, batterySaverCapsTheFrame, bloomGlowStrength, capsSimultaneousVisibleObjectsClosest, crepuscularRadialLightShaftsAround, dynamicResolutionScaling, floatingObjectText, floatingObjectTextSummary, friendColorAmber, friendColorCyan, friendColorGreen, friendColorPink, friendColorViolet, friendHighlightColor, general, godRayIntensity, hapticFeedback, maxLabelDistance, maxLabelDistanceSummary, maxRenderedObjects, meshAvatars, nameTagModeNearby, nameTagModeOff, nameTagModeOn, nameTagVisibility, nameTagsAndFloatingText, nameTagsFooter, nameTagsFriendColor, nameTagsFriendColorCyan, nameTagsFriendColorGold, nameTagsFriendColorGreen, nameTagsFriendColorLavender, nameTagsMaxDistance, nameTagsMode, nameTagsModeAll, nameTagsModeOff, nameTagsModeOthers, nameTagsSection, nameTagsShowDistance, nameTagsShowHoverText, nameTagsShowUsername, nightTwilightSkyAurora, objectMeshDetailLodFactor, performanceVsQuality, powerEfficiencyAdaptiveVSync, predictiveTexturePreloading, presetNameEGClubbing, progressiveAvatarLoadIn, qualityAndSpeedLowTo, resetGraphicsToRecommendedMid, saveCustomGraphicsProfilesE, savedGraphicsPresets, scalesHeightAwareAtmosphericHaze, showDistance, showDistanceSummary, showUsername, showUsernameSummary, skyAuroraIntensity, storeYourCurrentDrawDistance, streamsYourAvatarNearbyResidents, sunMoonGodRays, switchBetweenFullMetalFilament, v3dRenderEngine, v3dRenderEngine2, vSyncFramePacing, vSyncMode, visibilityHorizonForPrimsMeshes, thermalAaSummary, thermalBackendLimit, thermalBadgeLimit, thermalBloomStrengthSummary, thermalDynamicResSummary, thermalGlowSummary, thermalGodRaysSummary, thermalOffscreenDisabled, thermalPhototoolsPostfxNotice, thermalPhototoolsQualityNote, thermalPredictivePreloadSummary, thermalShadowProjectorsSummary, thermalSkyAuroraSummary, thermalSsaoSummary, thermalSsrSummary, backendSunMoonSummaryFilament, backendProjectorsSummaryFilament]
    }

    public enum GridSplash {
        public static let checking = L10nKey(rawValue: "shell_grid_splash_checking")
        public static let errorInfoHttp = L10nKey(rawValue: "shell_grid_splash_error_info_http")
        public static let errorInfoUnreachable = L10nKey(rawValue: "shell_grid_splash_error_info_unreachable")
        public static let errorStatusHttp = L10nKey(rawValue: "shell_grid_splash_error_status_http")
        public static let errorStatusUnreachable = L10nKey(rawValue: "shell_grid_splash_error_status_unreachable")
        public static let statusCustomLocal = L10nKey(rawValue: "shell_grid_splash_status_custom_local")
        public static let statusOpensimReachable = L10nKey(rawValue: "shell_grid_splash_status_opensim_reachable")
        public static let statusReceived = L10nKey(rawValue: "shell_grid_splash_status_received")
        public static let unavailable = L10nKey(rawValue: "shell_grid_splash_unavailable")
        public static let allKeys: [L10nKey] = [checking, errorInfoHttp, errorInfoUnreachable, errorStatusHttp, errorStatusUnreachable, statusCustomLocal, statusOpensimReachable, statusReceived, unavailable]
    }

    public enum Groups {
        public static let activateTag = L10nKey(rawValue: "shell.groups.activate_tag")
        public static let activateTagA11y = L10nKey(rawValue: "shell.groups.activate_tag_a11y")
        public static let activeBadge = L10nKey(rawValue: "shell.groups.active_badge")
        public static let activeTag = L10nKey(rawValue: "shell.groups.active_tag")
        public static let activeTagA11y = L10nKey(rawValue: "shell.groups.active_tag_a11y")
        public static let addEventIcs = L10nKey(rawValue: "shell.groups.add_event_ics")
        public static let attachInventoryItem = L10nKey(rawValue: "shell.groups.attach_inventory_item")
        public static let attachInventoryItemHint = L10nKey(rawValue: "shell.groups.attach_inventory_item_hint")
        public static let attachmentLabel = L10nKey(rawValue: "shell.groups.attachment_label")
        public static let attachmentNone = L10nKey(rawValue: "shell.groups.attachment_none")
        public static let cancelComposeNoticeA11y = L10nKey(rawValue: "shell.groups.cancel_compose_notice_a11y")
        public static let chooseAttachment = L10nKey(rawValue: "shell.groups.choose_attachment")
        public static let clearAttachment = L10nKey(rawValue: "shell.groups.clear_attachment")
        public static let clearAttachmentHint = L10nKey(rawValue: "shell.groups.clear_attachment_hint")
        public static let closeChat = L10nKey(rawValue: "shell.groups.close_chat")
        public static let closeChatA11y = L10nKey(rawValue: "shell.groups.close_chat_a11y")
        public static let composeNotice = L10nKey(rawValue: "shell.groups.compose_notice")
        public static let composeNoticeA11y = L10nKey(rawValue: "shell.groups.compose_notice_a11y")
        public static let composeNoticeA11yHint = L10nKey(rawValue: "shell.groups.compose_notice_a11y_hint")
        public static let confirmPayFee = L10nKey(rawValue: "shell.groups.confirm_pay_fee")
        public static let declined = L10nKey(rawValue: "shell.groups.declined")
        public static let exportIcs = L10nKey(rawValue: "shell.groups.export_ics")
        public static let groupActions = L10nKey(rawValue: "shell.groups.group_actions")
        public static let groupActionsA11y = L10nKey(rawValue: "shell.groups.group_actions_a11y")
        public static let groupChatInvitation = L10nKey(rawValue: "shell.groups.group_chat_invitation")
        public static let groupSessionJoinedMessagesSent = L10nKey(rawValue: "shell.groups.group_session_joined_messages_sent")
        public static let join = L10nKey(rawValue: "shell.groups.join")
        public static let leave = L10nKey(rawValue: "shell.groups.leave")
        public static let leaveGroup = L10nKey(rawValue: "shell.groups.leave_group")
        public static let leaveGroupA11y = L10nKey(rawValue: "shell.groups.leave_group_a11y")
        public static let live = L10nKey(rawValue: "shell.groups.live")
        public static let loadInventoryAttachmentHint = L10nKey(rawValue: "shell.groups.load_inventory_attachment_hint")
        public static let loadingNoticeDetail = L10nKey(rawValue: "shell.groups.loading_notice_detail")
        public static let loadingNotices = L10nKey(rawValue: "shell.groups.loading_notices")
        public static let newNotice = L10nKey(rawValue: "shell.groups.new_notice")
        public static let noGroupsYetJoinA = L10nKey(rawValue: "shell.groups.no_groups_yet_join_a")
        public static let noTransferableItems = L10nKey(rawValue: "shell.groups.no_transferable_items")
        public static let noticeAttachment = L10nKey(rawValue: "shell.groups.notice_attachment")
        public static let noticeAttachmentPickerEmptyFolder = L10nKey(rawValue: "shell.groups.notice_attachment_picker_empty_folder")
        public static let noticeAttachmentPickerEmptySearch = L10nKey(rawValue: "shell.groups.notice_attachment_picker_empty_search")
        public static let noticeAttachmentPickerTitle = L10nKey(rawValue: "shell.groups.notice_attachment_picker_title")
        public static let noticeAttachmentSection = L10nKey(rawValue: "shell.groups.notice_attachment_section")
        public static let noticeComposerTitle = L10nKey(rawValue: "shell.groups.notice_composer_title")
        public static let noticeGroupPicker = L10nKey(rawValue: "shell.groups.notice_group_picker")
        public static let noticeMessage = L10nKey(rawValue: "shell.groups.notice_message")
        public static let noticeMessageLabel = L10nKey(rawValue: "shell.groups.notice_message_label")
        public static let noticeMessagePlaceholder = L10nKey(rawValue: "shell.groups.notice_message_placeholder")
        public static let noticeSentStatus = L10nKey(rawValue: "shell.groups.notice_sent_status")
        public static let noticeSubject = L10nKey(rawValue: "shell.groups.notice_subject")
        public static let noticeSubjectLabel = L10nKey(rawValue: "shell.groups.notice_subject_label")
        public static let noticeSubjectPlaceholder = L10nKey(rawValue: "shell.groups.notice_subject_placeholder")
        public static let noticeUnauthorizedError = L10nKey(rawValue: "shell.groups.notice_unauthorized_error")
        public static let noticeUnsupportedError = L10nKey(rawValue: "shell.groups.notice_unsupported_error")
        public static let noticesReadOnlyHint = L10nKey(rawValue: "shell.groups.notices_read_only_hint")
        public static let noticesRefreshedStatus = L10nKey(rawValue: "shell.groups.notices_refreshed_status")
        public static let paidInviteBalanceAfterLabel = L10nKey(rawValue: "shell.groups.paid_invite_balance_after_label")
        public static let paidInviteCurrentBalanceLabel = L10nKey(rawValue: "shell.groups.paid_invite_current_balance_label")
        public static let paidInviteFeeLabel = L10nKey(rawValue: "shell.groups.paid_invite_fee_label")
        public static let paidInviteGroupLabel = L10nKey(rawValue: "shell.groups.paid_invite_group_label")
        public static let paidInviteHeading = L10nKey(rawValue: "shell.groups.paid_invite_heading")
        public static let paidInviteInviterLabel = L10nKey(rawValue: "shell.groups.paid_invite_inviter_label")
        public static let paidInviteMessageLabel = L10nKey(rawValue: "shell.groups.paid_invite_message_label")
        public static let paidInviteTitle = L10nKey(rawValue: "shell.groups.paid_invite_title")
        public static let receiveNotices = L10nKey(rawValue: "shell.groups.receive_notices")
        public static let receiveNoticesSummary = L10nKey(rawValue: "shell.groups.receive_notices_summary")
        public static let refreshNotices = L10nKey(rawValue: "shell.groups.refresh_notices")
        public static let refreshNoticesA11yHint = L10nKey(rawValue: "shell.groups.refresh_notices_a11y_hint")
        public static let saveAttachment = L10nKey(rawValue: "shell.groups.save_attachment")
        public static let savedToInventory = L10nKey(rawValue: "shell.groups.saved_to_inventory")
        public static let sendNotice = L10nKey(rawValue: "shell.groups.send_notice")
        public static let sendNoticeA11y = L10nKey(rawValue: "shell.groups.send_notice_a11y")
        public static let sendingNotice = L10nKey(rawValue: "shell.groups.sending_notice")
        public static let sessionInvitations = L10nKey(rawValue: "shell.groups.session_invitations")
        public static let snoozeFor15Minutes = L10nKey(rawValue: "shell.groups.snooze_for_15_minutes")
        public static let snoozeFor30Minutes = L10nKey(rawValue: "shell.groups.snooze_for_30_minutes")
        public static let snoozeFor1Hour = L10nKey(rawValue: "shell.groups.snooze_for_1_hour")
        public static let snoozeFor8Hours = L10nKey(rawValue: "shell.groups.snooze_for_8_hours")
        public static let snoozeUntilITurnIt = L10nKey(rawValue: "shell.groups.snooze_until_i_turn_it")
        public static let tapToLoadNotice = L10nKey(rawValue: "shell.groups.tap_to_load_notice")
        public static let turnSnoozeOff = L10nKey(rawValue: "shell.groups.turn_snooze_off")
        public static let groupInfo = L10nKey(rawValue: "shell.groups.group_info")
        public static let groupInfoA11y = L10nKey(rawValue: "shell.groups.group_info_a11y")
        public static let tabGeneral = L10nKey(rawValue: "shell.groups.tab_general")
        public static let tabMembers = L10nKey(rawValue: "shell.groups.tab_members")
        public static let tabRoles = L10nKey(rawValue: "shell.groups.tab_roles")
        public static let tabBanList = L10nKey(rawValue: "shell.groups.tab_ban_list")
        public static let tabLandAndMoney = L10nKey(rawValue: "shell.groups.tab_land_and_money")
        public static let landParcelsHeading = L10nKey(rawValue: "shell.groups.land_parcels_heading")
        public static let noParcelsOwned = L10nKey(rawValue: "shell.groups.no_parcels_owned")
        public static let showOnMap = L10nKey(rawValue: "shell.groups.show_on_map")
        public static let teleportToParcel = L10nKey(rawValue: "shell.groups.teleport_to_parcel")
        public static let landQuotaHeading = L10nKey(rawValue: "shell.groups.land_quota_heading")
        public static let totalLandInUse = L10nKey(rawValue: "shell.groups.total_land_in_use")
        public static let landAvailable = L10nKey(rawValue: "shell.groups.land_available")
        public static let totalContribution = L10nKey(rawValue: "shell.groups.total_contribution")
        public static let yourContribution = L10nKey(rawValue: "shell.groups.your_contribution")
        public static let maxAvailableContribution = L10nKey(rawValue: "shell.groups.max_available_contribution")
        public static let overLimitWarning = L10nKey(rawValue: "shell.groups.over_limit_warning")
        public static let contributionInputLabel = L10nKey(rawValue: "shell.groups.contribution_input_label")
        public static let contributionInputPlaceholder = L10nKey(rawValue: "shell.groups.contribution_input_placeholder")
        public static let updateContribution = L10nKey(rawValue: "shell.groups.update_contribution")
        public static let confirmContributionTitle = L10nKey(rawValue: "shell.groups.confirm_contribution_title")
        public static let confirmContributionAction = L10nKey(rawValue: "shell.groups.confirm_contribution_action")
        public static let accountingHeading = L10nKey(rawValue: "shell.groups.accounting_heading")
        public static let accountingPermissionRequired = L10nKey(rawValue: "shell.groups.accounting_permission_required")
        public static let accountingTabPlanning = L10nKey(rawValue: "shell.groups.accounting_tab_planning")
        public static let accountingTabDetails = L10nKey(rawValue: "shell.groups.accounting_tab_details")
        public static let accountingTabSales = L10nKey(rawValue: "shell.groups.accounting_tab_sales")
        public static let accountingPeriodPrevious = L10nKey(rawValue: "shell.groups.accounting_period_previous")
        public static let accountingPeriodNext = L10nKey(rawValue: "shell.groups.accounting_period_next")
        public static let accountingPeriodStart = L10nKey(rawValue: "shell.groups.accounting_period_start")
        public static let accountingBalance = L10nKey(rawValue: "shell.groups.accounting_balance")
        public static let accountingTotalCredits = L10nKey(rawValue: "shell.groups.accounting_total_credits")
        public static let accountingTotalDebits = L10nKey(rawValue: "shell.groups.accounting_total_debits")
        public static let accountingNetBalance = L10nKey(rawValue: "shell.groups.accounting_net_balance")
        public static let accountingCurrentTaxes = L10nKey(rawValue: "shell.groups.accounting_current_taxes")
        public static let accountingEstimatedTaxes = L10nKey(rawValue: "shell.groups.accounting_estimated_taxes")
        public static let accountingLandTax = L10nKey(rawValue: "shell.groups.accounting_land_tax")
        public static let accountingParcelDirFee = L10nKey(rawValue: "shell.groups.accounting_parcel_dir_fee")
        public static let accountingObjectTax = L10nKey(rawValue: "shell.groups.accounting_object_tax")
        public static let accountingGroupTax = L10nKey(rawValue: "shell.groups.accounting_group_tax")
        public static let accountingNonExemptMembers = L10nKey(rawValue: "shell.groups.accounting_non_exempt_members")
        public static let accountingLastTaxDate = L10nKey(rawValue: "shell.groups.accounting_last_tax_date")
        public static let accountingNextTaxDate = L10nKey(rawValue: "shell.groups.accounting_next_tax_date")
        public static let accountingNoDetails = L10nKey(rawValue: "shell.groups.accounting_no_details")
        public static let accountingNoSales = L10nKey(rawValue: "shell.groups.accounting_no_sales")
        public static let accountingNoSummary = L10nKey(rawValue: "shell.groups.accounting_no_summary")
        public static let charterHeading = L10nKey(rawValue: "shell.groups.charter_heading")
        public static let founderLabel = L10nKey(rawValue: "shell.groups.founder_label")
        public static let enrollmentLabel = L10nKey(rawValue: "shell.groups.enrollment_label")
        public static let enrollmentOpen = L10nKey(rawValue: "shell.groups.enrollment_open")
        public static let enrollmentClosed = L10nKey(rawValue: "shell.groups.enrollment_closed")
        public static let feeLabel = L10nKey(rawValue: "shell.groups.fee_label")
        public static let feeFree = L10nKey(rawValue: "shell.groups.fee_free")
        public static let activeRoleTitleHeading = L10nKey(rawValue: "shell.groups.active_role_title_heading")
        public static let noRoleTitlesLoaded = L10nKey(rawValue: "shell.groups.no_role_titles_loaded")
        public static let searchMembersPlaceholder = L10nKey(rawValue: "shell.groups.search_members_placeholder")
        public static let loadMoreMembers = L10nKey(rawValue: "shell.groups.load_more_members")
        public static let noMembersLoaded = L10nKey(rawValue: "shell.groups.no_members_loaded")
        public static let noMatchingMembers = L10nKey(rawValue: "shell.groups.no_matching_members")
        public static let inviteMembers = L10nKey(rawValue: "shell.groups.invite_members")
        public static let inviteToGroup = L10nKey(rawValue: "shell.groups.invite_to_group")
        public static let inviteToGroupA11y = L10nKey(rawValue: "shell.groups.invite_to_group_a11y")
        public static let selectGroupLabel = L10nKey(rawValue: "shell.groups.select_group_label")
        public static let selectRoleLabel = L10nKey(rawValue: "shell.groups.select_role_label")
        public static let sendInvites = L10nKey(rawValue: "shell.groups.send_invites")
        public static let sendInvite = L10nKey(rawValue: "shell.groups.send_invite")
        public static let batchInviteHint = L10nKey(rawValue: "shell.groups.batch_invite_hint")
        public static let addResidentUuidPlaceholder = L10nKey(rawValue: "shell.groups.add_resident_uuid_placeholder")
        public static let addResidentButton = L10nKey(rawValue: "shell.groups.add_resident_button")
        public static let memberRolesHeading = L10nKey(rawValue: "shell.groups.member_roles_heading")
        public static let ejectMember = L10nKey(rawValue: "shell.groups.eject_member")
        public static let banMember = L10nKey(rawValue: "shell.groups.ban_member")
        public static let createRole = L10nKey(rawValue: "shell.groups.create_role")
        public static let copyRole = L10nKey(rawValue: "shell.groups.copy_role")
        public static let editRole = L10nKey(rawValue: "shell.groups.edit_role")
        public static let deleteRole = L10nKey(rawValue: "shell.groups.delete_role")
        public static let roleNamePlaceholder = L10nKey(rawValue: "shell.groups.role_name_placeholder")
        public static let roleTitlePlaceholder = L10nKey(rawValue: "shell.groups.role_title_placeholder")
        public static let roleDescriptionPlaceholder = L10nKey(rawValue: "shell.groups.role_description_placeholder")
        public static let roleAbilitiesHeading = L10nKey(rawValue: "shell.groups.role_abilities_heading")
        public static let noRolesLoaded = L10nKey(rawValue: "shell.groups.no_roles_loaded")
        public static let removeBan = L10nKey(rawValue: "shell.groups.remove_ban")
        public static let noBansLoaded = L10nKey(rawValue: "shell.groups.no_bans_loaded")
        public static let readOnlyNotice = L10nKey(rawValue: "shell.groups.read_only_notice")
        public static let offlineAdminNotice = L10nKey(rawValue: "shell.groups.offline_admin_notice")
        public static let ownerBadge = L10nKey(rawValue: "shell.groups.owner_badge")
        public static let memberDetailsTitle = L10nKey(rawValue: "shell.groups.member_details_title")
        public static let saveRole = L10nKey(rawValue: "shell.groups.save_role")
        public static let saveRoles = L10nKey(rawValue: "shell.groups.save_roles")
        public static let refreshInfo = L10nKey(rawValue: "shell.groups.refresh_info")
        public static let showInProfile = L10nKey(rawValue: "shell.groups.show_in_profile")
        public static let showInProfileSummary = L10nKey(rawValue: "shell.groups.show_in_profile_summary")
        public static let editGroupSettings = L10nKey(rawValue: "shell.groups.edit_group_settings")
        public static let saveGroupSettings = L10nKey(rawValue: "shell.groups.save_group_settings")
        public static let charterPlaceholder = L10nKey(rawValue: "shell.groups.charter_placeholder")
        public static let openEnrollmentToggle = L10nKey(rawValue: "shell.groups.open_enrollment_toggle")
        public static let openEnrollmentSummary = L10nKey(rawValue: "shell.groups.open_enrollment_summary")
        public static let membershipFeePlaceholder = L10nKey(rawValue: "shell.groups.membership_fee_placeholder")
        public static let currentActiveTitle = L10nKey(rawValue: "shell.groups.current_active_title")
        public static let removeOwnRoleTitle = L10nKey(rawValue: "shell.groups.remove_own_role_title")
        public static let removeOwnRoleMessage = L10nKey(rawValue: "shell.groups.remove_own_role_message")
        public static let removeOwnRoleConfirm = L10nKey(rawValue: "shell.groups.remove_own_role_confirm")
        public static let allKeys: [L10nKey] = [accountingBalance, accountingCurrentTaxes, accountingEstimatedTaxes, accountingGroupTax, accountingHeading, accountingLandTax, accountingLastTaxDate, accountingNetBalance, accountingNextTaxDate, accountingNoDetails, accountingNoSales, accountingNoSummary, accountingNonExemptMembers, accountingObjectTax, accountingParcelDirFee, accountingPeriodNext, accountingPeriodPrevious, accountingPeriodStart, accountingPermissionRequired, accountingTabDetails, accountingTabPlanning, accountingTabSales, accountingTotalCredits, accountingTotalDebits, activateTag, activateTagA11y, activeBadge, activeRoleTitleHeading, activeTag, activeTagA11y, addEventIcs, addResidentButton, addResidentUuidPlaceholder, attachInventoryItem, attachInventoryItemHint, attachmentLabel, attachmentNone, banMember, batchInviteHint, cancelComposeNoticeA11y, charterHeading, charterPlaceholder, chooseAttachment, clearAttachment, clearAttachmentHint, closeChat, closeChatA11y, composeNotice, composeNoticeA11y, composeNoticeA11yHint, confirmContributionAction, confirmContributionTitle, confirmPayFee, contributionInputLabel, contributionInputPlaceholder, copyRole, createRole, currentActiveTitle, declined, deleteRole, editGroupSettings, editRole, ejectMember, enrollmentClosed, enrollmentLabel, enrollmentOpen, exportIcs, feeFree, feeLabel, founderLabel, groupActions, groupActionsA11y, groupChatInvitation, groupInfo, groupInfoA11y, groupSessionJoinedMessagesSent, inviteMembers, inviteToGroup, inviteToGroupA11y, join, landAvailable, landParcelsHeading, landQuotaHeading, leave, leaveGroup, leaveGroupA11y, live, loadInventoryAttachmentHint, loadMoreMembers, loadingNoticeDetail, loadingNotices, maxAvailableContribution, memberDetailsTitle, memberRolesHeading, membershipFeePlaceholder, newNotice, noBansLoaded, noGroupsYetJoinA, noMatchingMembers, noMembersLoaded, noParcelsOwned, noRoleTitlesLoaded, noRolesLoaded, noTransferableItems, noticeAttachment, noticeAttachmentPickerEmptyFolder, noticeAttachmentPickerEmptySearch, noticeAttachmentPickerTitle, noticeAttachmentSection, noticeComposerTitle, noticeGroupPicker, noticeMessage, noticeMessageLabel, noticeMessagePlaceholder, noticeSentStatus, noticeSubject, noticeSubjectLabel, noticeSubjectPlaceholder, noticeUnauthorizedError, noticeUnsupportedError, noticesReadOnlyHint, noticesRefreshedStatus, offlineAdminNotice, openEnrollmentSummary, openEnrollmentToggle, overLimitWarning, ownerBadge, paidInviteBalanceAfterLabel, paidInviteCurrentBalanceLabel, paidInviteFeeLabel, paidInviteGroupLabel, paidInviteHeading, paidInviteInviterLabel, paidInviteMessageLabel, paidInviteTitle, readOnlyNotice, receiveNotices, receiveNoticesSummary, refreshInfo, refreshNotices, refreshNoticesA11yHint, removeBan, removeOwnRoleConfirm, removeOwnRoleMessage, removeOwnRoleTitle, roleAbilitiesHeading, roleDescriptionPlaceholder, roleNamePlaceholder, roleTitlePlaceholder, saveAttachment, saveGroupSettings, saveRole, saveRoles, savedToInventory, searchMembersPlaceholder, selectGroupLabel, selectRoleLabel, sendInvite, sendInvites, sendNotice, sendNoticeA11y, sendingNotice, sessionInvitations, showInProfile, showInProfileSummary, showOnMap, snoozeFor15Minutes, snoozeFor1Hour, snoozeFor30Minutes, snoozeFor8Hours, snoozeUntilITurnIt, tabBanList, tabGeneral, tabLandAndMoney, tabMembers, tabRoles, tapToLoadNotice, teleportToParcel, totalContribution, totalLandInUse, turnSnoozeOff, updateContribution, yourContribution]
    }

    public enum Help {
        public static let aboutSection = L10nKey(rawValue: "shell.help.about_section")
        public static let controlsGuideSection = L10nKey(rawValue: "shell.help.controls_guide_section")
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
        public static let replayWorldControls = L10nKey(rawValue: "shell.help.replay_world_controls")
        public static let replayWorldControlsConfirmation = L10nKey(rawValue: "shell.help.replay_world_controls_confirmation")
        public static let reportIssueOnGithub = L10nKey(rawValue: "shell.help.report_issue_on_github")
        public static let shareSystemInfo = L10nKey(rawValue: "shell.help.share_system_info")
        public static let supportLinksSection = L10nKey(rawValue: "shell.help.support_links_section")
        public static let systemInfoCopied = L10nKey(rawValue: "shell.help.system_info_copied")
        public static let title = L10nKey(rawValue: "shell.help.title")
        public static let versionLabel = L10nKey(rawValue: "shell.help.version_label")
        public static let allKeys: [L10nKey] = [aboutSection, controlsGuideSection, copySystemInfo, diagnosticsAndReportsSection, disclosureSection, gridLabel, notConnected, openBugReports, openDiagnostics, openGithubRepository, regionLabel, rendererLabel, replayWorldControls, replayWorldControlsConfirmation, reportIssueOnGithub, shareSystemInfo, supportLinksSection, systemInfoCopied, title, versionLabel]
    }

    public enum Onboarding {
        public static let controlsCloseA11y = L10nKey(rawValue: "shell.onboarding.controls_close_a11y")
        public static let controlsDone = L10nKey(rawValue: "shell.onboarding.controls_done")
        public static let controlsInteractDetail = L10nKey(rawValue: "shell.onboarding.controls_interact_detail")
        public static let controlsInteractTitle = L10nKey(rawValue: "shell.onboarding.controls_interact_title")
        public static let controlsMoveDetail = L10nKey(rawValue: "shell.onboarding.controls_move_detail")
        public static let controlsMoveTitle = L10nKey(rawValue: "shell.onboarding.controls_move_title")
        public static let controlsOrbitDetail = L10nKey(rawValue: "shell.onboarding.controls_orbit_detail")
        public static let controlsOrbitTitle = L10nKey(rawValue: "shell.onboarding.controls_orbit_title")
        public static let controlsSubtitle = L10nKey(rawValue: "shell.onboarding.controls_subtitle")
        public static let controlsTitle = L10nKey(rawValue: "shell.onboarding.controls_title")
        public static let controlsZoomDetail = L10nKey(rawValue: "shell.onboarding.controls_zoom_detail")
        public static let controlsZoomTitle = L10nKey(rawValue: "shell.onboarding.controls_zoom_title")
        public static let welcomeCard1Body = L10nKey(rawValue: "shell.onboarding.welcome_card1_body")
        public static let welcomeCard1Title = L10nKey(rawValue: "shell.onboarding.welcome_card1_title")
        public static let welcomeCard2Body = L10nKey(rawValue: "shell.onboarding.welcome_card2_body")
        public static let welcomeCard2Title = L10nKey(rawValue: "shell.onboarding.welcome_card2_title")
        public static let welcomeContinueLogin = L10nKey(rawValue: "shell.onboarding.welcome_continue_login")
        public static let welcomeCreateAccount = L10nKey(rawValue: "shell.onboarding.welcome_create_account")
        public static let welcomeSkip = L10nKey(rawValue: "shell.onboarding.welcome_skip")
        public static let welcomeTitle = L10nKey(rawValue: "shell.onboarding.welcome_title")
        public static let allKeys: [L10nKey] = [controlsCloseA11y, controlsDone, controlsInteractDetail, controlsInteractTitle, controlsMoveDetail, controlsMoveTitle, controlsOrbitDetail, controlsOrbitTitle, controlsSubtitle, controlsTitle, controlsZoomDetail, controlsZoomTitle, welcomeCard1Body, welcomeCard1Title, welcomeCard2Body, welcomeCard2Title, welcomeContinueLogin, welcomeCreateAccount, welcomeSkip, welcomeTitle]
    }

    public enum Inventory {
        public static let alpha = L10nKey(rawValue: "shell.inventory.alpha")
        public static let confirmToStartTeleportingTo = L10nKey(rawValue: "shell.inventory.confirm_to_start_teleporting_to")
        public static let deletePermanently = L10nKey(rawValue: "shell.inventory.delete_permanently")
        public static let deletePermanently2 = L10nKey(rawValue: "shell.inventory.delete_permanently_2")
        public static let editNotecard = L10nKey(rawValue: "shell.inventory.edit_notecard")
        public static let embeddedSlurlDestinations = L10nKey(rawValue: "shell.inventory.embedded_slurl_destinations")
        public static let filterDestinationFolders = L10nKey(rawValue: "shell.inventory.filter_destination_folders")
        public static let findOriginal = L10nKey(rawValue: "shell.inventory.find_original")
        public static let findOriginalItemA11y = L10nKey(rawValue: "shell.inventory.find_original_item_a11y")
        public static let folderName = L10nKey(rawValue: "shell.inventory.folder_name")
        public static let moveToFolder = L10nKey(rawValue: "shell.inventory.move_to_folder")
        public static let moveToTrash = L10nKey(rawValue: "shell.inventory.move_to_trash")
        public static let newFolder = L10nKey(rawValue: "shell.inventory.new_folder")
        public static let newName = L10nKey(rawValue: "shell.inventory.new_name")
        public static let noMatchingDestinationFolders = L10nKey(rawValue: "shell.inventory.no_matching_destination_folders")
        public static let notecardBytesCounter = L10nKey(rawValue: "shell.inventory.notecard_bytes_counter")
        public static let notecardCreateAction = L10nKey(rawValue: "shell.inventory.notecard_create_action")
        public static let notecardDiscardDraft = L10nKey(rawValue: "shell.inventory.notecard_discard_draft")
        public static let notecardDraftRestored = L10nKey(rawValue: "shell.inventory.notecard_draft_restored")
        public static let notecardEditTitle = L10nKey(rawValue: "shell.inventory.notecard_edit_title")
        public static let notecardMoreEmbeddedItems = L10nKey(rawValue: "shell.inventory.notecard_more_embedded_items")
        public static let notecardNewTitle = L10nKey(rawValue: "shell.inventory.notecard_new_title")
        public static let notecardNoCopyHint = L10nKey(rawValue: "shell.inventory.notecard_no_copy_hint")
        public static let notecardNoModifyNotice = L10nKey(rawValue: "shell.inventory.notecard_no_modify_notice")
        public static let notecardPayloadOverLimit = L10nKey(rawValue: "shell.inventory.notecard_payload_over_limit")
        public static let notecardReadyToCreate = L10nKey(rawValue: "shell.inventory.notecard_ready_to_create")
        public static let notecardTitle = L10nKey(rawValue: "shell.inventory.notecard_title")
        public static let notecardUnsavedChanges = L10nKey(rawValue: "shell.inventory.notecard_unsaved_changes")
        public static let playGesture = L10nKey(rawValue: "shell.inventory.play_gesture")
        public static let protectedSystemFoldersCannotBe = L10nKey(rawValue: "shell.inventory.protected_system_folders_cannot_be")
        public static let readNotecard = L10nKey(rawValue: "shell.inventory.read_notecard")
        public static let rename = L10nKey(rawValue: "shell.inventory.rename")
        public static let rezzesBoxCopiesContentsInto = L10nKey(rawValue: "shell.inventory.rezzes_box_copies_contents_into")
        public static let searchLoadedFoldersItems = L10nKey(rawValue: "shell.inventory.search_loaded_folders_items")
        public static let teleportToLandmark = L10nKey(rawValue: "shell.inventory.teleport_to_landmark")
        public static let thisLandmarkHasNoDestination = L10nKey(rawValue: "shell.inventory.this_landmark_has_no_destination")
        public static let unpackBoxRezCopyContents = L10nKey(rawValue: "shell.inventory.unpack_box_rez_copy_contents")
        public static let unpackNotOwner = L10nKey(rawValue: "shell.inventory.unpack_not_owner")
        public static let notecardBodyOverLimit = L10nKey(rawValue: "shell.inventory.notecard_body_over_limit")
        public static let overflowMoreCount = L10nKey(rawValue: "shell.inventory.overflow_more_count")
        public static let allKeys: [L10nKey] = [unpackNotOwner, alpha, confirmToStartTeleportingTo, deletePermanently, deletePermanently2, editNotecard, embeddedSlurlDestinations, filterDestinationFolders, findOriginal, findOriginalItemA11y, folderName, moveToFolder, moveToTrash, newFolder, newName, noMatchingDestinationFolders, notecardBodyOverLimit, notecardBytesCounter, notecardCreateAction, notecardDiscardDraft, notecardDraftRestored, notecardEditTitle, notecardMoreEmbeddedItems, notecardNewTitle, notecardNoCopyHint, notecardNoModifyNotice, notecardPayloadOverLimit, notecardReadyToCreate, notecardTitle, notecardUnsavedChanges, overflowMoreCount, playGesture, protectedSystemFoldersCannotBe, readNotecard, rename, rezzesBoxCopiesContentsInto, searchLoadedFoldersItems, teleportToLandmark, thisLandmarkHasNoDestination, unpackBoxRezCopyContents]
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
        public static let clipboardPasteAsLinkFailed = L10nKey(rawValue: "shell.inventory_ext.clipboard_paste_as_link_failed")
        public static let clipboardPasteFailed = L10nKey(rawValue: "shell.inventory_ext.clipboard_paste_failed")
        public static let copiedToClipboardNotice = L10nKey(rawValue: "shell.inventory_ext.copied_to_clipboard_notice")
        public static let copiedManyToClipboardNotice = L10nKey(rawValue: "shell.inventory_ext.copied_many_to_clipboard_notice")
        public static let copyAction = L10nKey(rawValue: "shell.inventory_ext.copy_action")
        public static let copyItemA11y = L10nKey(rawValue: "shell.inventory_ext.copy_item_a11y")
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
        public static let giveItemUnavailable = L10nKey(rawValue: "shell.inventory_ext.give_item_unavailable")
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
        public static let modeReceived = L10nKey(rawValue: "shell.inventory_ext.mode_received")
        public static let modeRecent = L10nKey(rawValue: "shell.inventory_ext.mode_recent")
        public static let moveAction = L10nKey(rawValue: "shell.inventory_ext.move_action")
        public static let moveSelectedA11y = L10nKey(rawValue: "shell.inventory_ext.move_selected_a11y")
        public static let moveToTrashManyMessage = L10nKey(rawValue: "shell.inventory_ext.move_to_trash_many_message")
        public static let moveToTrashOneMessage = L10nKey(rawValue: "shell.inventory_ext.move_to_trash_one_message")
        public static let moveToTrashTitle = L10nKey(rawValue: "shell.inventory_ext.move_to_trash_title")
        public static let nearbySubtitle = L10nKey(rawValue: "shell.inventory_ext.nearby_subtitle")
        public static let noRecipientsAvailable = L10nKey(rawValue: "shell.inventory_ext.no_recipients_available")
        public static let notecardEmpty = L10nKey(rawValue: "shell.inventory_ext.notecard_empty")
        public static let pasteAction = L10nKey(rawValue: "shell.inventory_ext.paste_action")
        public static let pasteAsLinkAction = L10nKey(rawValue: "shell.inventory_ext.paste_as_link_action")
        public static let pasteAsLinkIntoFolderA11y = L10nKey(rawValue: "shell.inventory_ext.paste_as_link_into_folder_a11y")
        public static let pasteIntoFolderA11y = L10nKey(rawValue: "shell.inventory_ext.paste_into_folder_a11y")
        public static let pastedIntoFolderNotice = L10nKey(rawValue: "shell.inventory_ext.pasted_into_folder_notice")
        public static let pastedManyIntoFolderNotice = L10nKey(rawValue: "shell.inventory_ext.pasted_many_into_folder_notice")
        public static let pastedLinkIntoFolderNotice = L10nKey(rawValue: "shell.inventory_ext.pasted_link_into_folder_notice")
        public static let pastedLinkManyIntoFolderNotice = L10nKey(rawValue: "shell.inventory_ext.pasted_link_many_into_folder_notice")
        public static let refreshFolder = L10nKey(rawValue: "shell.inventory_ext.refresh_folder")
        public static let replaceAction = L10nKey(rawValue: "shell.inventory_ext.replace_action")
        public static let restoreFromTrashAction = L10nKey(rawValue: "shell.inventory_ext.restore_from_trash_action")
        public static let restoreFromTrashItemA11y = L10nKey(rawValue: "shell.inventory_ext.restore_from_trash_item_a11y")
        public static let restoredFromTrashNotice = L10nKey(rawValue: "shell.inventory_ext.restored_from_trash_notice")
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
        public static let textureUuidClipLabel = L10nKey(rawValue: "shell.inventory_ext.texture_uuid_clip_label")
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
        public static let filterButton = L10nKey(rawValue: "shell.inventory_ext.filter_button")
        public static let filterSheetTitle = L10nKey(rawValue: "shell.inventory_ext.filter_sheet_title")
        public static let filterPermissionsSection = L10nKey(rawValue: "shell.inventory_ext.filter_permissions_section")
        public static let filterModify = L10nKey(rawValue: "shell.inventory_ext.filter_modify")
        public static let filterCopy = L10nKey(rawValue: "shell.inventory_ext.filter_copy")
        public static let filterTransfer = L10nKey(rawValue: "shell.inventory_ext.filter_transfer")
        public static let filterCreatorSection = L10nKey(rawValue: "shell.inventory_ext.filter_creator_section")
        public static let filterCreatorMe = L10nKey(rawValue: "shell.inventory_ext.filter_creator_me")
        public static let filterCreatorOthers = L10nKey(rawValue: "shell.inventory_ext.filter_creator_others")
        public static let filterLinksSection = L10nKey(rawValue: "shell.inventory_ext.filter_links_section")
        public static let filterLinksInclude = L10nKey(rawValue: "shell.inventory_ext.filter_links_include")
        public static let filterLinksHide = L10nKey(rawValue: "shell.inventory_ext.filter_links_hide")
        public static let filterLinksOnly = L10nKey(rawValue: "shell.inventory_ext.filter_links_only")
        public static let filterSearchBySection = L10nKey(rawValue: "shell.inventory_ext.filter_search_by_section")
        public static let searchScopeName = L10nKey(rawValue: "shell.inventory_ext.search_scope_name")
        public static let searchScopeDescription = L10nKey(rawValue: "shell.inventory_ext.search_scope_description")
        public static let searchScopeCreator = L10nKey(rawValue: "shell.inventory_ext.search_scope_creator")
        public static let searchScopeUuid = L10nKey(rawValue: "shell.inventory_ext.search_scope_uuid")
        public static let filterReset = L10nKey(rawValue: "shell.inventory_ext.filter_reset")
        public static let filterRemoveChipA11y = L10nKey(rawValue: "shell.inventory_ext.filter_remove_chip_a11y")
        public static let filterDateSection = L10nKey(rawValue: "shell.inventory_ext.filter_section_date")
        public static let filterSinceLogoff = L10nKey(rawValue: "shell.inventory_ext.filter_since_logoff")
        public static let filterSinceLogoffSummary = L10nKey(rawValue: "shell.inventory_ext.filter_since_logoff_summary")
        public static let filterSinceLogoffFallbackSummary = L10nKey(rawValue: "shell.inventory_ext.filter_since_logoff_fallback_summary")
        public static let filterDateNewerThan = L10nKey(rawValue: "shell.inventory_ext.filter_date_newer_than")
        public static let filterDateOlderThan = L10nKey(rawValue: "shell.inventory_ext.filter_date_older_than")
        public static let filterDateHours = L10nKey(rawValue: "shell.inventory_ext.filter_date_hours")
        public static let filterDateDays = L10nKey(rawValue: "shell.inventory_ext.filter_date_days")
        public static let newInventoryWindow = L10nKey(rawValue: "shell.inventory_ext.new_inventory_window")
        public static let splitViewToggle = L10nKey(rawValue: "shell.inventory_ext.split_view_toggle")
        public static let splitViewEnterA11y = L10nKey(rawValue: "shell.inventory_ext.split_view_enter_a11y")
        public static let splitViewExitA11y = L10nKey(rawValue: "shell.inventory_ext.split_view_exit_a11y")
        public static let moveToOtherPane = L10nKey(rawValue: "shell.inventory_ext.move_to_other_pane")
        public static let moveToOtherPaneNamed = L10nKey(rawValue: "shell.inventory_ext.move_to_other_pane_named")
        public static let createNewAction = L10nKey(rawValue: "shell.inventory_ext.create_new_action")
        public static let createNewA11y = L10nKey(rawValue: "shell.inventory_ext.create_new_a11y")
        public static let newMaterial = L10nKey(rawValue: "shell.inventory_ext.new_material")
        public static let newClothes = L10nKey(rawValue: "shell.inventory_ext.new_clothes")
        public static let newBodyParts = L10nKey(rawValue: "shell.inventory_ext.new_body_parts")
        public static let newSettings = L10nKey(rawValue: "shell.inventory_ext.new_settings")
        public static let newSky = L10nKey(rawValue: "shell.inventory_ext.new_sky")
        public static let newWater = L10nKey(rawValue: "shell.inventory_ext.new_water")
        public static let newDayCycle = L10nKey(rawValue: "shell.inventory_ext.new_day_cycle")
        public static let allKeys: [L10nKey] = [activateGesture, addAction, attachAction, attachItemTitle, attachModePicker, bodyPointsSection, cancelDeepSearch, chipAnimation, chipClothing, chipGesture, chipLandmark, chipNotecard, chipObject, chipScript, chipSound, chipTexture, clipboardPasteAsLinkFailed, clipboardPasteFailed, copiedToClipboardNotice, copiedManyToClipboardNotice, copyAction, copyItemA11y, createNewA11y, createNewAction, deactivateGesture, deletePermanentlyMessage, deletePermanentlyTitle, deleteSelectedA11y, deleteSelectedManyMessage, deleteSelectedOneMessage, deleteSelectedTitle, deliveryCheckSection, detachAction, doneSelectingA11y, emptyTrashAction, emptyTrashEllipsis, emptyTrashMessage, emptyTrashTitle, filterA11y, filterButton, filterCopy, filterCreatorMe, filterCreatorOthers, filterCreatorSection, filterDateDays, filterDateHours, filterDateNewerThan, filterDateOlderThan, filterDateSection, filterLinksHide, filterLinksInclude, filterLinksOnly, filterLinksSection, filterModify, filterPermissionsSection, filterRemoveChipA11y, filterReset, filterSearchBySection, filterSheetTitle, filterSinceLogoff, filterSinceLogoffFallbackSummary, filterSinceLogoffSummary, filterTransfer, friendOnlineSubtitle, friendSubtitle, giveDeniedInTrash, giveDeniedInvalidRecipient, giveDeniedIsLink, giveDeniedNoTransfer, giveDeniedNotConnected, giveDeniedSelf, giveItemAction, giveItemUnavailable, giveNoCopyConfirm, giveNoCopyMessage, giveNoCopyTitle, giveReadyToOffer, giveToRecipientAction, giveToResidentEllipsis, giveToResidentTitle, hudPointsSection, insideFolder, inventoryMode, inventoryRootFallback, itemSection, modeAll, modeHeader, modeReceived, modeRecent, moveAction, moveSelectedA11y, moveToOtherPane, moveToOtherPaneNamed, moveToTrashManyMessage, moveToTrashOneMessage, moveToTrashTitle, nearbySubtitle, newBodyParts, newClothes, newDayCycle, newInventoryWindow, newMaterial, newSettings, newSky, newWater, noRecipientsAvailable, notecardEmpty, pasteAction, pasteAsLinkAction, pasteAsLinkIntoFolderA11y, pasteIntoFolderA11y, pastedIntoFolderNotice, pastedLinkIntoFolderNotice, pastedLinkManyIntoFolderNotice, pastedManyIntoFolderNotice, refreshFolder, replaceAction, restoreFromTrashAction, restoreFromTrashItemA11y, restoredFromTrashNotice, searchScopeCreator, searchScopeDescription, searchScopeName, searchScopeUuid, searchUnloadedMany, searchUnloadedOne, searchingUnloadedFolders, searchingUnloadedFoldersValue, searchingUnloadedProgress, selectAction, selectAllAction, selectItemsA11y, selectRecipientSection, selectedCount, shareNoCopyMessage, shareNoCopyTitle, shareSelectedManyTitle, shareSelectedOneTitle, sortAZ, sortAZA11y, sortNewest, sortNewestA11y, splitViewEnterA11y, splitViewExitA11y, splitViewToggle, takeOffAction, teleportDestinationLabel, teleportToLandmarkTitle, textureUuidClipLabel, thisResidentFallback, trashAction, trashSelectedA11y, unloadedNotInRecentMany, unloadedNotInRecentOne, wearAction, window24Hours, window30Days, window7Days, windowSinceLogin]
    }

    public enum InventoryAssetType {
        public static let folderLink = L10nKey(rawValue: "inventory_asset_type_folder_link")
        public static let itemWithCode = L10nKey(rawValue: "inventory_asset_type_item_with_code")
        public static let link = L10nKey(rawValue: "inventory_asset_type_link")
        public static let linkSuffix = L10nKey(rawValue: "inventory_asset_type_link_suffix")
        public static let allKeys: [L10nKey] = [folderLink, itemWithCode, link, linkSuffix]
    }

    public enum Language {
        public static let applyAccessibility = L10nKey(rawValue: "shell.language.apply_accessibility")
        public static let applySaved = L10nKey(rawValue: "shell.language.apply_saved")
        public static let gridToldNow = L10nKey(rawValue: "shell.language.grid_told_now")
        public static let gridToldOnConnect = L10nKey(rawValue: "shell.language.grid_told_on_connect")
        public static let notAvailable = L10nKey(rawValue: "shell.language.not_available")
        public static let pickerChangeAction = L10nKey(rawValue: "shell.language.picker.change_action")
        public static let pickerNoResults = L10nKey(rawValue: "shell.language.picker.no_results")
        public static let pickerSearchPlaceholder = L10nKey(rawValue: "shell.language.picker.search_placeholder")
        public static let pickerTitle = L10nKey(rawValue: "shell.language.picker.title")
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
        public static let allKeys: [L10nKey] = [applyAccessibility, applySaved, gridToldNow, gridToldOnConnect, notAvailable, pickerChangeAction, pickerNoResults, pickerSearchPlaceholder, pickerTitle, purgePending, pushFailed, pushNoCap, pushNoSession, pushPushed, pushSending, saveFailed, savedChoiceHint, shareExplainer, shareWithScripts, systemDefault, title, usingLanguage]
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
        public static let entityLoginUrl = L10nKey(rawValue: "shell.local_region.entity_login_url")
        public static let entityInviteCode = L10nKey(rawValue: "shell.local_region.entity_invite_code")
        public static let allKeys: [L10nKey] = [aCompactSingleRegionOpensim, access, addThisLoginUrlAs, deviceOnly, hosting, hostingRunsOnlyWhileThe, onDeviceHostingArrivesIn, runLocalRegion, shareOnWiFiLan, theShareAddressAppearsAfter, yourLocalRegion, entityLoginUrl, entityInviteCode]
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
        public static let addCustomGridAction = L10nKey(rawValue: "shell.login.add_custom_grid_action")
        public static let ambiguousGridHostMessage = L10nKey(rawValue: "shell.login.ambiguous_grid_host_message")
        public static let authenticatorCode = L10nKey(rawValue: "shell.login.authenticator_code")
        public static let biometricUnlockCancelled = L10nKey(rawValue: "shell.login.biometric_unlock_cancelled")
        public static let biometricUnlockFailed = L10nKey(rawValue: "shell.login.biometric_unlock_failed")
        public static let biometricUnlockLockout = L10nKey(rawValue: "shell.login.biometric_unlock_lockout")
        public static let biometricUnlockMismatch = L10nKey(rawValue: "shell.login.biometric_unlock_mismatch")
        public static let biometricUnlockNotFound = L10nKey(rawValue: "shell.login.biometric_unlock_not_found")
        public static let biometricUnlockReason = L10nKey(rawValue: "shell.login.biometric_unlock_reason")
        public static let biometricUnlockUnavailable = L10nKey(rawValue: "shell.login.biometric_unlock_unavailable")
        public static let clearSavedPassword = L10nKey(rawValue: "shell.login.clear_saved_password")
        public static let createAccount = L10nKey(rawValue: "shell.login.create_account")
        public static let customProfile = L10nKey(rawValue: "shell.login.custom_profile")
        public static let customRegionOrSlurl = L10nKey(rawValue: "shell.login.custom_region_or_slurl")
        public static let customStartLabel = L10nKey(rawValue: "shell.login.custom_start_label")
        public static let deleteCustomGridHint = L10nKey(rawValue: "shell.login.delete_custom_grid_hint")
        public static let destinationValue = L10nKey(rawValue: "shell.login.destination_value")
        public static let enterAValidRegionName = L10nKey(rawValue: "shell.login.enter_a_valid_region_name")
        public static let failedCheckDetails = L10nKey(rawValue: "shell.login.failed_check_details")
        public static let failedCouldNotConnect = L10nKey(rawValue: "shell.login.failed_could_not_connect")
        public static let failedTosRequired = L10nKey(rawValue: "shell.login.failed_tos_required")
        public static let failedUnknownError = L10nKey(rawValue: "shell.login.failed_unknown_error")
        public static let forgotPassword = L10nKey(rawValue: "shell.login.forgot_password")
        public static let grid = L10nKey(rawValue: "shell.login.grid")
        public static let hidePassword = L10nKey(rawValue: "shell.login.hide_password")
        public static let home = L10nKey(rawValue: "shell.login.home")
        public static let iAgreeToTheTerms = L10nKey(rawValue: "shell.login.i_agree_to_the_terms")
        public static let lastLocation = L10nKey(rawValue: "shell.login.last_location")
        public static let localRegionBackgroundStart = L10nKey(rawValue: "shell.login.local_region_background_start")
        public static let localRegionStartTimeout = L10nKey(rawValue: "shell.login.local_region_start_timeout")
        public static let logIn = L10nKey(rawValue: "shell.login.log_in")
        public static let loggingIn = L10nKey(rawValue: "shell.login.logging_in")
        public static let mismatchedGridHostWarning = L10nKey(rawValue: "shell.login.mismatched_grid_host_warning")
        public static let passwordsAreSentOnlyTo = L10nKey(rawValue: "shell.login.passwords_are_sent_only_to")
        public static let readTosGrid = L10nKey(rawValue: "shell.login.read_tos_grid")
        public static let readTosWebsite = L10nKey(rawValue: "shell.login.read_tos_website")
        public static let regionRegionXYZ = L10nKey(rawValue: "shell.login.region_region_x_y_z")
        public static let rememberMyNameOnThis = L10nKey(rawValue: "shell.login.remember_my_name_on_this")
        public static let savePasswordEncrypted = L10nKey(rawValue: "shell.login.save_password_encrypted")
        public static let savedAccounts = L10nKey(rawValue: "shell.login.saved_accounts")
        public static let savedPasswordBadge = L10nKey(rawValue: "shell.login.saved_password_badge")
        public static let sendBugReportSaved = L10nKey(rawValue: "shell.login.send_bug_report_saved")
        public static let restoreBackup = L10nKey(rawValue: "shell.login.restore_backup")
        public static let showPassword = L10nKey(rawValue: "shell.login.show_password")
        public static let startAt = L10nKey(rawValue: "shell.login.start_at")
        public static let switchToMatchedGrid = L10nKey(rawValue: "shell.login.switch_to_matched_grid")
        public static let unlockSavedPassword = L10nKey(rawValue: "shell.login.unlock_saved_password")
        public static let unrecognizedGridHostMessage = L10nKey(rawValue: "shell.login.unrecognized_grid_host_message")
        public static let unrecognizedGridHostWarning = L10nKey(rawValue: "shell.login.unrecognized_grid_host_warning")
        public static let verifyAndLogIn = L10nKey(rawValue: "shell.login.verify_and_log_in")
        public static let viewerVersion = L10nKey(rawValue: "shell.login.viewer_version")
        public static let clearDestinationHistory = L10nKey(rawValue: "shell.login.clear_destination_history")
        public static let favoritesSection = L10nKey(rawValue: "shell.login.favorites_section")
        public static let loginDestinationsSection = L10nKey(rawValue: "shell.login.login_destinations_section")
        public static let recentRegionsSection = L10nKey(rawValue: "shell.login.recent_regions_section")
        public static let showLoginDestinationsToggle = L10nKey(rawValue: "shell.login.show_login_destinations_toggle")
        public static let starterDestinationsSection = L10nKey(rawValue: "shell.login.starter_destinations_section")
        public static let allKeys: [L10nKey] = [addCustomGridAction, ambiguousGridHostMessage, authenticatorCode, biometricUnlockCancelled, biometricUnlockFailed, biometricUnlockLockout, biometricUnlockMismatch, biometricUnlockNotFound, biometricUnlockReason, biometricUnlockUnavailable, clearSavedPassword, createAccount, customProfile, customRegionOrSlurl, customStartLabel, deleteCustomGridHint, destinationValue, enterAValidRegionName, failedCheckDetails, failedCouldNotConnect, failedTosRequired, failedUnknownError, forgotPassword, grid, hidePassword, home, iAgreeToTheTerms, lastLocation, localRegionBackgroundStart, localRegionStartTimeout, logIn, loggingIn, mismatchedGridHostWarning, passwordsAreSentOnlyTo, readTosGrid, readTosWebsite, regionRegionXYZ, rememberMyNameOnThis, savePasswordEncrypted, savedAccounts, savedPasswordBadge, sendBugReportSaved, showPassword, startAt, switchToMatchedGrid, unlockSavedPassword, unrecognizedGridHostMessage, unrecognizedGridHostWarning, verifyAndLogIn, viewerVersion, clearDestinationHistory, favoritesSection, loginDestinationsSection, recentRegionsSection, showLoginDestinationsToggle, starterDestinationsSection, restoreBackup]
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
        public static let enforcementRlvaActive = L10nKey(rawValue: "shell.macro.enforcement_rlva_active")
        public static let enforcementRlvaDisabled = L10nKey(rawValue: "shell.macro.enforcement_rlva_disabled")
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
        public static let allKeys: [L10nKey] = [allowLslCommandsOnSummary, allowLslCommandsTitle, automationScript, automationScriptEditorA11y, automationScriptHeader, callbackRuleLine, callbacks, callbacksHeader, clearOutput, commandPlaceholder, commandPrefix, consoleTitle, enforcementRlvaActive, enforcementRlvaDisabled, errorFormat, lslCommandPrefixA11y, lslPrefix, maxStepsPerRun, noOnChatOnIm, noSavedScriptNote, nothingRunYetPrintLines, offIsTheSafeDefault, oneCommand, oneCommandDescription, oneCommandHeader, output, outputHeader, ranAtLoginBanner, refreshCallbacksA11y, refreshCallbacksHint, registeredBy, run, runScript, runSingleCommandA11y, runSingleCommandHint, runningEllipsis, runningScriptBanner, runningScriptEllipsis, runsOnceAsTheAutomation, saveFailedNote, saveScript, saveSettings, savedNote, scriptFileName, scriptFileNameA11y, settingsFileCoreFormat, settingsHeader, singleMacroCommandA11y, summaryBanner, summaryStatus]
    }

    public enum Logo {
        public static let defaultDescription = L10nKey(rawValue: "shell.logo.default_description")
        public static let fullDescription = L10nKey(rawValue: "shell.logo.full_description")
        public static let crystalLoading = L10nKey(rawValue: "shell.logo.crystal_loading")
        public static let crystalDescription = L10nKey(rawValue: "shell.logo.crystal_description")
        public static let teleportHeroDescription = L10nKey(rawValue: "shell.logo.teleport_hero_description")
        public static let allKeys: [L10nKey] = [defaultDescription, fullDescription, crystalLoading, crystalDescription, teleportHeroDescription]
    }

    public enum Minimap {
        public static let rotateWaitingHeading = L10nKey(rawValue: "shell.minimap.rotate_waiting_heading")
        public static let rotateA11y = L10nKey(rawValue: "shell.minimap.rotate_a11y")
        public static let rotateUnavailableA11y = L10nKey(rawValue: "shell.minimap.rotate_unavailable_a11y")
        public static let rangeRingsA11y = L10nKey(rawValue: "shell.minimap.range_rings_a11y")
        public static let leaderTag = L10nKey(rawValue: "shell.minimap.leader_tag")
        public static let markerDistanceA11y = L10nKey(rawValue: "shell.minimap.marker_distance_a11y")
        public static let leaderA11y = L10nKey(rawValue: "shell.minimap.leader_a11y")
        public static let aboveA11y = L10nKey(rawValue: "shell.minimap.above_a11y")
        public static let bearingElevationBadge = L10nKey(rawValue: "shell.minimap.bearing_elevation_badge")
        public static let autopilotActive = L10nKey(rawValue: "shell.minimap.autopilot_active")
        public static let autopilotAnnounceStopped = L10nKey(rawValue: "shell.minimap.autopilot_announce_stopped")
        public static let autopilotAnnounceFollowing = L10nKey(rawValue: "shell.minimap.autopilot_announce_following")
        public static let autopilotAnnounceWalkingTo = L10nKey(rawValue: "shell.minimap.autopilot_announce_walking_to")
        public static let autopilotAnnounceArrived = L10nKey(rawValue: "shell.minimap.autopilot_announce_arrived")
        public static let autopilotAnnounceWalkingToWaypoint = L10nKey(rawValue: "shell.minimap.autopilot_announce_walking_to_waypoint")
        public static let autopilotAnnounceWaypointEnded = L10nKey(rawValue: "shell.minimap.autopilot_announce_waypoint_ended")
        public static let belowA11y = L10nKey(rawValue: "shell.minimap.below_a11y")
        public static let offMapClampedA11y = L10nKey(rawValue: "shell.minimap.off_map_clamped_a11y")
        public static let canvasTitleA11y = L10nKey(rawValue: "shell.minimap.canvas_title_a11y")
        public static let canvasRegionA11y = L10nKey(rawValue: "shell.minimap.canvas_region_a11y")
        public static let canvasSpanA11y = L10nKey(rawValue: "shell.minimap.canvas_span_a11y")
        public static let orientationRotatedA11y = L10nKey(rawValue: "shell.minimap.orientation_rotated_a11y")
        public static let orientationNorthUpA11y = L10nKey(rawValue: "shell.minimap.orientation_north_up_a11y")
        public static let rangeRingsShownA11y = L10nKey(rawValue: "shell.minimap.range_rings_shown_a11y")
        public static let rangeRingsHiddenA11y = L10nKey(rawValue: "shell.minimap.range_rings_hidden_a11y")
        public static let cameraLookingA11y = L10nKey(rawValue: "shell.minimap.camera_looking_a11y")
        public static let nearestMarkerA11y = L10nKey(rawValue: "shell.minimap.nearest_marker_a11y")
        public static let zoomClose = L10nKey(rawValue: "shell.minimap.zoom_close")
        public static let zoomMedium = L10nKey(rawValue: "shell.minimap.zoom_medium")
        public static let zoomFar = L10nKey(rawValue: "shell.minimap.zoom_far")
        public static let kindYou = L10nKey(rawValue: "shell.minimap.kind_you")
        public static let kindFriend = L10nKey(rawValue: "shell.minimap.kind_friend")
        public static let kindResident = L10nKey(rawValue: "shell.minimap.kind_resident")
        public static let kindParty = L10nKey(rawValue: "shell.minimap.kind_party")
        public static let kindPing = L10nKey(rawValue: "shell.minimap.kind_ping")
        public static let kindWaypoint = L10nKey(rawValue: "shell.minimap.kind_waypoint")
        public static let ringWhisper = L10nKey(rawValue: "shell.minimap.ring_whisper")
        public static let ringChat = L10nKey(rawValue: "shell.minimap.ring_chat")
        public static let ringShout = L10nKey(rawValue: "shell.minimap.ring_shout")
        public static let statusLive = L10nKey(rawValue: "shell.minimap.status_live")
        public static let statusLiveVector = L10nKey(rawValue: "shell.minimap.status_live_vector")
        public static let statusLiveNoTiles = L10nKey(rawValue: "shell.minimap.status_live_no_tiles")
        public static let orientationNorthUp = L10nKey(rawValue: "shell.minimap.orientation_north_up")
        public static let orientationRotated = L10nKey(rawValue: "shell.minimap.orientation_rotated")
        public static let orientationHeadingUp = L10nKey(rawValue: "shell.minimap.orientation_heading_up")
        public static let markerRow = L10nKey(rawValue: "shell.minimap.marker_row")
        public static let waypointRowRegionDistance = L10nKey(rawValue: "shell.minimap.waypoint_row_region_distance")
        public static let waypointRowRegion = L10nKey(rawValue: "shell.minimap.waypoint_row_region")
        public static let waypointRowCoords = L10nKey(rawValue: "shell.minimap.waypoint_row_coords")
        public static let waypointRowSender = L10nKey(rawValue: "shell.minimap.waypoint_row_sender")
        public static let waypointRowDistance = L10nKey(rawValue: "shell.minimap.waypoint_row_distance")
        public static let residentName = L10nKey(rawValue: "shell.minimap.resident_name")
        public static let unknownName = L10nKey(rawValue: "shell.minimap.unknown_name")
        public static let unknownRegion = L10nKey(rawValue: "shell.minimap.unknown_region")
        public static let distanceMeters = L10nKey(rawValue: "shell.minimap.distance_meters")
        public static let waypointFlagLabel = L10nKey(rawValue: "shell.minimap.waypoint_flag_label")
        public static let clearWaypoint = L10nKey(rawValue: "shell.minimap.clear_waypoint")
        public static let goToRegionOrSlurl = L10nKey(rawValue: "shell.minimap.go_to_region_or_slurl")
        public static let markers = L10nKey(rawValue: "shell.minimap.markers")
        public static let mutedAvatarDotsArriveWith = L10nKey(rawValue: "shell.minimap.muted_avatar_dots_arrive_with")
        public static let noOtherAvatarsInThis = L10nKey(rawValue: "shell.minimap.no_other_avatars_in_this")
        public static let noWaypointPromoteAPing = L10nKey(rawValue: "shell.minimap.no_waypoint_promote_a_ping")
        public static let notConnected = L10nKey(rawValue: "shell.minimap.not_connected")
        public static let rangeRings = L10nKey(rawValue: "shell.minimap.range_rings")
        public static let propertyLines = L10nKey(rawValue: "shell.minimap.property_lines")
        public static let propertyLinesA11y = L10nKey(rawValue: "shell.minimap.property_lines_a11y")
        public static let propertyLinesShownA11y = L10nKey(rawValue: "shell.minimap.property_lines_shown_a11y")
        public static let parcelsForSale = L10nKey(rawValue: "shell.minimap.parcels_for_sale")
        public static let parcelsForSaleA11y = L10nKey(rawValue: "shell.minimap.parcels_for_sale_a11y")
        public static let parcelsForSaleShownA11y = L10nKey(rawValue: "shell.minimap.parcels_for_sale_shown_a11y")
        public static let region12812830Or = L10nKey(rawValue: "shell.minimap.region_128_128_30_or")
        public static let rotate = L10nKey(rawValue: "shell.minimap.rotate")
        public static let rotateArrivesWithThe3d = L10nKey(rawValue: "shell.minimap.rotate_arrives_with_the_3d")
        public static let selected = L10nKey(rawValue: "shell.minimap.selected")
        public static let teleportToASlurlDestination = L10nKey(rawValue: "shell.minimap.teleport_to_a_slurl_destination")
        public static let teleportToWaypoint = L10nKey(rawValue: "shell.minimap.teleport_to_waypoint")
        public static let teleportToWaypointArrivesWith = L10nKey(rawValue: "shell.minimap.teleport_to_waypoint_arrives_with")
        public static let theMinimapIsLiveOnly = L10nKey(rawValue: "shell.minimap.the_minimap_is_live_only")
        public static let you = L10nKey(rawValue: "shell.minimap.you")
        public static let miniRegionLabel = L10nKey(rawValue: "shell.minimap.mini_region_label")
        public static let miniPositionLabel = L10nKey(rawValue: "shell.minimap.mini_position_label")
        public static let miniHeadingLabel = L10nKey(rawValue: "shell.minimap.mini_heading_label")
        public static let miniDrawLabel = L10nKey(rawValue: "shell.minimap.mini_draw_label")
        public static let miniFooter = L10nKey(rawValue: "shell.minimap.mini_footer")
        public static let allKeys: [L10nKey] = [zoomClose, zoomMedium, zoomFar, kindYou, kindFriend, kindResident, kindParty, kindPing, kindWaypoint, ringWhisper, ringChat, ringShout, statusLive, statusLiveVector, statusLiveNoTiles, orientationNorthUp, orientationRotated, orientationHeadingUp, markerRow, waypointRowRegionDistance, waypointRowRegion, waypointRowCoords, waypointRowSender, waypointRowDistance, residentName, unknownName, unknownRegion, rotateWaitingHeading, rotateA11y, rotateUnavailableA11y, rangeRingsA11y, leaderTag, markerDistanceA11y, leaderA11y, aboveA11y, belowA11y, offMapClampedA11y, canvasTitleA11y, canvasRegionA11y, canvasSpanA11y, orientationRotatedA11y, orientationNorthUpA11y, rangeRingsShownA11y, rangeRingsHiddenA11y, cameraLookingA11y, nearestMarkerA11y, clearWaypoint, goToRegionOrSlurl, markers, mutedAvatarDotsArriveWith, noOtherAvatarsInThis, noWaypointPromoteAPing, notConnected, rangeRings, propertyLines, propertyLinesA11y, propertyLinesShownA11y, parcelsForSale, parcelsForSaleA11y, parcelsForSaleShownA11y, region12812830Or, rotate, rotateArrivesWithThe3d, selected, teleportToASlurlDestination, teleportToWaypoint, teleportToWaypointArrivesWith, theMinimapIsLiveOnly, you, distanceMeters, waypointFlagLabel, bearingElevationBadge, autopilotActive, autopilotAnnounceStopped, autopilotAnnounceFollowing, autopilotAnnounceWalkingTo, autopilotAnnounceArrived, autopilotAnnounceWalkingToWaypoint, autopilotAnnounceWaypointEnded, miniRegionLabel, miniPositionLabel, miniHeadingLabel, miniDrawLabel, miniFooter]
    }

    public enum More {
        public static let moreConversationsCount = L10nKey(rawValue: "shell.more.conversations_count")
        public static let moreGroupThreadsCount = L10nKey(rawValue: "shell.more.group_threads_count")
        public static let moreGroupsCount = L10nKey(rawValue: "shell.more.groups_count")
        public static let moreImThreadsCount = L10nKey(rawValue: "shell.more.im_threads_count")
        public static let moreLogChannelsCount = L10nKey(rawValue: "shell.more.log_channels_count")
        public static let myProfileBioPicksClassifieds = L10nKey(rawValue: "shell.more.my_profile_bio_picks_classifieds")
        public static let allKeys: [L10nKey] = [moreConversationsCount, moreGroupThreadsCount, moreGroupsCount, moreImThreadsCount, moreLogChannelsCount, myProfileBioPicksClassifieds]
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

    public enum NotecardAssetType {
        public static let animation = L10nKey(rawValue: "notecard_asset_type_animation")
        public static let bodyPart = L10nKey(rawValue: "notecard_asset_type_body_part")
        public static let callingCard = L10nKey(rawValue: "notecard_asset_type_calling_card")
        public static let clothing = L10nKey(rawValue: "notecard_asset_type_clothing")
        public static let folder = L10nKey(rawValue: "notecard_asset_type_folder")
        public static let gesture = L10nKey(rawValue: "notecard_asset_type_gesture")
        public static let item = L10nKey(rawValue: "notecard_asset_type_item")
        public static let landmark = L10nKey(rawValue: "notecard_asset_type_landmark")
        public static let material = L10nKey(rawValue: "notecard_asset_type_material")
        public static let mesh = L10nKey(rawValue: "notecard_asset_type_mesh")
        public static let notecard = L10nKey(rawValue: "notecard_asset_type_notecard")
        public static let object = L10nKey(rawValue: "notecard_asset_type_object")
        public static let script = L10nKey(rawValue: "notecard_asset_type_script")
        public static let settings = L10nKey(rawValue: "notecard_asset_type_settings")
        public static let sound = L10nKey(rawValue: "notecard_asset_type_sound")
        public static let texture = L10nKey(rawValue: "notecard_asset_type_texture")
        public static let allKeys: [L10nKey] = [animation, bodyPart, callingCard, clothing, folder, gesture, item, landmark, material, mesh, notecard, object, script, settings, sound, texture]
    }

    public enum Notifications {
        public static let bellDoNotDisturbCd = L10nKey(rawValue: "shell.notifications.bell_do_not_disturb_cd")
        public static let bellSecurityWarningCd = L10nKey(rawValue: "shell.notifications.bell_security_warning_cd")
        public static let bellUnreadCd = L10nKey(rawValue: "shell.notifications.bell_unread_cd")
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
        public static let groupNoticeFallback = L10nKey(rawValue: "social_info_group_notice_fallback")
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
        public static let webLinkInChat = L10nKey(rawValue: "shell.notifications.web_link_in_chat")
        public static let webLinkRequestTitle = L10nKey(rawValue: "shell.notifications.web_link_request_title")
        public static let macOsNotificationSettings = L10nKey(rawValue: "shell.notifications.macos_notification_settings")
        public static let macOsNotificationSettingsSubtitle = L10nKey(rawValue: "shell.notifications.macos_notification_settings_subtitle")
        public static let macOsSystemNotificationsBody = L10nKey(rawValue: "shell.notifications.macos_system_notifications_body")
        public static let scriptPermissionRequest = L10nKey(rawValue: "shell.notifications.script_permission_request")
        public static let scriptCautionAnnouncement = L10nKey(rawValue: "social_script_caution_announcement")
        public static let allKeys: [L10nKey] = [groupNoticeFallback, scriptCautionAnnouncement, bellDoNotDisturbCd, bellSecurityWarningCd, bellUnreadCd, blockedUnsafeLink, clearRead, deny, denyPermission, destinationHost, dndSummary, doNotDisturb, externalBrowserNotice, filterPicker, grant, iosBackgroundPowerStatus, iosNotificationSettings, iosNotificationSettingsHint, markRead, notificationCategories, objectField, openLink, ownerField, requestedField, scriptedObject, securityWarningTitle, systemNotifications, systemNotificationsBody, title, unknownOwner, unreadA11y, webLinkInChat, webLinkRequestTitle, macOsNotificationSettings, macOsNotificationSettingsSubtitle, macOsSystemNotificationsBody, scriptPermissionRequest]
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
        public static let addItemToOutfit = L10nKey(rawValue: "shell.outfits.add_item_to_outfit")
        public static let addItemToOutfitA11y = L10nKey(rawValue: "shell.outfits.add_item_to_outfit_a11y")
        public static let addToOutfit = L10nKey(rawValue: "shell.outfits.add_to_outfit")
        public static let addToOutfitA11y = L10nKey(rawValue: "shell.outfits.add_to_outfit_a11y")
        public static let allCount = L10nKey(rawValue: "shell.outfits.all_count")
        public static let appearanceXmlExport = L10nKey(rawValue: "shell.outfits.appearance_xml_export")
        public static let appearanceXmlExportFailed = L10nKey(rawValue: "shell.outfits.appearance_xml_export_failed")
        public static let appearanceXmlExportSuccess = L10nKey(rawValue: "shell.outfits.appearance_xml_export_success")
        public static let appearanceXmlImport = L10nKey(rawValue: "shell.outfits.appearance_xml_import")
        public static let appearanceXmlImportApplied = L10nKey(rawValue: "shell.outfits.appearance_xml_import_applied")
        public static let appearanceXmlImportApplyButton = L10nKey(rawValue: "shell.outfits.appearance_xml_import_apply_button")
        public static let appearanceXmlImportCategoryHeader = L10nKey(rawValue: "shell.outfits.appearance_xml_import_category_header")
        public static let appearanceXmlImportCloseCd = L10nKey(rawValue: "shell.outfits.appearance_xml_import_close_cd")
        public static let appearanceXmlImportCollapseCatCd = L10nKey(rawValue: "shell.outfits.appearance_xml_import_collapse_cat_cd")
        public static let appearanceXmlImportCounts = L10nKey(rawValue: "shell.outfits.appearance_xml_import_counts")
        public static let appearanceXmlImportDismissErrorCd = L10nKey(rawValue: "shell.outfits.appearance_xml_import_dismiss_error_cd")
        public static let appearanceXmlImportEmptyInput = L10nKey(rawValue: "shell.outfits.appearance_xml_import_empty_input")
        public static let appearanceXmlImportEmptyParams = L10nKey(rawValue: "shell.outfits.appearance_xml_import_empty_params")
        public static let appearanceXmlImportExpandCatCd = L10nKey(rawValue: "shell.outfits.appearance_xml_import_expand_cat_cd")
        public static let appearanceXmlImportInvalidSchema = L10nKey(rawValue: "shell.outfits.appearance_xml_import_invalid_schema")
        public static let appearanceXmlImportMalformed = L10nKey(rawValue: "shell.outfits.appearance_xml_import_malformed")
        public static let appearanceXmlImportNoChanges = L10nKey(rawValue: "shell.outfits.appearance_xml_import_no_changes")
        public static let appearanceXmlImportNoModifyNotice = L10nKey(rawValue: "shell.outfits.appearance_xml_import_no_modify_notice")
        public static let appearanceXmlImportPreviewTitle = L10nKey(rawValue: "shell.outfits.appearance_xml_import_preview_title")
        public static let appearanceXmlImportReadError = L10nKey(rawValue: "shell.outfits.appearance_xml_import_read_error")
        public static let appearanceXmlImportSexChangeToFemale = L10nKey(rawValue: "shell.outfits.appearance_xml_import_sex_change_to_female")
        public static let appearanceXmlImportSexChangeToMale = L10nKey(rawValue: "shell.outfits.appearance_xml_import_sex_change_to_male")
        public static let appearanceXmlImportTooLarge = L10nKey(rawValue: "shell.outfits.appearance_xml_import_too_large")
        public static let appearanceXmlImportUnsupportedVersion = L10nKey(rawValue: "shell.outfits.appearance_xml_import_unsupported_version")
        public static let arcAboveLimit = L10nKey(rawValue: "shell.outfits.arc_above_limit")
        public static let arcCeilingTris = L10nKey(rawValue: "shell.outfits.arc_ceiling_tris")
        public static let arcItemBadge = L10nKey(rawValue: "shell.outfits.arc_item_badge")
        public static let arcOverCeilingTris = L10nKey(rawValue: "shell.outfits.arc_over_ceiling_tris")
        public static let arcScore = L10nKey(rawValue: "shell.outfits.arc_score")
        public static let arcSort = L10nKey(rawValue: "shell.outfits.arc_sort")
        public static let arcSortA11y = L10nKey(rawValue: "shell.outfits.arc_sort_a11y")
        public static let arcTrisOnly = L10nKey(rawValue: "shell.outfits.arc_tris_only")
        public static let arcUnavailable = L10nKey(rawValue: "shell.outfits.arc_unavailable")
        public static let arcUnlimited = L10nKey(rawValue: "shell.outfits.arc_unlimited")
        public static let arcWithinLimit = L10nKey(rawValue: "shell.outfits.arc_within_limit")
        public static let attachment = L10nKey(rawValue: "shell.outfits.attachment")
        public static let attachmentsCount = L10nKey(rawValue: "shell.outfits.attachments_count")
        public static let bodyShape = L10nKey(rawValue: "shell.outfits.body_shape")
        public static let bodyShapeSaveUnavailable = L10nKey(rawValue: "shell.outfits.body_shape_save_unavailable")
        public static let bom = L10nKey(rawValue: "shell.outfits.bom")
        public static let captureViewportThumbnail = L10nKey(rawValue: "shell.outfits.capture_viewport_thumbnail")
        public static let capturedThumbnailPreviewA11y = L10nKey(rawValue: "shell.outfits.captured_thumbnail_preview_a11y")
        public static let capturingViewportSnapshot = L10nKey(rawValue: "shell.outfits.capturing_viewport_snapshot")
        public static let clearSearchA11y = L10nKey(rawValue: "shell.outfits.clear_search_a11y")
        public static let closeLookbookA11y = L10nKey(rawValue: "shell.outfits.close_lookbook_a11y")
        public static let currentlyActiveOutfitA11y = L10nKey(rawValue: "shell.outfits.currently_active_outfit_a11y")
        public static let currentlyWornCount = L10nKey(rawValue: "shell.outfits.currently_worn_count")
        public static let deleteFailed = L10nKey(rawValue: "shell.outfits.delete_failed")
        public static let deleteMessage = L10nKey(rawValue: "shell.outfits.delete_message")
        public static let deleteOutfit = L10nKey(rawValue: "shell.outfits.delete_outfit")
        public static let deletePermanently = L10nKey(rawValue: "shell.outfits.delete_permanently")
        public static let deletedOutfit = L10nKey(rawValue: "shell.outfits.deleted_outfit")
        public static let detach = L10nKey(rawValue: "shell.outfits.detach")
        public static let dismissNoticeA11y = L10nKey(rawValue: "shell.outfits.dismiss_notice_a11y")
        public static let edit = L10nKey(rawValue: "shell.outfits.edit")
        public static let editBodyShape = L10nKey(rawValue: "shell.outfits.edit_body_shape")
        public static let editShapeA11y = L10nKey(rawValue: "shell.outfits.edit_shape_a11y")
        public static let editWearableA11y = L10nKey(rawValue: "shell.outfits.edit_wearable_a11y")
        public static let errorRebakeUnavailable = L10nKey(rawValue: "shell.outfits.error_rebake_unavailable")
        public static let errorShapeSyncFailed = L10nKey(rawValue: "shell.outfits.error_shape_sync_failed")
        public static let filterByName = L10nKey(rawValue: "shell.outfits.filter_by_name")
        public static let findOriginalA11y = L10nKey(rawValue: "shell.outfits.find_original_a11y")
        public static let folderEmpty = L10nKey(rawValue: "shell.outfits.folder_empty")
        public static let inOutfit = L10nKey(rawValue: "shell.outfits.in_outfit")
        public static let itemCountMany = L10nKey(rawValue: "shell.outfits.item_count_many")
        public static let itemCountOne = L10nKey(rawValue: "shell.outfits.item_count_one")
        public static let itemDetached = L10nKey(rawValue: "shell.outfits.item_detached")
        public static let lookbookThumbnailSection = L10nKey(rawValue: "shell.outfits.lookbook_thumbnail_section")
        public static let manageFolder = L10nKey(rawValue: "shell.outfits.manage_folder")
        public static let moveToTrash = L10nKey(rawValue: "shell.outfits.move_to_trash")
        public static let moveToTrashFailed = L10nKey(rawValue: "shell.outfits.move_to_trash_failed")
        public static let movedToTrash = L10nKey(rawValue: "shell.outfits.moved_to_trash")
        public static let myOutfitsCount = L10nKey(rawValue: "shell.outfits.my_outfits_count")
        public static let newOutfitNameA11y = L10nKey(rawValue: "shell.outfits.new_outfit_name_a11y")
        public static let newOutfitPlaceholder = L10nKey(rawValue: "shell.outfits.new_outfit_placeholder")
        public static let noAdditionalAttachments = L10nKey(rawValue: "shell.outfits.no_additional_attachments")
        public static let noItemsInOutfit = L10nKey(rawValue: "shell.outfits.no_items_in_outfit")
        public static let noSavedOutfits = L10nKey(rawValue: "shell.outfits.no_saved_outfits")
        public static let noWornWearables = L10nKey(rawValue: "shell.outfits.no_worn_wearables")
        public static let openActionsA11y = L10nKey(rawValue: "shell.outfits.open_actions_a11y")
        public static let outfitItemsCount = L10nKey(rawValue: "shell.outfits.outfit_items_count")
        public static let outfitName = L10nKey(rawValue: "shell.outfits.outfit_name")
        public static let overwriteOutfitAction = L10nKey(rawValue: "shell.outfits.overwrite_outfit_action")
        public static let overwriteOutfitMessage = L10nKey(rawValue: "shell.outfits.overwrite_outfit_message")
        public static let pinnedCount = L10nKey(rawValue: "shell.outfits.pinned_count")
        public static let refreshOutfits = L10nKey(rawValue: "shell.outfits.refresh_outfits")
        public static let refreshThumbnail = L10nKey(rawValue: "shell.outfits.refresh_thumbnail")
        public static let removeFromSlot = L10nKey(rawValue: "shell.outfits.remove_from_slot")
        public static let removeItemFromOutfitA11y = L10nKey(rawValue: "shell.outfits.remove_item_from_outfit_a11y")
        public static let rename = L10nKey(rawValue: "shell.outfits.rename")
        public static let renameFailed = L10nKey(rawValue: "shell.outfits.rename_failed")
        public static let renameOutfit = L10nKey(rawValue: "shell.outfits.rename_outfit")
        public static let renamePrompt = L10nKey(rawValue: "shell.outfits.rename_prompt")
        public static let renamedOutfit = L10nKey(rawValue: "shell.outfits.renamed_outfit")
        public static let replaceDescription = L10nKey(rawValue: "shell.outfits.replace_description")
        public static let required = L10nKey(rawValue: "shell.outfits.required")
        public static let requiredBodyPartNote = L10nKey(rawValue: "shell.outfits.required_body_part_note")
        public static let wornLayer = L10nKey(rawValue: "outfits_worn_layer")
        public static let wornRequiredBodyPart = L10nKey(rawValue: "outfits_worn_required_body_part")
        public static let saveAs = L10nKey(rawValue: "shell.outfits.save_as")
        public static let saveAsLookbookA11y = L10nKey(rawValue: "shell.outfits.save_as_lookbook_a11y")
        public static let saveAsNewOutfit = L10nKey(rawValue: "shell.outfits.save_as_new_outfit")
        public static let saveCurrentLookHere = L10nKey(rawValue: "shell.outfits.save_current_look_here")
        public static let saveCurrentOutfit = L10nKey(rawValue: "shell.outfits.save_current_outfit")
        public static let saveOutfitMessage = L10nKey(rawValue: "shell.outfits.save_outfit_message")
        public static let saveToActiveOutfit = L10nKey(rawValue: "shell.outfits.save_to_active_outfit")
        public static let syncInProgress = L10nKey(rawValue: "shell.outfits.sync_in_progress")
        public static let takeOff = L10nKey(rawValue: "shell.outfits.take_off")
        public static let takeOffOutfit = L10nKey(rawValue: "shell.outfits.take_off_outfit")
        public static let takeOffOutfitDescription = L10nKey(rawValue: "shell.outfits.take_off_outfit_description")
        public static let takeOffSlotA11y = L10nKey(rawValue: "shell.outfits.take_off_slot_a11y")
        public static let thumbnailForA11y = L10nKey(rawValue: "shell.outfits.thumbnail_for_a11y")
        public static let thumbnailPlaceholderA11y = L10nKey(rawValue: "shell.outfits.thumbnail_placeholder_a11y")
        public static let title = L10nKey(rawValue: "shell.outfits.title")
        public static let unsavedBadge = L10nKey(rawValue: "shell.outfits.unsaved_badge")
        public static let unsavedBadgeA11y = L10nKey(rawValue: "shell.outfits.unsaved_badge_a11y")
        public static let updatingOutfit = L10nKey(rawValue: "shell.outfits.updating_outfit")
        public static let updatingFolderStatus = L10nKey(rawValue: "shell.outfits.updating_folder_status")
        public static let wear = L10nKey(rawValue: "shell.outfits.wear")
        public static let wearA11y = L10nKey(rawValue: "shell.outfits.wear_a11y")
        public static let wearHintA11y = L10nKey(rawValue: "shell.outfits.wear_hint_a11y")
        public static let wearReplace = L10nKey(rawValue: "shell.outfits.wear_replace")
        public static let noMatchingWearables = L10nKey(rawValue: "shell.outfits.no_matching_wearables")
        public static let noPinnedOutfits = L10nKey(rawValue: "shell.outfits.no_pinned_outfits")
        public static let noWearableItemsLoaded = L10nKey(rawValue: "shell.outfits.no_wearable_items_loaded")
        public static let openWorldViewportForThumbnail = L10nKey(rawValue: "shell.outfits.open_world_viewport_for_thumbnail")
        public static let pinToLookbookTop = L10nKey(rawValue: "shell.outfits.pin_to_lookbook_top")
        public static let pinToTop = L10nKey(rawValue: "shell.outfits.pin_to_top")
        public static let replaceOutfitItemsDetail = L10nKey(rawValue: "shell.outfits.replace_outfit_items_detail")
        public static let switchToListView = L10nKey(rawValue: "shell.outfits.switch_to_list_view")
        public static let switchToLookbookGridView = L10nKey(rawValue: "shell.outfits.switch_to_lookbook_grid_view")
        public static let unpin = L10nKey(rawValue: "shell.outfits.unpin")
        public static let unpinFromLookbookTop = L10nKey(rawValue: "shell.outfits.unpin_from_lookbook_top")
        public static let updateActiveOutfitDetail = L10nKey(rawValue: "shell.outfits.update_active_outfit_detail")
        public static let bodyAttachmentsCount = L10nKey(rawValue: "shell.outfits.body_attachments_count")
        public static let detachAllAttachments = L10nKey(rawValue: "shell.outfits.detach_all_attachments")
        public static let detachAllAttachmentsConfirmMessage = L10nKey(rawValue: "shell.outfits.detach_all_attachments_confirm_message")
        public static let detachAllHuds = L10nKey(rawValue: "shell.outfits.detach_all_huds")
        public static let detachAllHudsConfirmMessage = L10nKey(rawValue: "shell.outfits.detach_all_huds_confirm_message")
        public static let move = L10nKey(rawValue: "shell.outfits.move")
        public static let moveAttachmentTitle = L10nKey(rawValue: "shell.outfits.move_attachment_title")
        public static let noBodyAttachments = L10nKey(rawValue: "shell.outfits.no_body_attachments")
        public static let noWornHuds = L10nKey(rawValue: "shell.outfits.no_worn_huds")
        public static let wornHudsCount = L10nKey(rawValue: "shell.outfits.worn_huds_count")
        public static let allKeys: [L10nKey] = [appearanceXmlExport, appearanceXmlExportFailed, appearanceXmlExportSuccess, appearanceXmlImport, appearanceXmlImportApplied, appearanceXmlImportApplyButton, appearanceXmlImportCategoryHeader, appearanceXmlImportCloseCd, appearanceXmlImportCollapseCatCd, appearanceXmlImportCounts, appearanceXmlImportDismissErrorCd, appearanceXmlImportEmptyInput, appearanceXmlImportEmptyParams, appearanceXmlImportExpandCatCd, appearanceXmlImportInvalidSchema, appearanceXmlImportMalformed, appearanceXmlImportNoChanges, appearanceXmlImportNoModifyNotice, appearanceXmlImportPreviewTitle, appearanceXmlImportReadError, appearanceXmlImportSexChangeToFemale, appearanceXmlImportSexChangeToMale, appearanceXmlImportTooLarge, appearanceXmlImportUnsupportedVersion, addDescription, addItemToOutfit, addItemToOutfitA11y, addToOutfit, addToOutfitA11y, allCount, arcAboveLimit, arcCeilingTris, arcItemBadge, arcOverCeilingTris, arcScore, arcSort, arcSortA11y, arcTrisOnly, arcUnavailable, arcUnlimited, arcWithinLimit, attachment, attachmentsCount, bodyAttachmentsCount, bodyShape, bodyShapeSaveUnavailable, bom, captureViewportThumbnail, capturedThumbnailPreviewA11y, capturingViewportSnapshot, clearSearchA11y, closeLookbookA11y, currentlyActiveOutfitA11y, currentlyWornCount, deleteFailed, deleteMessage, deleteOutfit, deletePermanently, deletedOutfit, detach, detachAllAttachments, detachAllAttachmentsConfirmMessage, detachAllHuds, detachAllHudsConfirmMessage, dismissNoticeA11y, edit, editBodyShape, editShapeA11y, editWearableA11y, errorRebakeUnavailable, errorShapeSyncFailed, filterByName, findOriginalA11y, folderEmpty, inOutfit, itemCountMany, itemCountOne, itemDetached, lookbookThumbnailSection, manageFolder, move, moveAttachmentTitle, moveToTrash, moveToTrashFailed, movedToTrash, myOutfitsCount, newOutfitNameA11y, newOutfitPlaceholder, noAdditionalAttachments, noBodyAttachments, noItemsInOutfit, noSavedOutfits, noWornHuds, noWornWearables, openActionsA11y, outfitItemsCount, outfitName, overwriteOutfitAction, overwriteOutfitMessage, pinnedCount, refreshOutfits, refreshThumbnail, removeFromSlot, removeItemFromOutfitA11y, rename, renameFailed, renameOutfit, renamePrompt, renamedOutfit, replaceDescription, required, requiredBodyPartNote, wornLayer, wornRequiredBodyPart, saveAs, saveAsLookbookA11y, saveAsNewOutfit, saveCurrentLookHere, saveCurrentOutfit, saveOutfitMessage, saveToActiveOutfit, syncInProgress, takeOff, takeOffOutfit, takeOffOutfitDescription, takeOffSlotA11y, thumbnailForA11y, thumbnailPlaceholderA11y, title, unsavedBadge, unsavedBadgeA11y, updatingOutfit, updatingFolderStatus, wear, wearA11y, wearHintA11y, wearReplace, wornHudsCount, noMatchingWearables, noPinnedOutfits, noWearableItemsLoaded, openWorldViewportForThumbnail, pinToLookbookTop, pinToTop, replaceOutfitItemsDetail, switchToListView, switchToLookbookGridView, unpin, unpinFromLookbookTop, updateActiveOutfitDetail]
    }

    public enum Payment {
        public static let biometricConfirmSummary = L10nKey(rawValue: "shell.payment.biometric_confirm_summary")
        public static let biometricConfirmTitle = L10nKey(rawValue: "shell.payment.biometric_confirm_title")
        public static let biometricLaunchFailed = L10nKey(rawValue: "shell_biometric_launch_failed")
        public static let biometricThresholdAmount = L10nKey(rawValue: "shell.payment.biometric_threshold_amount")
        public static let biometricThresholdEvery = L10nKey(rawValue: "shell.payment.biometric_threshold_every")
        public static let biometricThresholdTitle = L10nKey(rawValue: "shell.payment.biometric_threshold_title")
        public static let biometricUnavailableNote = L10nKey(rawValue: "shell.payment.biometric_unavailable_note")
        public static let currentBalance = L10nKey(rawValue: "shell.payment.current_balance")
        public static let customLAmount = L10nKey(rawValue: "shell.payment.custom_l_amount")
        public static let ledgerAmount = L10nKey(rawValue: "shell.payment.ledger_amount")
        public static let loadingPayPrices = L10nKey(rawValue: "shell.payment.loading_pay_prices")
        public static let noPaymentsYetThisSession = L10nKey(rawValue: "shell.payment.no_payments_yet_this_session")
        public static let objectLoadFailed = L10nKey(rawValue: "payment.object.load_failed")
        public static let owner = L10nKey(rawValue: "shell.payment.owner")
        public static let paymentNoteOptional = L10nKey(rawValue: "shell.payment.payment_note_optional")
        public static let pleaseConfirmExactPaymentDetails = L10nKey(rawValue: "shell.payment.please_confirm_exact_payment_details")
        public static let projectedBalance = L10nKey(rawValue: "shell.payment.projected_balance")
        public static let spendGuardrailAcknowledge = L10nKey(rawValue: "shell.payment.spend_guardrail_acknowledge")
        public static let thisObjectHasHiddenAll = L10nKey(rawValue: "shell.payment.this_object_has_hidden_all")
        public static let transferDisabled = L10nKey(rawValue: "payment.transfer.disabled")
        public static let yourBalance = L10nKey(rawValue: "shell.payment.your_balance")
        public static let dailyCapA11y = L10nKey(rawValue: "shell.payment.daily_cap_a11y")
        public static let dailyCapDisabledLabel = L10nKey(rawValue: "shell.payment.daily_cap_disabled_label")
        public static let duplicateWindowA11y = L10nKey(rawValue: "shell.payment.duplicate_window_a11y")
        public static let duplicateWindowDisabledLabel = L10nKey(rawValue: "shell.payment.duplicate_window_disabled_label")
        public static let enforcementModeHeader = L10nKey(rawValue: "shell.payment.enforcement_mode_header")
        public static let limitsSavedPerAccount = L10nKey(rawValue: "shell.payment.limits_saved_per_account")
        public static let noDailyCapSet = L10nKey(rawValue: "shell.payment.no_daily_cap_set")
        public static let remainingDailyAllowance = L10nKey(rawValue: "shell.payment.remaining_daily_allowance")
        public static let resetToDefaults = L10nKey(rawValue: "shell.payment.reset_to_defaults")
        public static let reviewSpendGuardrails = L10nKey(rawValue: "shell.payment.review_spend_guardrails")
        public static let saveSpendGuardrails = L10nKey(rawValue: "shell.payment.save_spend_guardrails")
        public static let singlePaymentLimitA11y = L10nKey(rawValue: "shell.payment.single_payment_limit_a11y")
        public static let singlePaymentLimitDisabledLabel = L10nKey(rawValue: "shell.payment.single_payment_limit_disabled_label")
        public static let spendGuardrails = L10nKey(rawValue: "shell.payment.spend_guardrails")
        public static let spendLimitsFooter = L10nKey(rawValue: "shell.payment.spend_limits_footer")
        public static let spendLimitsHeader = L10nKey(rawValue: "shell.payment.spend_limits_header")
        public static let todaysActivityHeader = L10nKey(rawValue: "shell.payment.todays_activity_header")
        public static let todaysOutgoingSpend = L10nKey(rawValue: "shell.payment.todays_outgoing_spend")
        public static let historyClearFilters = L10nKey(rawValue: "shell.payment.history_clear_filters")
        public static let historyCopyCsv = L10nKey(rawValue: "shell.payment.history_copy_csv")
        public static let historyCsvCopied = L10nKey(rawValue: "shell.payment.history_csv_copied")
        public static let historyExportCsv = L10nKey(rawValue: "shell.payment.history_export_csv")
        public static let historyFilterAll = L10nKey(rawValue: "shell.payment.history_filter_all")
        public static let historyFilterFailedOnly = L10nKey(rawValue: "shell.payment.history_filter_failed_only")
        public static let historyFilterIncoming = L10nKey(rawValue: "shell.payment.history_filter_incoming")
        public static let historyFilterOutgoing = L10nKey(rawValue: "shell.payment.history_filter_outgoing")
        public static let historyFilterSystem = L10nKey(rawValue: "shell.payment.history_filter_system")
        public static let historyNoMatchingTransactions = L10nKey(rawValue: "shell.payment.history_no_matching_transactions")
        public static let historySearchLabel = L10nKey(rawValue: "shell.payment.history_search_label")
        public static let historySearchPlaceholder = L10nKey(rawValue: "shell.payment.history_search_placeholder")
        public static let historyTotalNet = L10nKey(rawValue: "shell.payment.history_total_net")
        public static let historyTotalPaid = L10nKey(rawValue: "shell.payment.history_total_paid")
        public static let historyTotalReceived = L10nKey(rawValue: "shell.payment.history_total_received")
        public static let allKeys: [L10nKey] = [biometricConfirmSummary, biometricConfirmTitle, biometricLaunchFailed, biometricThresholdAmount, biometricThresholdEvery, biometricThresholdTitle, biometricUnavailableNote, currentBalance, customLAmount, ledgerAmount, loadingPayPrices, noPaymentsYetThisSession, objectLoadFailed, owner, paymentNoteOptional, pleaseConfirmExactPaymentDetails, projectedBalance, spendGuardrailAcknowledge, thisObjectHasHiddenAll, transferDisabled, yourBalance, dailyCapA11y, dailyCapDisabledLabel, duplicateWindowA11y, duplicateWindowDisabledLabel, enforcementModeHeader, limitsSavedPerAccount, noDailyCapSet, remainingDailyAllowance, resetToDefaults, reviewSpendGuardrails, saveSpendGuardrails, singlePaymentLimitA11y, singlePaymentLimitDisabledLabel, spendGuardrails, spendLimitsFooter, spendLimitsHeader, todaysActivityHeader, todaysOutgoingSpend, historyClearFilters, historyCopyCsv, historyCsvCopied, historyExportCsv, historyFilterAll, historyFilterFailedOnly, historyFilterIncoming, historyFilterOutgoing, historyFilterSystem, historyNoMatchingTransactions, historySearchLabel, historySearchPlaceholder, historyTotalNet, historyTotalPaid, historyTotalReceived]
    }

    public enum Desktop {
        public static let camHud = L10nKey(rawValue: "shell.desktop.cam_hud")
        public static let floaterOpen = L10nKey(rawValue: "shell.desktop.floater_open")
        public static let nearbyChatPlaceholder = L10nKey(rawValue: "shell.desktop.nearby_chat_placeholder")
        public static let sayButton = L10nKey(rawValue: "shell.desktop.say_button")
        public static let themeStudio = L10nKey(rawValue: "shell.desktop.theme_studio")
        public static let menuItemFileUpload = L10nKey(rawValue: "shell.desktop.menu_item_file_upload")
        public static let menuItemFileSnapshot = L10nKey(rawValue: "shell.desktop.menu_item_file_snapshot")
        public static let menuItemFilePreferences = L10nKey(rawValue: "shell.desktop.menu_item_file_preferences")
        public static let menuItemFileAppearance = L10nKey(rawValue: "shell.desktop.menu_item_file_appearance")
        public static let menuItemFileLogout = L10nKey(rawValue: "shell.desktop.menu_item_file_logout")
        public static let menuItemEditUndo = L10nKey(rawValue: "shell.desktop.menu_item_edit_undo")
        public static let menuItemEditRedo = L10nKey(rawValue: "shell.desktop.menu_item_edit_redo")
        public static let menuItemEditProfile = L10nKey(rawValue: "shell.desktop.menu_item_edit_profile")
        public static let menuItemEditOutfits = L10nKey(rawValue: "shell.desktop.menu_item_edit_outfits")
        public static let menuItemEditAo = L10nKey(rawValue: "shell.desktop.menu_item_edit_ao")
        public static let menuItemEditGestures = L10nKey(rawValue: "shell.desktop.menu_item_edit_gestures")
        public static let menuItemWorldTeleportHome = L10nKey(rawValue: "shell.desktop.menu_item_world_teleport_home")
        public static let menuItemWorldMap = L10nKey(rawValue: "shell.desktop.menu_item_world_map")
        public static let menuItemWorldMinimap = L10nKey(rawValue: "shell.desktop.menu_item_world_minimap")
        public static let menuItemWorldPlaces = L10nKey(rawValue: "shell.desktop.menu_item_world_places")
        public static let menuItemWorldFly = L10nKey(rawValue: "shell.desktop.menu_item_world_fly")
        public static let menuItemWorldSit = L10nKey(rawValue: "shell.desktop.menu_item_world_sit")
        public static let menuItemWorldEnvironment = L10nKey(rawValue: "shell.desktop.menu_item_world_environment")
        public static let menuItemWorldParcel = L10nKey(rawValue: "shell.desktop.menu_item_world_parcel")
        public static let menuItemBuildTools = L10nKey(rawValue: "shell.desktop.menu_item_build_tools")
        public static let menuItemBuildFocus = L10nKey(rawValue: "shell.desktop.menu_item_build_focus")
        public static let menuItemBuildMove = L10nKey(rawValue: "shell.desktop.menu_item_build_move")
        public static let menuItemBuildRotate = L10nKey(rawValue: "shell.desktop.menu_item_build_rotate")
        public static let menuItemBuildStretch = L10nKey(rawValue: "shell.desktop.menu_item_build_stretch")
        public static let menuItemBuildScriptDebug = L10nKey(rawValue: "shell.desktop.menu_item_build_script_debug")
        public static let menuItemBuildAreaSearch = L10nKey(rawValue: "shell.desktop.menu_item_build_area_search")
        public static let menuItemHelpShortcuts = L10nKey(rawValue: "shell.desktop.menu_item_help_shortcuts")
        public static let menuItemHelpDiagnostics = L10nKey(rawValue: "shell.desktop.menu_item_help_diagnostics")
        public static let menuItemHelpAvatarHealth = L10nKey(rawValue: "shell.desktop.menu_item_help_avatar_health")
        public static let menuItemHelpCache = L10nKey(rawValue: "shell.desktop.menu_item_help_cache")
        public static let menuItemHelpAbout = L10nKey(rawValue: "shell.desktop.menu_item_help_about")
        public static let dockFly = L10nKey(rawValue: "shell.desktop.dock_fly")
        public static let dockFlyCd = L10nKey(rawValue: "shell.desktop.dock_fly_cd")
        public static let dockSit = L10nKey(rawValue: "shell.desktop.dock_sit")
        public static let dockSitCd = L10nKey(rawValue: "shell.desktop.dock_sit_cd")
        public static let dockSnap = L10nKey(rawValue: "shell.desktop.dock_snap")
        public static let dockSnapCd = L10nKey(rawValue: "shell.desktop.dock_snap_cd")
        public static let dockMini = L10nKey(rawValue: "shell.desktop.dock_mini")
        public static let dockMiniCd = L10nKey(rawValue: "shell.desktop.dock_mini_cd")
        public static let dockInv = L10nKey(rawValue: "shell.desktop.dock_inv")
        public static let dockInvCd = L10nKey(rawValue: "shell.desktop.dock_inv_cd")
        public static let dockHome = L10nKey(rawValue: "shell.desktop.dock_home")
        public static let dockHomeCd = L10nKey(rawValue: "shell.desktop.dock_home_cd")
        public static let dockAo = L10nKey(rawValue: "shell.desktop.dock_ao")
        public static let dockAoCd = L10nKey(rawValue: "shell.desktop.dock_ao_cd")
        public static let dockSun = L10nKey(rawValue: "shell.desktop.dock_sun")
        public static let dockSunCd = L10nKey(rawValue: "shell.desktop.dock_sun_cd")
        public static let dockBuild = L10nKey(rawValue: "shell.desktop.dock_build")
        public static let dockBuildCd = L10nKey(rawValue: "shell.desktop.dock_build_cd")
        public static let dockMap = L10nKey(rawValue: "shell.desktop.dock_map")
        public static let dockMapCd = L10nKey(rawValue: "shell.desktop.dock_map_cd")
        public static let dockRadar = L10nKey(rawValue: "shell.desktop.dock_radar")
        public static let dockRadarCd = L10nKey(rawValue: "shell.desktop.dock_radar_cd")
        public static let dockVoice = L10nKey(rawValue: "shell.desktop.dock_voice")
        public static let dockVoiceCd = L10nKey(rawValue: "shell.desktop.dock_voice_cd")
        public static let menuFile = L10nKey(rawValue: "shell.desktop.menu_file")
        public static let menuEdit = L10nKey(rawValue: "shell.desktop.menu_edit")
        public static let menuView = L10nKey(rawValue: "shell.desktop.menu_view")
        public static let menuWorld = L10nKey(rawValue: "shell.desktop.menu_world")
        public static let menuBuild = L10nKey(rawValue: "shell.desktop.menu_build")
        public static let menuHelp = L10nKey(rawValue: "shell.desktop.menu_help")
        public static let shortcutGroupDesktopMenu = L10nKey(rawValue: "shell.desktop.shortcut_group_desktop_menu")
        public static let shortcutGroupBuildMode = L10nKey(rawValue: "shell.desktop.shortcut_group_build_mode")
        public static let shortcutGroupFloatersWindows = L10nKey(rawValue: "shell.desktop.shortcut_group_floaters_windows")
        public static let shortcutTakeSnapshot = L10nKey(rawValue: "shell.desktop.shortcut_take_snapshot")
        public static let shortcutPreferences = L10nKey(rawValue: "shell.desktop.shortcut_preferences")
        public static let shortcutThemeStudio = L10nKey(rawValue: "shell.desktop.shortcut_theme_studio")
        public static let shortcutUploadAsset = L10nKey(rawValue: "shell.desktop.shortcut_upload_asset")
        public static let shortcutTeleportHome = L10nKey(rawValue: "shell.desktop.shortcut_teleport_home")
        public static let shortcutWorldMap = L10nKey(rawValue: "shell.desktop.shortcut_world_map")
        public static let shortcutMiniMap = L10nKey(rawValue: "shell.desktop.shortcut_mini_map")
        public static let shortcutPlacesLandmarks = L10nKey(rawValue: "shell.desktop.shortcut_places_landmarks")
        public static let shortcutSitStand = L10nKey(rawValue: "shell.desktop.shortcut_sit_stand")
        public static let shortcutToggleBuildTools = L10nKey(rawValue: "shell.desktop.shortcut_toggle_build_tools")
        public static let shortcutBuildFocus = L10nKey(rawValue: "shell.desktop.shortcut_build_focus")
        public static let shortcutBuildMove = L10nKey(rawValue: "shell.desktop.shortcut_build_move")
        public static let shortcutBuildRotate = L10nKey(rawValue: "shell.desktop.shortcut_build_rotate")
        public static let shortcutBuildStretch = L10nKey(rawValue: "shell.desktop.shortcut_build_stretch")
        public static let shortcutNearbyChat = L10nKey(rawValue: "shell.desktop.shortcut_nearby_chat")
        public static let shortcutInventory = L10nKey(rawValue: "shell.desktop.shortcut_inventory")
        public static let shortcutSearch = L10nKey(rawValue: "shell.desktop.shortcut_search")
        public static let shortcutOutfitsAppearance = L10nKey(rawValue: "shell.desktop.shortcut_outfits_appearance")
        public static let shortcutFriends = L10nKey(rawValue: "shell.desktop.shortcut_friends")
        public static let shortcutGroups = L10nKey(rawValue: "shell.desktop.shortcut_groups")
        public static let shortcutRadar = L10nKey(rawValue: "shell.desktop.shortcut_radar")
        public static let shortcutObjects = L10nKey(rawValue: "shell.desktop.shortcut_objects")
        public static let shortcutTeleport = L10nKey(rawValue: "shell.desktop.shortcut_teleport")
        public static let shortcutMyProfile = L10nKey(rawValue: "shell.desktop.shortcut_my_profile")
        public static let shortcutDiagnosticsStats = L10nKey(rawValue: "shell.desktop.shortcut_diagnostics_stats")
        public static let shortcutCycleSidePane = L10nKey(rawValue: "shell.desktop.shortcut_cycle_side_pane")
        public static let resizeFloaterA11y = L10nKey(rawValue: "shell.desktop.resize_floater_a11y")
        public static let allKeys: [L10nKey] = [camHud, floaterOpen, nearbyChatPlaceholder, sayButton, themeStudio, menuItemFileUpload, menuItemFileSnapshot, menuItemFilePreferences, menuItemFileAppearance, menuItemFileLogout, menuItemEditUndo, menuItemEditRedo, menuItemEditProfile, menuItemEditOutfits, menuItemEditAo, menuItemEditGestures, menuItemWorldTeleportHome, menuItemWorldMap, menuItemWorldMinimap, menuItemWorldPlaces, menuItemWorldFly, menuItemWorldSit, menuItemWorldEnvironment, menuItemWorldParcel, menuItemBuildTools, menuItemBuildFocus, menuItemBuildMove, menuItemBuildRotate, menuItemBuildStretch, menuItemBuildScriptDebug, menuItemBuildAreaSearch, menuItemHelpShortcuts, menuItemHelpDiagnostics, menuItemHelpAvatarHealth, menuItemHelpCache, menuItemHelpAbout, dockFly, dockFlyCd, dockSit, dockSitCd, dockSnap, dockSnapCd, dockMini, dockMiniCd, dockInv, dockInvCd, dockHome, dockHomeCd, dockAo, dockAoCd, dockSun, dockSunCd, dockBuild, dockBuildCd, dockMap, dockMapCd, dockRadar, dockRadarCd, dockVoice, dockVoiceCd, menuFile, menuEdit, menuView, menuWorld, menuBuild, menuHelp, shortcutGroupDesktopMenu, shortcutGroupBuildMode, shortcutGroupFloatersWindows, shortcutTakeSnapshot, shortcutPreferences, shortcutThemeStudio, shortcutUploadAsset, shortcutTeleportHome, shortcutWorldMap, shortcutMiniMap, shortcutPlacesLandmarks, shortcutSitStand, shortcutToggleBuildTools, shortcutBuildFocus, shortcutBuildMove, shortcutBuildRotate, shortcutBuildStretch, shortcutNearbyChat, shortcutInventory, shortcutSearch, shortcutOutfitsAppearance, shortcutFriends, shortcutGroups, shortcutRadar, shortcutObjects, shortcutTeleport, shortcutMyProfile, shortcutDiagnosticsStats, shortcutCycleSidePane, resizeFloaterA11y]
    }

    public enum Pip {
        public static let announcementEntered = L10nKey(rawValue: "shell.pip.announcement_entered")
        public static let announcementExited = L10nKey(rawValue: "shell.pip.announcement_exited")
        public static let allKeys: [L10nKey] = [announcementEntered, announcementExited]
    }

    public enum PrivacyShield {
        public static let maskedBalance = L10nKey(rawValue: "shell.privacy_shield.masked_balance")
        public static let redactedSpokenGroupChat = L10nKey(rawValue: "shell.privacy_shield.redacted_spoken_group_chat")
        public static let redactedSpokenLocalChat = L10nKey(rawValue: "shell.privacy_shield.redacted_spoken_local_chat")
        public static let redactedSpokenRadarAlert = L10nKey(rawValue: "shell.privacy_shield.redacted_spoken_radar_alert")
        public static let redactedSpokenScriptDialog = L10nKey(rawValue: "shell.privacy_shield.redacted_spoken_script_dialog")
        public static let screenshotBannerBody = L10nKey(rawValue: "shell.privacy_shield.screenshot_banner_body")
        public static let screenshotBannerEnable = L10nKey(rawValue: "shell.privacy_shield.screenshot_banner_enable")
        public static let screenshotBannerTitle = L10nKey(rawValue: "shell.privacy_shield.screenshot_banner_title")
        public static let topbarPillCd = L10nKey(rawValue: "shell.privacy_shield.topbar_pill_cd")
        public static let topbarPillLabel = L10nKey(rawValue: "shell.privacy_shield.topbar_pill_label")
        public static let topbarRecordingAction = L10nKey(rawValue: "shell.privacy_shield.topbar_recording_action")
        public static let topbarRecordingLockedSnackbar = L10nKey(rawValue: "shell.privacy_shield.topbar_recording_locked_snackbar")
        public static let topbarStateActive = L10nKey(rawValue: "shell.privacy_shield.topbar_state_active")
        public static let topbarStateRecording = L10nKey(rawValue: "shell.privacy_shield.topbar_state_recording")
        public static let topbarTurnOffAction = L10nKey(rawValue: "shell.privacy_shield.topbar_turn_off_action")
        public static let allKeys: [L10nKey] = [maskedBalance, redactedSpokenGroupChat, redactedSpokenLocalChat, redactedSpokenRadarAlert, redactedSpokenScriptDialog, screenshotBannerBody, screenshotBannerEnable, screenshotBannerTitle, topbarPillCd, topbarPillLabel, topbarRecordingAction, topbarRecordingLockedSnackbar, topbarStateActive, topbarStateRecording, topbarTurnOffAction]
    }

    public enum Presence {
        public static let autoAway10Min = L10nKey(rawValue: "shell.presence.auto_away_10_min")
        public static let autoAway15Min = L10nKey(rawValue: "shell.presence.auto_away_15_min")
        public static let autoAway1Min = L10nKey(rawValue: "shell.presence.auto_away_1_min")
        public static let autoAway5Min = L10nKey(rawValue: "shell.presence.auto_away_5_min")
        public static let autoAwayFooter = L10nKey(rawValue: "shell.presence.auto_away_footer")
        public static let autoAwayOff = L10nKey(rawValue: "shell.presence.auto_away_off")
        public static let autoAwayOnBackground = L10nKey(rawValue: "shell.presence.auto_away_on_background")
        public static let autoAwayOnBackgroundSummary = L10nKey(rawValue: "shell.presence.auto_away_on_background_summary")
        public static let autoAwayTimeout = L10nKey(rawValue: "shell.presence.auto_away_timeout")
        public static let autoDeclineFriendsWhenBusy = L10nKey(rawValue: "shell.presence.auto_decline_friends_when_busy")
        public static let autoDeclineGroupInvitesWhenBusy = L10nKey(rawValue: "shell.presence.auto_decline_group_invites_when_busy")
        public static let autoDeclineInventoryWhenBusy = L10nKey(rawValue: "shell.presence.auto_decline_inventory_when_busy")
        public static let autoDeclineTeleportsWhenBusy = L10nKey(rawValue: "shell.presence.auto_decline_teleports_when_busy")
        public static let autoReplyMessages = L10nKey(rawValue: "shell.presence.auto_reply_messages")
        public static let automaticallyRefusesIncomingFriendRequests = L10nKey(rawValue: "shell.presence.automatically_refuses_incoming_friend_requests")
        public static let automaticallyRefusesIncomingGroupInvites = L10nKey(rawValue: "shell.presence.automatically_refuses_incoming_group_invites")
        public static let automaticallyRefusesIncomingInventoryOffers = L10nKey(rawValue: "shell.presence.automatically_refuses_incoming_inventory_offers")
        public static let automaticallyRefusesIncomingTeleportOffers = L10nKey(rawValue: "shell.presence.automatically_refuses_incoming_teleport_offers")
        public static let awayAndBusyTriggerSimulator = L10nKey(rawValue: "shell.presence.away_and_busy_trigger_simulator")
        public static let awayAutoReply = L10nKey(rawValue: "shell.presence.away_auto_reply")
        public static let busyAutoDeclineSection = L10nKey(rawValue: "shell.presence.busy_auto_decline_section")
        public static let busyAutoReply = L10nKey(rawValue: "shell.presence.busy_auto_reply")
        public static let currentStatus = L10nKey(rawValue: "shell.presence.current_status")
        public static let idleAutoAwaySection = L10nKey(rawValue: "shell.presence.idle_auto_away_section")
        public static let mutedAutoResponseMessage = L10nKey(rawValue: "shell.presence.muted_auto_response_message")
        public static let mutedAutoResponseSummary = L10nKey(rawValue: "shell.presence.muted_auto_response_summary")
        public static let mutedAutoResponseToggle = L10nKey(rawValue: "shell.presence.muted_auto_response_toggle")
        public static let nonFriendAutoResponseMessage = L10nKey(rawValue: "shell.presence.non_friend_auto_response_message")
        public static let nonFriendAutoResponseSummary = L10nKey(rawValue: "shell.presence.non_friend_auto_response_summary")
        public static let nonFriendAutoResponseToggle = L10nKey(rawValue: "shell.presence.non_friend_auto_response_toggle")
        public static let onlineAutoResponseMessage = L10nKey(rawValue: "shell.presence.online_auto_response_message")
        public static let onlineAutoResponseSummary = L10nKey(rawValue: "shell.presence.online_auto_response_summary")
        public static let onlineAutoResponseToggle = L10nKey(rawValue: "shell.presence.online_auto_response_toggle")
        public static let presenceStatus = L10nKey(rawValue: "shell.presence.presence_status")
        public static let allKeys: [L10nKey] = [autoAway10Min, autoAway15Min, autoAway1Min, autoAway5Min, autoAwayFooter, autoAwayOff, autoAwayOnBackground, autoAwayOnBackgroundSummary, autoAwayTimeout, autoDeclineFriendsWhenBusy, autoDeclineGroupInvitesWhenBusy, autoDeclineInventoryWhenBusy, autoDeclineTeleportsWhenBusy, autoReplyMessages, automaticallyRefusesIncomingFriendRequests, automaticallyRefusesIncomingGroupInvites, automaticallyRefusesIncomingInventoryOffers, automaticallyRefusesIncomingTeleportOffers, awayAndBusyTriggerSimulator, awayAutoReply, busyAutoDeclineSection, busyAutoReply, currentStatus, idleAutoAwaySection, mutedAutoResponseMessage, mutedAutoResponseSummary, mutedAutoResponseToggle, nonFriendAutoResponseMessage, nonFriendAutoResponseSummary, nonFriendAutoResponseToggle, onlineAutoResponseMessage, onlineAutoResponseSummary, onlineAutoResponseToggle, presenceStatus]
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
        public static let customBadge = L10nKey(rawValue: "shell.quick_prefs.custom_badge")
        public static let disableCameraConstraints = L10nKey(rawValue: "shell.quick_prefs.disable_camera_constraints")
        public static let gyroSensitivity = L10nKey(rawValue: "shell.quick_prefs.gyro_sensitivity")
        public static let handheldGyroLook = L10nKey(rawValue: "shell.quick_prefs.handheld_gyro_look")
        public static let hudEdgePadding = L10nKey(rawValue: "shell.quick_prefs.hud_edge_padding")
        public static let hudScale = L10nKey(rawValue: "shell.quick_prefs.hud_scale")
        public static let avatarRender = L10nKey(rawValue: "shell.quick_prefs.avatar_render")
        public static let avatarRenderExceptions = L10nKey(rawValue: "shell.quick_prefs.avatar_render_exceptions")
        public static let avatarRenderOverridesComplexity = L10nKey(rawValue: "shell.quick_prefs.avatar_render_overrides_complexity")
        public static let avatarRenderJellydollNote = L10nKey(rawValue: "shell.quick_prefs.avatar_render_jellydoll_note")
        public static let avatarRenderFilterMode = L10nKey(rawValue: "shell.quick_prefs.avatar_render_filter_mode")
        public static let avatarRenderEmptyHint = L10nKey(rawValue: "shell.quick_prefs.avatar_render_empty_hint")
        public static let avatarRenderNormally = L10nKey(rawValue: "shell.quick_prefs.avatar_render_normally")
        public static let avatarRenderSavedOverrides = L10nKey(rawValue: "shell.quick_prefs.avatar_render_saved_overrides")
        public static let avatarRenderClearAll = L10nKey(rawValue: "shell.quick_prefs.avatar_render_clear_all")
        public static let avatarRenderClearAllTitle = L10nKey(rawValue: "shell.quick_prefs.avatar_render_clear_all_title")
        public static let avatarRenderResetAllAction = L10nKey(rawValue: "shell.quick_prefs.avatar_render_reset_all_action")
        public static let avatarRenderClearAllMessage = L10nKey(rawValue: "shell.quick_prefs.avatar_render_clear_all_message")
        public static let commuteReadout = L10nKey(rawValue: "shell.quick_prefs.commute_readout")
        public static let spokenReadoutToggle = L10nKey(rawValue: "shell.quick_prefs.spoken_readout_toggle")
        public static let hudVisibilitySectionTitle = L10nKey(rawValue: "hud_visibility_section_title")
        public static let hudVisibilityTopBarTitle = L10nKey(rawValue: "hud_visibility_top_bar_title")
        public static let hudVisibilityTopBarSummary = L10nKey(rawValue: "hud_visibility_top_bar_summary")
        public static let hudVisibilityMovementPadTitle = L10nKey(rawValue: "hud_visibility_movement_pad_title")
        public static let hudVisibilityMovementPadSummary = L10nKey(rawValue: "hud_visibility_movement_pad_summary")
        public static let hudVisibilityActionClusterTitle = L10nKey(rawValue: "hud_visibility_action_cluster_title")
        public static let hudVisibilityActionClusterSummary = L10nKey(rawValue: "hud_visibility_action_cluster_summary")
        public static let hudVisibilityBottomChatBarTitle = L10nKey(rawValue: "hud_visibility_bottom_chat_bar_title")
        public static let hudVisibilityBottomChatBarSummary = L10nKey(rawValue: "hud_visibility_bottom_chat_bar_summary")
        public static let hudVisibilityMinimapTitle = L10nKey(rawValue: "hud_visibility_minimap_title")
        public static let hudVisibilityMinimapSummary = L10nKey(rawValue: "hud_visibility_minimap_summary")
        public static let hudVisibilityPerformanceTitle = L10nKey(rawValue: "hud_visibility_performance_title")
        public static let hudVisibilityPerformanceSummary = L10nKey(rawValue: "hud_visibility_performance_summary")
        public static let hudVisibilityShowAllButton = L10nKey(rawValue: "hud_visibility_show_all_button")
        public static let postureControlsCd = L10nKey(rawValue: "world_posture_controls_cd")
        public static let allKeys: [L10nKey] = [postureControlsCd, alwaysRun, batterySaver30Fps, cameraPresets, flightMode, glowBloom, maxAvatarComplexity, movementControls, presence, reset000m, skyChoiceIsSavedFor, skyLighting, statusOnlyAutoReplyTexts, thisPresetIsRecordedFor, customBadge, disableCameraConstraints, gyroSensitivity, handheldGyroLook, hudEdgePadding, hudScale, avatarRender, avatarRenderExceptions, avatarRenderOverridesComplexity, avatarRenderJellydollNote, avatarRenderFilterMode, avatarRenderEmptyHint, avatarRenderNormally, avatarRenderSavedOverrides, avatarRenderClearAll, avatarRenderClearAllTitle, avatarRenderResetAllAction, avatarRenderClearAllMessage, commuteReadout, spokenReadoutToggle, hudVisibilitySectionTitle, hudVisibilityTopBarTitle, hudVisibilityTopBarSummary, hudVisibilityMovementPadTitle, hudVisibilityMovementPadSummary, hudVisibilityActionClusterTitle, hudVisibilityActionClusterSummary, hudVisibilityBottomChatBarTitle, hudVisibilityBottomChatBarSummary, hudVisibilityMinimapTitle, hudVisibilityMinimapSummary, hudVisibilityPerformanceTitle, hudVisibilityPerformanceSummary, hudVisibilityShowAllButton]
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
        public static let peopleStoppedFollowing = L10nKey(rawValue: "social_people_stopped_following")
        public static let teleportSessionEnded = L10nKey(rawValue: "shell.radar.teleport_session_ended")
        public static let teleportToAvatar = L10nKey(rawValue: "shell.radar.teleport_to_avatar")
        public static let viewProfile = L10nKey(rawValue: "shell.radar.view_profile")
        public static let walkTo = L10nKey(rawValue: "shell.radar.walk_to")
        public static let walkingTo = L10nKey(rawValue: "shell.radar.walking_to")
        public static let walkingToLabel = L10nKey(rawValue: "shell.radar.walking_to_label")
        public static let summaryEmpty = L10nKey(rawValue: "shell.radar.summary_empty")
        public static let summaryCountOne = L10nKey(rawValue: "shell.radar.summary_count_one")
        public static let summaryCountMany = L10nKey(rawValue: "shell.radar.summary_count_many")
        public static let summaryFriendOne = L10nKey(rawValue: "shell.radar.summary_friend_one")
        public static let summaryFriendMany = L10nKey(rawValue: "shell.radar.summary_friend_many")
        public static let summaryBlocked = L10nKey(rawValue: "shell.radar.summary_blocked")
        public static let summaryPlain = L10nKey(rawValue: "shell.radar.summary_plain")
        public static let summaryNearest = L10nKey(rawValue: "shell.radar.summary_nearest")
        public static let summaryNearestBearing = L10nKey(rawValue: "shell.radar.summary_nearest_bearing")
        public static let summaryNearestHere = L10nKey(rawValue: "shell.radar.summary_nearest_here")
        public static let meterOne = L10nKey(rawValue: "shell.radar.meter_one")
        public static let meterMany = L10nKey(rawValue: "shell.radar.meter_many")
        public static let compassNorth = L10nKey(rawValue: "shell.radar.compass_north")
        public static let compassNorthNorthEast = L10nKey(rawValue: "shell.radar.compass_north_north_east")
        public static let compassNorthEast = L10nKey(rawValue: "shell.radar.compass_north_east")
        public static let compassEastNorthEast = L10nKey(rawValue: "shell.radar.compass_east_north_east")
        public static let compassEast = L10nKey(rawValue: "shell.radar.compass_east")
        public static let compassEastSouthEast = L10nKey(rawValue: "shell.radar.compass_east_south_east")
        public static let compassSouthEast = L10nKey(rawValue: "shell.radar.compass_south_east")
        public static let compassSouthSouthEast = L10nKey(rawValue: "shell.radar.compass_south_south_east")
        public static let compassSouth = L10nKey(rawValue: "shell.radar.compass_south")
        public static let compassSouthSouthWest = L10nKey(rawValue: "shell.radar.compass_south_south_west")
        public static let compassSouthWest = L10nKey(rawValue: "shell.radar.compass_south_west")
        public static let compassWestSouthWest = L10nKey(rawValue: "shell.radar.compass_west_south_west")
        public static let compassWest = L10nKey(rawValue: "shell.radar.compass_west")
        public static let compassWestNorthWest = L10nKey(rawValue: "shell.radar.compass_west_north_west")
        public static let compassNorthWest = L10nKey(rawValue: "shell.radar.compass_north_west")
        public static let compassNorthNorthWest = L10nKey(rawValue: "shell.radar.compass_north_north_west")
        public static let elevationLevel = L10nKey(rawValue: "shell.radar.elevation_level")
        public static let shapeDiamond = L10nKey(rawValue: "shell.radar.shape_diamond")
        public static let shapeCrossedSquare = L10nKey(rawValue: "shell.radar.shape_crossed_square")
        public static let shapeCircle = L10nKey(rawValue: "shell.radar.shape_circle")
        public static let spokenFriend = L10nKey(rawValue: "shell.radar.spoken_friend")
        public static let spokenBlocked = L10nKey(rawValue: "shell.radar.spoken_blocked")
        public static let spokenResident = L10nKey(rawValue: "shell.radar.spoken_resident")
        public static let shapeLegend = L10nKey(rawValue: "shell.radar.shape_legend")
        public static let alertsTitle = L10nKey(rawValue: "shell.radar.alerts_title")
        public static let alertChatEnter = L10nKey(rawValue: "shell.radar.alert_chat_enter")
        public static let alertChatLeave = L10nKey(rawValue: "shell.radar.alert_chat_leave")
        public static let alertDrawEnter = L10nKey(rawValue: "shell.radar.alert_draw_enter")
        public static let alertDrawLeave = L10nKey(rawValue: "shell.radar.alert_draw_leave")
        public static let alertRegionEnter = L10nKey(rawValue: "shell.radar.alert_region_enter")
        public static let alertRegionLeave = L10nKey(rawValue: "shell.radar.alert_region_leave")
        public static let alertYoungAvatar = L10nKey(rawValue: "shell.radar.alert_young_avatar")
        public static let alertAgeThresholdDays = L10nKey(rawValue: "shell.radar.alert_age_threshold_days")
        public static let searchPlaceholder = L10nKey(rawValue: "shell.radar.search_placeholder")
        public static let searchHiddenPlaceholder = L10nKey(rawValue: "shell.radar.search_hidden_placeholder")
        public static let filterAll = L10nKey(rawValue: "shell.radar.filter_all")
        public static let filterChatRange = L10nKey(rawValue: "shell.radar.filter_chat_range")
        public static let filterFriends = L10nKey(rawValue: "shell.radar.filter_friends")
        public static let filterSameAltitude = L10nKey(rawValue: "shell.radar.filter_same_altitude")
        public static let sortLabel = L10nKey(rawValue: "shell.radar.sort_label")
        public static let sortDistance = L10nKey(rawValue: "shell.radar.sort_distance")
        public static let sortName = L10nKey(rawValue: "shell.radar.sort_name")
        public static let sortAltitude = L10nKey(rawValue: "shell.radar.sort_altitude")
        public static let sortFriendsFirst = L10nKey(rawValue: "shell.radar.sort_friends_first")
        public static let statusTyping = L10nKey(rawValue: "shell.radar.status_typing")
        public static let statusSitting = L10nKey(rawValue: "shell.radar.status_sitting")
        public static let allKeys: [L10nKey] = [follow, followUnavailableId, following, followingDistance, followingName, friend, imEnterMessage, imSendFailed, imUnavailableId, instantMessage, lookAt, lookingAt, mapBackdrop, mapBackdropA11y, messagePlaceholder, mute, muteUnavailableId, nearbyResidentsCount, noOtherResidentsNearby, notConnectedRadarHint, notConnectedSession, notNearbyToFollow, party, payLinden, profileUnavailableId, regionCoords, regionRadarNotConnected, sendIm, sentImTo, stop, stopAutopilotA11y, stopFollowing, stoppedFollowing, peopleStoppedFollowing, teleportSessionEnded, teleportToAvatar, viewProfile, walkTo, walkingTo, walkingToLabel, summaryEmpty, summaryCountOne, summaryCountMany, summaryFriendOne, summaryFriendMany, summaryBlocked, summaryPlain, summaryNearest, summaryNearestBearing, summaryNearestHere, meterOne, meterMany, compassNorth, compassNorthNorthEast, compassNorthEast, compassEastNorthEast, compassEast, compassEastSouthEast, compassSouthEast, compassSouthSouthEast, compassSouth, compassSouthSouthWest, compassSouthWest, compassWestSouthWest, compassWest, compassWestNorthWest, compassNorthWest, compassNorthNorthWest, elevationLevel, shapeDiamond, shapeCrossedSquare, shapeCircle, spokenFriend, spokenBlocked, spokenResident, shapeLegend, alertsTitle, alertChatEnter, alertChatLeave, alertDrawEnter, alertDrawLeave, alertRegionEnter, alertRegionLeave, alertYoungAvatar, alertAgeThresholdDays, searchPlaceholder, searchHiddenPlaceholder, filterAll, filterChatRange, filterFriends, filterSameAltitude, sortLabel, sortDistance, sortName, sortAltitude, sortFriendsFirst, statusTyping, statusSitting]
    }

    public enum Recording {
        public static let donTIncludeMeIn = L10nKey(rawValue: "shell.recording.don_t_include_me_in")
        public static let allKeys: [L10nKey] = [donTIncludeMeIn]
    }

    public enum Rlva {
        public static let activeRestrictions = L10nKey(rawValue: "shell.rlva.active_restrictions")
        public static let activeRestrictionsByObject = L10nKey(rawValue: "shell.rlva.active_restrictions_by_object")
        public static let allowed = L10nKey(rawValue: "shell.rlva.allowed")
        public static let alwaysRunRestrictedNotice = L10nKey(rawValue: "shell.rlva.always_run_restricted_notice")
        public static let auditTitle = L10nKey(rawValue: "shell.rlva.audit_title")
        public static let capabilityGates = L10nKey(rawValue: "shell.rlva.capability_gates")
        public static let closeAuditA11y = L10nKey(rawValue: "shell.rlva.close_audit_a11y")
        public static let controls = L10nKey(rawValue: "shell.rlva.controls")
        public static let disableAndClear = L10nKey(rawValue: "shell.rlva.disable_and_clear")
        public static let emergencyClearAll = L10nKey(rawValue: "shell.rlva.emergency_clear_all")
        public static let enableRlva = L10nKey(rawValue: "shell.rlva.enable_rlva")
        public static let enableRlvaDescription = L10nKey(rawValue: "shell.rlva.enable_rlva_description")
        public static let farTouchBlockedNotice = L10nKey(rawValue: "shell.rlva.far_touch_blocked_notice")
        public static let hudHiddenNotice = L10nKey(rawValue: "shell.rlva.hud_hidden_notice")
        public static let hudTouchBlockedNotice = L10nKey(rawValue: "shell.rlva.hud_touch_blocked_notice")
        public static let inventoryBlockedNotice = L10nKey(rawValue: "shell.rlva.inventory_blocked_notice")
        public static let issuingObjects = L10nKey(rawValue: "shell.rlva.issuing_objects")
        public static let noActiveRestrictions = L10nKey(rawValue: "shell.rlva.no_active_restrictions")
        public static let overview = L10nKey(rawValue: "shell.rlva.overview")
        public static let receiveImBlockedNotice = L10nKey(rawValue: "shell.rlva.receive_im_blocked_notice")
        public static let restricted = L10nKey(rawValue: "shell.rlva.restricted")
        public static let rlvaStatus = L10nKey(rawValue: "shell.rlva.rlva_status")
        public static let sendImBlockedNotice = L10nKey(rawValue: "shell.rlva.send_im_blocked_notice")
        public static let teleportLureBlockedNotice = L10nKey(rawValue: "shell.rlva.teleport_lure_blocked_notice")
        public static let visionSphere = L10nKey(rawValue: "shell.rlva.vision_sphere")
        public static let worldMapBlockedNotice = L10nKey(rawValue: "shell.rlva.world_map_blocked_notice")
        public static let worldTouchBlockedNotice = L10nKey(rawValue: "shell.rlva.world_touch_blocked_notice")
        public static let allKeys: [L10nKey] = [activeRestrictions, activeRestrictionsByObject, allowed, alwaysRunRestrictedNotice, auditTitle, capabilityGates, closeAuditA11y, controls, disableAndClear, emergencyClearAll, enableRlva, enableRlvaDescription, farTouchBlockedNotice, hudHiddenNotice, hudTouchBlockedNotice, inventoryBlockedNotice, issuingObjects, noActiveRestrictions, overview, receiveImBlockedNotice, restricted, rlvaStatus, sendImBlockedNotice, teleportLureBlockedNotice, visionSphere, worldMapBlockedNotice, worldTouchBlockedNotice]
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

    public enum SidePane {
        public static let hide = L10nKey(rawValue: "shell.side_pane_hide")
        public static let show = L10nKey(rawValue: "shell.side_pane_show")
        public static let allKeys: [L10nKey] = [hide, show]
    }

    public enum ShapeStudio {
        public static let alphaMaskHeader = L10nKey(rawValue: "shell.shape_studio.alpha_mask_header")
        public static let categoryBody = L10nKey(rawValue: "shell.shape_studio.category_body")
        public static let categoryChin = L10nKey(rawValue: "shell.shape_studio.category_chin")
        public static let categoryEars = L10nKey(rawValue: "shell.shape_studio.category_ears")
        public static let categoryEyes = L10nKey(rawValue: "shell.shape_studio.category_eyes")
        public static let categoryHead = L10nKey(rawValue: "shell.shape_studio.category_head")
        public static let categoryLegs = L10nKey(rawValue: "shell.shape_studio.category_legs")
        public static let categoryMouth = L10nKey(rawValue: "shell.shape_studio.category_mouth")
        public static let categoryNose = L10nKey(rawValue: "shell.shape_studio.category_nose")
        public static let categoryTorso = L10nKey(rawValue: "shell.shape_studio.category_torso")
        public static let categorySlidersA11y = L10nKey(rawValue: "shell.shape_studio.category_sliders_a11y")
        public static let clearTexture = L10nKey(rawValue: "shell.shape_studio.clear_texture")
        public static let closeShapeStudioA11y = L10nKey(rawValue: "shell.shape_studio.close_shape_studio_a11y")
        public static let colorTintHeader = L10nKey(rawValue: "shell.shape_studio.color_tint_header")
        public static let descriptionOptionalPlaceholder = L10nKey(rawValue: "shell.shape_studio.description_optional_placeholder")
        public static let discardChanges = L10nKey(rawValue: "shell.shape_studio.discard_changes")
        public static let dismissAppearanceStatusA11y = L10nKey(rawValue: "shell.shape_studio.dismiss_appearance_status_a11y")
        public static let hideAlphaRegion = L10nKey(rawValue: "shell.shape_studio.hide_alpha_region")
        public static let loadFailedBanner = L10nKey(rawValue: "shell.shape_studio.load_failed_banner")
        public static let loadingWearable = L10nKey(rawValue: "shell.shape_studio.loading_wearable")
        public static let loadingWornShape = L10nKey(rawValue: "shell.shape_studio.loading_worn_shape")
        public static let noModifyBanner = L10nKey(rawValue: "shell.shape_studio.no_modify_banner")
        public static let pickTexture = L10nKey(rawValue: "shell.shape_studio.pick_texture")
        public static let pickTextureTitle = L10nKey(rawValue: "shell.shape_studio.pick_texture_title")
        public static let reset = L10nKey(rawValue: "shell.shape_studio.reset")
        public static let resetSlidersA11y = L10nKey(rawValue: "shell.shape_studio.reset_sliders_a11y")
        public static let resetTint = L10nKey(rawValue: "shell.shape_studio.reset_tint")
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
        public static let shapeXmlMenuA11y = L10nKey(rawValue: "shell.shape_studio.shape_xml_menu_a11y")
        public static let syncingAppearanceA11y = L10nKey(rawValue: "shell.shape_studio.syncing_appearance_a11y")
        public static let textureStatusCustom = L10nKey(rawValue: "shell.shape_studio.texture_status_custom")
        public static let textureStatusDefault = L10nKey(rawValue: "shell.shape_studio.texture_status_default")
        public static let textureStatusInvisible = L10nKey(rawValue: "shell.shape_studio.texture_status_invisible")
        public static let texturesHeader = L10nKey(rawValue: "shell.shape_studio.textures_header")
        public static let tintColorA11y = L10nKey(rawValue: "shell.shape_studio.tint_color_a11y")
        public static let title = L10nKey(rawValue: "shell.shape_studio.title")
        public static let unsavedChangesMessage = L10nKey(rawValue: "shell.shape_studio.unsaved_changes_message")
        public static let unsavedChangesTitle = L10nKey(rawValue: "shell.shape_studio.unsaved_changes_title")
        public static let wearableSlotA11y = L10nKey(rawValue: "shell.shape_studio.wearable_slot_a11y")
        public static let allKeys: [L10nKey] = [alphaMaskHeader, categoryBody, categoryChin, categoryEars, categoryEyes, categoryHead, categoryLegs, categoryMouth, categoryNose, categorySlidersA11y, categoryTorso, clearTexture, closeShapeStudioA11y, colorTintHeader, descriptionOptionalPlaceholder, discardChanges, dismissAppearanceStatusA11y, hideAlphaRegion, loadFailedBanner, loadingWearable, loadingWornShape, noModifyBanner, pickTexture, pickTextureTitle, reset, resetSlidersA11y, resetTint, retryAppearanceSyncA11y, saveAndContinue, saveAsCopyA11y, saveAsEllipsis, saveAsMessage, saveAsNew, saveAsNewShapeA11y, saveChangesA11y, saveCopy, saveShapeAsTitle, shapeNamePlaceholder, shapeXmlMenuA11y, syncingAppearanceA11y, textureStatusCustom, textureStatusDefault, textureStatusInvisible, texturesHeader, tintColorA11y, title, unsavedChangesMessage, unsavedChangesTitle, wearableSlotA11y]
    }

    public enum Sound {
        public static let ambientVolume = L10nKey(rawValue: "shell.sound.ambient_volume")
        public static let dataSaverOverrideDetail = L10nKey(rawValue: "shell.sound.data_saver_override_detail")
        public static let dataSaverOverrideTitle = L10nKey(rawValue: "shell.sound.data_saver_override_title")
        public static let dataSaverPausedDetail = L10nKey(rawValue: "shell.sound.data_saver_paused_detail")
        public static let dataSaverPausedTitle = L10nKey(rawValue: "shell.sound.data_saver_paused_title")
        public static let dataSaverPlayAnyway = L10nKey(rawValue: "shell.sound.data_saver_play_anyway")
        public static let dataSaverPlayAnywayAccessibility = L10nKey(rawValue: "shell.sound.data_saver_play_anyway_accessibility")
        public static let dataSaverRepause = L10nKey(rawValue: "shell.sound.data_saver_repause")
        public static let dataSaverRepauseAccessibility = L10nKey(rawValue: "shell.sound.data_saver_repause_accessibility")
        public static let disconnected = L10nKey(rawValue: "shell.sound.disconnected")
        public static let effectsVolume = L10nKey(rawValue: "shell.sound.effects_volume")
        public static let gestureVolume = L10nKey(rawValue: "shell.sound.gesture_volume")
        public static let headTrackedSpatialAudio = L10nKey(rawValue: "shell.sound.head_tracked_spatial_audio")
        public static let hudAudioPlayAccessibility = L10nKey(rawValue: "shell.sound.hud_audio_play_accessibility")
        public static let hudAudioPlayChip = L10nKey(rawValue: "shell.sound.hud_audio_play_chip")
        public static let hudAudioStateStopped = L10nKey(rawValue: "shell.sound.hud_audio_state_stopped")
        public static let hudAudioStopAccessibility = L10nKey(rawValue: "shell.sound.hud_audio_stop_accessibility")
        public static let hudAudioStopChip = L10nKey(rawValue: "shell.sound.hud_audio_stop_chip")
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
        public static let sfxVolume = L10nKey(rawValue: "shell.sound.sfx_volume")
        public static let spatialAudioSection = L10nKey(rawValue: "shell.sound.spatial_audio_section")
        public static let spatialEarsAtCamera = L10nKey(rawValue: "shell.sound.spatial_ears_at_camera")
        public static let spatialRoute = L10nKey(rawValue: "shell.sound.spatial_route")
        public static let spatialStatusActive = L10nKey(rawValue: "world_sound_spatial_status_active")
        public static let spatialStatusDisabled = L10nKey(rawValue: "world_sound_spatial_status_disabled")
        public static let spatialStatusDisabledHeadphonesReady = L10nKey(rawValue: "world_sound_spatial_status_disabled_earbuds_ready")
        public static let spatialStatusNoHeadTracker = L10nKey(rawValue: "world_sound_spatial_status_no_head_tracker")
        public static let spatialStatusSystemOff = L10nKey(rawValue: "world_sound_spatial_status_system_off")
        public static let spatialStatusUnsupported = L10nKey(rawValue: "world_sound_spatial_status_unsupported")
        public static let streamStatus = L10nKey(rawValue: "shell.sound.stream_status")
        public static let streamStatusConnecting = L10nKey(rawValue: "world_sound_stream_status_connecting")
        public static let streamStatusCouldNotPlay = L10nKey(rawValue: "world_sound_stream_status_could_not_play")
        public static let streamStatusIdle = L10nKey(rawValue: "world_sound_stream_status_idle")
        public static let streamStatusOffMuted = L10nKey(rawValue: "world_sound_stream_status_off_muted")
        public static let streamStatusPaused = L10nKey(rawValue: "world_sound_stream_status_paused")
        public static let streamStatusPlaying = L10nKey(rawValue: "world_sound_stream_status_playing")
        public static let streamAccessDeniedHttp = L10nKey(rawValue: "world_sound_stream_access_denied_http")
        public static let streamBlockedNonPublic = L10nKey(rawValue: "world_sound_stream_blocked_non_public")
        public static let streamBlockedPolicy = L10nKey(rawValue: "world_sound_stream_blocked_policy")
        public static let streamErrorDetail = L10nKey(rawValue: "world_sound_stream_error_detail")
        public static let streamNoPlayableUrl = L10nKey(rawValue: "world_sound_stream_no_playable_url")
        public static let streamOfflineHttp = L10nKey(rawValue: "world_sound_stream_offline_http")
        public static let streamReconnecting = L10nKey(rawValue: "world_sound_stream_reconnecting")
        public static let streamResolving = L10nKey(rawValue: "world_sound_stream_resolving")
        public static let streamStatusWrapper = L10nKey(rawValue: "world_sound_stream_status")
        public static let streamUnavailableHttp = L10nKey(rawValue: "world_sound_stream_unavailable_http")
        public static let streamUnsupportedUrl = L10nKey(rawValue: "world_sound_stream_unsupported_url")
        public static let uiInteractionSounds = L10nKey(rawValue: "shell.sound.ui_interaction_sounds")
        public static let uiSounds = L10nKey(rawValue: "shell.sound.ui_sounds")
        public static let uiVolume = L10nKey(rawValue: "shell.sound.ui_volume")
        public static let unavailable = L10nKey(rawValue: "shell.sound.unavailable")
        public static let voiceProcessingFooter = L10nKey(rawValue: "shell.sound.voice_processing_footer")
        public static let voiceSection = L10nKey(rawValue: "shell.sound.voice_section")
        public static let voiceVolume = L10nKey(rawValue: "shell.sound.voice_volume")
        public static let keywordAlerts = L10nKey(rawValue: "shell.sound.keyword_alerts")
        public static let keywordAlertsSummary = L10nKey(rawValue: "shell.sound.keyword_alerts_summary")
        public static let keywordHighlightStyle = L10nKey(rawValue: "shell.sound.keyword_highlight_style")
        public static let keywordIncludeAvatarName = L10nKey(rawValue: "shell.sound.keyword_include_avatar_name")
        public static let keywordNoPreviewMatches = L10nKey(rawValue: "shell.sound.keyword_no_preview_matches")
        public static let keywordWatchGroupChat = L10nKey(rawValue: "shell.sound.keyword_watch_group_chat")
        public static let keywordWatchNearbyChat = L10nKey(rawValue: "shell.sound.keyword_watch_nearby_chat")
        public static let keywordWatchPrivateMessages = L10nKey(rawValue: "shell.sound.keyword_watch_private_messages")
        public static let keywordWholeWordsOnly = L10nKey(rawValue: "shell.sound.keyword_whole_words_only")
        public static let keywordBadge = L10nKey(rawValue: "shell.sound.keyword_badge")
        public static let keywordBadgeAccessibility = L10nKey(rawValue: "shell.sound.keyword_badge_accessibility")
        public static let keywordList = L10nKey(rawValue: "shell.sound.keyword_list")
        public static let keywordListPrompt = L10nKey(rawValue: "shell.sound.keyword_list_prompt")
        public static let keywordPreviewMessage = L10nKey(rawValue: "shell.sound.keyword_preview_message")
        public static let keywordPreviewPrompt = L10nKey(rawValue: "shell.sound.keyword_preview_prompt")
        public static let keywordStyleAmber = L10nKey(rawValue: "shell.sound.keyword_style_amber")
        public static let keywordStyleError = L10nKey(rawValue: "shell.sound.keyword_style_error")
        public static let keywordStylePrimary = L10nKey(rawValue: "shell.sound.keyword_style_primary")
        public static let keywordStyleTertiary = L10nKey(rawValue: "shell.sound.keyword_style_tertiary")
        public static let spokenReadoutSection = L10nKey(rawValue: "shell.sound.spoken_readout_section")
        public static let spokenReadoutEnable = L10nKey(rawValue: "shell.sound.spoken_readout_enable")
        public static let spokenReadoutSummary = L10nKey(rawValue: "shell.sound.spoken_readout_summary")
        public static let spokenReadoutVolume = L10nKey(rawValue: "shell.sound.spoken_readout_volume")
        public static let spokenReadoutRate = L10nKey(rawValue: "shell.sound.spoken_readout_rate")
        public static let spokenReadoutHeadsetOnly = L10nKey(rawValue: "shell.sound.spoken_readout_headset_only")
        public static let spokenReadoutChannels = L10nKey(rawValue: "shell.sound.spoken_readout_channels")
        public static let spokenReadoutChannelLocalChat = L10nKey(rawValue: "shell.sound.spoken_readout_channel_local_chat")
        public static let spokenReadoutChannelPrivateIm = L10nKey(rawValue: "shell.sound.spoken_readout_channel_private_im")
        public static let spokenReadoutChannelGroupChat = L10nKey(rawValue: "shell.sound.spoken_readout_channel_group_chat")
        public static let spokenReadoutChannelRadarAlerts = L10nKey(rawValue: "shell.sound.spoken_readout_channel_radar_alerts")
        public static let spokenReadoutChannelScriptDialogs = L10nKey(rawValue: "shell.sound.spoken_readout_channel_script_dialogs")
        public static let spokenReadoutSkip = L10nKey(rawValue: "shell.sound.spoken_readout_skip")
        public static let spokenReadoutMute = L10nKey(rawValue: "shell.sound.spoken_readout_mute")
        public static let spokenReadoutUnmute = L10nKey(rawValue: "shell.sound.spoken_readout_unmute")
        public static let spokenReadoutEngineUnavailable = L10nKey(rawValue: "shell.sound.spoken_readout_engine_unavailable")
        public static let spokenReadoutLanguageMissing = L10nKey(rawValue: "shell.sound.spoken_readout_language_missing")
        public static let spokenReadoutNowPlayingTitle = L10nKey(rawValue: "shell.sound.spoken_readout_now_playing_title")
        public static let soundExplorer = L10nKey(rawValue: "shell.sound.sound_explorer")
        public static let openSoundExplorer = L10nKey(rawValue: "shell.sound.open_sound_explorer")
        public static let soundExplorerFilters = L10nKey(rawValue: "shell.sound.explorer_filters")
        public static let soundExplorerFilterAvatars = L10nKey(rawValue: "shell.sound.explorer_filter_avatars")
        public static let soundExplorerFilterObjects = L10nKey(rawValue: "shell.sound.explorer_filter_objects")
        public static let soundExplorerFilterRepeated = L10nKey(rawValue: "shell.sound.explorer_filter_repeated")
        public static let soundExplorerPauseLog = L10nKey(rawValue: "shell.sound.explorer_pause_log")
        public static let soundExplorerSoundsSection = L10nKey(rawValue: "shell.sound.explorer_sounds_section")
        public static let soundExplorerEmpty = L10nKey(rawValue: "shell.sound.explorer_empty")
        public static let soundExplorerPlaying = L10nKey(rawValue: "shell.sound.explorer_playing")
        public static let soundExplorerRecent = L10nKey(rawValue: "shell.sound.explorer_recent")
        public static let soundExplorerSourceAvatar = L10nKey(rawValue: "shell.sound.explorer_source_avatar")
        public static let soundExplorerSourceObject = L10nKey(rawValue: "shell.sound.explorer_source_object")
        public static let soundExplorerPlaybackLooping = L10nKey(rawValue: "shell.sound.explorer_playback_looping")
        public static let soundExplorerPlaybackTriggered = L10nKey(rawValue: "shell.sound.explorer_playback_triggered")
        public static let soundExplorerPlaybackAttached = L10nKey(rawValue: "shell.sound.explorer_playback_attached")
        public static let soundExplorerOwnerLabel = L10nKey(rawValue: "shell.sound.explorer_owner_label")
        public static let soundExplorerObjectLabel = L10nKey(rawValue: "shell.sound.explorer_object_label")
        public static let soundExplorerSoundUuidLabel = L10nKey(rawValue: "shell.sound.explorer_sound_uuid_label")
        public static let soundExplorerPlayLocally = L10nKey(rawValue: "shell.sound.explorer_play_locally")
        public static let soundExplorerStopLocally = L10nKey(rawValue: "shell.sound.explorer_stop_locally")
        public static let soundExplorerLookAt = L10nKey(rawValue: "shell.sound.explorer_look_at")
        public static let soundExplorerStop = L10nKey(rawValue: "shell.sound.explorer_stop")
        public static let soundExplorerBlacklistTemp = L10nKey(rawValue: "shell.sound.explorer_blacklist_temp")
        public static let soundExplorerBlacklistPerm = L10nKey(rawValue: "shell.sound.explorer_blacklist_perm")
        public static let soundExplorerRemoveBlacklist = L10nKey(rawValue: "shell.sound.explorer_remove_blacklist")
        public static let soundExplorerBlacklistedBadge = L10nKey(rawValue: "shell.sound.explorer_blacklisted_badge")
        public static let soundExplorerClearHistory = L10nKey(rawValue: "shell.sound.explorer_clear_history")
        public static let soundExplorerFocusedStatus = L10nKey(rawValue: "shell.sound.explorer_focused_status")
        public static let soundExplorerFocusUnavailable = L10nKey(rawValue: "shell.sound.explorer_focus_unavailable")
        public static let allKeys: [L10nKey] = [ambientVolume, dataSaverOverrideDetail, dataSaverOverrideTitle, dataSaverPausedDetail, dataSaverPausedTitle, dataSaverPlayAnyway, dataSaverPlayAnywayAccessibility, dataSaverRepause, dataSaverRepauseAccessibility, disconnected, effectsVolume, gestureVolume, headTrackedSpatialAudio, hudAudioPlayAccessibility, hudAudioPlayChip, hudAudioStateStopped, hudAudioStopAccessibility, hudAudioStopChip, live, masterAudio, masterVolume, microphone, muteAllAudio, muted, openVoiceMixer, parcelMediaStream, parcelMediaUnavailable, parcelMusicStream, sfxVolume, spatialAudioSection, spatialEarsAtCamera, spatialRoute, spatialStatusActive, spatialStatusDisabled, spatialStatusDisabledHeadphonesReady, spatialStatusNoHeadTracker, spatialStatusSystemOff, spatialStatusUnsupported, streamStatus, streamStatusConnecting, streamStatusCouldNotPlay, streamStatusIdle, streamStatusOffMuted, streamStatusPaused, streamStatusPlaying, streamAccessDeniedHttp, streamBlockedNonPublic, streamBlockedPolicy, streamErrorDetail, streamNoPlayableUrl, streamOfflineHttp, streamReconnecting, streamResolving, streamStatusWrapper, streamUnavailableHttp, streamUnsupportedUrl, uiInteractionSounds, uiSounds, uiVolume, unavailable, voiceProcessingFooter, voiceSection, voiceVolume, keywordAlerts, keywordAlertsSummary, keywordHighlightStyle, keywordIncludeAvatarName, keywordNoPreviewMatches, keywordWatchGroupChat, keywordWatchNearbyChat, keywordWatchPrivateMessages, keywordWholeWordsOnly, keywordBadge, keywordBadgeAccessibility, keywordList, keywordListPrompt, keywordPreviewMessage, keywordPreviewPrompt, keywordStyleAmber, keywordStyleError, keywordStylePrimary, keywordStyleTertiary, spokenReadoutSection, spokenReadoutEnable, spokenReadoutSummary, spokenReadoutVolume, spokenReadoutRate, spokenReadoutHeadsetOnly, spokenReadoutChannels, spokenReadoutChannelLocalChat, spokenReadoutChannelPrivateIm, spokenReadoutChannelGroupChat, spokenReadoutChannelRadarAlerts, spokenReadoutChannelScriptDialogs, spokenReadoutSkip, spokenReadoutMute, spokenReadoutUnmute, spokenReadoutEngineUnavailable, spokenReadoutLanguageMissing, spokenReadoutNowPlayingTitle, soundExplorer, openSoundExplorer, soundExplorerFilters, soundExplorerFilterAvatars, soundExplorerFilterObjects, soundExplorerFilterRepeated, soundExplorerPauseLog, soundExplorerSoundsSection, soundExplorerEmpty, soundExplorerPlaying, soundExplorerRecent, soundExplorerSourceAvatar, soundExplorerSourceObject, soundExplorerPlaybackLooping, soundExplorerPlaybackTriggered, soundExplorerPlaybackAttached, soundExplorerOwnerLabel, soundExplorerObjectLabel, soundExplorerSoundUuidLabel, soundExplorerPlayLocally, soundExplorerStopLocally, soundExplorerLookAt, soundExplorerStop, soundExplorerBlacklistTemp, soundExplorerBlacklistPerm, soundExplorerRemoveBlacklist, soundExplorerBlacklistedBadge, soundExplorerClearHistory, soundExplorerFocusedStatus, soundExplorerFocusUnavailable]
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
        public static let milestoneStateCompleted = L10nKey(rawValue: "shell.teleport.milestone_state_completed")
        public static let milestoneStateFailed = L10nKey(rawValue: "shell.teleport.milestone_state_failed")
        public static let milestoneStateInProgress = L10nKey(rawValue: "shell.teleport.milestone_state_in_progress")
        public static let milestoneStatePending = L10nKey(rawValue: "shell.teleport.milestone_state_pending")
        public static let notConnectedRetryWillFail = L10nKey(rawValue: "shell.teleport.not_connected_retry_will_fail")
        public static let region = L10nKey(rawValue: "shell.teleport.region")
        public static let retryTeleport = L10nKey(rawValue: "shell.teleport.retry_teleport")
        public static let allKeys: [L10nKey] = [elapsed, milestoneStateCompleted, milestoneStateFailed, milestoneStateInProgress, milestoneStatePending, notConnectedRetryWillFail, region, retryTeleport]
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
        public static let cancelCheck = L10nKey(rawValue: "shell.updates.cancel_check")
        public static let checkForUpdates = L10nKey(rawValue: "shell.updates.check_for_updates")
        public static let checkingForUpdates = L10nKey(rawValue: "shell.updates.checking_for_updates")
        public static let openAppStore = L10nKey(rawValue: "shell.updates.open_app_store")
        public static let skipThisVersion = L10nKey(rawValue: "shell.updates.skip_this_version")
        public static let updateNow = L10nKey(rawValue: "shell.updates.update_now")
        public static let allKeys: [L10nKey] = [cancelCheck, checkForUpdates, checkingForUpdates, openAppStore, skipThisVersion, updateNow]
    }

    public enum Upload {
        public static let alphaMode = L10nKey(rawValue: "shell.upload.alpha_mode")
        public static let animationSettings = L10nKey(rawValue: "shell.upload.animation_settings")
        public static let applyUnitScale = L10nKey(rawValue: "shell.upload.apply_unit_scale")
        public static let baseColor = L10nKey(rawValue: "shell.upload.base_color")
        public static let bitDepth = L10nKey(rawValue: "shell.upload.bit_depth")
        public static let cancelRemaining = L10nKey(rawValue: "shell.upload.cancel_remaining")
        public static let channels = L10nKey(rawValue: "shell.upload.channels")
        public static let characters = L10nKey(rawValue: "shell.upload.characters")
        public static let clearQueue = L10nKey(rawValue: "shell.upload.clear_queue")
        public static let clearUploaded = L10nKey(rawValue: "shell.upload.clear_uploaded")
        public static let conversion = L10nKey(rawValue: "shell.upload.conversion")
        public static let convertToYUp = L10nKey(rawValue: "shell.upload.convert_to_y_up")
        public static let convertedFromCollada = L10nKey(rawValue: "shell.upload.converted_from_collada")
        public static let copyUuid = L10nKey(rawValue: "shell.upload.copy_uuid")
        public static let defaultAssetDescription = L10nKey(rawValue: "shell.upload.default_asset_description")
        public static let defaultAssetName = L10nKey(rawValue: "shell.upload.default_asset_name")
        public static let description = L10nKey(rawValue: "shell.upload.description")
        public static let destinationFolder = L10nKey(rawValue: "shell.upload.destination_folder")
        public static let dimensions = L10nKey(rawValue: "shell.upload.dimensions")
        public static let dimensionsAreNotPowerOf = L10nKey(rawValue: "shell.upload.dimensions_are_not_power_of")
        public static let easeIn = L10nKey(rawValue: "shell.upload.ease_in")
        public static let easeOut = L10nKey(rawValue: "shell.upload.ease_out")
        public static let errorDecodeImageFile = L10nKey(rawValue: "shell.upload.error_decode_image_file")
        public static let errorMeshPackagingIncomplete = L10nKey(rawValue: "shell.upload.error_mesh_packaging_incomplete")
        public static let pipelineStateCompleted = L10nKey(rawValue: "shell.upload.pipeline_state_completed")
        public static let pipelineStateInProgress = L10nKey(rawValue: "shell.upload.pipeline_state_in_progress")
        public static let pipelineStatePending = L10nKey(rawValue: "shell.upload.pipeline_state_pending")
        public static let errorOpenImageFile = L10nKey(rawValue: "shell.upload.error_open_image_file")
        public static let errorSelectedFileEmpty = L10nKey(rawValue: "shell.upload.error_selected_file_empty")
        public static let expressionEmote = L10nKey(rawValue: "shell.upload.expression_emote")
        public static let facialExpression = L10nKey(rawValue: "shell.upload.facial_expression")
        public static let file = L10nKey(rawValue: "shell.upload.file")
        public static let frames = L10nKey(rawValue: "shell.upload.frames")
        public static let geometry = L10nKey(rawValue: "shell.upload.geometry")
        public static let gltfBinary = L10nKey(rawValue: "shell.upload.gltf_binary")
        public static let handPose = L10nKey(rawValue: "shell.upload.hand_pose")
        public static let joints = L10nKey(rawValue: "shell.upload.joints")
        public static let kind = L10nKey(rawValue: "shell.upload.kind")
        public static let lindenBalance = L10nKey(rawValue: "shell.upload.linden_balance")
        public static let lines = L10nKey(rawValue: "shell.upload.lines")
        public static let llmeshPayload = L10nKey(rawValue: "shell.upload.llmesh_payload")
        public static let loopAnimation = L10nKey(rawValue: "shell.upload.loop_animation")
        public static let loopIn = L10nKey(rawValue: "shell.upload.loop_in")
        public static let loopInPercent = L10nKey(rawValue: "shell.upload.loop_in_percent")
        public static let loopOut = L10nKey(rawValue: "shell.upload.loop_out")
        public static let loopOutPercent = L10nKey(rawValue: "shell.upload.loop_out_percent")
        public static let materials = L10nKey(rawValue: "shell.upload.materials")
        public static let micCountdown = L10nKey(rawValue: "upload_mic_countdown")
        public static let micDialogTitle = L10nKey(rawValue: "upload_mic_dialog_title")
        public static let micDiscardBody = L10nKey(rawValue: "upload_mic_discard_body")
        public static let micDiscardConfirm = L10nKey(rawValue: "upload_mic_discard_confirm")
        public static let micDiscardKeep = L10nKey(rawValue: "upload_mic_discard_keep")
        public static let micDiscardTitle = L10nKey(rawValue: "upload_mic_discard_title")
        public static let micElapsed = L10nKey(rawValue: "upload_mic_elapsed")
        public static let micEmptyCapture = L10nKey(rawValue: "upload_mic_empty_capture")
        public static let micEncodeFailed = L10nKey(rawValue: "upload_mic_encode_failed")
        public static let micEncoding = L10nKey(rawValue: "upload_mic_encoding")
        public static let micHint = L10nKey(rawValue: "upload_mic_hint")
        public static let micLevelLabel = L10nKey(rawValue: "upload_mic_level_label")
        public static let micPermissionDenied = L10nKey(rawValue: "upload_mic_permission_denied")
        public static let micPlay = L10nKey(rawValue: "upload_mic_play")
        public static let micPlaybackFailed = L10nKey(rawValue: "upload_mic_playback_failed")
        public static let micPlaybackProgress = L10nKey(rawValue: "upload_mic_playback_progress")
        public static let micReadFailed = L10nKey(rawValue: "upload_mic_read_failed")
        public static let micRetake = L10nKey(rawValue: "upload_mic_retake")
        public static let micStart = L10nKey(rawValue: "upload_mic_start")
        public static let micStop = L10nKey(rawValue: "upload_mic_stop")
        public static let micStopPlay = L10nKey(rawValue: "upload_mic_stop_play")
        public static let micUnavailable = L10nKey(rawValue: "upload_mic_unavailable")
        public static let micUseClip = L10nKey(rawValue: "upload_mic_use_clip")
        public static let metallic = L10nKey(rawValue: "shell.upload.metallic")
        public static let modify = L10nKey(rawValue: "shell.upload.modify")
        public static let nameIsLimitedTo63 = L10nKey(rawValue: "shell.upload.name_is_limited_to_63")
        public static let nextOwnerPermissions = L10nKey(rawValue: "shell.upload.next_owner_permissions")
        public static let objectBuyPermNoTransfer = L10nKey(rawValue: "commerce_object_buy_perm_no_transfer")
        public static let pickFiles = L10nKey(rawValue: "shell.upload.pick_files")
        public static let pickPhoto = L10nKey(rawValue: "shell.upload.pick_photo")
        public static let pickPhotos = L10nKey(rawValue: "shell.upload.pick_photos")
        public static let preFlight = L10nKey(rawValue: "shell.upload.pre_flight")
        public static let priority = L10nKey(rawValue: "shell.upload.priority")
        public static let queueTitle = L10nKey(rawValue: "shell.upload.queue_title")
        public static let removeItem = L10nKey(rawValue: "shell.upload.remove_item")
        public static let removeQueueItem = L10nKey(rawValue: "shell.upload.remove_queue_item")
        public static let retryFailed = L10nKey(rawValue: "shell.upload.retry_failed")
        public static let retryFailedCount = L10nKey(rawValue: "shell.upload.retry_failed_count")
        public static let retryRemaining = L10nKey(rawValue: "shell.upload.retry_remaining")
        public static let roughness = L10nKey(rawValue: "shell.upload.roughness")
        public static let sampleRate = L10nKey(rawValue: "shell.upload.sample_rate")
        public static let saveGlb = L10nKey(rawValue: "shell.upload.save_glb")
        public static let sourceAxisUnit = L10nKey(rawValue: "shell.upload.source_axis_unit")
        public static let tapConvertDaeGltf2 = L10nKey(rawValue: "shell.upload.tap_convert_dae_gltf_2")
        public static let transfer = L10nKey(rawValue: "shell.upload.transfer")
        public static let uploadReceipts = L10nKey(rawValue: "shell.upload.upload_receipts")
        public static let useCurrentFolder = L10nKey(rawValue: "shell.upload.use_current_folder")
        public static let meshPhysicsMode = L10nKey(rawValue: "shell.upload.mesh_physics_mode")
        public static let meshBoundingBoxHullHint = L10nKey(rawValue: "shell.upload.mesh_bounding_box_hull_hint")
        public static let meshIncludeSkinWeights = L10nKey(rawValue: "shell.upload.mesh_include_skin_weights")
        public static let meshJointsDetected = L10nKey(rawValue: "shell.upload.mesh_joints_detected")
        public static let meshNoJointWeights = L10nKey(rawValue: "shell.upload.mesh_no_joint_weights")
        public static let meshQuotedUploadFee = L10nKey(rawValue: "shell.upload.mesh_quoted_upload_fee")
        public static let meshDownloadWeight = L10nKey(rawValue: "shell.upload.mesh_download_weight")
        public static let meshPhysicsWeight = L10nKey(rawValue: "shell.upload.mesh_physics_weight")
        public static let meshServerWeight = L10nKey(rawValue: "shell.upload.mesh_server_weight")
        public static let meshLandImpact = L10nKey(rawValue: "shell.upload.mesh_land_impact")
        public static let meshQuoteWithoutWeights = L10nKey(rawValue: "shell.upload.mesh_quote_without_weights")
        public static let meshCalculateFeeHint = L10nKey(rawValue: "shell.upload.mesh_calculate_fee_hint")
        public static let allKeys: [L10nKey] = [alphaMode, animationSettings, applyUnitScale, baseColor, bitDepth, cancelRemaining, channels, characters, clearQueue, clearUploaded, conversion, convertToYUp, convertedFromCollada, copyUuid, defaultAssetDescription, defaultAssetName, description, destinationFolder, dimensions, dimensionsAreNotPowerOf, easeIn, easeOut, expressionEmote, facialExpression, file, frames, geometry, gltfBinary, handPose, joints, kind, lindenBalance, lines, llmeshPayload, loopAnimation, loopIn, loopInPercent, loopOut, loopOutPercent, materials, micCountdown, micDialogTitle, micDiscardBody, micDiscardConfirm, micDiscardKeep, micDiscardTitle, micElapsed, micEmptyCapture, micEncodeFailed, micEncoding, micHint, micLevelLabel, micPermissionDenied, micPlay, micPlaybackFailed, micPlaybackProgress, micReadFailed, micRetake, micStart, micStop, micStopPlay, micUnavailable, micUseClip, metallic, modify, nameIsLimitedTo63, nextOwnerPermissions, objectBuyPermNoTransfer, pickFiles, pickPhoto, pickPhotos, preFlight, priority, queueTitle, removeItem, removeQueueItem, retryFailed, retryFailedCount, retryRemaining, roughness, sampleRate, saveGlb, sourceAxisUnit, tapConvertDaeGltf2, transfer, uploadReceipts, useCurrentFolder, meshPhysicsMode, meshBoundingBoxHullHint, meshIncludeSkinWeights, meshJointsDetected, meshNoJointWeights, meshQuotedUploadFee, meshDownloadWeight, meshPhysicsWeight, meshServerWeight, meshLandImpact, meshQuoteWithoutWeights, meshCalculateFeeHint, errorDecodeImageFile, errorOpenImageFile, errorSelectedFileEmpty, errorMeshPackagingIncomplete, pipelineStateCompleted, pipelineStateInProgress, pipelineStatePending]
    }

    public enum Voice {
        public static let liveCaptionsClearAction = L10nKey(rawValue: "shell.voice.live_captions_clear_action")
        public static let liveCaptionsCopied = L10nKey(rawValue: "shell.voice.live_captions_copied")
        public static let liveCaptionsCopyA11y = L10nKey(rawValue: "shell.voice.live_captions_copy_a11y")
        public static let liveCaptionsCopyAction = L10nKey(rawValue: "shell.voice.live_captions_copy_action")
        public static let liveCaptionsErrorAudioInterrupted = L10nKey(rawValue: "shell.voice.live_captions_error_audio_interrupted")
        public static let liveCaptionsErrorLanguageUnavailable = L10nKey(rawValue: "shell.voice.live_captions_error_language_unavailable")
        public static let liveCaptionsErrorPermissionDenied = L10nKey(rawValue: "shell.voice.live_captions_error_permission_denied")
        public static let liveCaptionsErrorRecognizerBusy = L10nKey(rawValue: "shell.voice.live_captions_error_recognizer_busy")
        public static let liveCaptionsErrorUnavailable = L10nKey(rawValue: "shell.voice.live_captions_error_unavailable")
        public static let liveCaptionsHideA11y = L10nKey(rawValue: "shell.voice.live_captions_hide_a11y")
        public static let liveCaptionsListening = L10nKey(rawValue: "shell.voice.live_captions_listening")
        public static let liveCaptionsOpenSettingsAction = L10nKey(rawValue: "shell.voice.live_captions_open_settings_action")
        public static let liveCaptionsShareA11y = L10nKey(rawValue: "shell.voice.live_captions_share_a11y")
        public static let liveCaptionsShareAction = L10nKey(rawValue: "shell.voice.live_captions_share_action")
        public static let liveCaptionsSubtitle = L10nKey(rawValue: "shell.voice.live_captions_subtitle")
        public static let liveCaptionsTitle = L10nKey(rawValue: "shell.voice.live_captions_title")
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
        public static let allKeys: [L10nKey] = [liveCaptionsClearAction, liveCaptionsCopied, liveCaptionsCopyA11y, liveCaptionsCopyAction, liveCaptionsErrorAudioInterrupted, liveCaptionsErrorLanguageUnavailable, liveCaptionsErrorPermissionDenied, liveCaptionsErrorRecognizerBusy, liveCaptionsErrorUnavailable, liveCaptionsHideA11y, liveCaptionsListening, liveCaptionsOpenSettingsAction, liveCaptionsShareA11y, liveCaptionsShareAction, liveCaptionsSubtitle, liveCaptionsTitle, moderationOptions, muteAllVoices, muteForMeOnly, muteVoice, nearbyVoice, noOneIsInVoice, unmuteAllVoices, unmuteForMe, unmuteVoice, viewerDefaultsOnOnVery, voiceCallsAreNotWired, voiceProcessing]
    }

    public enum World {
        public static let cam = L10nKey(rawValue: "shell.world.cam")
        public static let fly = L10nKey(rawValue: "shell.world.fly")
        public static let hideHuds = L10nKey(rawValue: "shell.world.hide_huds")
        public static let planetViewportContentDescription = L10nKey(rawValue: "shell.world.planet_viewport_content_description")
        public static let planetViewportContentDescriptionNamed = L10nKey(rawValue: "shell.world.planet_viewport_content_description_named")
        public static let showHuds = L10nKey(rawValue: "shell.world.show_huds")
        public static let travellerFallbackName = L10nKey(rawValue: "shell.world.traveller_fallback_name")
        public static let unpackCopyDeliveryUnverified = L10nKey(rawValue: "shell.world.unpack_copy_delivery_unverified")
        public static let unpackCopyNoCopyPermission = L10nKey(rawValue: "shell.world.unpack_copy_no_copy_permission")
        public static let unpackCopyNoPermission = L10nKey(rawValue: "shell.world.unpack_copy_no_permission")
        public static let unpackCopyNotArrivedTimeout = L10nKey(rawValue: "shell.world.unpack_copy_not_arrived_timeout")
        public static let allKeys: [L10nKey] = [cam, fly, hideHuds, planetViewportContentDescription, planetViewportContentDescriptionNamed, showHuds, travellerFallbackName, unpackCopyDeliveryUnverified, unpackCopyNoCopyPermission, unpackCopyNoPermission, unpackCopyNotArrivedTimeout]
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
        public static let padButtonHint = L10nKey(rawValue: "shell.world_controls.pad_button_hint")
        public static let on = L10nKey(rawValue: "shell.world_controls.on")
        public static let run = L10nKey(rawValue: "shell.world_controls.run")
        public static let runDetent = L10nKey(rawValue: "shell.world_controls.run_detent")
        public static let runOff = L10nKey(rawValue: "shell.world_controls.run_off")
        public static let runOn = L10nKey(rawValue: "shell.world_controls.run_on")
        public static let runToggleHint = L10nKey(rawValue: "shell.world_controls.run_toggle_hint")
        public static let stagingSubtitle = L10nKey(rawValue: "shell.world_controls.staging_subtitle")
        public static let stagingTitle = L10nKey(rawValue: "shell.world_controls.staging_title")
        public static let switchToDPad = L10nKey(rawValue: "shell.world_controls.switch_to_d_pad")
        public static let switchToTouchJoystick = L10nKey(rawValue: "shell.world_controls.switch_to_touch_joystick")
        public static let allKeys: [L10nKey] = [active, axisForwardBack, axisLookPitch, axisLookYaw, axisStrafe, axisTurnYaw, axisUpDown, axisZoom, controlStyle, controllerInputStatus, gameControllers, hardwareInput, idle, liveMovementAxes, noneConnected, off, on, padButtonHint, run, runDetent, runOff, runOn, runToggleHint, stagingSubtitle, stagingTitle, switchToDPad, switchToTouchJoystick]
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
        public static let destinationGuideClearSearchA11y = L10nKey(rawValue: "shell.world_map.destination_guide_clear_search_a11y")
        public static let destinationGuideLoading = L10nKey(rawValue: "shell.world_map.destination_guide_loading")
        public static let destinationGuideMaturityA11y = L10nKey(rawValue: "shell.world_map.destination_guide_maturity_a11y")
        public static let destinationGuideMaturityAdult = L10nKey(rawValue: "shell.world_map.destination_guide_maturity_adult")
        public static let destinationGuideMaturityGeneral = L10nKey(rawValue: "shell.world_map.destination_guide_maturity_general")
        public static let destinationGuideMaturityModerate = L10nKey(rawValue: "shell.world_map.destination_guide_maturity_moderate")
        public static let destinationGuideNoMatchesDetail = L10nKey(rawValue: "shell.world_map.destination_guide_no_matches_detail")
        public static let destinationGuideNoMatchesTitle = L10nKey(rawValue: "shell.world_map.destination_guide_no_matches_title")
        public static let destinationGuideSearchLabel = L10nKey(rawValue: "shell.world_map.destination_guide_search_label")
        public static let destinationGuideSearchPlaceholder = L10nKey(rawValue: "shell.world_map.destination_guide_search_placeholder")
        public static let destinationGuideUnavailableDetail = L10nKey(rawValue: "shell.world_map.destination_guide_unavailable_detail")
        public static let destinationGuideUnavailableTitle = L10nKey(rawValue: "shell.world_map.destination_guide_unavailable_title")
        public static let destinationGuideVisitorsA11y = L10nKey(rawValue: "shell.world_map.destination_guide_visitors_a11y")
        public static let directory = L10nKey(rawValue: "shell.world_map.directory")
        public static let directoryA11y = L10nKey(rawValue: "shell.world_map.directory_a11y")
        public static let go = L10nKey(rawValue: "shell.world_map.go")
        public static let gridCoords = L10nKey(rawValue: "shell.world_map.grid_coords")
        public static let landmarkDescriptionA11y = L10nKey(rawValue: "shell.world_map.landmark_description_a11y")
        public static let landmarkNameA11y = L10nKey(rawValue: "shell.world_map.landmark_name_a11y")
        public static let landmarkNamePlaceholder = L10nKey(rawValue: "shell.world_map.landmark_name_placeholder")
        public static let legend = L10nKey(rawValue: "shell.world_map.legend")
        public static let legendA11y = L10nKey(rawValue: "shell.world_map.legend_a11y")
        public static let legendMaturityNotice = L10nKey(rawValue: "shell.world_map.legend_maturity_notice")
        public static let legendOverlaysSection = L10nKey(rawValue: "shell.world_map.legend_overlays_section")
        public static let legendTitle = L10nKey(rawValue: "shell.world_map.legend_title")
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
        public static let overlayAdultEvents = L10nKey(rawValue: "shell.world_map.overlay_adult_events")
        public static let overlayAdultEventsSummary = L10nKey(rawValue: "shell.world_map.overlay_adult_events_summary")
        public static let overlayGeneralEvents = L10nKey(rawValue: "shell.world_map.overlay_general_events")
        public static let overlayGeneralEventsSummary = L10nKey(rawValue: "shell.world_map.overlay_general_events_summary")
        public static let overlayInfohubs = L10nKey(rawValue: "shell.world_map.overlay_infohubs")
        public static let overlayInfohubsSummary = L10nKey(rawValue: "shell.world_map.overlay_infohubs_summary")
        public static let overlayLandForSale = L10nKey(rawValue: "shell.world_map.overlay_land_for_sale")
        public static let overlayLandForSaleSummary = L10nKey(rawValue: "shell.world_map.overlay_land_for_sale_summary")
        public static let overlayLandPriceArea = L10nKey(rawValue: "shell.world_map.overlay_land_price_area")
        public static let overlayModerateEvents = L10nKey(rawValue: "shell.world_map.overlay_moderate_events")
        public static let overlayModerateEventsSummary = L10nKey(rawValue: "shell.world_map.overlay_moderate_events_summary")
        public static let overlayPeople = L10nKey(rawValue: "shell.world_map.overlay_people")
        public static let overlayPeopleSummary = L10nKey(rawValue: "shell.world_map.overlay_people_summary")
        public static let overlaySummaryCounts = L10nKey(rawValue: "shell.world_map.overlay_summary_counts")
        public static let overlayTelehub = L10nKey(rawValue: "shell.world_map.overlay_telehub")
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
        public static let allKeys: [L10nKey] = [agentsOnline, categoryA11y, categoryAll, center, centerA11y, createLandmarkA11y, createLandmarkFailed, createLandmarkHere, createdLandmark, currentLocation, descriptionOptional, destinationGuideClearSearchA11y, destinationGuideLoading, destinationGuideMaturityA11y, destinationGuideMaturityAdult, destinationGuideMaturityGeneral, destinationGuideMaturityModerate, destinationGuideNoMatchesDetail, destinationGuideNoMatchesTitle, destinationGuideSearchLabel, destinationGuideSearchPlaceholder, destinationGuideUnavailableDetail, destinationGuideUnavailableTitle, destinationGuideVisitorsA11y, directory, directoryA11y, go, gridCoords, landmarkDescriptionA11y, landmarkNameA11y, landmarkNamePlaceholder, legend, legendA11y, legendMaturityNotice, legendOverlaysSection, legendTitle, mapSummaryBase, mapSummaryOffline, mapSummaryOnline, mapSummaryRegion, modeDestinations, modeHistory, modeLandmarks, modeMinimap, modeViewA11y, modeWorldMap, noLandmarksHint, noLandmarksSaved, noTeleportHistory, noTeleportHistoryHint, offlineWater, overlayAdultEvents, overlayAdultEventsSummary, overlayGeneralEvents, overlayGeneralEventsSummary, overlayInfohubs, overlayInfohubsSummary, overlayLandForSale, overlayLandForSaleSummary, overlayLandPriceArea, overlayModerateEvents, overlayModerateEventsSummary, overlayPeople, overlayPeopleSummary, overlaySummaryCounts, overlayTelehub, quickNavigation, savedLandmarksCount, search, searchA11y, slurlA11y, slurlPlaceholder, teleportBackA11y, teleportBackShortA11y, teleportForwardA11y, teleportForwardShortA11y, teleportToRegionCoordsA11y, visitedLocations, zoomInA11y, zoomOutA11y]
    }

    public enum Ui {
        public static let about = L10nKey(rawValue: "shell.ui.about")
        public static let aboutSecondLife = L10nKey(rawValue: "shell.ui.about_second_life")
        public static let accessBanLists = L10nKey(rawValue: "shell.ui.access_ban_lists")
        public static let accessList = L10nKey(rawValue: "shell.ui.access_list")
        public static let accountActionsFor = L10nKey(rawValue: "shell.ui.account_actions_for")
        public static let activeColourPresetGroup = L10nKey(rawValue: "shell.ui.active_colour_preset_group")
        public static let adaptiveDataSaver = L10nKey(rawValue: "shell.ui.adaptive_data_saver")
        public static let adaptiveDataSaverFooter = L10nKey(rawValue: "shell.ui.adaptive_data_saver_footer")
        public static let addAsAFriend = L10nKey(rawValue: "shell.ui.add_as_a_friend")
        public static let addAssetToBlacklist = L10nKey(rawValue: "shell.ui.add_asset_to_blacklist")
        public static let addFromInventory = L10nKey(rawValue: "shell.ui.add_from_inventory")
        public static let addMutedEntry = L10nKey(rawValue: "shell.ui.add_muted_entry")
        public static let addThisAnimationToTheSelected = L10nKey(rawValue: "shell.ui.add_this_animation_to_the_selected")
        public static let addToAssetBlacklist = L10nKey(rawValue: "shell.ui.add_to_asset_blacklist")
        public static let addToList = L10nKey(rawValue: "shell.ui.add_to_list")
        public static let addToMuteList = L10nKey(rawValue: "shell.ui.add_to_mute_list")
        public static let addToObject = L10nKey(rawValue: "shell.ui.add_to_object")
        public static let advanceToTheNextStandAnimation = L10nKey(rawValue: "shell.ui.advance_to_the_next_stand_animation")
        public static let ambientOcclusionSsao = L10nKey(rawValue: "shell.ui.ambient_occlusion_ssao")
        public static let animationOverrider = L10nKey(rawValue: "shell.ui.animation_overrider")
        public static let antiAliasing = L10nKey(rawValue: "shell.ui.anti_aliasing")
        public static let aoStatus = L10nKey(rawValue: "shell.ui.ao_status")
        public static let appleThermalPowerPerformance = L10nKey(rawValue: "shell.ui.apple_thermal_power_performance")
        public static let appliesTheColourPalette = L10nKey(rawValue: "shell.ui.applies_the_colour_palette")
        public static let appliesTheLayoutPack = L10nKey(rawValue: "shell.ui.applies_the_layout_pack")
        public static let applyAccessibilitySettings = L10nKey(rawValue: "shell.ui.apply_accessibility_settings")
        public static let applyPreset = L10nKey(rawValue: "shell.ui.apply_preset")
        public static let applyRemapTable = L10nKey(rawValue: "shell.ui.apply_remap_table")
        public static let applyToParcel = L10nKey(rawValue: "shell.ui.apply_to_parcel")
        public static let applyToRegion = L10nKey(rawValue: "shell.ui.apply_to_region")
        public static let assetType = L10nKey(rawValue: "shell.ui.asset_type")
        public static let autoReconnectAfterNetworkChange = L10nKey(rawValue: "shell.ui.auto_reconnect_after_network_change")
        public static let automaticGainControl = L10nKey(rawValue: "shell.ui.automatic_gain_control")
        public static let batterySaver = L10nKey(rawValue: "shell.ui.battery_saver")
        public static let bind = L10nKey(rawValue: "shell.ui.bind")
        public static let bindsEscapeToThisActionEscape = L10nKey(rawValue: "shell.ui.binds_escape_to_this_action_escape")
        public static let bindsTabToThisActionShift = L10nKey(rawValue: "shell.ui.binds_tab_to_this_action_shift")
        public static let bindsTo = L10nKey(rawValue: "shell.ui.binds_to")
        public static let blacklist = L10nKey(rawValue: "shell.ui.blacklist")
        public static let blank = L10nKey(rawValue: "shell.ui.blank")
        public static let boundTo = L10nKey(rawValue: "shell.ui.bound_to")
        public static let browse = L10nKey(rawValue: "shell.ui.browse")
        public static let browseTexture = L10nKey(rawValue: "shell.ui.browse_texture")
        public static let build = L10nKey(rawValue: "shell.ui.build")
        public static let buyL = L10nKey(rawValue: "shell.ui.buy_l")
        public static let call = L10nKey(rawValue: "shell.ui.call")
        public static let cameraMode = L10nKey(rawValue: "shell.ui.camera_mode")
        public static let cameraMode2 = L10nKey(rawValue: "shell.ui.camera_mode_2")
        public static let cameraX = L10nKey(rawValue: "shell.ui.camera_x")
        public static let cameraY = L10nKey(rawValue: "shell.ui.camera_y")
        public static let cameraZ = L10nKey(rawValue: "shell.ui.camera_z")
        public static let cancelTeleport = L10nKey(rawValue: "shell.ui.cancel_teleport")
        public static let captureKeyframeFromTheLiveCamera = L10nKey(rawValue: "shell.ui.capture_keyframe_from_the_live_camera")
        public static let channel0IsPublicLocalChat = L10nKey(rawValue: "shell.ui.channel_0_is_public_local_chat")
        public static let chatChannel = L10nKey(rawValue: "shell.ui.chat_channel")
        public static let chatImLogs = L10nKey(rawValue: "shell.ui.chat_im_logs")
        public static let chatLogStatus = L10nKey(rawValue: "shell.ui.chat_log_status")
        public static let checksTheAppStoreForA = L10nKey(rawValue: "shell.ui.checks_the_app_store_for_a")
        public static let checksTheAppStoreForUpdates = L10nKey(rawValue: "shell.ui.checks_the_app_store_for_updates")
        public static let clearAllCaches = L10nKey(rawValue: "shell.ui.clear_all_caches")
        public static let clearAllQueuedBugReports = L10nKey(rawValue: "shell.ui.clear_all_queued_bug_reports")
        public static let clearChatLogs = L10nKey(rawValue: "shell.ui.clear_chat_logs")
        public static let clearChatLogs2 = L10nKey(rawValue: "shell.ui.clear_chat_logs_2")
        public static let clearLogSearch = L10nKey(rawValue: "shell.ui.clear_log_search")
        public static let clearSessionDerenders = L10nKey(rawValue: "shell.ui.clear_session_derenders")
        public static let clearTemporaryDerenders = L10nKey(rawValue: "shell.ui.clear_temporary_derenders")
        public static let clearTexture = L10nKey(rawValue: "shell.ui.clear_texture")
        public static let close = L10nKey(rawValue: "shell.ui.close")
        public static let closeObjectSelection = L10nKey(rawValue: "shell.ui.close_object_selection")
        public static let closePurchasePreview = L10nKey(rawValue: "shell.ui.close_purchase_preview")
        public static let compactRenderStatsStrip = L10nKey(rawValue: "shell.ui.compact_render_stats_strip")
        public static let compilerOutput = L10nKey(rawValue: "shell.ui.compiler_output")
        public static let confirmPayL = L10nKey(rawValue: "shell.ui.confirm_pay_l")
        public static let controllerMapping = L10nKey(rawValue: "shell.ui.controller_mapping")
        public static let controlsAndKeybindings = L10nKey(rawValue: "shell.ui.controls_and_keybindings")
        public static let controlsAndKeybindingsTitle = L10nKey(rawValue: "shell.ui.controls_and_keybindings_title")
        public static let copyMarkdownFor = L10nKey(rawValue: "shell.ui.copy_markdown_for")
        public static let copyTheActivePresetSOffsets = L10nKey(rawValue: "shell.ui.copy_the_active_preset_s_offsets")
        public static let copyToInventory = L10nKey(rawValue: "shell.ui.copy_to_inventory")
        public static let copyUuidFor = L10nKey(rawValue: "shell.ui.copy_uuid_for")
        public static let copyWear = L10nKey(rawValue: "shell.ui.copy_wear")
        public static let createASetWithThisName = L10nKey(rawValue: "shell.ui.create_a_set_with_this_name")
        public static let customizeKeyboardChordsGameController = L10nKey(rawValue: "shell.ui.customize_keyboard_chords_game_controller")
        public static let dPad = L10nKey(rawValue: "shell.ui.d_pad")
        public static let dPadIsTheOnScreen = L10nKey(rawValue: "shell.ui.d_pad_is_the_on_screen")
        public static let dataSaverMode = L10nKey(rawValue: "shell.ui.data_saver_mode")
        public static let dataSaverStatus = L10nKey(rawValue: "shell.ui.data_saver_status")
        public static let dataSaverStatusSummary = L10nKey(rawValue: "shell.ui.data_saver_status_summary")
        public static let dataSaverTextureCapPreset = L10nKey(rawValue: "shell.ui.data_saver_texture_cap_preset")
        public static let dayLength = L10nKey(rawValue: "shell.ui.day_length")
        public static let deleteBox = L10nKey(rawValue: "shell.ui.delete_box")
        public static let deleteCustomPreset = L10nKey(rawValue: "shell.ui.delete_custom_preset")
        public static let deleteCustomPreset2 = L10nKey(rawValue: "shell.ui.delete_custom_preset_2")
        public static let deletePreset = L10nKey(rawValue: "shell.ui.delete_preset")
        public static let deleteReport = L10nKey(rawValue: "shell.ui.delete_report")
        public static let deleteSavedPreset = L10nKey(rawValue: "shell.ui.delete_saved_preset")
        public static let deleteTheActiveSetTheLast = L10nKey(rawValue: "shell.ui.delete_the_active_set_the_last")
        public static let deleteTrack = L10nKey(rawValue: "shell.ui.delete_track")
        public static let derender = L10nKey(rawValue: "shell.ui.derender")
        public static let destination = L10nKey(rawValue: "shell.ui.destination")
        public static let discardUnsavedChanges = L10nKey(rawValue: "shell.ui.discard_unsaved_changes")
        public static let discardUnsavedSliderEditsFor = L10nKey(rawValue: "shell.ui.discard_unsaved_slider_edits_for")
        public static let dismissAlert = L10nKey(rawValue: "shell.ui.dismiss_alert")
        public static let dismissCrashReportPrompt = L10nKey(rawValue: "shell.ui.dismiss_crash_report_prompt")
        public static let dismissTeleportProgress = L10nKey(rawValue: "shell.ui.dismiss_teleport_progress")
        public static let dismissUnpackStatus = L10nKey(rawValue: "shell.ui.dismiss_unpack_status")
        public static let dismissesThisScriptDialogWithoutSending = L10nKey(rawValue: "shell.ui.dismisses_this_script_dialog_without_sending")
        public static let distance = L10nKey(rawValue: "shell.ui.distance")
        public static let dragToMoveOrUseVoiceover = L10nKey(rawValue: "shell.ui.drag_to_move_or_use_voiceover")
        public static let echoCancellation = L10nKey(rawValue: "shell.ui.echo_cancellation")
        public static let editProfile = L10nKey(rawValue: "shell.ui.edit_profile")
        public static let editingPreset = L10nKey(rawValue: "shell.ui.editing_preset")
        public static let elapsedTime = L10nKey(rawValue: "shell.ui.elapsed_time")
        public static let error = L10nKey(rawValue: "shell.ui.error")
        public static let filterResidents = L10nKey(rawValue: "shell.ui.filter_residents")
        public static let filtersColourPresetsTo = L10nKey(rawValue: "shell.ui.filters_colour_presets_to")
        public static let firstLifeNotes = L10nKey(rawValue: "shell.ui.first_life_notes")
        public static let focusX = L10nKey(rawValue: "shell.ui.focus_x")
        public static let focusY = L10nKey(rawValue: "shell.ui.focus_y")
        public static let focusZ = L10nKey(rawValue: "shell.ui.focus_z")
        public static let folder = L10nKey(rawValue: "shell.ui.folder")
        public static let framing = L10nKey(rawValue: "shell.ui.framing")
        public static let framingMode = L10nKey(rawValue: "shell.ui.framing_mode")
        public static let fullbright = L10nKey(rawValue: "shell.ui.fullbright")
        public static let groups = L10nKey(rawValue: "shell.ui.groups")
        public static let hidesPromptsForThisRelease = L10nKey(rawValue: "shell.ui.hides_prompts_for_this_release")
        public static let holdOrToggle = L10nKey(rawValue: "shell.ui.hold_or_toggle")
        public static let holdToggleHint = L10nKey(rawValue: "shell.ui.hold_toggle_hint")
        public static let hoverHeight = L10nKey(rawValue: "shell.ui.hover_height")
        public static let howLongEachStandAnimationPlays = L10nKey(rawValue: "shell.ui.how_long_each_stand_animation_plays")
        public static let imagePreviewByPixels = L10nKey(rawValue: "shell.ui.image_preview_by_pixels")
        public static let inspect = L10nKey(rawValue: "shell.ui.inspect")
        public static let inspectBuyOrViewContentsOf = L10nKey(rawValue: "shell.ui.inspect_buy_or_view_contents_of")
        public static let inspectInBuildStudio = L10nKey(rawValue: "shell.ui.inspect_in_build_studio")
        public static let interpolationPhaseOutDisabled = L10nKey(rawValue: "shell.ui.interpolation_phase_out_disabled")
        public static let interpolationPhaseOutSeconds = L10nKey(rawValue: "shell.ui.interpolation_phase_out_seconds")
        public static let interpolationTimeDisabled = L10nKey(rawValue: "shell.ui.interpolation_time_disabled")
        public static let interpolationTimeSeconds = L10nKey(rawValue: "shell.ui.interpolation_time_seconds")
        public static let joinDetails = L10nKey(rawValue: "shell.ui.join_details")
        public static let joinSpatialVoice = L10nKey(rawValue: "shell.ui.join_spatial_voice")
        public static let joystickHorizontalDirection = L10nKey(rawValue: "shell.ui.joystick_horizontal_direction")
        public static let keepEditing = L10nKey(rawValue: "shell.ui.keep_editing")
        public static let keyframeAt = L10nKey(rawValue: "shell.ui.keyframe_at")
        public static let keyframeTime = L10nKey(rawValue: "shell.ui.keyframe_time")
        public static let label = L10nKey(rawValue: "shell.ui.label")
        public static let label2 = L10nKey(rawValue: "shell.ui.label_2")
        public static let label3 = L10nKey(rawValue: "shell.ui.label_3")
        public static let label4 = L10nKey(rawValue: "shell.ui.label_4")
        public static let label5 = L10nKey(rawValue: "shell.ui.label_5")
        public static let label6 = L10nKey(rawValue: "shell.ui.label_6")
        public static let lastCaptureCameraSpec = L10nKey(rawValue: "shell.ui.last_capture_camera_spec")
        public static let leaveVoice = L10nKey(rawValue: "shell.ui.leave_voice")
        public static let liveCaptionsVoiceDescription = L10nKey(rawValue: "shell.ui.live_captions_voice_description")
        public static let localRegion = L10nKey(rawValue: "shell.ui.local_region")
        public static let localRegionAccessMode = L10nKey(rawValue: "shell.ui.local_region_access_mode")
        public static let localRegionFailed = L10nKey(rawValue: "shell.ui.local_region_failed")
        public static let lodDebugOverlay = L10nKey(rawValue: "shell.ui.lod_debug_overlay")
        public static let loopTrack = L10nKey(rawValue: "shell.ui.loop_track")
        public static let lslByteCountUtf8 = L10nKey(rawValue: "shell.ui.lsl_byte_count_utf8")
        public static let lslCaseSensitive = L10nKey(rawValue: "shell.ui.lsl_case_sensitive")
        public static let lslCursorPosition = L10nKey(rawValue: "shell.ui.lsl_cursor_position")
        public static let lslDiscardChangesMessage = L10nKey(rawValue: "shell.ui.lsl_discard_changes_message")
        public static let lslFind = L10nKey(rawValue: "shell.ui.lsl_find")
        public static let lslFindPlaceholder = L10nKey(rawValue: "shell.ui.lsl_find_placeholder")
        public static let lslGo = L10nKey(rawValue: "shell.ui.lsl_go")
        public static let lslGoToLine = L10nKey(rawValue: "shell.ui.lsl_go_to_line")
        public static let lslLineNumber = L10nKey(rawValue: "shell.ui.lsl_line_number")
        public static let lslMatchCounter = L10nKey(rawValue: "shell.ui.lsl_match_counter")
        public static let lslMono = L10nKey(rawValue: "shell.ui.lsl_mono")
        public static let lslNextMatch = L10nKey(rawValue: "shell.ui.lsl_next_match")
        public static let lslNoMatches = L10nKey(rawValue: "shell.ui.lsl_no_matches")
        public static let lslPreviousMatch = L10nKey(rawValue: "shell.ui.lsl_previous_match")
        public static let lslReplaceAll = L10nKey(rawValue: "shell.ui.lsl_replace_all")
        public static let lslReplacePlaceholder = L10nKey(rawValue: "shell.ui.lsl_replace_placeholder")
        public static let lslRunning = L10nKey(rawValue: "shell.ui.lsl_running")
        public static let manageFriendPermissionsFor = L10nKey(rawValue: "shell.ui.manage_friend_permissions_for")
        public static let mention = L10nKey(rawValue: "shell.ui.mention")
        public static let mentionedYou = L10nKey(rawValue: "shell.ui.mentioned_you")
        public static let mentionedYouTapToOpenProfile = L10nKey(rawValue: "shell.ui.mentioned_you_tap_to_open_profile")
        public static let meshLODDebugOverlay = L10nKey(rawValue: "shell.ui.mesh_l_o_d_debug_overlay")
        public static let message = L10nKey(rawValue: "shell.ui.message")
        public static let meteredDataBudgetWarning = L10nKey(rawValue: "shell.ui.metered_data_budget_warning")
        public static let milestone = L10nKey(rawValue: "shell.ui.milestone")
        public static let moderationSection = L10nKey(rawValue: "shell.ui.moderation_section")
        public static let modifyMyObjects = L10nKey(rawValue: "shell.ui.modify_my_objects")
        public static let moreActions = L10nKey(rawValue: "shell.ui.more_actions")
        public static let motionSmoothingComingWith3dView = L10nKey(rawValue: "shell.ui.motion_smoothing_coming_with_3d_view")
        public static let moveGrabbedObject = L10nKey(rawValue: "shell.ui.move_grabbed_object")
        public static let moveGrabbedObjectToThePosition = L10nKey(rawValue: "shell.ui.move_grabbed_object_to_the_position")
        public static let movementControlStyle = L10nKey(rawValue: "shell.ui.movement_control_style")
        public static let mute = L10nKey(rawValue: "shell.ui.mute")
        public static let muteResident = L10nKey(rawValue: "shell.ui.mute_resident")
        public static let navigatesUpOneFolder = L10nKey(rawValue: "shell.ui.navigates_up_one_folder")
        public static let newScript = L10nKey(rawValue: "shell.ui.new_script")
        public static let noCopySharingGivesAwayOnlyCopy = L10nKey(rawValue: "shell.ui.no_copy_sharing_gives_away_only_copy")
        public static let noMatchingInventoryItems = L10nKey(rawValue: "shell.ui.no_matching_inventory_items")
        public static let noViewportFrameCaptured = L10nKey(rawValue: "shell.ui.no_viewport_frame_captured")
        public static let noiseSuppression = L10nKey(rawValue: "shell.ui.noise_suppression")
        public static let notConnectedRetryWillFailImmediately = L10nKey(rawValue: "shell.ui.not_connected_retry_will_fail_immediately")
        public static let nothingToShareHereYet = L10nKey(rawValue: "shell.ui.nothing_to_share_here_yet")
        public static let notices = L10nKey(rawValue: "shell.ui.notices")
        public static let offerTeleportTo = L10nKey(rawValue: "shell.ui.offer_teleport_to")
        public static let offline = L10nKey(rawValue: "shell.ui.offline")
        public static let onYourSitAnimationPlaysWhen = L10nKey(rawValue: "shell.ui.on_your_sit_animation_plays_when")
        public static let online = L10nKey(rawValue: "shell.ui.online")
        public static let openAppleLiveCaptionsSettings = L10nKey(rawValue: "shell.ui.open_apple_live_captions_settings")
        public static let openFolder = L10nKey(rawValue: "shell.ui.open_folder")
        public static let openInBrowser = L10nKey(rawValue: "shell.ui.open_in_browser")
        public static let openProfile = L10nKey(rawValue: "shell.ui.open_profile")
        public static let openProfileFor = L10nKey(rawValue: "shell.ui.open_profile_for")
        public static let openRoutinesAndAutoRulesStudio = L10nKey(rawValue: "shell.ui.open_routines_and_auto_rules_studio")
        public static let opensFolder = L10nKey(rawValue: "shell.ui.opens_folder")
        public static let opensLiveKeyboardAndGameController = L10nKey(rawValue: "shell.ui.opens_live_keyboard_and_game_controller")
        public static let opensModeratorVoiceControlsForAnd = L10nKey(rawValue: "shell.ui.opens_moderator_voice_controls_for_and")
        public static let opensPaymentSheetFor = L10nKey(rawValue: "shell.ui.opens_payment_sheet_for")
        public static let opensSystemAccessibilityLiveCaptions = L10nKey(rawValue: "shell.ui.opens_system_accessibility_live_captions")
        public static let opensTheAppStorePageTo = L10nKey(rawValue: "shell.ui.opens_the_app_store_page_to")
        public static let opensTheGamepadDiagramTapA = L10nKey(rawValue: "shell.ui.opens_the_gamepad_diagram_tap_a")
        public static let parentFolder = L10nKey(rawValue: "shell.ui.parent_folder")
        public static let pausedByDataSaverNote = L10nKey(rawValue: "shell.ui.paused_by_data_saver_note")
        public static let payLToObject = L10nKey(rawValue: "shell.ui.pay_l_to_object")
        public static let people = L10nKey(rawValue: "shell.ui.people")
        public static let peopleSection = L10nKey(rawValue: "shell.ui.people_section")
        public static let performanceMonitorHud = L10nKey(rawValue: "shell.ui.performance_monitor_hud")
        public static let permanentlyBlacklist = L10nKey(rawValue: "shell.ui.permanently_blacklist")
        public static let persistPermanently = L10nKey(rawValue: "shell.ui.persist_permanently")
        public static let pickTheNextStandAnimationAt = L10nKey(rawValue: "shell.ui.pick_the_next_stand_animation_at")
        public static let picks = L10nKey(rawValue: "shell.ui.picks")
        public static let playGesture = L10nKey(rawValue: "shell.ui.play_gesture")
        public static let playTrack = L10nKey(rawValue: "shell.ui.play_track")
        public static let playbackState = L10nKey(rawValue: "shell.ui.playback_state")
        public static let playhead = L10nKey(rawValue: "shell.ui.playhead")
        public static let presenceAutoResponse = L10nKey(rawValue: "shell.ui.presence_auto_response")
        public static let presenceSavedAccounts = L10nKey(rawValue: "shell.ui.presence_saved_accounts")
        public static let presenceStatusTapToChange = L10nKey(rawValue: "shell.ui.presence_status_tap_to_change")
        public static let presetName = L10nKey(rawValue: "shell.ui.preset_name")
        public static let previousCrashDetected = L10nKey(rawValue: "shell.ui.previous_crash_detected")
        public static let pushToTalk = L10nKey(rawValue: "shell.ui.push_to_talk")
        public static let rebind = L10nKey(rawValue: "shell.ui.rebind")
        public static let rebind2 = L10nKey(rawValue: "shell.ui.rebind_2")
        public static let rebindKey = L10nKey(rawValue: "shell.ui.rebind_key")
        public static let recenterGyro = L10nKey(rawValue: "shell.ui.recenter_gyro")
        public static let refreshCameraPresetsAndTheCamera = L10nKey(rawValue: "shell.ui.refresh_camera_presets_and_the_camera")
        public static let refreshGestures = L10nKey(rawValue: "shell.ui.refresh_gestures")
        public static let refreshLindenDollarBalance = L10nKey(rawValue: "shell.ui.refresh_linden_dollar_balance")
        public static let refreshNearbyObjectsLandmarksGesturesAnd = L10nKey(rawValue: "shell.ui.refresh_nearby_objects_landmarks_gestures_and")
        public static let region = L10nKey(rawValue: "shell.ui.region")
        public static let regionCrossingInterpolationTimeDisabled = L10nKey(rawValue: "shell.ui.region_crossing_interpolation_time_disabled")
        public static let regionCrossingInterpolationTimeSeconds = L10nKey(rawValue: "shell.ui.region_crossing_interpolation_time_seconds")
        public static let reloadsTheCurrentInventoryFolder = L10nKey(rawValue: "shell.ui.reloads_the_current_inventory_folder")
        public static let remapKeysAndButtons = L10nKey(rawValue: "shell.ui.remap_keys_and_buttons")
        public static let remapKeysButtons = L10nKey(rawValue: "shell.ui.remap_keys_buttons")
        public static let removeFriend = L10nKey(rawValue: "shell.ui.remove_friend")
        public static let removeFrom = L10nKey(rawValue: "shell.ui.remove_from")
        public static let removeFromFriends = L10nKey(rawValue: "shell.ui.remove_from_friends")
        public static let removesTheBindingFrom = L10nKey(rawValue: "shell.ui.removes_the_binding_from")
        public static let reopenPane = L10nKey(rawValue: "shell.ui.reopen_pane")
        public static let replace = L10nKey(rawValue: "shell.ui.replace")
        public static let replaceTheBuiltInLocomotionAnimations = L10nKey(rawValue: "shell.ui.replace_the_built_in_locomotion_animations")
        public static let replaceUnbind = L10nKey(rawValue: "shell.ui.replace_unbind")
        public static let replaceUnbindTheOtherAction = L10nKey(rawValue: "shell.ui.replace_unbind_the_other_action")
        public static let requestBriefBackgroundGraceTime = L10nKey(rawValue: "shell.ui.request_brief_background_grace_time")
        public static let requestTeleport = L10nKey(rawValue: "shell.ui.request_teleport")
        public static let requestTeleportFrom = L10nKey(rawValue: "shell.ui.request_teleport_from")
        public static let resetCameraPresetsToDefaults = L10nKey(rawValue: "shell.ui.reset_camera_presets_to_defaults")
        public static let resetChatChannelTo0 = L10nKey(rawValue: "shell.ui.reset_chat_channel_to_0")
        public static let resetCounter = L10nKey(rawValue: "shell.ui.reset_counter")
        public static let resetLODFactorTo = L10nKey(rawValue: "shell.ui.reset_l_o_d_factor_to")
        public static let resetSessionMeteredDataCounter = L10nKey(rawValue: "shell.ui.reset_session_metered_data_counter")
        public static let resetsAvatarHoverHeightTo0 = L10nKey(rawValue: "shell.ui.resets_avatar_hover_height_to_0")
        public static let residentDetails = L10nKey(rawValue: "shell.ui.resident_details")
        public static let residentId = L10nKey(rawValue: "shell.ui.resident_id")
        public static let resolution = L10nKey(rawValue: "shell.ui.resolution")
        public static let restoresTheSlStandardPresetA = L10nKey(rawValue: "shell.ui.restores_the_sl_standard_preset_a")
        public static let restoresTheViewerDefaultsKeyboardAnd = L10nKey(rawValue: "shell.ui.restores_the_viewer_defaults_keyboard_and")
        public static let resumeAudio = L10nKey(rawValue: "shell.ui.resume_audio")
        public static let resumeFromHold = L10nKey(rawValue: "shell.ui.resume_from_hold")
        public static let retake = L10nKey(rawValue: "shell.ui.retake")
        public static let retakeSnapshot = L10nKey(rawValue: "shell.ui.retake_snapshot")
        public static let retryTeleportTo = L10nKey(rawValue: "shell.ui.retry_teleport_to")
        public static let revert = L10nKey(rawValue: "shell.ui.revert")
        public static let routinesAndRules = L10nKey(rawValue: "shell.ui.routines_and_rules")
        public static let saveAndApplyEditedPreset = L10nKey(rawValue: "shell.ui.save_and_apply_edited_preset")
        public static let saveCustomPreset = L10nKey(rawValue: "shell.ui.save_custom_preset")
        public static let saveEditedPreset = L10nKey(rawValue: "shell.ui.save_edited_preset")
        public static let saveGraphicsPreset = L10nKey(rawValue: "shell.ui.save_graphics_preset")
        public static let saveLogsAsTextFile = L10nKey(rawValue: "shell.ui.save_logs_as_text_file")
        public static let savePreset = L10nKey(rawValue: "shell.ui.save_preset")
        public static let saveToDiskEllipsis = L10nKey(rawValue: "shell.ui.save_to_disk_ellipsis")
        public static let saveToInventory = L10nKey(rawValue: "shell.ui.save_to_inventory")
        public static let saveToPhotos = L10nKey(rawValue: "shell.ui.save_to_photos")
        public static let saveTrack = L10nKey(rawValue: "shell.ui.save_track")
        public static let screenSpaceReflectionsSsr = L10nKey(rawValue: "shell.ui.screen_space_reflections_ssr")
        public static let searchLoadedInventory = L10nKey(rawValue: "shell.ui.search_loaded_inventory")
        public static let searchTranscripts = L10nKey(rawValue: "shell.ui.search_transcripts")
        public static let seeOnMap = L10nKey(rawValue: "shell.ui.see_on_map")
        public static let seeOnlineStatus = L10nKey(rawValue: "shell.ui.see_online_status")
        public static let segmentDuration = L10nKey(rawValue: "shell.ui.segment_duration")
        public static let selectObjectForMoving = L10nKey(rawValue: "shell.ui.select_object_for_moving")
        public static let selectsThis = L10nKey(rawValue: "shell.ui.selects_this")
        public static let sendBugReportToGithub = L10nKey(rawValue: "shell.ui.send_bug_report_to_github")
        public static let sendBugReportToGithub2 = L10nKey(rawValue: "shell.ui.send_bug_report_to_github_2")
        public static let sendChatMessage = L10nKey(rawValue: "shell.ui.send_chat_message")
        public static let sendQueuedReportsToCollectorNow = L10nKey(rawValue: "shell.ui.send_queued_reports_to_collector_now")
        public static let sendsYourTypedReplyToThe = L10nKey(rawValue: "shell.ui.sends_your_typed_reply_to_the")
        public static let sessionBudgetWarning = L10nKey(rawValue: "shell.ui.session_budget_warning")
        public static let sessionDataBudgetWarningThreshold = L10nKey(rawValue: "shell.ui.session_data_budget_warning_threshold")
        public static let sessionMeteredData = L10nKey(rawValue: "shell.ui.session_metered_data")
        public static let shareChatLogs = L10nKey(rawValue: "shell.ui.share_chat_logs")
        public static let shareInventory = L10nKey(rawValue: "shell.ui.share_inventory")
        public static let shareInventoryWith = L10nKey(rawValue: "shell.ui.share_inventory_with")
        public static let shareItemWith = L10nKey(rawValue: "shell.ui.share_item_with")
        public static let shareReport = L10nKey(rawValue: "shell.ui.share_report")
        public static let shareWith = L10nKey(rawValue: "shell.ui.share_with")
        public static let showInSearch = L10nKey(rawValue: "shell.ui.show_in_search")
        public static let sit = L10nKey(rawValue: "shell.ui.sit")
        public static let sitOn = L10nKey(rawValue: "shell.ui.sit_on")
        public static let slStandardIsTwinStickMovement = L10nKey(rawValue: "shell.ui.sl_standard_is_twin_stick_movement")
        public static let snapshot = L10nKey(rawValue: "shell.ui.snapshot")
        public static let snapshotDescription = L10nKey(rawValue: "shell.ui.snapshot_description")
        public static let snapshotName = L10nKey(rawValue: "shell.ui.snapshot_name")
        public static let snapshotPreview = L10nKey(rawValue: "shell.ui.snapshot_preview")
        public static let socialActionsFor = L10nKey(rawValue: "shell.ui.social_actions_for")
        public static let speechRange = L10nKey(rawValue: "shell.ui.speech_range")
        public static let stand = L10nKey(rawValue: "shell.ui.stand")
        public static let start = L10nKey(rawValue: "shell.ui.start")
        public static let startAnimation = L10nKey(rawValue: "shell.ui.start_animation")
        public static let status = L10nKey(rawValue: "shell.ui.status")
        public static let step = L10nKey(rawValue: "shell.ui.step")
        public static let stopAnimation = L10nKey(rawValue: "shell.ui.stop_animation")
        public static let stopPlayback = L10nKey(rawValue: "shell.ui.stop_playback")
        public static let streamVolume = L10nKey(rawValue: "shell.ui.stream_volume")
        public static let tapAnyPresetGroupBelowTo = L10nKey(rawValue: "shell.ui.tap_any_preset_group_below_to")
        public static let teleportPhase = L10nKey(rawValue: "shell.ui.teleport_phase")
        public static let teleportProgress = L10nKey(rawValue: "shell.ui.teleport_progress")
        public static let teleportToLandmark = L10nKey(rawValue: "shell.ui.teleport_to_landmark")
        public static let temporarilyDerender = L10nKey(rawValue: "shell.ui.temporarily_derender")
        public static let textureCapPreset = L10nKey(rawValue: "shell.ui.texture_cap_preset")
        public static let textureMode = L10nKey(rawValue: "shell.ui.texture_mode")
        public static let theAoSetToPlaySets = L10nKey(rawValue: "shell.ui.the_ao_set_to_play_sets")
        public static let theLocomotionSlotTheseAnimationsOverride = L10nKey(rawValue: "shell.ui.the_locomotion_slot_these_animations_override")
        public static let timeOfDayScrub = L10nKey(rawValue: "shell.ui.time_of_day_scrub")
        public static let totalDuration = L10nKey(rawValue: "shell.ui.total_duration")
        public static let touch = L10nKey(rawValue: "shell.ui.touch")
        public static let track = L10nKey(rawValue: "shell.ui.track")
        public static let turnSteersLeftAndRightStrafe = L10nKey(rawValue: "shell.ui.turn_steers_left_and_right_strafe")
        public static let turnTheAoOffAndRestore = L10nKey(rawValue: "shell.ui.turn_the_ao_off_and_restore")
        public static let type = L10nKey(rawValue: "shell.ui.type")
        public static let typeAMessageMeWhisperShout = L10nKey(rawValue: "shell.ui.type_a_message_me_whisper_shout")
        public static let unbindsEveryControllerButton = L10nKey(rawValue: "shell.ui.unbinds_every_controller_button")
        public static let unmute = L10nKey(rawValue: "shell.ui.unmute")
        public static let unmute2 = L10nKey(rawValue: "shell.ui.unmute_2")
        public static let unmuteEntry = L10nKey(rawValue: "shell.ui.unmute_entry")
        public static let unmuteResident = L10nKey(rawValue: "shell.ui.unmute_resident")
        public static let unreadMessages = L10nKey(rawValue: "shell.ui.unread_messages")
        public static let unsavedChanges = L10nKey(rawValue: "shell.ui.unsaved_changes")
        public static let upOneFolder = L10nKey(rawValue: "shell.ui.up_one_folder")
        public static let upToCharacters = L10nKey(rawValue: "shell.ui.up_to_characters")
        public static let updateAvailable = L10nKey(rawValue: "shell.ui.update_available")
        public static let updateFailed = L10nKey(rawValue: "shell.ui.update_failed")
        public static let upload = L10nKey(rawValue: "shell.ui.upload")
        public static let visibility = L10nKey(rawValue: "shell.ui.visibility")
        public static let visualControllerMappingGamepad = L10nKey(rawValue: "shell.ui.visual_controller_mapping_gamepad")
        public static let volume = L10nKey(rawValue: "shell.ui.volume")
        public static let waypoint = L10nKey(rawValue: "shell.ui.waypoint")
        public static let x = L10nKey(rawValue: "shell.ui.x")
        public static let y = L10nKey(rawValue: "shell.ui.y")
        public static let z = L10nKey(rawValue: "shell.ui.z")
        public static let includeLocation = L10nKey(rawValue: "shell.ui.include_location")
        public static let lockAspectRatio = L10nKey(rawValue: "shell.ui.lock_aspect_ratio")
        public static let zoomX = L10nKey(rawValue: "shell.ui.zoom_x")
        public static let eepSliderAmbientLight = L10nKey(rawValue: "shell.ui.eep_slider_ambient_light")
        public static let eepSliderBlurMultiplier = L10nKey(rawValue: "shell.ui.eep_slider_blur_multiplier")
        public static let eepSliderCloudCoverage = L10nKey(rawValue: "shell.ui.eep_slider_cloud_coverage")
        public static let eepSliderCloudScale = L10nKey(rawValue: "shell.ui.eep_slider_cloud_scale")
        public static let eepSliderDayLengthHours = L10nKey(rawValue: "shell.ui.eep_slider_day_length_hours")
        public static let eepSliderFogDensity = L10nKey(rawValue: "shell.ui.eep_slider_fog_density")
        public static let eepSliderFresnelOffset = L10nKey(rawValue: "shell.ui.eep_slider_fresnel_offset")
        public static let eepSliderFresnelScale = L10nKey(rawValue: "shell.ui.eep_slider_fresnel_scale")
        public static let eepSliderHazeDensity = L10nKey(rawValue: "shell.ui.eep_slider_haze_density")
        public static let eepSliderHazeHorizon = L10nKey(rawValue: "shell.ui.eep_slider_haze_horizon")
        public static let eepSliderHorizonBlue = L10nKey(rawValue: "shell.ui.eep_slider_horizon_blue")
        public static let eepSliderHorizonGreen = L10nKey(rawValue: "shell.ui.eep_slider_horizon_green")
        public static let eepSliderHorizonRed = L10nKey(rawValue: "shell.ui.eep_slider_horizon_red")
        public static let eepSliderMoonBrightness = L10nKey(rawValue: "shell.ui.eep_slider_moon_brightness")
        public static let eepSliderProbeAmbiance = L10nKey(rawValue: "shell.ui.eep_slider_probe_ambiance")
        public static let eepSliderSkyGamma = L10nKey(rawValue: "shell.ui.eep_slider_sky_gamma")
        public static let eepSliderStarBrightness = L10nKey(rawValue: "shell.ui.eep_slider_star_brightness")
        public static let eepSliderSunAzimuth = L10nKey(rawValue: "shell.ui.eep_slider_sun_azimuth")
        public static let eepSliderSunElevation = L10nKey(rawValue: "shell.ui.eep_slider_sun_elevation")
        public static let eepSliderSunlightBlue = L10nKey(rawValue: "shell.ui.eep_slider_sunlight_blue")
        public static let eepSliderSunlightGreen = L10nKey(rawValue: "shell.ui.eep_slider_sunlight_green")
        public static let eepSliderSunlightRed = L10nKey(rawValue: "shell.ui.eep_slider_sunlight_red")
        public static let eepSliderUnderwaterFogMod = L10nKey(rawValue: "shell.ui.eep_slider_underwater_fog_mod")
        public static let eepSliderWaterFogBlue = L10nKey(rawValue: "shell.ui.eep_slider_water_fog_blue")
        public static let eepSliderWaterFogGreen = L10nKey(rawValue: "shell.ui.eep_slider_water_fog_green")
        public static let eepSliderWaterFogRed = L10nKey(rawValue: "shell.ui.eep_slider_water_fog_red")
        public static let eepSliderWaveSpeed = L10nKey(rawValue: "shell.ui.eep_slider_wave_speed")
        public static let eepDayCycleAddKeyframe = L10nKey(rawValue: "shell.ui.eep_daycycle_add_keyframe")
        public static let eepDayCycleClearTrack = L10nKey(rawValue: "shell.ui.eep_daycycle_clear_track")
        public static let eepDayCycleCloneFromTrack = L10nKey(rawValue: "shell.ui.eep_daycycle_clone_from_track")
        public static let eepDayCycleCloneTrack = L10nKey(rawValue: "shell.ui.eep_daycycle_clone_track")
        public static let eepDayCycleDeleteKeyframe = L10nKey(rawValue: "shell.ui.eep_daycycle_delete_keyframe")
        public static let eepDayCycleFramesCount = L10nKey(rawValue: "shell.ui.eep_daycycle_frames_count")
        public static let eepDayCycleKeyframeMarkerA11y = L10nKey(rawValue: "shell.ui.eep_daycycle_keyframe_marker_a11y")
        public static let eepDayCycleKeyframePosition = L10nKey(rawValue: "shell.ui.eep_daycycle_keyframe_position")
        public static let eepDayCycleLoadKeyframePreset = L10nKey(rawValue: "shell.ui.eep_daycycle_load_keyframe_preset")
        public static let eepDayCycleLoadTrack = L10nKey(rawValue: "shell.ui.eep_daycycle_load_track")
        public static let eepDayCycleModeFiveTrack = L10nKey(rawValue: "shell.ui.eep_daycycle_mode_five_track")
        public static let eepDayCycleNoMatchingPresets = L10nKey(rawValue: "shell.ui.eep_daycycle_no_matching_presets")
        public static let eepDayCyclePause = L10nKey(rawValue: "shell.ui.eep_daycycle_pause")
        public static let eepDayCyclePlay = L10nKey(rawValue: "shell.ui.eep_daycycle_play")
        public static let eepDayCycleStepBack = L10nKey(rawValue: "shell.ui.eep_daycycle_step_back")
        public static let eepDayCycleStepForward = L10nKey(rawValue: "shell.ui.eep_daycycle_step_forward")
        public static let allKeys: [L10nKey] = [about, aboutSecondLife, accessBanLists, accessList, accountActionsFor, activeColourPresetGroup, adaptiveDataSaver, adaptiveDataSaverFooter, addAsAFriend, addAssetToBlacklist, addFromInventory, addMutedEntry, addThisAnimationToTheSelected, addToAssetBlacklist, addToList, addToMuteList, addToObject, advanceToTheNextStandAnimation, ambientOcclusionSsao, animationOverrider, antiAliasing, aoStatus, appleThermalPowerPerformance, appliesTheColourPalette, appliesTheLayoutPack, applyAccessibilitySettings, applyPreset, applyRemapTable, applyToParcel, applyToRegion, assetType, autoReconnectAfterNetworkChange, automaticGainControl, batterySaver, bind, bindsEscapeToThisActionEscape, bindsTabToThisActionShift, bindsTo, blacklist, blank, boundTo, browse, browseTexture, build, buyL, call, cameraMode, cameraMode2, cameraX, cameraY, cameraZ, cancelTeleport, captureKeyframeFromTheLiveCamera, channel0IsPublicLocalChat, chatChannel, chatImLogs, chatLogStatus, checksTheAppStoreForA, checksTheAppStoreForUpdates, clearAllCaches, clearAllQueuedBugReports, clearChatLogs, clearChatLogs2, clearLogSearch, clearSessionDerenders, clearTemporaryDerenders, clearTexture, close, closeObjectSelection, closePurchasePreview, compactRenderStatsStrip, compilerOutput, confirmPayL, controllerMapping, controlsAndKeybindings, controlsAndKeybindingsTitle, copyMarkdownFor, copyTheActivePresetSOffsets, copyToInventory, copyUuidFor, copyWear, createASetWithThisName, customizeKeyboardChordsGameController, dPad, dPadIsTheOnScreen, dataSaverMode, dataSaverStatus, dataSaverStatusSummary, dataSaverTextureCapPreset, dayLength, deleteBox, deleteCustomPreset, deleteCustomPreset2, deletePreset, deleteReport, deleteSavedPreset, deleteTheActiveSetTheLast, deleteTrack, derender, destination, discardUnsavedChanges, discardUnsavedSliderEditsFor, dismissAlert, dismissCrashReportPrompt, dismissTeleportProgress, dismissUnpackStatus, dismissesThisScriptDialogWithoutSending, distance, dragToMoveOrUseVoiceover, echoCancellation, editProfile, editingPreset, elapsedTime, error, filterResidents, filtersColourPresetsTo, firstLifeNotes, focusX, focusY, focusZ, folder, framing, framingMode, fullbright, groups, hidesPromptsForThisRelease, holdOrToggle, holdToggleHint, hoverHeight, howLongEachStandAnimationPlays, imagePreviewByPixels, includeLocation, inspect, inspectBuyOrViewContentsOf, inspectInBuildStudio, interpolationPhaseOutDisabled, interpolationPhaseOutSeconds, interpolationTimeDisabled, interpolationTimeSeconds, joinDetails, joinSpatialVoice, joystickHorizontalDirection, keepEditing, keyframeAt, keyframeTime, label, label2, label3, label4, label5, label6, lastCaptureCameraSpec, leaveVoice, liveCaptionsVoiceDescription, localRegion, localRegionAccessMode, localRegionFailed, lockAspectRatio, lodDebugOverlay, loopTrack, lslByteCountUtf8, lslCaseSensitive, lslCursorPosition, lslDiscardChangesMessage, lslFind, lslFindPlaceholder, lslGo, lslGoToLine, lslLineNumber, lslMatchCounter, lslMono, lslNextMatch, lslNoMatches, lslPreviousMatch, lslReplaceAll, lslReplacePlaceholder, lslRunning, manageFriendPermissionsFor, mention, mentionedYou, mentionedYouTapToOpenProfile, meshLODDebugOverlay, message, meteredDataBudgetWarning, milestone, moderationSection, modifyMyObjects, moreActions, motionSmoothingComingWith3dView, moveGrabbedObject, moveGrabbedObjectToThePosition, movementControlStyle, mute, muteResident, navigatesUpOneFolder, newScript, noCopySharingGivesAwayOnlyCopy, noMatchingInventoryItems, noViewportFrameCaptured, noiseSuppression, notConnectedRetryWillFailImmediately, nothingToShareHereYet, notices, offerTeleportTo, offline, onYourSitAnimationPlaysWhen, online, openAppleLiveCaptionsSettings, openFolder, openInBrowser, openProfile, openProfileFor, openRoutinesAndAutoRulesStudio, opensFolder, opensLiveKeyboardAndGameController, opensModeratorVoiceControlsForAnd, opensPaymentSheetFor, opensSystemAccessibilityLiveCaptions, opensTheAppStorePageTo, opensTheGamepadDiagramTapA, parentFolder, pausedByDataSaverNote, payLToObject, people, peopleSection, performanceMonitorHud, permanentlyBlacklist, persistPermanently, pickTheNextStandAnimationAt, picks, playGesture, playTrack, playbackState, playhead, presenceAutoResponse, presenceSavedAccounts, presenceStatusTapToChange, presetName, previousCrashDetected, pushToTalk, rebind, rebind2, rebindKey, recenterGyro, refreshCameraPresetsAndTheCamera, refreshGestures, refreshLindenDollarBalance, refreshNearbyObjectsLandmarksGesturesAnd, region, regionCrossingInterpolationTimeDisabled, regionCrossingInterpolationTimeSeconds, reloadsTheCurrentInventoryFolder, remapKeysAndButtons, remapKeysButtons, removeFriend, removeFrom, removeFromFriends, removesTheBindingFrom, reopenPane, replace, replaceTheBuiltInLocomotionAnimations, replaceUnbind, replaceUnbindTheOtherAction, requestBriefBackgroundGraceTime, requestTeleport, requestTeleportFrom, resetCameraPresetsToDefaults, resetChatChannelTo0, resetCounter, resetLODFactorTo, resetSessionMeteredDataCounter, resetsAvatarHoverHeightTo0, residentDetails, residentId, resolution, restoresTheSlStandardPresetA, restoresTheViewerDefaultsKeyboardAnd, resumeAudio, resumeFromHold, retake, retakeSnapshot, retryTeleportTo, revert, routinesAndRules, saveAndApplyEditedPreset, saveCustomPreset, saveEditedPreset, saveGraphicsPreset, saveLogsAsTextFile, savePreset, saveToDiskEllipsis, saveToInventory, saveToPhotos, saveTrack, screenSpaceReflectionsSsr, searchLoadedInventory, searchTranscripts, seeOnMap, seeOnlineStatus, segmentDuration, selectObjectForMoving, selectsThis, sendBugReportToGithub, sendBugReportToGithub2, sendChatMessage, sendQueuedReportsToCollectorNow, sendsYourTypedReplyToThe, sessionBudgetWarning, sessionDataBudgetWarningThreshold, sessionMeteredData, shareChatLogs, shareInventory, shareInventoryWith, shareItemWith, shareReport, shareWith, showInSearch, sit, sitOn, slStandardIsTwinStickMovement, snapshot, snapshotDescription, snapshotName, snapshotPreview, socialActionsFor, speechRange, stand, start, startAnimation, status, step, stopAnimation, stopPlayback, streamVolume, tapAnyPresetGroupBelowTo, teleportPhase, teleportProgress, teleportToLandmark, temporarilyDerender, textureCapPreset, textureMode, theAoSetToPlaySets, theLocomotionSlotTheseAnimationsOverride, timeOfDayScrub, totalDuration, touch, track, turnSteersLeftAndRightStrafe, turnTheAoOffAndRestore, type, typeAMessageMeWhisperShout, unbindsEveryControllerButton, unmute, unmute2, unmuteEntry, unmuteResident, unreadMessages, unsavedChanges, upOneFolder, upToCharacters, updateAvailable, updateFailed, upload, visibility, visualControllerMappingGamepad, volume, waypoint, x, y, z, zoomX, eepSliderAmbientLight, eepSliderBlurMultiplier, eepSliderCloudCoverage, eepSliderCloudScale, eepSliderDayLengthHours, eepSliderFogDensity, eepSliderFresnelOffset, eepSliderFresnelScale, eepSliderHazeDensity, eepSliderHazeHorizon, eepSliderHorizonBlue, eepSliderHorizonGreen, eepSliderHorizonRed, eepSliderMoonBrightness, eepSliderProbeAmbiance, eepSliderSkyGamma, eepSliderStarBrightness, eepSliderSunAzimuth, eepSliderSunElevation, eepSliderSunlightBlue, eepSliderSunlightGreen, eepSliderSunlightRed, eepSliderUnderwaterFogMod, eepSliderWaterFogBlue, eepSliderWaterFogGreen, eepSliderWaterFogRed, eepSliderWaveSpeed, eepDayCycleAddKeyframe, eepDayCycleClearTrack, eepDayCycleCloneFromTrack, eepDayCycleCloneTrack, eepDayCycleDeleteKeyframe, eepDayCycleFramesCount, eepDayCycleKeyframeMarkerA11y, eepDayCycleKeyframePosition, eepDayCycleLoadKeyframePreset, eepDayCycleLoadTrack, eepDayCycleModeFiveTrack, eepDayCycleNoMatchingPresets, eepDayCyclePause, eepDayCyclePlay, eepDayCycleStepBack, eepDayCycleStepForward]
    }

    public enum SharedMedia {
        public static let addAllowedDomain = L10nKey(rawValue: "shell.shared_media.add_allowed_domain")
        public static let addBlockedDomain = L10nKey(rawValue: "shell.shared_media.add_blocked_domain")
        public static let clearGridWebData = L10nKey(rawValue: "shell.shared_media.clear_grid_web_data")
        public static let disabledMessage = L10nKey(rawValue: "shell.shared_media.disabled_message")
        public static let enableAction = L10nKey(rawValue: "shell.shared_media.enable_action")
        public static let faceLabel = L10nKey(rawValue: "shell.shared_media.face_label")
        public static let noFacesMessage = L10nKey(rawValue: "shell.shared_media.no_faces_message")
        public static let avPlayerUnavailable = L10nKey(rawValue: "shell.shared_media.avplayer_unavailable")
        public static let httpsVideoHostA11y = L10nKey(rawValue: "shell.shared_media.https_video_host_a11y")
        public static let openInSafariShort = L10nKey(rawValue: "shell.shared_media.open_in_safari_short")
        public static let openParcelMediaInSafariA11y = L10nKey(rawValue: "shell.shared_media.open_parcel_media_in_safari_a11y")
        public static let playVideo = L10nKey(rawValue: "shell.shared_media.play_video")
        public static let allKeys: [L10nKey] = [addAllowedDomain, addBlockedDomain, clearGridWebData, disabledMessage, enableAction, faceLabel, noFacesMessage, avPlayerUnavailable, httpsVideoHostA11y, openInSafariShort, openParcelMediaInSafariA11y, playVideo]
    }

    public enum MediaSettings {
        public static let activeBadge = L10nKey(rawValue: "shell.media_settings.active_badge")
        public static let altImageEnable = L10nKey(rawValue: "shell.media_settings.alt_image_enable")
        public static let applyAction = L10nKey(rawValue: "shell.media_settings.apply_action")
        public static let autoLoop = L10nKey(rawValue: "shell.media_settings.auto_loop")
        public static let autoPlay = L10nKey(rawValue: "shell.media_settings.auto_play")
        public static let autoScale = L10nKey(rawValue: "shell.media_settings.auto_scale")
        public static let autoZoom = L10nKey(rawValue: "shell.media_settings.auto_zoom")
        public static let controlPermissions = L10nKey(rawValue: "shell.media_settings.control_permissions")
        public static let controlStyle = L10nKey(rawValue: "shell.media_settings.control_style")
        public static let controlStyleMini = L10nKey(rawValue: "shell.media_settings.control_style_mini")
        public static let controlStyleStandard = L10nKey(rawValue: "shell.media_settings.control_style_standard")
        public static let controlsSection = L10nKey(rawValue: "shell.media_settings.controls_section")
        public static let currentUrl = L10nKey(rawValue: "shell.media_settings.current_url")
        public static let dimensionsSection = L10nKey(rawValue: "shell.media_settings.dimensions_section")
        public static let duplicatePattern = L10nKey(rawValue: "shell.media_settings.duplicate_pattern")
        public static let firstClickInteract = L10nKey(rawValue: "shell.media_settings.first_click_interact")
        public static let heightPixels = L10nKey(rawValue: "shell.media_settings.height_pixels")
        public static let homeUrl = L10nKey(rawValue: "shell.media_settings.home_url")
        public static let interactPermissions = L10nKey(rawValue: "shell.media_settings.interact_permissions")
        public static let invalidDimension = L10nKey(rawValue: "shell.media_settings.invalid_dimension")
        public static let loadingStatus = L10nKey(rawValue: "shell.media_settings.loading_status")
        public static let noMediaFace = L10nKey(rawValue: "shell.media_settings.no_media_face")
        public static let openAction = L10nKey(rawValue: "shell.media_settings.open_action")
        public static let permEveryone = L10nKey(rawValue: "shell.media_settings.perm_everyone")
        public static let permGroup = L10nKey(rawValue: "shell.media_settings.perm_group")
        public static let permOwner = L10nKey(rawValue: "shell.media_settings.perm_owner")
        public static let playbackSection = L10nKey(rawValue: "shell.media_settings.playback_section")
        public static let readonlyNoCapability = L10nKey(rawValue: "shell.media_settings.readonly_no_capability")
        public static let readonlyNoModify = L10nKey(rawValue: "shell.media_settings.readonly_no_modify")
        public static let readonlyNoObjectId = L10nKey(rawValue: "shell.media_settings.readonly_no_object_id")
        public static let readonlyNoSession = L10nKey(rawValue: "shell.media_settings.readonly_no_session")
        public static let removeAction = L10nKey(rawValue: "shell.media_settings.remove_action")
        public static let removeConfirmMessage = L10nKey(rawValue: "shell.media_settings.remove_confirm_message")
        public static let removeConfirmTitle = L10nKey(rawValue: "shell.media_settings.remove_confirm_title")
        public static let removePatternA11y = L10nKey(rawValue: "shell.media_settings.remove_pattern_a11y")
        public static let removedBanner = L10nKey(rawValue: "shell.media_settings.removed_banner")
        public static let removingProgress = L10nKey(rawValue: "shell.media_settings.removing_progress")
        public static let savedBanner = L10nKey(rawValue: "shell.media_settings.saved_banner")
        public static let savingProgress = L10nKey(rawValue: "shell.media_settings.saving_progress")
        public static let sectionTitle = L10nKey(rawValue: "shell.media_settings.section_title")
        public static let sheetTitle = L10nKey(rawValue: "shell.media_settings.sheet_title")
        public static let tabCustomize = L10nKey(rawValue: "shell.media_settings.tab_customize")
        public static let tabGeneral = L10nKey(rawValue: "shell.media_settings.tab_general")
        public static let tabPicker = L10nKey(rawValue: "shell.media_settings.tab_picker")
        public static let tabSecurity = L10nKey(rawValue: "shell.media_settings.tab_security")
        public static let textureSyncFailed = L10nKey(rawValue: "shell.media_settings.texture_sync_failed")
        public static let urlPlaceholder = L10nKey(rawValue: "shell.media_settings.url_placeholder")
        public static let whitelistAdd = L10nKey(rawValue: "shell.media_settings.whitelist_add")
        public static let whitelistEmpty = L10nKey(rawValue: "shell.media_settings.whitelist_empty")
        public static let whitelistEnable = L10nKey(rawValue: "shell.media_settings.whitelist_enable")
        public static let whitelistPlaceholder = L10nKey(rawValue: "shell.media_settings.whitelist_placeholder")
        public static let whitelistSection = L10nKey(rawValue: "shell.media_settings.whitelist_section")
        public static let whitelistUsage = L10nKey(rawValue: "shell.media_settings.whitelist_usage")
        public static let widthPixels = L10nKey(rawValue: "shell.media_settings.width_pixels")
        public static let allKeys: [L10nKey] = [activeBadge, altImageEnable, applyAction, autoLoop, autoPlay, autoScale, autoZoom, controlPermissions, controlStyle, controlStyleMini, controlStyleStandard, controlsSection, currentUrl, dimensionsSection, duplicatePattern, firstClickInteract, heightPixels, homeUrl, interactPermissions, invalidDimension, loadingStatus, noMediaFace, openAction, permEveryone, permGroup, permOwner, playbackSection, readonlyNoCapability, readonlyNoModify, readonlyNoObjectId, readonlyNoSession, removeAction, removeConfirmMessage, removeConfirmTitle, removePatternA11y, removedBanner, removingProgress, savedBanner, savingProgress, sectionTitle, sheetTitle, tabCustomize, tabGeneral, tabPicker, tabSecurity, textureSyncFailed, urlPlaceholder, whitelistAdd, whitelistEmpty, whitelistEnable, whitelistPlaceholder, whitelistSection, whitelistUsage, widthPixels]
    }

    public enum Typed {}

    public enum AbuseReport {
        public static let abuseCategoryFooter = L10nKey(rawValue: "shell.abuse_report.abuse_category_footer")
        public static let abuseCategoryHeader = L10nKey(rawValue: "shell.abuse_report.abuse_category_header")
        public static let abuserNameOptional = L10nKey(rawValue: "shell.abuse_report.abuser_name_optional")
        public static let abuserUuidOptional = L10nKey(rawValue: "shell.abuse_report.abuser_uuid_optional")
        public static let briefSummaryRequired = L10nKey(rawValue: "shell.abuse_report.brief_summary_required")
        public static let capturingFrozenFrame = L10nKey(rawValue: "shell.abuse_report.capturing_frozen_frame")
        public static let frozenScreenshotA11y = L10nKey(rawValue: "shell.abuse_report.frozen_screenshot_a11y")
        public static let incidentDescriptionHeader = L10nKey(rawValue: "shell.abuse_report.incident_description_header")
        public static let includeViewerScreenshot = L10nKey(rawValue: "shell.abuse_report.include_viewer_screenshot")
        public static let locationHeader = L10nKey(rawValue: "shell.abuse_report.location_header")
        public static let objectNameOptional = L10nKey(rawValue: "shell.abuse_report.object_name_optional")
        public static let objectUuidOptional = L10nKey(rawValue: "shell.abuse_report.object_uuid_optional")
        public static let regionName = L10nKey(rawValue: "shell.abuse_report.region_name")
        public static let reportAbuse = L10nKey(rawValue: "shell.abuse_report.report_abuse")
        public static let reportAbuseForA11y = L10nKey(rawValue: "shell.abuse_report.report_abuse_for_a11y")
        public static let retakeViewerScreenshot = L10nKey(rawValue: "shell.abuse_report.retake_viewer_screenshot")
        public static let screenshotAttached = L10nKey(rawValue: "shell.abuse_report.screenshot_attached")
        public static let selectCategory = L10nKey(rawValue: "shell.abuse_report.select_category")
        public static let sendAbuseReport = L10nKey(rawValue: "shell.abuse_report.send_abuse_report")
        public static let sendingAbuseReport = L10nKey(rawValue: "shell.abuse_report.sending_abuse_report")
        public static let slurl = L10nKey(rawValue: "shell.abuse_report.slurl")
        public static let uploadingScreenshot = L10nKey(rawValue: "shell.abuse_report.uploading_screenshot")
        public static let viewerFrameFrozen = L10nKey(rawValue: "shell.abuse_report.viewer_frame_frozen")
        public static let viewerScreenshotFooter = L10nKey(rawValue: "shell.abuse_report.viewer_screenshot_footer")
        public static let viewerScreenshotHeader = L10nKey(rawValue: "shell.abuse_report.viewer_screenshot_header")
        public static let allKeys: [L10nKey] = [abuseCategoryFooter, abuseCategoryHeader, abuserNameOptional, abuserUuidOptional, briefSummaryRequired, capturingFrozenFrame, frozenScreenshotA11y, incidentDescriptionHeader, includeViewerScreenshot, locationHeader, objectNameOptional, objectUuidOptional, regionName, reportAbuse, reportAbuseForA11y, retakeViewerScreenshot, screenshotAttached, selectCategory, sendAbuseReport, sendingAbuseReport, slurl, uploadingScreenshot, viewerFrameFrozen, viewerScreenshotFooter, viewerScreenshotHeader]
    }

    public enum AnimationExplorer {
        public static let actionBlacklist = L10nKey(rawValue: "shell.animation_explorer.action_blacklist")
        public static let actionBlacklisted = L10nKey(rawValue: "shell.animation_explorer.action_blacklisted")
        public static let actionPreview = L10nKey(rawValue: "shell.animation_explorer.action_preview")
        public static let actionPreviewStop = L10nKey(rawValue: "shell.animation_explorer.action_preview_stop")
        public static let actionStop = L10nKey(rawValue: "shell.animation_explorer.action_stop")
        public static let actionStopRevoke = L10nKey(rawValue: "shell.animation_explorer.action_stop_revoke")
        public static let closeA11y = L10nKey(rawValue: "shell.animation_explorer.close_a11y")
        public static let collapseA11y = L10nKey(rawValue: "shell.animation_explorer.collapse_a11y")
        public static let emptyActive = L10nKey(rawValue: "shell.animation_explorer.empty_active")
        public static let emptyRecent = L10nKey(rawValue: "shell.animation_explorer.empty_recent")
        public static let expandA11y = L10nKey(rawValue: "shell.animation_explorer.expand_a11y")
        public static let hideOwned = L10nKey(rawValue: "shell.animation_explorer.hide_owned")
        public static let offlineHint = L10nKey(rawValue: "shell.animation_explorer.offline_hint")
        public static let openFromHealthSubtitle = L10nKey(rawValue: "shell.animation_explorer.open_from_health_subtitle")
        public static let ownedBadge = L10nKey(rawValue: "shell.animation_explorer.owned_badge")
        public static let priorityUnknown = L10nKey(rawValue: "shell.animation_explorer.priority_unknown")
        public static let priorityValue = L10nKey(rawValue: "shell.animation_explorer.priority_value")
        public static let statePlaying = L10nKey(rawValue: "shell.animation_explorer.state_playing")
        public static let stateStopped = L10nKey(rawValue: "shell.animation_explorer.state_stopped")
        public static let statusBlacklisted = L10nKey(rawValue: "shell.animation_explorer.status_blacklisted")
        public static let statusPreviewStopped = L10nKey(rawValue: "shell.animation_explorer.status_preview_stopped")
        public static let statusPreviewing = L10nKey(rawValue: "shell.animation_explorer.status_previewing")
        public static let statusRevoked = L10nKey(rawValue: "shell.animation_explorer.status_revoked")
        public static let statusStopped = L10nKey(rawValue: "shell.animation_explorer.status_stopped")
        public static let subtitle = L10nKey(rawValue: "shell.animation_explorer.subtitle")
        public static let tabActive = L10nKey(rawValue: "shell.animation_explorer.tab_active")
        public static let tabRecent = L10nKey(rawValue: "shell.animation_explorer.tab_recent")
        public static let title = L10nKey(rawValue: "shell.animation_explorer.title")
        public static let unknownSource = L10nKey(rawValue: "shell.animation_explorer.unknown_source")
        public static let allKeys: [L10nKey] = [actionBlacklist, actionBlacklisted, actionPreview, actionPreviewStop, actionStop, actionStopRevoke, closeA11y, collapseA11y, emptyActive, emptyRecent, expandA11y, hideOwned, offlineHint, openFromHealthSubtitle, ownedBadge, priorityUnknown, priorityValue, statePlaying, stateStopped, statusBlacklisted, statusPreviewStopped, statusPreviewing, statusRevoked, statusStopped, subtitle, tabActive, tabRecent, title, unknownSource]
    }

    public enum AvatarHealth {
        public static let animationsAndScriptsHeader = L10nKey(rawValue: "shell.avatar_health.animations_and_scripts_header")
        public static let appearanceAndAttachmentsHeader = L10nKey(rawValue: "shell.avatar_health.appearance_and_attachments_header")
        public static let complexityDetach = L10nKey(rawValue: "shell.avatar_health.complexity_detach")
        public static let complexityDetachA11y = L10nKey(rawValue: "shell.avatar_health.complexity_detach_a11y")
        public static let complexityDetachFailed = L10nKey(rawValue: "shell.avatar_health.complexity_detach_failed")
        public static let complexityEmpty = L10nKey(rawValue: "shell.avatar_health.complexity_empty")
        public static let complexityEntryMetrics = L10nKey(rawValue: "shell.avatar_health.complexity_entry_metrics")
        public static let complexityEntryPointMetrics = L10nKey(rawValue: "shell.avatar_health.complexity_entry_point_metrics")
        public static let complexityShowAll = L10nKey(rawValue: "shell.avatar_health.complexity_show_all")
        public static let complexityShowLess = L10nKey(rawValue: "shell.avatar_health.complexity_show_less")
        public static let complexityTitle = L10nKey(rawValue: "shell.avatar_health.complexity_title")
        public static let complexityUnavailable = L10nKey(rawValue: "shell.avatar_health.complexity_unavailable")
        public static let fittingPoses = L10nKey(rawValue: "shell.avatar_health.fitting_poses")
        public static let forceAppearanceRebake = L10nKey(rawValue: "shell.avatar_health.force_appearance_rebake")
        public static let offlineBanner = L10nKey(rawValue: "shell.avatar_health.offline_banner")
        public static let poseStand = L10nKey(rawValue: "shell.avatar_health.pose_stand")
        public static let preferencesHeader = L10nKey(rawValue: "shell.avatar_health.preferences_header")
        public static let refreshAttachments = L10nKey(rawValue: "shell.avatar_health.refresh_attachments")
        public static let refreshAttachmentsSubtitle = L10nKey(rawValue: "shell.avatar_health.refresh_attachments_subtitle")
        public static let refreshTextures = L10nKey(rawValue: "shell.avatar_health.refresh_textures")
        public static let refreshTexturesSubtitle = L10nKey(rawValue: "shell.avatar_health.refresh_textures_subtitle")
        public static let resetSkeletonAfterStandUp = L10nKey(rawValue: "shell.avatar_health.reset_skeleton_after_stand_up")
        public static let skeletonAndUndeformHeader = L10nKey(rawValue: "shell.avatar_health.skeleton_and_undeform_header")
        public static let skeletonResetSummary = L10nKey(rawValue: "shell.avatar_health.skeleton_reset_summary")
        public static let title = L10nKey(rawValue: "shell.avatar_health.title")
        public static let allKeys: [L10nKey] = [animationsAndScriptsHeader, appearanceAndAttachmentsHeader, complexityDetach, complexityDetachA11y, complexityDetachFailed, complexityEmpty, complexityEntryMetrics, complexityEntryPointMetrics, complexityShowAll, complexityShowLess, complexityTitle, complexityUnavailable, fittingPoses, forceAppearanceRebake, offlineBanner, poseStand, preferencesHeader, refreshAttachments, refreshAttachmentsSubtitle, refreshTextures, refreshTexturesSubtitle, resetSkeletonAfterStandUp, skeletonAndUndeformHeader, skeletonResetSummary, title]
    }

    public enum Mcp {
        public static let allowOnce = L10nKey(rawValue: "shell.mcp.allow_once")
        public static let allowSession = L10nKey(rawValue: "shell.mcp.allow_session")
        public static let argumentsLabel = L10nKey(rawValue: "shell.mcp.arguments_label")
        public static let auditLogHeader = L10nKey(rawValue: "shell.mcp.audit_log_header")
        public static let bearerTokenAndConfigHeader = L10nKey(rawValue: "shell.mcp.bearer_token_and_config_header")
        public static let bearerTokenRotatedNotice = L10nKey(rawValue: "shell.mcp.bearer_token_rotated_notice")
        public static let bridgeStatusFooter = L10nKey(rawValue: "shell.mcp.bridge_status_footer")
        public static let bridgeStatusHeader = L10nKey(rawValue: "shell.mcp.bridge_status_header")
        public static let clientLabel = L10nKey(rawValue: "shell.mcp.client_label")
        public static let clipboardLabelBearerToken = L10nKey(rawValue: "shell.mcp.clipboard_label_bearer_token")
        public static let clipboardLabelClientJson = L10nKey(rawValue: "shell.mcp.clipboard_label_client_json")
        public static let clipboardLabelConnectionBlock = L10nKey(rawValue: "shell.mcp.clipboard_label_connection_block")
        public static let controlCenterAppliedPreset = L10nKey(rawValue: "shell.mcp.control_center_applied_preset")
        public static let controlCenterStatusFailed = L10nKey(rawValue: "shell.mcp.control_center_status_failed")
        public static let controlCenterStatusRunning = L10nKey(rawValue: "shell.mcp.control_center_status_running")
        public static let controlCenterStatusRunningRelay = L10nKey(rawValue: "shell.mcp.control_center_status_running_relay")
        public static let controlCenterStatusStarting = L10nKey(rawValue: "shell.mcp.control_center_status_starting")
        public static let controlCenterStatusStopped = L10nKey(rawValue: "shell.mcp.control_center_status_stopped")
        public static let copiedNotice = L10nKey(rawValue: "shell.mcp.copied_notice")
        public static let copyClientConfigJson = L10nKey(rawValue: "shell.mcp.copy_client_config_json")
        public static let copyConnectionBlock = L10nKey(rawValue: "shell.mcp.copy_connection_block")
        public static let copyToken = L10nKey(rawValue: "shell.mcp.copy_token")
        public static let emergencyKillSwitchHeader = L10nKey(rawValue: "shell.mcp.emergency_kill_switch_header")
        public static let engageEmergencyKillSwitch = L10nKey(rawValue: "shell.mcp.engage_emergency_kill_switch")
        public static let hubSubtitle = L10nKey(rawValue: "shell.mcp.hub_subtitle")
        public static let hudAnnounceApprovalExtended = L10nKey(rawValue: "shell.mcp.hud_announce_approval_extended")
        public static let hudAnnounceApprovalRequest = L10nKey(rawValue: "shell.mcp.hud_announce_approval_request")
        public static let hudAnnounceExpiryWarning = L10nKey(rawValue: "shell.mcp.hud_announce_expiry_warning")
        public static let hudAnnounceKillSwitch = L10nKey(rawValue: "shell.mcp.hud_announce_kill_switch")
        public static let hudAnnouncePendingMany = L10nKey(rawValue: "shell.mcp.hud_announce_pending_many")
        public static let hudAnnouncePendingNone = L10nKey(rawValue: "shell.mcp.hud_announce_pending_none")
        public static let hudAnnouncePendingOne = L10nKey(rawValue: "shell.mcp.hud_announce_pending_one")
        public static let hudChipHalted = L10nKey(rawValue: "shell.mcp.hud_chip_halted")
        public static let hudChipKill = L10nKey(rawValue: "shell.mcp.hud_chip_kill")
        public static let hudChipKillCount = L10nKey(rawValue: "shell.mcp.hud_chip_kill_count")
        public static let hudChipKillDescription = L10nKey(rawValue: "shell.mcp.hud_chip_kill_description")
        public static let pendingApprovalHeader = L10nKey(rawValue: "shell.mcp.pending_approval_header")
        public static let relayStatusClosedRetry = L10nKey(rawValue: "shell.mcp.relay_status_closed_retry")
        public static let relayStatusConnected = L10nKey(rawValue: "shell.mcp.relay_status_connected")
        public static let relayStatusConnecting = L10nKey(rawValue: "shell.mcp.relay_status_connecting")
        public static let relayStatusDisconnected = L10nKey(rawValue: "shell.mcp.relay_status_disconnected")
        public static let relayStatusOff = L10nKey(rawValue: "shell.mcp.relay_status_off")
        public static let relayStatusReconnectingRetry = L10nKey(rawValue: "shell.mcp.relay_status_reconnecting_retry")
        public static let relayValidationBlockedMetadataHost = L10nKey(rawValue: "shell.mcp.relay_validation_blocked_metadata_host")
        public static let relayValidationPublicCredentials = L10nKey(rawValue: "shell.mcp.relay_validation_public_credentials")
        public static let relayValidationPublicEmpty = L10nKey(rawValue: "shell.mcp.relay_validation_public_empty")
        public static let relayValidationPublicHostMissing = L10nKey(rawValue: "shell.mcp.relay_validation_public_host_missing")
        public static let relayValidationPublicMalformed = L10nKey(rawValue: "shell.mcp.relay_validation_public_malformed")
        public static let relayValidationPublicPlainHttp = L10nKey(rawValue: "shell.mcp.relay_validation_public_plain_http")
        public static let relayValidationPublicScheme = L10nKey(rawValue: "shell.mcp.relay_validation_public_scheme")
        public static let relayValidationRelayCredentials = L10nKey(rawValue: "shell.mcp.relay_validation_relay_credentials")
        public static let relayValidationRelayEmpty = L10nKey(rawValue: "shell.mcp.relay_validation_relay_empty")
        public static let relayValidationRelayHostMissing = L10nKey(rawValue: "shell.mcp.relay_validation_relay_host_missing")
        public static let relayValidationRelayMalformed = L10nKey(rawValue: "shell.mcp.relay_validation_relay_malformed")
        public static let relayValidationRelayPlainWs = L10nKey(rawValue: "shell.mcp.relay_validation_relay_plain_ws")
        public static let relayValidationRelayScheme = L10nKey(rawValue: "shell.mcp.relay_validation_relay_scheme")
        public static let resumeAgentActions = L10nKey(rawValue: "shell.mcp.resume_agent_actions")
        public static let rotateToken = L10nKey(rawValue: "shell.mcp.rotate_token")
        public static let serverIdProtocol = L10nKey(rawValue: "shell.mcp.server_id_protocol")
        public static let toolApprovalRequired = L10nKey(rawValue: "shell.mcp.tool_approval_required")
        public static let toolLabel = L10nKey(rawValue: "shell.mcp.tool_label")
        public static let allKeys: [L10nKey] = [allowOnce, allowSession, argumentsLabel, auditLogHeader, bearerTokenAndConfigHeader, bearerTokenRotatedNotice, bridgeStatusFooter, bridgeStatusHeader, clientLabel, clipboardLabelBearerToken, clipboardLabelClientJson, clipboardLabelConnectionBlock, controlCenterAppliedPreset, controlCenterStatusFailed, controlCenterStatusRunning, controlCenterStatusRunningRelay, controlCenterStatusStarting, controlCenterStatusStopped, copiedNotice, copyClientConfigJson, copyConnectionBlock, copyToken, emergencyKillSwitchHeader, engageEmergencyKillSwitch, hubSubtitle, hudAnnounceApprovalExtended, hudAnnounceApprovalRequest, hudAnnounceExpiryWarning, hudAnnounceKillSwitch, hudAnnouncePendingMany, hudAnnouncePendingNone, hudAnnouncePendingOne, hudChipHalted, hudChipKill, hudChipKillCount, hudChipKillDescription, pendingApprovalHeader, relayStatusClosedRetry, relayStatusConnected, relayStatusConnecting, relayStatusDisconnected, relayStatusOff, relayStatusReconnectingRetry, relayValidationBlockedMetadataHost, relayValidationPublicCredentials, relayValidationPublicEmpty, relayValidationPublicHostMissing, relayValidationPublicMalformed, relayValidationPublicPlainHttp, relayValidationPublicScheme, relayValidationRelayCredentials, relayValidationRelayEmpty, relayValidationRelayHostMissing, relayValidationRelayMalformed, relayValidationRelayPlainWs, relayValidationRelayScheme, resumeAgentActions, rotateToken, serverIdProtocol, toolApprovalRequired, toolLabel]
    }

    public enum People {
        public static let aResidentFallback = L10nKey(rawValue: "shell.people.a_resident_fallback")
        public static let badgeBlocked = L10nKey(rawValue: "shell.people.badge_blocked")
        public static let follow = L10nKey(rawValue: "shell.people.follow")
        public static let presenceOffline = L10nKey(rawValue: "shell.people.presence_offline")
        public static let presenceOnline = L10nKey(rawValue: "shell.people.presence_online")
        public static let statusUnknown = L10nKey(rawValue: "shell.people.status_unknown")
        public static let stop = L10nKey(rawValue: "shell.people.stop")
        public static let allKeys: [L10nKey] = [aResidentFallback, badgeBlocked, follow, presenceOffline, presenceOnline, statusUnknown, stop]
    }

    public enum Places {
        public static let aboutLandmark = L10nKey(rawValue: "shell.places.about_landmark")
        public static let areaSqmLabel = L10nKey(rawValue: "shell.places.area_sqm_label")
        public static let clearHistoryConfirm = L10nKey(rawValue: "shell.places.clear_history_confirm")
        public static let clearHistoryMessage = L10nKey(rawValue: "shell.places.clear_history_message")
        public static let clearHistoryTitle = L10nKey(rawValue: "shell.places.clear_history_title")
        public static let clearLandmarksSearchA11y = L10nKey(rawValue: "shell.places.clear_landmarks_search_a11y")
        public static let clearPlacesSearchA11y = L10nKey(rawValue: "shell.places.clear_places_search_a11y")
        public static let clearSlurlInputA11y = L10nKey(rawValue: "shell.places.clear_slurl_input_a11y")
        public static let copySlurl = L10nKey(rawValue: "shell.places.copy_slurl")
        public static let deleteLandmarkPermanentlyMessage = L10nKey(rawValue: "shell.places.delete_landmark_permanently_message")
        public static let deleteLandmarkPermanentlyTitle = L10nKey(rawValue: "shell.places.delete_landmark_permanently_title")
        public static let destinationsCategoryA11y = L10nKey(rawValue: "shell.places.destinations_category_a11y")
        public static let emptyFolder = L10nKey(rawValue: "shell.places.empty_folder")
        public static let historyActionsA11y = L10nKey(rawValue: "shell.places.history_actions_a11y")
        public static let historyEarlier = L10nKey(rawValue: "shell.places.history_earlier")
        public static let historyToday = L10nKey(rawValue: "shell.places.history_today")
        public static let historyYesterday = L10nKey(rawValue: "shell.places.history_yesterday")
        public static let landingLabel = L10nKey(rawValue: "shell.places.landing_label")
        public static let landmarkCoordinatesLabel = L10nKey(rawValue: "shell.places.landmark_coordinates_label")
        public static let landmarkResolving = L10nKey(rawValue: "shell.places.landmark_resolving")
        public static let landmarkSlurlLabel = L10nKey(rawValue: "shell.places.landmark_slurl_label")
        public static let landmarkUnresolved = L10nKey(rawValue: "shell.places.landmark_unresolved")
        public static let loadingFolder = L10nKey(rawValue: "shell.places.loading_folder")
        public static let manageLandmarkA11y = L10nKey(rawValue: "shell.places.manage_landmark_a11y")
        public static let moveEarlierInFavoritesA11y = L10nKey(rawValue: "shell.places.move_earlier_in_favorites_a11y")
        public static let moveLandmarkToFolderA11y = L10nKey(rawValue: "shell.places.move_landmark_to_folder_a11y")
        public static let moveLaterInFavoritesA11y = L10nKey(rawValue: "shell.places.move_later_in_favorites_a11y")
        public static let moveToFolder = L10nKey(rawValue: "shell.places.move_to_folder")
        public static let newFolder = L10nKey(rawValue: "shell.places.new_folder")
        public static let newFolderCreatedFeedback = L10nKey(rawValue: "shell.places.new_folder_created_feedback")
        public static let newFolderFailedFeedback = L10nKey(rawValue: "shell.places.new_folder_failed_feedback")
        public static let newFolderMessage = L10nKey(rawValue: "shell.places.new_folder_message")
        public static let newFolderNamePlaceholder = L10nKey(rawValue: "shell.places.new_folder_name_placeholder")
        public static let newFolderTitle = L10nKey(rawValue: "shell.places.new_folder_title")
        public static let noInventoryFoldersLoaded = L10nKey(rawValue: "shell.places.no_inventory_folders_loaded")
        public static let noMatchingLandmarks = L10nKey(rawValue: "shell.places.no_matching_landmarks")
        public static let noPlacesFound = L10nKey(rawValue: "shell.places.no_places_found")
        public static let openPlacesDrawerToPinA11y = L10nKey(rawValue: "shell.places.open_places_drawer_to_pin_a11y")
        public static let otherFolders = L10nKey(rawValue: "shell.places.other_folders")
        public static let pinToFavorites = L10nKey(rawValue: "shell.places.pin_to_favorites")
        public static let pinnedFavoriteFeedback = L10nKey(rawValue: "shell.places.pinned_favorite_feedback")
        public static let pinnedFavoritesCount = L10nKey(rawValue: "shell.places.pinned_favorites_count")
        public static let ratingLabel = L10nKey(rawValue: "shell.places.rating_label")
        public static let regionLabel = L10nKey(rawValue: "shell.places.region_label")
        public static let renameLandmarkMessage = L10nKey(rawValue: "shell.places.rename_landmark_message")
        public static let renameLandmarkTitle = L10nKey(rawValue: "shell.places.rename_landmark_title")
        public static let saveAsLandmark = L10nKey(rawValue: "shell.places.save_as_landmark")
        public static let saveHistoryLandmarkFailed = L10nKey(rawValue: "shell.places.save_history_landmark_failed")
        public static let saveLandmark = L10nKey(rawValue: "shell.places.save_landmark")
        public static let saveLandmarkAtCurrentA11y = L10nKey(rawValue: "shell.places.save_landmark_at_current_a11y")
        public static let savedHistoryLandmarkFeedback = L10nKey(rawValue: "shell.places.saved_history_landmark_feedback")
        public static let savedLandmarksCount = L10nKey(rawValue: "shell.places.saved_landmarks_count")
        public static let searchGridPlacesA11y = L10nKey(rawValue: "shell.places.search_grid_places_a11y")
        public static let searchLandmarksA11y = L10nKey(rawValue: "shell.places.search_landmarks_a11y")
        public static let searchLandmarksPlaceholder = L10nKey(rawValue: "shell.places.search_landmarks_placeholder")
        public static let searchPlacesA11y = L10nKey(rawValue: "shell.places.search_places_a11y")
        public static let segmentTabA11y = L10nKey(rawValue: "shell.places.segment_tab_a11y")
        public static let shareQr = L10nKey(rawValue: "shell.places.share_qr")
        public static let shareQrHint = L10nKey(rawValue: "shell.places.share_qr_hint")
        public static let shareQrTitle = L10nKey(rawValue: "shell.places.share_qr_title")
        public static let shareQrUnavailable = L10nKey(rawValue: "shell.places.share_qr_unavailable")
        public static let showAllRecentTeleportsA11y = L10nKey(rawValue: "shell.places.show_all_recent_teleports_a11y")
        public static let showOnMap = L10nKey(rawValue: "shell.places.show_on_map")
        public static let showOnMapUnavailable = L10nKey(rawValue: "shell.places.show_on_map_unavailable")
        public static let slurlCopied = L10nKey(rawValue: "shell.places.slurl_copied")
        public static let slurlCopiedFeedback = L10nKey(rawValue: "shell.places.slurl_copied_feedback")
        public static let slurlDestinationA11y = L10nKey(rawValue: "shell.places.slurl_destination_a11y")
        public static let teleportBackA11y = L10nKey(rawValue: "shell.places.teleport_back_a11y")
        public static let teleportForwardA11y = L10nKey(rawValue: "shell.places.teleport_forward_a11y")
        public static let teleportToFavoriteA11y = L10nKey(rawValue: "shell.places.teleport_to_favorite_a11y")
        public static let teleportToNameA11y = L10nKey(rawValue: "shell.places.teleport_to_name_a11y")
        public static let teleportToSlurlA11y = L10nKey(rawValue: "shell.places.teleport_to_slurl_a11y")
        public static let unpinFromFavorites = L10nKey(rawValue: "shell.places.unpin_from_favorites")
        public static let unpinnedFavoriteFeedback = L10nKey(rawValue: "shell.places.unpinned_favorite_feedback")
        public static let allKeys: [L10nKey] = [aboutLandmark, areaSqmLabel, clearHistoryConfirm, clearHistoryMessage, clearHistoryTitle, clearLandmarksSearchA11y, clearPlacesSearchA11y, clearSlurlInputA11y, copySlurl, deleteLandmarkPermanentlyMessage, deleteLandmarkPermanentlyTitle, destinationsCategoryA11y, emptyFolder, historyActionsA11y, historyEarlier, historyToday, historyYesterday, landingLabel, landmarkCoordinatesLabel, landmarkResolving, landmarkSlurlLabel, landmarkUnresolved, loadingFolder, manageLandmarkA11y, moveEarlierInFavoritesA11y, moveLandmarkToFolderA11y, moveLaterInFavoritesA11y, moveToFolder, newFolder, newFolderCreatedFeedback, newFolderFailedFeedback, newFolderMessage, newFolderNamePlaceholder, newFolderTitle, noInventoryFoldersLoaded, noMatchingLandmarks, noPlacesFound, openPlacesDrawerToPinA11y, otherFolders, pinToFavorites, pinnedFavoriteFeedback, pinnedFavoritesCount, ratingLabel, regionLabel, renameLandmarkMessage, renameLandmarkTitle, saveAsLandmark, saveHistoryLandmarkFailed, saveLandmark, saveLandmarkAtCurrentA11y, savedHistoryLandmarkFeedback, savedLandmarksCount, searchGridPlacesA11y, searchLandmarksA11y, searchLandmarksPlaceholder, searchPlacesA11y, segmentTabA11y, shareQr, shareQrHint, shareQrTitle, shareQrUnavailable, showAllRecentTeleportsA11y, showOnMap, showOnMapUnavailable, slurlCopied, slurlCopiedFeedback, slurlDestinationA11y, teleportBackA11y, teleportForwardA11y, teleportToFavoriteA11y, teleportToNameA11y, teleportToSlurlA11y, unpinFromFavorites, unpinnedFavoriteFeedback]
    }

    public enum AutoReplace {
        public static let addEntry = L10nKey(rawValue: "shell.auto_replace.add_entry")
        public static let addEntryDialogTitle = L10nKey(rawValue: "shell.auto_replace.add_entry_dialog_title")
        public static let bannerSummary = L10nKey(rawValue: "shell.auto_replace.banner_summary")
        public static let cancel = L10nKey(rawValue: "shell.auto_replace.cancel")
        public static let create = L10nKey(rawValue: "shell.auto_replace.create")
        public static let deleteConfirm = L10nKey(rawValue: "shell.auto_replace.delete_confirm")
        public static let deleteEntry = L10nKey(rawValue: "shell.auto_replace.delete_entry")
        public static let deleteListA11y = L10nKey(rawValue: "shell.auto_replace.delete_list_a11y")
        public static let deleteListMessage = L10nKey(rawValue: "shell.auto_replace.delete_list_message")
        public static let deleteListTitle = L10nKey(rawValue: "shell.auto_replace.delete_list_title")
        public static let editEntryA11y = L10nKey(rawValue: "shell.auto_replace.edit_entry_a11y")
        public static let editEntryDialogTitle = L10nKey(rawValue: "shell.auto_replace.edit_entry_dialog_title")
        public static let enableSubtitle = L10nKey(rawValue: "shell.auto_replace.enable_subtitle")
        public static let enableTitle = L10nKey(rawValue: "shell.auto_replace.enable_title")
        public static let entriesInList = L10nKey(rawValue: "shell.auto_replace.entries_in_list")
        public static let entryCountOne = L10nKey(rawValue: "shell.auto_replace.entry_count_one")
        public static let entryCountOther = L10nKey(rawValue: "shell.auto_replace.entry_count_other")
        public static let exportFailed = L10nKey(rawValue: "shell.auto_replace.export_failed")
        public static let exportList = L10nKey(rawValue: "shell.auto_replace.export_list")
        public static let exportSuccess = L10nKey(rawValue: "shell.auto_replace.export_success")
        public static let importEmpty = L10nKey(rawValue: "shell.auto_replace.import_empty")
        public static let importInvalidSchema = L10nKey(rawValue: "shell.auto_replace.import_invalid_schema")
        public static let importList = L10nKey(rawValue: "shell.auto_replace.import_list")
        public static let importMalformed = L10nKey(rawValue: "shell.auto_replace.import_malformed")
        public static let importNoLists = L10nKey(rawValue: "shell.auto_replace.import_no_lists")
        public static let importReadError = L10nKey(rawValue: "shell.auto_replace.import_read_error")
        public static let importSuccessOne = L10nKey(rawValue: "shell.auto_replace.import_success_one")
        public static let importSuccessOther = L10nKey(rawValue: "shell.auto_replace.import_success_other")
        public static let importTooLarge = L10nKey(rawValue: "shell.auto_replace.import_too_large")
        public static let keywordEmptyError = L10nKey(rawValue: "shell.auto_replace.keyword_empty_error")
        public static let keywordLabel = L10nKey(rawValue: "shell.auto_replace.keyword_label")
        public static let listNameDuplicateError = L10nKey(rawValue: "shell.auto_replace.list_name_duplicate_error")
        public static let listNameEmptyError = L10nKey(rawValue: "shell.auto_replace.list_name_empty_error")
        public static let listNameLabel = L10nKey(rawValue: "shell.auto_replace.list_name_label")
        public static let listsHeader = L10nKey(rawValue: "shell.auto_replace.lists_header")
        public static let moveDownA11y = L10nKey(rawValue: "shell.auto_replace.move_down_a11y")
        public static let moveUpA11y = L10nKey(rawValue: "shell.auto_replace.move_up_a11y")
        public static let newList = L10nKey(rawValue: "shell.auto_replace.new_list")
        public static let newListDialogTitle = L10nKey(rawValue: "shell.auto_replace.new_list_dialog_title")
        public static let noEntries = L10nKey(rawValue: "shell.auto_replace.no_entries")
        public static let noLists = L10nKey(rawValue: "shell.auto_replace.no_lists")
        public static let replacementEmptyError = L10nKey(rawValue: "shell.auto_replace.replacement_empty_error")
        public static let replacementLabel = L10nKey(rawValue: "shell.auto_replace.replacement_label")
        public static let rowTitle = L10nKey(rawValue: "shell.auto_replace.row_title")
        public static let save = L10nKey(rawValue: "shell.auto_replace.save")
        public static let screenTitle = L10nKey(rawValue: "shell.auto_replace.screen_title")
        public static let undo = L10nKey(rawValue: "shell.auto_replace.undo")
        public static let allKeys: [L10nKey] = [addEntry, addEntryDialogTitle, bannerSummary, cancel, create, deleteConfirm, deleteEntry, deleteListA11y, deleteListMessage, deleteListTitle, editEntryA11y, editEntryDialogTitle, enableSubtitle, enableTitle, entriesInList, entryCountOne, entryCountOther, exportFailed, exportList, exportSuccess, importEmpty, importInvalidSchema, importList, importMalformed, importNoLists, importReadError, importSuccessOne, importSuccessOther, importTooLarge, keywordEmptyError, keywordLabel, listNameDuplicateError, listNameEmptyError, listNameLabel, listsHeader, moveDownA11y, moveUpA11y, newList, newListDialogTitle, noEntries, noLists, replacementEmptyError, replacementLabel, rowTitle, save, screenTitle, undo]
    }

    public enum LinkManager {
        public static let ais3UnavailableMessage = L10nKey(rawValue: "shell.link_manager.ais3_unavailable_message")
        public static let ais3UnavailableTitle = L10nKey(rawValue: "shell.link_manager.ais3_unavailable_title")
        public static let auditBrokenLinksA11y = L10nKey(rawValue: "shell.link_manager.audit_broken_links_a11y")
        public static let auditBrokenLinksAction = L10nKey(rawValue: "shell.link_manager.audit_broken_links_action")
        public static let brokenReasonCycle = L10nKey(rawValue: "shell.link_manager.broken_reason_cycle")
        public static let brokenReasonMissing = L10nKey(rawValue: "shell.link_manager.broken_reason_missing")
        public static let brokenReasonNull = L10nKey(rawValue: "shell.link_manager.broken_reason_null")
        public static let brokenSourceBadge = L10nKey(rawValue: "shell.link_manager.broken_source_badge")
        public static let bulkProgressCounts = L10nKey(rawValue: "shell.link_manager.bulk_progress_counts")
        public static let bulkProgressTitle = L10nKey(rawValue: "shell.link_manager.bulk_progress_title")
        public static let cancelOperation = L10nKey(rawValue: "shell.link_manager.cancel_operation")
        public static let cancelScan = L10nKey(rawValue: "shell.link_manager.cancel_scan")
        public static let changeReplacement = L10nKey(rawValue: "shell.link_manager.change_replacement")
        public static let changeSource = L10nKey(rawValue: "shell.link_manager.change_source")
        public static let chooseReplacement = L10nKey(rawValue: "shell.link_manager.choose_replacement")
        public static let chooseSource = L10nKey(rawValue: "shell.link_manager.choose_source")
        public static let crawlIncompleteBrokenWarning = L10nKey(rawValue: "shell.link_manager.crawl_incomplete_broken_warning")
        public static let crawlingProgress = L10nKey(rawValue: "shell.link_manager.crawling_progress")
        public static let deleteBrokenActionCount = L10nKey(rawValue: "shell.link_manager.delete_broken_action_count")
        public static let deleteBrokenConfirmButton = L10nKey(rawValue: "shell.link_manager.delete_broken_confirm_button")
        public static let deleteBrokenConfirmMessage = L10nKey(rawValue: "shell.link_manager.delete_broken_confirm_message")
        public static let deleteBrokenConfirmTitle = L10nKey(rawValue: "shell.link_manager.delete_broken_confirm_title")
        public static let dismissResult = L10nKey(rawValue: "shell.link_manager.dismiss_result")
        public static let findAllLinksA11y = L10nKey(rawValue: "shell.link_manager.find_all_links_a11y")
        public static let findAllLinksAction = L10nKey(rawValue: "shell.link_manager.find_all_links_action")
        public static let folderReplaceUnsupported = L10nKey(rawValue: "shell.link_manager.folder_replace_unsupported")
        public static let layerOrderPreserved = L10nKey(rawValue: "shell.link_manager.layer_order_preserved")
        public static let matchesSummary = L10nKey(rawValue: "shell.link_manager.matches_summary")
        public static let noBrokenLinksFound = L10nKey(rawValue: "shell.link_manager.no_broken_links_found")
        public static let noLinksFound = L10nKey(rawValue: "shell.link_manager.no_links_found")
        public static let noReplacementSelected = L10nKey(rawValue: "shell.link_manager.no_replacement_selected")
        public static let noSourceSelected = L10nKey(rawValue: "shell.link_manager.no_source_selected")
        public static let pickerNoResults = L10nKey(rawValue: "shell.link_manager.picker_no_results")
        public static let pickerReplacementTitle = L10nKey(rawValue: "shell.link_manager.picker_replacement_title")
        public static let pickerSearchLabel = L10nKey(rawValue: "shell.link_manager.picker_search_label")
        public static let pickerSearchPrompt = L10nKey(rawValue: "shell.link_manager.picker_search_prompt")
        public static let pickerSourceTitle = L10nKey(rawValue: "shell.link_manager.picker_source_title")
        public static let protectedCurrentOutfit = L10nKey(rawValue: "shell.link_manager.protected_current_outfit")
        public static let protectedLibrary = L10nKey(rawValue: "shell.link_manager.protected_library")
        public static let replaceActionCount = L10nKey(rawValue: "shell.link_manager.replace_action_count")
        public static let replaceConfirmButton = L10nKey(rawValue: "shell.link_manager.replace_confirm_button")
        public static let replaceConfirmMessage = L10nKey(rawValue: "shell.link_manager.replace_confirm_message")
        public static let replaceConfirmTitle = L10nKey(rawValue: "shell.link_manager.replace_confirm_title")
        public static let replaceLinksAction = L10nKey(rawValue: "shell.link_manager.replace_links_action")
        public static let replaceSummary = L10nKey(rawValue: "shell.link_manager.replace_summary")
        public static let replacementSectionTitle = L10nKey(rawValue: "shell.link_manager.replacement_section_title")
        public static let resultCancelledTitle = L10nKey(rawValue: "shell.link_manager.result_cancelled_title")
        public static let resultCompleteTitle = L10nKey(rawValue: "shell.link_manager.result_complete_title")
        public static let revealInInventory = L10nKey(rawValue: "shell.link_manager.reveal_in_inventory")
        public static let revealInInventoryA11y = L10nKey(rawValue: "shell.link_manager.reveal_in_inventory_a11y")
        public static let scanRemainingFolders = L10nKey(rawValue: "shell.link_manager.scan_remaining_folders")
        public static let scopeAllInventory = L10nKey(rawValue: "shell.link_manager.scope_all_inventory")
        public static let scopeMyOutfits = L10nKey(rawValue: "shell.link_manager.scope_my_outfits")
        public static let sourceSectionTitle = L10nKey(rawValue: "shell.link_manager.source_section_title")
        public static let tabBrokenLinks = L10nKey(rawValue: "shell.link_manager.tab_broken_links")
        public static let tabFindLinks = L10nKey(rawValue: "shell.link_manager.tab_find_links")
        public static let tabReplace = L10nKey(rawValue: "shell.link_manager.tab_replace")
        public static let title = L10nKey(rawValue: "shell.link_manager.title")
        public static let unloadedFoldersWarning = L10nKey(rawValue: "shell.link_manager.unloaded_folders_warning")
        public static let allKeys: [L10nKey] = [ais3UnavailableMessage, ais3UnavailableTitle, auditBrokenLinksA11y, auditBrokenLinksAction, brokenReasonCycle, brokenReasonMissing, brokenReasonNull, brokenSourceBadge, bulkProgressCounts, bulkProgressTitle, cancelOperation, cancelScan, changeReplacement, changeSource, chooseReplacement, chooseSource, crawlIncompleteBrokenWarning, crawlingProgress, deleteBrokenActionCount, deleteBrokenConfirmButton, deleteBrokenConfirmMessage, deleteBrokenConfirmTitle, dismissResult, findAllLinksA11y, findAllLinksAction, folderReplaceUnsupported, layerOrderPreserved, matchesSummary, noBrokenLinksFound, noLinksFound, noReplacementSelected, noSourceSelected, pickerNoResults, pickerReplacementTitle, pickerSearchLabel, pickerSearchPrompt, pickerSourceTitle, protectedCurrentOutfit, protectedLibrary, replaceActionCount, replaceConfirmButton, replaceConfirmMessage, replaceConfirmTitle, replaceLinksAction, replaceSummary, replacementSectionTitle, resultCancelledTitle, resultCompleteTitle, revealInInventory, revealInInventoryA11y, scanRemainingFolders, scopeAllInventory, scopeMyOutfits, sourceSectionTitle, tabBrokenLinks, tabFindLinks, tabReplace, title, unloadedFoldersWarning]
    }

    public enum RegionRestart {
        public static let countdown = L10nKey(rawValue: "region_restart.countdown")
        public static let countdownUnknown = L10nKey(rawValue: "region_restart.countdown_unknown")
        public static let teleportLandmark = L10nKey(rawValue: "region_restart.teleport_landmark")
        public static let teleportHome = L10nKey(rawValue: "region_restart.teleport_home")
        public static let stay = L10nKey(rawValue: "region_restart.stay")
        public static let dismiss = L10nKey(rawValue: "region_restart.dismiss")
        public static let cancelled = L10nKey(rawValue: "region_restart.cancelled")
        public static let landmarkFallbackName = L10nKey(rawValue: "region_restart.landmark_fallback_name")
        public static let allKeys: [L10nKey] = [countdown, countdownUnknown, teleportLandmark, teleportHome, stay, dismiss, cancelled, landmarkFallbackName]
    }

    public enum RegionEstate {
        public static let tabRegionDebug = L10nKey(rawValue: "region_estate.tab.region_debug")
        public static let tabAccess = L10nKey(rawValue: "region_estate.tab.access")
        public static let tabTopObjects = L10nKey(rawValue: "region_estate.tab.top_objects")
        public static let tabEstateCovenant = L10nKey(rawValue: "region_estate.tab.estate_covenant")
        public static let roleGodlike = L10nKey(rawValue: "region_estate.role.godlike")
        public static let roleOwner = L10nKey(rawValue: "region_estate.role.owner")
        public static let roleManager = L10nKey(rawValue: "region_estate.role.manager")
        public static let roleResident = L10nKey(rawValue: "region_estate.role.resident")
        public static let readOnlyNotice = L10nKey(rawValue: "region_estate.read_only_notice")
        public static let capabilityUnavailable = L10nKey(rawValue: "region_estate.capability_unavailable")
        public static let sectionRegionSummary = L10nKey(rawValue: "region_estate.section.region_summary")
        public static let sectionDebugFlags = L10nKey(rawValue: "region_estate.section.debug_flags")
        public static let sectionRestart = L10nKey(rawValue: "region_estate.section.restart")
        public static let sectionEstateMessage = L10nKey(rawValue: "region_estate.section.estate_message")
        public static let sectionModeration = L10nKey(rawValue: "region_estate.section.moderation")
        public static let disableScripts = L10nKey(rawValue: "region_estate.debug.disable_scripts")
        public static let disableCollisions = L10nKey(rawValue: "region_estate.debug.disable_collisions")
        public static let disablePhysics = L10nKey(rawValue: "region_estate.debug.disable_physics")
        public static let restartDelayLabel = L10nKey(rawValue: "region_estate.restart.delay_label")
        public static let scheduleRestart = L10nKey(rawValue: "region_estate.restart.schedule")
        public static let cancelRestart = L10nKey(rawValue: "region_estate.restart.cancel")
        public static let estateMessagePlaceholder = L10nKey(rawValue: "region_estate.message.placeholder")
        public static let sendEstateMessage = L10nKey(rawValue: "region_estate.message.send")
        public static let kickResidentPlaceholder = L10nKey(rawValue: "region_estate.moderation.kick_placeholder")
        public static let kickResidentAction = L10nKey(rawValue: "region_estate.moderation.kick_resident")
        public static let kickAllAction = L10nKey(rawValue: "region_estate.moderation.kick_all")
        public static let accessManagers = L10nKey(rawValue: "region_estate.access.managers")
        public static let accessAllowedResidents = L10nKey(rawValue: "region_estate.access.allowed_residents")
        public static let accessAllowedGroups = L10nKey(rawValue: "region_estate.access.allowed_groups")
        public static let accessBannedResidents = L10nKey(rawValue: "region_estate.access.banned_residents")
        public static let accessEmpty = L10nKey(rawValue: "region_estate.access.empty")
        public static let accessAddPlaceholder = L10nKey(rawValue: "region_estate.access.add_placeholder")
        public static let accessAddButton = L10nKey(rawValue: "region_estate.access.add_button")
        public static let accessRemoveA11y = L10nKey(rawValue: "region_estate.access.remove_a11y")
        public static let accessManagersOwnerOnly = L10nKey(rawValue: "region_estate.access.managers_owner_only")
        public static let topScripts = L10nKey(rawValue: "region_estate.top_objects.scripts")
        public static let topColliders = L10nKey(rawValue: "region_estate.top_objects.colliders")
        public static let topFilterPlaceholder = L10nKey(rawValue: "region_estate.top_objects.filter_placeholder")
        public static let topSortScore = L10nKey(rawValue: "region_estate.top_objects.sort_score")
        public static let topSortName = L10nKey(rawValue: "region_estate.top_objects.sort_name")
        public static let topSortOwner = L10nKey(rawValue: "region_estate.top_objects.sort_owner")
        public static let topEmpty = L10nKey(rawValue: "region_estate.top_objects.empty")
        public static let topBeacon = L10nKey(rawValue: "region_estate.top_objects.beacon")
        public static let topTeleport = L10nKey(rawValue: "region_estate.top_objects.teleport")
        public static let topReturnSelected = L10nKey(rawValue: "region_estate.top_objects.return_selected")
        public static let topReturnOwner = L10nKey(rawValue: "region_estate.top_objects.return_owner")
        public static let covenantTitle = L10nKey(rawValue: "region_estate.covenant.title")
        public static let covenantRefresh = L10nKey(rawValue: "region_estate.covenant.refresh")
        public static let covenantEmpty = L10nKey(rawValue: "region_estate.covenant.empty")
        public static let refreshRegionInfo = L10nKey(rawValue: "region_estate.refresh_region_info")
        public static let loadingLabel = L10nKey(rawValue: "region_estate.loading")
        public static let confirmTitle = L10nKey(rawValue: "region_estate.confirm.title")
        public static let confirmProceed = L10nKey(rawValue: "region_estate.confirm.proceed")
        public static let confirmDisableScripts = L10nKey(rawValue: "region_estate.confirm.disable_scripts")
        public static let confirmDisablePhysics = L10nKey(rawValue: "region_estate.confirm.disable_physics")
        public static let confirmRestart = L10nKey(rawValue: "region_estate.confirm.restart")
        public static let confirmKickResident = L10nKey(rawValue: "region_estate.confirm.kick_resident")
        public static let confirmKickAll = L10nKey(rawValue: "region_estate.confirm.kick_all")
        public static let confirmReturnSelected = L10nKey(rawValue: "region_estate.confirm.return_selected")
        public static let confirmReturnOwner = L10nKey(rawValue: "region_estate.confirm.return_owner")
        public static let allKeys: [L10nKey] = [tabRegionDebug, tabAccess, tabTopObjects, tabEstateCovenant, roleGodlike, roleOwner, roleManager, roleResident, readOnlyNotice, capabilityUnavailable, sectionRegionSummary, sectionDebugFlags, sectionRestart, sectionEstateMessage, sectionModeration, disableScripts, disableCollisions, disablePhysics, restartDelayLabel, scheduleRestart, cancelRestart, estateMessagePlaceholder, sendEstateMessage, kickResidentPlaceholder, kickResidentAction, kickAllAction, accessManagers, accessAllowedResidents, accessAllowedGroups, accessBannedResidents, accessEmpty, accessAddPlaceholder, accessAddButton, accessRemoveA11y, accessManagersOwnerOnly, topScripts, topColliders, topFilterPlaceholder, topSortScore, topSortName, topSortOwner, topEmpty, topBeacon, topTeleport, topReturnSelected, topReturnOwner, covenantTitle, covenantRefresh, covenantEmpty, refreshRegionInfo, loadingLabel, confirmTitle, confirmProceed, confirmDisableScripts, confirmDisablePhysics, confirmRestart, confirmKickResident, confirmKickAll, confirmReturnSelected, confirmReturnOwner]
    }

    public enum Thumbnail {
        public static let aisUnavailableNotice = L10nKey(rawValue: "shell.thumbnail.ais_unavailable_notice")
        public static let captureFailedNotice = L10nKey(rawValue: "shell.thumbnail.capture_failed_notice")
        public static let captureViewport = L10nKey(rawValue: "shell.thumbnail.capture_viewport")
        public static let captureViewportHint = L10nKey(rawValue: "shell.thumbnail.capture_viewport_hint")
        public static let captureViewportSubtitle = L10nKey(rawValue: "shell.thumbnail.capture_viewport_subtitle")
        public static let changeThumbnail = L10nKey(rawValue: "shell.thumbnail.change_thumbnail")
        public static let changeThumbnailA11y = L10nKey(rawValue: "shell.thumbnail.change_thumbnail_a11y")
        public static let changeThumbnailHint = L10nKey(rawValue: "shell.thumbnail.change_thumbnail_hint")
        public static let chooseDevicePhoto = L10nKey(rawValue: "shell.thumbnail.choose_device_photo")
        public static let chooseDevicePhotoHint = L10nKey(rawValue: "shell.thumbnail.choose_device_photo_hint")
        public static let chooseDevicePhotoSubtitle = L10nKey(rawValue: "shell.thumbnail.choose_device_photo_subtitle")
        public static let chooseInventoryTexture = L10nKey(rawValue: "shell.thumbnail.choose_inventory_texture")
        public static let chooseInventoryTextureHint = L10nKey(rawValue: "shell.thumbnail.choose_inventory_texture_hint")
        public static let chooseInventoryTextureSubtitle = L10nKey(rawValue: "shell.thumbnail.choose_inventory_texture_subtitle")
        public static let clearThumbnail = L10nKey(rawValue: "shell.thumbnail.clear_thumbnail")
        public static let clearThumbnailHint = L10nKey(rawValue: "shell.thumbnail.clear_thumbnail_hint")
        public static let clearThumbnailSubtitle = L10nKey(rawValue: "shell.thumbnail.clear_thumbnail_subtitle")
        public static let clearedNotice = L10nKey(rawValue: "shell.thumbnail.cleared_notice")
        public static let confirmUploadAction = L10nKey(rawValue: "shell.thumbnail.confirm_upload_action")
        public static let confirmUploadFreeAction = L10nKey(rawValue: "shell.thumbnail.confirm_upload_free_action")
        public static let confirmUploadFreeMessage = L10nKey(rawValue: "shell.thumbnail.confirm_upload_free_message")
        public static let confirmUploadMessage = L10nKey(rawValue: "shell.thumbnail.confirm_upload_message")
        public static let confirmUploadTitle = L10nKey(rawValue: "shell.thumbnail.confirm_upload_title")
        public static let currentPreviewA11y = L10nKey(rawValue: "shell.thumbnail.current_preview_a11y")
        public static let encodeFailedNotice = L10nKey(rawValue: "shell.thumbnail.encode_failed_notice")
        public static let errorFolderInTrash = L10nKey(rawValue: "shell.thumbnail.error_folder_in_trash")
        public static let errorInventoryLinkReadOnly = L10nKey(rawValue: "shell.thumbnail.error_inventory_link_read_only")
        public static let errorItemInCurrentOutfit = L10nKey(rawValue: "shell.thumbnail.error_item_in_current_outfit")
        public static let errorItemInTrash = L10nKey(rawValue: "shell.thumbnail.error_item_in_trash")
        public static let errorLibraryFolderReadOnly = L10nKey(rawValue: "shell.thumbnail.error_library_folder_read_only")
        public static let errorLibraryItemReadOnly = L10nKey(rawValue: "shell.thumbnail.error_library_item_read_only")
        public static let localOnlyOutfitStatusLabel = L10nKey(rawValue: "shell.thumbnail.local_only_outfit_status_label")
        public static let noThumbnailPlaceholderA11y = L10nKey(rawValue: "shell.thumbnail.no_thumbnail_placeholder_a11y")
        public static let pickTextureTitle = L10nKey(rawValue: "shell.thumbnail.pick_texture_title")
        public static let quotingFeeStatus = L10nKey(rawValue: "shell.thumbnail.quoting_fee_status")
        public static let savingStatus = L10nKey(rawValue: "shell.thumbnail.saving_status")
        public static let syncedStatusLabel = L10nKey(rawValue: "shell.thumbnail.synced_status_label")
        public static let updateFailedNotice = L10nKey(rawValue: "shell.thumbnail.update_failed_notice")
        public static let updatedLocalNotice = L10nKey(rawValue: "shell.thumbnail.updated_local_notice")
        public static let updatedNotice = L10nKey(rawValue: "shell.thumbnail.updated_notice")
        public static let uploadAssetDescription = L10nKey(rawValue: "shell.thumbnail.upload_asset_description")
        public static let uploadAssetName = L10nKey(rawValue: "shell.thumbnail.upload_asset_name")
        public static let uploadCapabilityUnavailable = L10nKey(rawValue: "shell.thumbnail.upload_capability_unavailable")
        public static let uploadingStatus = L10nKey(rawValue: "shell.thumbnail.uploading_status")
        public static let allKeys: [L10nKey] = [aisUnavailableNotice, captureFailedNotice, captureViewport, captureViewportHint, captureViewportSubtitle, changeThumbnail, changeThumbnailA11y, changeThumbnailHint, chooseDevicePhoto, chooseDevicePhotoHint, chooseDevicePhotoSubtitle, chooseInventoryTexture, chooseInventoryTextureHint, chooseInventoryTextureSubtitle, clearThumbnail, clearThumbnailHint, clearThumbnailSubtitle, clearedNotice, confirmUploadAction, confirmUploadFreeAction, confirmUploadFreeMessage, confirmUploadMessage, confirmUploadTitle, currentPreviewA11y, encodeFailedNotice, errorFolderInTrash, errorInventoryLinkReadOnly, errorItemInCurrentOutfit, errorItemInTrash, errorLibraryFolderReadOnly, errorLibraryItemReadOnly, localOnlyOutfitStatusLabel, noThumbnailPlaceholderA11y, pickTextureTitle, quotingFeeStatus, savingStatus, syncedStatusLabel, updateFailedNotice, updatedLocalNotice, updatedNotice, uploadAssetDescription, uploadAssetName, uploadCapabilityUnavailable, uploadingStatus]
    }

    public enum Experiences {
        public static let actionAllow = L10nKey(rawValue: "shell.experiences.action_allow")
        public static let actionBlock = L10nKey(rawValue: "shell.experiences.action_block")
        public static let actionForget = L10nKey(rawValue: "shell.experiences.action_forget")
        public static let agentActionsUnavailable = L10nKey(rawValue: "shell.experiences.agent_actions_unavailable")
        public static let estateReadOnlyTitle = L10nKey(rawValue: "shell.experiences.estate_read_only_title")
        public static let fieldExperienceId = L10nKey(rawValue: "shell.experiences.field_experience_id")
        public static let fieldGroup = L10nKey(rawValue: "shell.experiences.field_group")
        public static let fieldLocation = L10nKey(rawValue: "shell.experiences.field_location")
        public static let fieldMaturity = L10nKey(rawValue: "shell.experiences.field_maturity")
        public static let fieldOwner = L10nKey(rawValue: "shell.experiences.field_owner")
        public static let inspectProfile = L10nKey(rawValue: "shell.experiences.inspect_profile")
        public static let promptOwner = L10nKey(rawValue: "shell.experiences.prompt_owner")
        public static let allKeys: [L10nKey] = [actionAllow, actionBlock, actionForget, agentActionsUnavailable, estateReadOnlyTitle, fieldExperienceId, fieldGroup, fieldLocation, fieldMaturity, fieldOwner, inspectProfile, promptOwner]
    }

    public enum LocalCapture {
        public static let bomLocalSectionHint = L10nKey(rawValue: "shell.capture.bom_local_section_hint")
        public static let bomLocalSectionTitle = L10nKey(rawValue: "shell.capture.bom_local_section_title")
        public static let bomPaintLocalPreviewBtn = L10nKey(rawValue: "shell.capture.bom_paint_local_preview_btn")
        public static let bomRevertLocalPreviewBtn = L10nKey(rawValue: "shell.capture.bom_revert_local_preview_btn")
        public static let cameraCaptureBtn = L10nKey(rawValue: "shell.capture.camera_capture_btn")
        public static let cameraPermissionDenied = L10nKey(rawValue: "shell.capture.camera_permission_denied")
        public static let cameraRetakeBtn = L10nKey(rawValue: "shell.capture.camera_retake_btn")
        public static let cameraSizeLabel = L10nKey(rawValue: "shell.capture.camera_size_label")
        public static let cameraTilePreview = L10nKey(rawValue: "shell.capture.camera_tile_preview")
        public static let cameraTitle = L10nKey(rawValue: "shell.capture.camera_title")
        public static let cameraUnavailable = L10nKey(rawValue: "shell.capture.camera_unavailable")
        public static let cameraUsePhotoBtn = L10nKey(rawValue: "shell.capture.camera_use_photo_btn")
        public static let capturePhoto = L10nKey(rawValue: "shell.capture.capture_photo")
        public static let localTextureActiveBadge = L10nKey(rawValue: "shell.capture.local_texture_active_badge")
        public static let localTextureAppliedStatus = L10nKey(rawValue: "shell.capture.local_texture_applied_status")
        public static let localTextureApplyBtn = L10nKey(rawValue: "shell.capture.local_texture_apply_btn")
        public static let localTextureDecodeError = L10nKey(rawValue: "shell.capture.local_texture_decode_error")
        public static let localTextureEmpty = L10nKey(rawValue: "shell.capture.local_texture_empty")
        public static let localTextureMemoryFormat = L10nKey(rawValue: "shell.capture.local_texture_memory_format")
        public static let localTexturePickFile = L10nKey(rawValue: "shell.capture.local_texture_pick_file")
        public static let localTexturePickPhoto = L10nKey(rawValue: "shell.capture.local_texture_pick_photo")
        public static let localTexturePickerTitle = L10nKey(rawValue: "shell.capture.local_texture_picker_title")
        public static let localTexturePromotedStatus = L10nKey(rawValue: "shell.capture.local_texture_promoted_status")
        public static let localTextureRemoveBtn = L10nKey(rawValue: "shell.capture.local_texture_remove_btn")
        public static let localTextureRevertBtn = L10nKey(rawValue: "shell.capture.local_texture_revert_btn")
        public static let localTextureRevertedStatus = L10nKey(rawValue: "shell.capture.local_texture_reverted_status")
        public static let localTextureSectionHint = L10nKey(rawValue: "shell.capture.local_texture_section_hint")
        public static let localTextureSectionTitle = L10nKey(rawValue: "shell.capture.local_texture_section_title")
        public static let localTextureUploadBtn = L10nKey(rawValue: "shell.capture.local_texture_upload_btn")
        public static let micElapsedFormat = L10nKey(rawValue: "shell.capture.mic_elapsed_format")
        public static let micLevelLabel = L10nKey(rawValue: "shell.capture.mic_level_label")
        public static let micPermissionDenied = L10nKey(rawValue: "shell.capture.mic_permission_denied")
        public static let micPlayBtn = L10nKey(rawValue: "shell.capture.mic_play_btn")
        public static let micStartBtn = L10nKey(rawValue: "shell.capture.mic_start_btn")
        public static let micStopBtn = L10nKey(rawValue: "shell.capture.mic_stop_btn")
        public static let micStopPreviewBtn = L10nKey(rawValue: "shell.capture.mic_stop_preview_btn")
        public static let micSubtitle = L10nKey(rawValue: "shell.capture.mic_subtitle")
        public static let micTitle = L10nKey(rawValue: "shell.capture.mic_title")
        public static let micUseRecordingBtn = L10nKey(rawValue: "shell.capture.mic_use_recording_btn")
        public static let micVoicePausedNotice = L10nKey(rawValue: "shell.capture.mic_voice_paused_notice")
        public static let openSettings = L10nKey(rawValue: "shell.capture.open_settings")
        public static let recordSound = L10nKey(rawValue: "shell.capture.record_sound")
        public static let sketchpadBrushOpacity = L10nKey(rawValue: "shell.capture.sketchpad_brush_opacity")
        public static let sketchpadBrushSize = L10nKey(rawValue: "shell.capture.sketchpad_brush_size")
        public static let sketchpadBrushTool = L10nKey(rawValue: "shell.capture.sketchpad_brush_tool")
        public static let sketchpadClear = L10nKey(rawValue: "shell.capture.sketchpad_clear")
        public static let sketchpadDefaultName = L10nKey(rawValue: "shell.capture.sketchpad_default_name")
        public static let sketchpadEditBtn = L10nKey(rawValue: "shell.capture.sketchpad_edit_btn")
        public static let sketchpadEraserTool = L10nKey(rawValue: "shell.capture.sketchpad_eraser_tool")
        public static let sketchpadNewBtn = L10nKey(rawValue: "shell.capture.sketchpad_new_btn")
        public static let sketchpadPromoteBtn = L10nKey(rawValue: "shell.capture.sketchpad_promote_btn")
        public static let sketchpadRedo = L10nKey(rawValue: "shell.capture.sketchpad_redo")
        public static let sketchpadReloadError = L10nKey(rawValue: "shell.capture.sketchpad_reload_error")
        public static let sketchpadTitle = L10nKey(rawValue: "shell.capture.sketchpad_title")
        public static let sketchpadUndo = L10nKey(rawValue: "shell.capture.sketchpad_undo")
        public static let sketchpadUvGuideLabel = L10nKey(rawValue: "shell.capture.sketchpad_uv_guide_label")
        public static let sketchpadUvHead = L10nKey(rawValue: "shell.capture.sketchpad_uv_head")
        public static let sketchpadUvLower = L10nKey(rawValue: "shell.capture.sketchpad_uv_lower")
        public static let sketchpadUvNone = L10nKey(rawValue: "shell.capture.sketchpad_uv_none")
        public static let sketchpadUvUpper = L10nKey(rawValue: "shell.capture.sketchpad_uv_upper")
        public static let sketchpadZoomIn = L10nKey(rawValue: "shell.capture.sketchpad_zoom_in")
        public static let sketchpadZoomOut = L10nKey(rawValue: "shell.capture.sketchpad_zoom_out")
        public static let sketchpadZoomReset = L10nKey(rawValue: "shell.capture.sketchpad_zoom_reset")
        public static let allKeys: [L10nKey] = [
            bomLocalSectionHint,
            bomLocalSectionTitle,
            bomPaintLocalPreviewBtn,
            bomRevertLocalPreviewBtn,
            cameraCaptureBtn,
            cameraPermissionDenied,
            cameraRetakeBtn,
            cameraSizeLabel,
            cameraTilePreview,
            cameraTitle,
            cameraUnavailable,
            cameraUsePhotoBtn,
            capturePhoto,
            localTextureActiveBadge,
            localTextureAppliedStatus,
            localTextureApplyBtn,
            localTextureDecodeError,
            localTextureEmpty,
            localTextureMemoryFormat,
            localTexturePickFile,
            localTexturePickPhoto,
            localTexturePickerTitle,
            localTexturePromotedStatus,
            localTextureRemoveBtn,
            localTextureRevertBtn,
            localTextureRevertedStatus,
            localTextureSectionHint,
            localTextureSectionTitle,
            localTextureUploadBtn,
            micElapsedFormat,
            micLevelLabel,
            micPermissionDenied,
            micPlayBtn,
            micStartBtn,
            micStopBtn,
            micStopPreviewBtn,
            micSubtitle,
            micTitle,
            micUseRecordingBtn,
            micVoicePausedNotice,
            openSettings,
            recordSound,
            sketchpadBrushOpacity,
            sketchpadBrushSize,
            sketchpadBrushTool,
            sketchpadClear,
            sketchpadDefaultName,
            sketchpadEditBtn,
            sketchpadEraserTool,
            sketchpadNewBtn,
            sketchpadPromoteBtn,
            sketchpadRedo,
            sketchpadReloadError,
            sketchpadTitle,
            sketchpadUndo,
            sketchpadUvGuideLabel,
            sketchpadUvHead,
            sketchpadUvLower,
            sketchpadUvNone,
            sketchpadUvUpper,
            sketchpadZoomIn,
            sketchpadZoomOut,
            sketchpadZoomReset,
        ]
    }

    public enum Backup {
        public static let appVersionLabel = L10nKey(rawValue: "shell.backup.app_version_label")
        public static let applyRestoreAction = L10nKey(rawValue: "shell.backup.apply_restore_action")
        public static let cancelPreviewAction = L10nKey(rawValue: "shell.backup.cancel_preview_action")
        public static let chooseFileAction = L10nKey(rawValue: "shell.backup.choose_file_action")
        public static let conflictMerge = L10nKey(rawValue: "shell.backup.conflict_merge")
        public static let conflictModeFooter = L10nKey(rawValue: "shell.backup.conflict_mode_footer")
        public static let conflictModeHeader = L10nKey(rawValue: "shell.backup.conflict_mode_header")
        public static let conflictModeLabel = L10nKey(rawValue: "shell.backup.conflict_mode_label")
        public static let conflictReplace = L10nKey(rawValue: "shell.backup.conflict_replace")
        public static let emptyBackupError = L10nKey(rawValue: "shell.backup.empty_backup_error")
        public static let exportAction = L10nKey(rawValue: "shell.backup.export_action")
        public static let exportFailed = L10nKey(rawValue: "shell.backup.export_failed")
        public static let exportFooter = L10nKey(rawValue: "shell.backup.export_footer")
        public static let exportHeader = L10nKey(rawValue: "shell.backup.export_header")
        public static let exportSuccess = L10nKey(rawValue: "shell.backup.export_success")
        public static let exportedDateLabel = L10nKey(rawValue: "shell.backup.exported_date_label")
        public static let groupFilesSummary = L10nKey(rawValue: "shell.backup.group_files_summary")
        public static let groupFilesTitle = L10nKey(rawValue: "shell.backup.group_files_title")
        public static let groupGlobalSummary = L10nKey(rawValue: "shell.backup.group_global_summary")
        public static let groupGlobalTitle = L10nKey(rawValue: "shell.backup.group_global_title")
        public static let groupPreferencesSummary = L10nKey(rawValue: "shell.backup.group_preferences_summary")
        public static let groupPreferencesTitle = L10nKey(rawValue: "shell.backup.group_preferences_title")
        public static let groupsHeader = L10nKey(rawValue: "shell.backup.groups_header")
        public static let importFailed = L10nKey(rawValue: "shell.backup.import_failed")
        public static let importFooter = L10nKey(rawValue: "shell.backup.import_footer")
        public static let importHeader = L10nKey(rawValue: "shell.backup.import_header")
        public static let includedAccountsLabel = L10nKey(rawValue: "shell.backup.included_accounts_label")
        public static let noAccountsIncluded = L10nKey(rawValue: "shell.backup.no_accounts_included")
        public static let preLoginTitle = L10nKey(rawValue: "shell.backup.pre_login_title")
        public static let previewHeader = L10nKey(rawValue: "shell.backup.preview_header")
        public static let resetAllAction = L10nKey(rawValue: "shell.backup.reset_all_action")
        public static let resetConfirmAction = L10nKey(rawValue: "shell.backup.reset_confirm_action")
        public static let resetConfirmMessage = L10nKey(rawValue: "shell.backup.reset_confirm_message")
        public static let resetConfirmTitle = L10nKey(rawValue: "shell.backup.reset_confirm_title")
        public static let resetFailed = L10nKey(rawValue: "shell.backup.reset_failed")
        public static let resetFooter = L10nKey(rawValue: "shell.backup.reset_footer")
        public static let resetHeader = L10nKey(rawValue: "shell.backup.reset_header")
        public static let resetSelectedAction = L10nKey(rawValue: "shell.backup.reset_selected_action")
        public static let resetSuccess = L10nKey(rawValue: "shell.backup.reset_success")
        public static let restoreFailed = L10nKey(rawValue: "shell.backup.restore_failed")
        public static let restoreSuccess = L10nKey(rawValue: "shell.backup.restore_success")
        public static let screenTitle = L10nKey(rawValue: "shell.backup.screen_title")
        public static let undoResetAction = L10nKey(rawValue: "shell.backup.undo_reset_action")
        public static let undoResetSuccess = L10nKey(rawValue: "shell.backup.undo_reset_success")
        public static let allKeys: [L10nKey] = [appVersionLabel, applyRestoreAction, cancelPreviewAction, chooseFileAction, conflictMerge, conflictModeFooter, conflictModeHeader, conflictModeLabel, conflictReplace, emptyBackupError, exportAction, exportFailed, exportFooter, exportHeader, exportSuccess, exportedDateLabel, groupFilesSummary, groupFilesTitle, groupGlobalSummary, groupGlobalTitle, groupPreferencesSummary, groupPreferencesTitle, groupsHeader, importFailed, importFooter, importHeader, includedAccountsLabel, noAccountsIncluded, preLoginTitle, previewHeader, resetAllAction, resetConfirmAction, resetConfirmMessage, resetConfirmTitle, resetFailed, resetFooter, resetHeader, resetSelectedAction, resetSuccess, restoreFailed, restoreSuccess, screenTitle, undoResetAction, undoResetSuccess]
    }

    public enum MarketplaceListings {
        public static let activateAction = L10nKey(rawValue: "shell.marketplace_listings.activate_action")
        public static let associateConfirm = L10nKey(rawValue: "shell.marketplace_listings.associate_confirm")
        public static let associateFieldLabel = L10nKey(rawValue: "shell.marketplace_listings.associate_field_label")
        public static let associateListingAction = L10nKey(rawValue: "shell.marketplace_listings.associate_listing_action")
        public static let associateTitle = L10nKey(rawValue: "shell.marketplace_listings.associate_title")
        public static let createFolderConfirm = L10nKey(rawValue: "shell.marketplace_listings.create_folder_confirm")
        public static let createFolderNameLabel = L10nKey(rawValue: "shell.marketplace_listings.create_folder_name_label")
        public static let createFolderTitle = L10nKey(rawValue: "shell.marketplace_listings.create_folder_title")
        public static let createListingAction = L10nKey(rawValue: "shell.marketplace_listings.create_listing_action")
        public static let deactivateAction = L10nKey(rawValue: "shell.marketplace_listings.deactivate_action")
        public static let deleteListingAction = L10nKey(rawValue: "shell.marketplace_listings.delete_listing_action")
        public static let deleteListingConfirmMessage = L10nKey(rawValue: "shell.marketplace_listings.delete_listing_confirm_message")
        public static let deleteListingConfirmTitle = L10nKey(rawValue: "shell.marketplace_listings.delete_listing_confirm_title")
        public static let editOnWebAction = L10nKey(rawValue: "shell.marketplace_listings.edit_on_web_action")
        public static let emptyActive = L10nKey(rawValue: "shell.marketplace_listings.empty_active")
        public static let emptyAll = L10nKey(rawValue: "shell.marketplace_listings.empty_all")
        public static let emptyInactive = L10nKey(rawValue: "shell.marketplace_listings.empty_inactive")
        public static let emptyUnassociated = L10nKey(rawValue: "shell.marketplace_listings.empty_unassociated")
        public static let errorHttp = L10nKey(rawValue: "shell.marketplace_listings.error_http")
        public static let errorHttpDetail = L10nKey(rawValue: "shell.marketplace_listings.error_http_detail")
        public static let errorInvalidResponse = L10nKey(rawValue: "shell.marketplace_listings.error_invalid_response")
        public static let errorLoadFailed = L10nKey(rawValue: "shell.marketplace_listings.error_load_failed")
        public static let errorMissingCapability = L10nKey(rawValue: "shell.marketplace_listings.error_missing_capability")
        public static let errorUnsupportedGrid = L10nKey(rawValue: "shell.marketplace_listings.error_unsupported_grid")
        public static let fallbackListingTitle = L10nKey(rawValue: "shell.marketplace_listings.fallback_listing_title")
        public static let filterTabsLabel = L10nKey(rawValue: "shell.marketplace_listings.filter_tabs_label")
        public static let listingIdLabel = L10nKey(rawValue: "shell.marketplace_listings.listing_id_label")
        public static let missingRootFolderNotice = L10nKey(rawValue: "shell.marketplace_listings.missing_root_folder_notice")
        public static let newListingFolderAction = L10nKey(rawValue: "shell.marketplace_listings.new_listing_folder_action")
        public static let noSubfoldersForVersion = L10nKey(rawValue: "shell.marketplace_listings.no_subfolders_for_version")
        public static let noVersionFolderLabel = L10nKey(rawValue: "shell.marketplace_listings.no_version_folder_label")
        public static let openWorkspaceA11y = L10nKey(rawValue: "shell.marketplace_listings.open_workspace_a11y")
        public static let openWorkspaceAction = L10nKey(rawValue: "shell.marketplace_listings.open_workspace_action")
        public static let refreshAction = L10nKey(rawValue: "shell.marketplace_listings.refresh_action")
        public static let setVersionAction = L10nKey(rawValue: "shell.marketplace_listings.set_version_action")
        public static let setVersionTitle = L10nKey(rawValue: "shell.marketplace_listings.set_version_title")
        public static let statusActiveBadge = L10nKey(rawValue: "shell.marketplace_listings.status_active_badge")
        public static let statusInactiveBadge = L10nKey(rawValue: "shell.marketplace_listings.status_inactive_badge")
        public static let statusInitializing = L10nKey(rawValue: "shell.marketplace_listings.status_initializing")
        public static let statusNotMerchantBody = L10nKey(rawValue: "shell.marketplace_listings.status_not_merchant_body")
        public static let statusNotMerchantTitle = L10nKey(rawValue: "shell.marketplace_listings.status_not_merchant_title")
        public static let statusSyncing = L10nKey(rawValue: "shell.marketplace_listings.status_syncing")
        public static let statusUnassociatedBadge = L10nKey(rawValue: "shell.marketplace_listings.status_unassociated_badge")
        public static let statusUnavailableBody = L10nKey(rawValue: "shell.marketplace_listings.status_unavailable_body")
        public static let statusUnavailableTitle = L10nKey(rawValue: "shell.marketplace_listings.status_unavailable_title")
        public static let stockCount = L10nKey(rawValue: "shell.marketplace_listings.stock_count")
        public static let stockUnlimited = L10nKey(rawValue: "shell.marketplace_listings.stock_unlimited")
        public static let syncStockAction = L10nKey(rawValue: "shell.marketplace_listings.sync_stock_action")
        public static let tabActive = L10nKey(rawValue: "shell.marketplace_listings.tab_active")
        public static let tabAll = L10nKey(rawValue: "shell.marketplace_listings.tab_all")
        public static let tabInactive = L10nKey(rawValue: "shell.marketplace_listings.tab_inactive")
        public static let tabUnassociated = L10nKey(rawValue: "shell.marketplace_listings.tab_unassociated")
        public static let title = L10nKey(rawValue: "shell.marketplace_listings.title")
        public static let validateAction = L10nKey(rawValue: "shell.marketplace_listings.validate_action")
        public static let validationPassed = L10nKey(rawValue: "shell.marketplace_listings.validation_passed")
        public static let validationTitle = L10nKey(rawValue: "shell.marketplace_listings.validation_title")
        public static let versionFolderLabel = L10nKey(rawValue: "shell.marketplace_listings.version_folder_label")
        public static let allKeys: [L10nKey] = [activateAction, associateConfirm, associateFieldLabel, associateListingAction, associateTitle, createFolderConfirm, createFolderNameLabel, createFolderTitle, createListingAction, deactivateAction, deleteListingAction, deleteListingConfirmMessage, deleteListingConfirmTitle, editOnWebAction, emptyActive, emptyAll, emptyInactive, emptyUnassociated, errorHttp, errorHttpDetail, errorInvalidResponse, errorLoadFailed, errorMissingCapability, errorUnsupportedGrid, fallbackListingTitle, filterTabsLabel, listingIdLabel, missingRootFolderNotice, newListingFolderAction, noSubfoldersForVersion, noVersionFolderLabel, openWorkspaceA11y, openWorkspaceAction, refreshAction, setVersionAction, setVersionTitle, statusActiveBadge, statusInactiveBadge, statusInitializing, statusNotMerchantBody, statusNotMerchantTitle, statusSyncing, statusUnassociatedBadge, statusUnavailableBody, statusUnavailableTitle, stockCount, stockUnlimited, syncStockAction, tabActive, tabAll, tabInactive, tabUnassociated, title, validateAction, validationPassed, validationTitle, versionFolderLabel]
    }

    public enum Beacons {
        public static let title = L10nKey(rawValue: "shell.beacons.title")
        public static let subtitle = L10nKey(rawValue: "shell.beacons.subtitle")
        public static let categoriesHeader = L10nKey(rawValue: "shell.beacons.categories_header")
        public static let displayHeader = L10nKey(rawValue: "shell.beacons.display_header")
        public static let physicalObjects = L10nKey(rawValue: "shell.beacons.physical_objects")
        public static let scriptedObjects = L10nKey(rawValue: "shell.beacons.scripted_objects")
        public static let touchOnlyObjects = L10nKey(rawValue: "shell.beacons.touch_only_objects")
        public static let soundSources = L10nKey(rawValue: "shell.beacons.sound_sources")
        public static let particleSources = L10nKey(rawValue: "shell.beacons.particle_sources")
        public static let mediaSources = L10nKey(rawValue: "shell.beacons.media_sources")
        public static let showBeaconLines = L10nKey(rawValue: "shell.beacons.show_beacon_lines")
        public static let showHighlights = L10nKey(rawValue: "shell.beacons.show_highlights")
        public static let beamWidth = L10nKey(rawValue: "shell.beacons.beam_width")
        public static let clearAllBeacons = L10nKey(rawValue: "shell.beacons.clear_all_beacons")
        public static let highlightTransparent = L10nKey(rawValue: "shell.beacons.highlight_transparent")
        public static let highlightTransparentSummary = L10nKey(rawValue: "shell.beacons.highlight_transparent_summary")
        public static let beaconsSummary = L10nKey(rawValue: "shell.beacons.beacons_summary")
        public static let allKeys: [L10nKey] = [title, subtitle, categoriesHeader, displayHeader, physicalObjects, scriptedObjects, touchOnlyObjects, soundSources, particleSources, mediaSources, showBeaconLines, showHighlights, beamWidth, clearAllBeacons, highlightTransparent, highlightTransparentSummary, beaconsSummary]
    }

    public enum ChatAi {
        public static let capabilityAvailable = L10nKey(rawValue: "shell.chat_ai.capability_available")
        public static let capabilityDisabled = L10nKey(rawValue: "shell.chat_ai.capability_disabled")
        public static let capabilityModelNotReady = L10nKey(rawValue: "shell.chat_ai.capability_model_not_ready")
        public static let capabilityUnavailable = L10nKey(rawValue: "shell.chat_ai.capability_unavailable")
        public static let digestCollapseA11y = L10nKey(rawValue: "shell.chat_ai.digest_collapse_a11y")
        public static let digestDismissA11y = L10nKey(rawValue: "shell.chat_ai.digest_dismiss_a11y")
        public static let digestExpandA11y = L10nKey(rawValue: "shell.chat_ai.digest_expand_a11y")
        public static let digestHeader = L10nKey(rawValue: "shell.chat_ai.digest_header")
        public static let digestLoading = L10nKey(rawValue: "shell.chat_ai.digest_loading")
        public static let digestMentionsBadge = L10nKey(rawValue: "shell.chat_ai.digest_mentions_badge")
        public static let digestMentionsTitle = L10nKey(rawValue: "shell.chat_ai.digest_mentions_title")
        public static let digestOpenSlurlA11y = L10nKey(rawValue: "shell.chat_ai.digest_open_slurl_a11y")
        public static let digestRetainedHeader = L10nKey(rawValue: "shell.chat_ai.digest_retained_header")
        public static let digestSlurlsBadge = L10nKey(rawValue: "shell.chat_ai.digest_slurls_badge")
        public static let digestSlurlsTitle = L10nKey(rawValue: "shell.chat_ai.digest_slurls_title")
        public static let settingsCapabilityTitle = L10nKey(rawValue: "shell.chat_ai.settings_capability_title")
        public static let settingsClearCache = L10nKey(rawValue: "shell.chat_ai.settings_clear_cache")
        public static let settingsClearCacheDone = L10nKey(rawValue: "shell.chat_ai.settings_clear_cache_done")
        public static let settingsDigestsSummaryOff = L10nKey(rawValue: "shell.chat_ai.settings_digests_summary_off")
        public static let settingsDigestsSummaryOn = L10nKey(rawValue: "shell.chat_ai.settings_digests_summary_on")
        public static let settingsDigestsTitle = L10nKey(rawValue: "shell.chat_ai.settings_digests_title")
        public static let settingsResetOptOuts = L10nKey(rawValue: "shell.chat_ai.settings_reset_opt_outs")
        public static let settingsSectionFooter = L10nKey(rawValue: "shell.chat_ai.settings_section_footer")
        public static let settingsSectionTitle = L10nKey(rawValue: "shell.chat_ai.settings_section_title")
        public static let settingsSmartRepliesSummaryOff = L10nKey(rawValue: "shell.chat_ai.settings_smart_replies_summary_off")
        public static let settingsSmartRepliesSummaryOn = L10nKey(rawValue: "shell.chat_ai.settings_smart_replies_summary_on")
        public static let settingsSmartRepliesTitle = L10nKey(rawValue: "shell.chat_ai.settings_smart_replies_title")
        public static let settingsThresholdSummary = L10nKey(rawValue: "shell.chat_ai.settings_threshold_summary")
        public static let settingsThresholdTitle = L10nKey(rawValue: "shell.chat_ai.settings_threshold_title")
        public static let settingsThresholdValue = L10nKey(rawValue: "shell.chat_ai.settings_threshold_value")
        public static let settingsTier1SummaryOff = L10nKey(rawValue: "shell.chat_ai.settings_tier1_summary_off")
        public static let settingsTier1SummaryOn = L10nKey(rawValue: "shell.chat_ai.settings_tier1_summary_on")
        public static let settingsTier1Title = L10nKey(rawValue: "shell.chat_ai.settings_tier1_title")
        public static let smartReplySendA11y = L10nKey(rawValue: "shell.chat_ai.smart_reply_send_a11y")
        public static let smartReplyStripA11y = L10nKey(rawValue: "shell.chat_ai.smart_reply_strip_a11y")
        public static let threadMenuA11y = L10nKey(rawValue: "shell.chat_ai.thread_menu_a11y")
        public static let threadOptOutDisable = L10nKey(rawValue: "shell.chat_ai.thread_opt_out_disable")
        public static let threadOptOutEnable = L10nKey(rawValue: "shell.chat_ai.thread_opt_out_enable")
        public static let tierAppleIntelligence = L10nKey(rawValue: "shell.chat_ai.tier_apple_intelligence")
        public static let tierExtractive = L10nKey(rawValue: "shell.chat_ai.tier_extractive")
        public static let allKeys: [L10nKey] = [capabilityAvailable, capabilityDisabled, capabilityModelNotReady, capabilityUnavailable, digestCollapseA11y, digestDismissA11y, digestExpandA11y, digestHeader, digestLoading, digestMentionsBadge, digestMentionsTitle, digestOpenSlurlA11y, digestRetainedHeader, digestSlurlsBadge, digestSlurlsTitle, settingsCapabilityTitle, settingsClearCache, settingsClearCacheDone, settingsDigestsSummaryOff, settingsDigestsSummaryOn, settingsDigestsTitle, settingsResetOptOuts, settingsSectionFooter, settingsSectionTitle, settingsSmartRepliesSummaryOff, settingsSmartRepliesSummaryOn, settingsSmartRepliesTitle, settingsThresholdSummary, settingsThresholdTitle, settingsThresholdValue, settingsTier1SummaryOff, settingsTier1SummaryOn, settingsTier1Title, smartReplySendA11y, smartReplyStripA11y, threadMenuA11y, threadOptOutDisable, threadOptOutEnable, tierAppleIntelligence, tierExtractive]
    }

    public enum MediaFilter {
        public static let addAllowed = L10nKey(rawValue: "shell.media_filter.add_allowed")
        public static let addBlocked = L10nKey(rawValue: "shell.media_filter.add_blocked")
        public static let allow = L10nKey(rawValue: "shell.media_filter.allow")
        public static let allowA11y = L10nKey(rawValue: "shell.media_filter.allow_a11y")
        public static let allowedDomainLabel = L10nKey(rawValue: "shell.media_filter.allowed_domain_label")
        public static let allowedDomainPrompt = L10nKey(rawValue: "shell.media_filter.allowed_domain_prompt")
        public static let alwaysAllow = L10nKey(rawValue: "shell.media_filter.always_allow")
        public static let alwaysAllowA11y = L10nKey(rawValue: "shell.media_filter.always_allow_a11y")
        public static let alwaysDeny = L10nKey(rawValue: "shell.media_filter.always_deny")
        public static let alwaysDenyA11y = L10nKey(rawValue: "shell.media_filter.always_deny_a11y")
        public static let blockedDomainLabel = L10nKey(rawValue: "shell.media_filter.blocked_domain_label")
        public static let blockedDomainPrompt = L10nKey(rawValue: "shell.media_filter.blocked_domain_prompt")
        public static let clearSession = L10nKey(rawValue: "shell.media_filter.clear_session")
        public static let clearSessionA11y = L10nKey(rawValue: "shell.media_filter.clear_session_a11y")
        public static let deny = L10nKey(rawValue: "shell.media_filter.deny")
        public static let denyA11y = L10nKey(rawValue: "shell.media_filter.deny_a11y")
        public static let mediaKindAudio = L10nKey(rawValue: "shell.media_filter.media_kind_audio")
        public static let mediaKindSafari = L10nKey(rawValue: "shell.media_filter.media_kind_safari")
        public static let mediaKindVideo = L10nKey(rawValue: "shell.media_filter.media_kind_video")
        public static let mediaKindWebPage = L10nKey(rawValue: "shell.media_filter.media_kind_web_page")
        public static let promptSubtitle = L10nKey(rawValue: "shell.media_filter.prompt_subtitle")
        public static let promptTitle = L10nKey(rawValue: "shell.media_filter.prompt_title")
        public static let removeAllowedA11y = L10nKey(rawValue: "shell.media_filter.remove_allowed_a11y")
        public static let removeBlockedA11y = L10nKey(rawValue: "shell.media_filter.remove_blocked_a11y")
        public static let sectionTitle = L10nKey(rawValue: "shell.media_filter.section_title")
        public static let sessionDecisionsSummary = L10nKey(rawValue: "shell.media_filter.session_decisions_summary")
        public static let statusAddedAllowed = L10nKey(rawValue: "shell.media_filter.status_added_allowed")
        public static let statusAddedBlocked = L10nKey(rawValue: "shell.media_filter.status_added_blocked")
        public static let statusClearedSession = L10nKey(rawValue: "shell.media_filter.status_cleared_session")
        public static let statusInvalidPattern = L10nKey(rawValue: "shell.media_filter.status_invalid_pattern")
        public static let toggleSummary = L10nKey(rawValue: "shell.media_filter.toggle_summary")
        public static let toggleTitle = L10nKey(rawValue: "shell.media_filter.toggle_title")
        public static let allKeys: [L10nKey] = [addAllowed, addBlocked, allow, allowA11y, allowedDomainLabel, allowedDomainPrompt, alwaysAllow, alwaysAllowA11y, alwaysDeny, alwaysDenyA11y, blockedDomainLabel, blockedDomainPrompt, clearSession, clearSessionA11y, deny, denyA11y, mediaKindAudio, mediaKindSafari, mediaKindVideo, mediaKindWebPage, promptSubtitle, promptTitle, removeAllowedA11y, removeBlockedA11y, sectionTitle, sessionDecisionsSummary, statusAddedAllowed, statusAddedBlocked, statusClearedSession, statusInvalidPattern, toggleSummary, toggleTitle]
    }

    public enum OfflineOutbox {
        public static let accountLabel = L10nKey(rawValue: "offline_outbox.account_label")
        public static let addOutfitMode = L10nKey(rawValue: "offline_outbox.add_outfit_mode")
        public static let bannerReviewAction = L10nKey(rawValue: "offline_outbox.banner_review_action")
        public static let bannerTitle = L10nKey(rawValue: "offline_outbox.banner_title")
        public static let composeImAction = L10nKey(rawValue: "offline_outbox.compose_im_action")
        public static let composeNotecardAction = L10nKey(rawValue: "offline_outbox.compose_notecard_action")
        public static let composeOutfitAction = L10nKey(rawValue: "offline_outbox.compose_outfit_action")
        public static let deleteAction = L10nKey(rawValue: "offline_outbox.delete_action")
        public static let editAction = L10nKey(rawValue: "offline_outbox.edit_action")
        public static let emptyChat = L10nKey(rawValue: "offline_outbox.empty_chat")
        public static let emptyLookbook = L10nKey(rawValue: "offline_outbox.empty_lookbook")
        public static let emptyOutbox = L10nKey(rawValue: "offline_outbox.empty_outbox")
        public static let encryptionUnavailable = L10nKey(rawValue: "offline_outbox.encryption_unavailable")
        public static let errorEmptyContent = L10nKey(rawValue: "offline_outbox.error_empty_content")
        public static let errorNotecardTooLarge = L10nKey(rawValue: "offline_outbox.error_notecard_too_large")
        public static let errorQueueFull = L10nKey(rawValue: "offline_outbox.error_queue_full")
        public static let hubButton = L10nKey(rawValue: "offline_outbox.hub_button")
        public static let hubButtonWithCount = L10nKey(rawValue: "offline_outbox.hub_button_with_count")
        public static let hubTitle = L10nKey(rawValue: "offline_outbox.hub_title")
        public static let imBodyLabel = L10nKey(rawValue: "offline_outbox.im_body_label")
        public static let imNoPeers = L10nKey(rawValue: "offline_outbox.im_no_peers")
        public static let imPeerLabel = L10nKey(rawValue: "offline_outbox.im_peer_label")
        public static let imReplyTitle = L10nKey(rawValue: "offline_outbox.im_reply_title")
        public static let notecardBodyLabel = L10nKey(rawValue: "offline_outbox.notecard_body_label")
        public static let notecardDescriptionLabel = L10nKey(rawValue: "offline_outbox.notecard_description_label")
        public static let notecardTitleLabel = L10nKey(rawValue: "offline_outbox.notecard_title_label")
        public static let outfitFolderIdLabel = L10nKey(rawValue: "offline_outbox.outfit_folder_id_label")
        public static let outfitModeAdd = L10nKey(rawValue: "offline_outbox.outfit_mode_add")
        public static let outfitModeReplace = L10nKey(rawValue: "offline_outbox.outfit_mode_replace")
        public static let outfitPinnedBadge = L10nKey(rawValue: "offline_outbox.outfit_pinned_badge")
        public static let outfitTitleLabel = L10nKey(rawValue: "offline_outbox.outfit_title_label")
        public static let queueAction = L10nKey(rawValue: "offline_outbox.queue_action")
        public static let replaceOutfitMode = L10nKey(rawValue: "offline_outbox.replace_outfit_mode")
        public static let reviewApprovalNotice = L10nKey(rawValue: "offline_outbox.review_approval_notice")
        public static let reviewSendAction = L10nKey(rawValue: "offline_outbox.review_send_action")
        public static let reviewSendingStatus = L10nKey(rawValue: "offline_outbox.review_sending_status")
        public static let reviewSummary = L10nKey(rawValue: "offline_outbox.review_summary")
        public static let reviewTitle = L10nKey(rawValue: "offline_outbox.review_title")
        public static let saveAction = L10nKey(rawValue: "offline_outbox.save_action")
        public static let staleBadge = L10nKey(rawValue: "offline_outbox.stale_badge")
        public static let statusFailed = L10nKey(rawValue: "offline_outbox.status_failed")
        public static let statusPending = L10nKey(rawValue: "offline_outbox.status_pending")
        public static let statusSyncing = L10nKey(rawValue: "offline_outbox.status_syncing")
        public static let tabChat = L10nKey(rawValue: "offline_outbox.tab_chat")
        public static let tabLookbook = L10nKey(rawValue: "offline_outbox.tab_lookbook")
        public static let tabOutbox = L10nKey(rawValue: "offline_outbox.tab_outbox")
        public static let allKeys: [L10nKey] = [accountLabel, addOutfitMode, bannerReviewAction, bannerTitle, composeImAction, composeNotecardAction, composeOutfitAction, deleteAction, editAction, emptyChat, emptyLookbook, emptyOutbox, encryptionUnavailable, errorEmptyContent, errorNotecardTooLarge, errorQueueFull, hubButton, hubButtonWithCount, hubTitle, imBodyLabel, imNoPeers, imPeerLabel, imReplyTitle, notecardBodyLabel, notecardDescriptionLabel, notecardTitleLabel, outfitFolderIdLabel, outfitModeAdd, outfitModeReplace, outfitPinnedBadge, outfitTitleLabel, queueAction, replaceOutfitMode, reviewApprovalNotice, reviewSendAction, reviewSendingStatus, reviewSummary, reviewTitle, saveAction, staleBadge, statusFailed, statusPending, statusSyncing, tabChat, tabLookbook, tabOutbox]
    }

    public enum ScriptDebug {
        public static let allTab = L10nKey(rawValue: "shell.script_debug.all_tab")
        public static let attachmentResourcesUnavailable = L10nKey(rawValue: "shell.script_debug.attachment_resources_unavailable")
        public static let attachmentsSection = L10nKey(rawValue: "shell.script_debug.attachments_section")
        public static let clearAction = L10nKey(rawValue: "shell.script_debug.clear_action")
        public static let consoleTitle = L10nKey(rawValue: "shell.script_debug.console_title")
        public static let copiedNotice = L10nKey(rawValue: "shell.script_debug.copied_notice")
        public static let copyAction = L10nKey(rawValue: "shell.script_debug.copy_action")
        public static let emptyState = L10nKey(rawValue: "shell.script_debug.empty_state")
        public static let infoTitle = L10nKey(rawValue: "shell.script_debug.info_title")
        public static let infoUnavailableBanner = L10nKey(rawValue: "shell.script_debug.info_unavailable_banner")
        public static let landResourcesUnavailable = L10nKey(rawValue: "shell.script_debug.land_resources_unavailable")
        public static let loadingInfo = L10nKey(rawValue: "shell.script_debug.loading_info")
        public static let memoryLabel = L10nKey(rawValue: "shell.script_debug.memory_label")
        public static let noScriptedObjects = L10nKey(rawValue: "shell.script_debug.no_scripted_objects")
        public static let openFromEditor = L10nKey(rawValue: "shell.script_debug.open_from_editor")
        public static let ownerSayBadge = L10nKey(rawValue: "shell.script_debug.owner_say_badge")
        public static let parcelSection = L10nKey(rawValue: "shell.script_debug.parcel_section")
        public static let refreshAction = L10nKey(rawValue: "shell.script_debug.refresh_action")
        public static let routeOwnerSaySummary = L10nKey(rawValue: "shell.script_debug.route_owner_say_summary")
        public static let routeOwnerSayTitle = L10nKey(rawValue: "shell.script_debug.route_owner_say_title")
        public static let unavailableBanner = L10nKey(rawValue: "shell.script_debug.unavailable_banner")
        public static let urlCountBadge = L10nKey(rawValue: "shell.script_debug.url_count_badge")
        public static let urlsLabel = L10nKey(rawValue: "shell.script_debug.urls_label")
        public static let allKeys: [L10nKey] = [allTab, attachmentResourcesUnavailable, attachmentsSection, clearAction, consoleTitle, copiedNotice, copyAction, emptyState, infoTitle, infoUnavailableBanner, landResourcesUnavailable, loadingInfo, memoryLabel, noScriptedObjects, openFromEditor, ownerSayBadge, parcelSection, refreshAction, routeOwnerSaySummary, routeOwnerSayTitle, unavailableBanner, urlCountBadge, urlsLabel]
    }

    public enum VisualLens {
        public static let title = L10nKey(rawValue: "shell.visual_lens.title")
        public static let scanSign = L10nKey(rawValue: "shell.visual_lens.scan_sign")
        public static let scanSignA11y = L10nKey(rawValue: "shell.visual_lens.scan_sign_a11y")
        public static let launchFromPhotoTools = L10nKey(rawValue: "shell.visual_lens.launch_from_photo_tools")
        public static let sourcePrimTexture = L10nKey(rawValue: "shell.visual_lens.source_prim_texture")
        public static let sourceViewportCrop = L10nKey(rawValue: "shell.visual_lens.source_viewport_crop")
        public static let switchToPrimTexture = L10nKey(rawValue: "shell.visual_lens.switch_to_prim_texture")
        public static let switchToViewportCrop = L10nKey(rawValue: "shell.visual_lens.switch_to_viewport_crop")
        public static let rescanCrop = L10nKey(rawValue: "shell.visual_lens.rescan_crop")
        public static let scanning = L10nKey(rawValue: "shell.visual_lens.scanning")
        public static let emptyMessage = L10nKey(rawValue: "shell.visual_lens.empty_message")
        public static let tryViewportCrop = L10nKey(rawValue: "shell.visual_lens.try_viewport_crop")
        public static let errorCaptureFailed = L10nKey(rawValue: "shell.visual_lens.error_capture_failed")
        public static let errorCropFailed = L10nKey(rawValue: "shell.visual_lens.error_crop_failed")
        public static let errorEnginesFailed = L10nKey(rawValue: "shell.visual_lens.error_engines_failed")
        public static let partialOcrFailed = L10nKey(rawValue: "shell.visual_lens.partial_ocr_failed")
        public static let partialQrFailed = L10nKey(rawValue: "shell.visual_lens.partial_qr_failed")
        public static let retryScan = L10nKey(rawValue: "shell.visual_lens.retry_scan")
        public static let recaptureViewport = L10nKey(rawValue: "shell.visual_lens.recapture_viewport")
        public static let sectionActions = L10nKey(rawValue: "shell.visual_lens.section_actions")
        public static let sectionText = L10nKey(rawValue: "shell.visual_lens.section_text")
        public static let copyText = L10nKey(rawValue: "shell.visual_lens.copy_text")
        public static let copyLink = L10nKey(rawValue: "shell.visual_lens.copy_link")
        public static let shareText = L10nKey(rawValue: "shell.visual_lens.share_text")
        public static let copiedNotice = L10nKey(rawValue: "shell.visual_lens.copied_notice")
        public static let translateText = L10nKey(rawValue: "shell.visual_lens.translate_text")
        public static let translating = L10nKey(rawValue: "shell.visual_lens.translating")
        public static let showOriginal = L10nKey(rawValue: "shell.visual_lens.show_original")
        public static let showTranslation = L10nKey(rawValue: "shell.visual_lens.show_translation")
        public static let translationUnavailable = L10nKey(rawValue: "shell.visual_lens.translation_unavailable")
        public static let cropTitle = L10nKey(rawValue: "shell.visual_lens.crop_title")
        public static let cropHint = L10nKey(rawValue: "shell.visual_lens.crop_hint")
        public static let cropSurfaceA11y = L10nKey(rawValue: "shell.visual_lens.crop_surface_a11y")
        public static let cropMoveLeft = L10nKey(rawValue: "shell.visual_lens.crop_move_left")
        public static let cropMoveRight = L10nKey(rawValue: "shell.visual_lens.crop_move_right")
        public static let cropMoveUp = L10nKey(rawValue: "shell.visual_lens.crop_move_up")
        public static let cropMoveDown = L10nKey(rawValue: "shell.visual_lens.crop_move_down")
        public static let cropExpand = L10nKey(rawValue: "shell.visual_lens.crop_expand")
        public static let cropShrink = L10nKey(rawValue: "shell.visual_lens.crop_shrink")
        public static let cropReset = L10nKey(rawValue: "shell.visual_lens.crop_reset")
        public static let cropScan = L10nKey(rawValue: "shell.visual_lens.crop_scan")
        public static let cropCancel = L10nKey(rawValue: "shell.visual_lens.crop_cancel")
        public static let fallbackNonStandardUv = L10nKey(rawValue: "shell.visual_lens.fallback_non_standard_uv")
        public static let fallbackAnimatedTexture = L10nKey(rawValue: "shell.visual_lens.fallback_animated_texture")
        public static let fallbackSharedMedia = L10nKey(rawValue: "shell.visual_lens.fallback_shared_media")
        public static let fallbackTextureUnavailable = L10nKey(rawValue: "shell.visual_lens.fallback_texture_unavailable")
        public static let actionOpenSlurl = L10nKey(rawValue: "shell.visual_lens.action_open_slurl")
        public static let actionOpenViewerUri = L10nKey(rawValue: "shell.visual_lens.action_open_viewer_uri")
        public static let actionOpenWebUrl = L10nKey(rawValue: "shell.visual_lens.action_open_web_url")
        public static let actionCopyQr = L10nKey(rawValue: "shell.visual_lens.action_copy_qr")
        public static let actionCopyPairing = L10nKey(rawValue: "shell.visual_lens.action_copy_pairing")
        public static let allKeys: [L10nKey] = [
            title,
            scanSign,
            scanSignA11y,
            launchFromPhotoTools,
            sourcePrimTexture,
            sourceViewportCrop,
            switchToPrimTexture,
            switchToViewportCrop,
            rescanCrop,
            scanning,
            emptyMessage,
            tryViewportCrop,
            errorCaptureFailed,
            errorCropFailed,
            errorEnginesFailed,
            partialOcrFailed,
            partialQrFailed,
            retryScan,
            recaptureViewport,
            sectionActions,
            sectionText,
            copyText,
            copyLink,
            shareText,
            copiedNotice,
            translateText,
            translating,
            showOriginal,
            showTranslation,
            translationUnavailable,
            cropTitle,
            cropHint,
            cropSurfaceA11y,
            cropMoveLeft,
            cropMoveRight,
            cropMoveUp,
            cropMoveDown,
            cropExpand,
            cropShrink,
            cropReset,
            cropScan,
            cropCancel,
            fallbackNonStandardUv,
            fallbackAnimatedTexture,
            fallbackSharedMedia,
            fallbackTextureUnavailable,
            actionOpenSlurl,
            actionOpenViewerUri,
            actionOpenWebUrl,
            actionCopyQr,
            actionCopyPairing,
        ]
    }

    public static var allKeys: [L10nKey] { [Accessibility.allKeys, AnimationExplorer.allKeys, AutoReplace.allKeys, Backup.allKeys, Beacons.allKeys, Places.allKeys, LinkManager.allKeys, RegionRestart.allKeys, RegionEstate.allKeys, Mcp.allKeys, People.allKeys, AvatarHealth.allKeys, AbuseReport.allKeys, Account.allKeys, Ao.allKeys, AppShell.allKeys, Appearance.allKeys, AssetBlacklist.allKeys, Automation.allKeys, BugReport.allKeys, BuildStudio.allKeys, BuyLandValidation.allKeys, Cache.allKeys, Calendar.allKeys, Camera.allKeys, Chat.allKeys, ChatAi.allKeys, Common.allKeys, Connected.allKeys, Contacts.allKeys, Controls.allKeys, Crash.allKeys, Design.allKeys, Desktop.allKeys, Diagnostics.allKeys, Director.allKeys, Docked.allKeys, Experiences.allKeys, Gamepad.allKeys, Gestures.allKeys, Glow.allKeys, Graphics.allKeys, GridSplash.allKeys, Groups.allKeys, Help.allKeys, Inventory.allKeys, InventoryAssetType.allKeys, InventoryExt.allKeys, Language.allKeys, LocalCapture.allKeys, LocalRegion.allKeys, Lod.allKeys, Login.allKeys, Macro.allKeys, Logo.allKeys, MarketplaceListings.allKeys, MediaFilter.allKeys, MediaSettings.allKeys, Minimap.allKeys, More.allKeys, Motion.allKeys, NotecardAssetType.allKeys, Notifications.allKeys, OfflineOutbox.allKeys, Omnifilter.allKeys, Onboarding.allKeys, Outfits.allKeys, Payment.allKeys, Pip.allKeys, PrivacyShield.allKeys, Presence.allKeys, QuickPrefs.allKeys, Radar.allKeys, Recording.allKeys, Rlva.allKeys, SavedAccounts.allKeys, ScriptDebug.allKeys, ScriptDialog.allKeys, SidePane.allKeys, ShapeStudio.allKeys, SharedMedia.allKeys, Sound.allKeys, SpotShadow.allKeys, Streaming.allKeys, Teleport.allKeys, TextMode.allKeys, Thumbnail.allKeys, Typed.allKeys, Ui.allKeys, Updates.allKeys, Upload.allKeys, VisualLens.allKeys, Voice.allKeys, World.allKeys, WorldControls.allKeys, WorldMap.allKeys].flatMap { $0 } }
}

extension LocalizedStrings.Shell.Typed {
    public enum WorldAction {
        public static let moveForward = L10nKey(rawValue: "typed.world_action.move_forward")
        public static let moveBackward = L10nKey(rawValue: "typed.world_action.move_backward")
        public static let turnLeft = L10nKey(rawValue: "typed.world_action.turn_left")
        public static let turnRight = L10nKey(rawValue: "typed.world_action.turn_right")
        public static let strafeLeft = L10nKey(rawValue: "typed.world_action.strafe_left")
        public static let strafeRight = L10nKey(rawValue: "typed.world_action.strafe_right")
        public static let jumpFlyUp = L10nKey(rawValue: "typed.world_action.jump_fly_up")
        public static let crouchFlyDown = L10nKey(rawValue: "typed.world_action.crouch_fly_down")
        public static let toggleFly = L10nKey(rawValue: "typed.world_action.toggle_fly")
        public static let toggleRun = L10nKey(rawValue: "typed.world_action.toggle_run")
        public static let toggleMouselook = L10nKey(rawValue: "typed.world_action.toggle_mouselook")
        public static let resetCamera = L10nKey(rawValue: "typed.world_action.reset_camera")
        public static let zoomIn = L10nKey(rawValue: "typed.world_action.zoom_in")
        public static let zoomOut = L10nKey(rawValue: "typed.world_action.zoom_out")
        public static let orbitUp = L10nKey(rawValue: "typed.world_action.orbit_up")
        public static let orbitDown = L10nKey(rawValue: "typed.world_action.orbit_down")
        public static let orbitLeft = L10nKey(rawValue: "typed.world_action.orbit_left")
        public static let orbitRight = L10nKey(rawValue: "typed.world_action.orbit_right")
        public static let interactReticle = L10nKey(rawValue: "typed.world_action.interact_reticle")
        public static let sitOrStand = L10nKey(rawValue: "typed.world_action.sit_or_stand")
        public static let toggleVoiceMute = L10nKey(rawValue: "typed.world_action.toggle_voice_mute")
        public static let focusChat = L10nKey(rawValue: "typed.world_action.focus_chat")
        public static let toggleHud = L10nKey(rawValue: "typed.world_action.toggle_hud")
        public static let openQuickMenu = L10nKey(rawValue: "typed.world_action.open_quick_menu")
        public static let toggleHighlightTransparent = L10nKey(rawValue: "typed.world_action.toggle_highlight_transparent")
        public static let toggleBeacons = L10nKey(rawValue: "typed.world_action.toggle_beacons")
        public static let allKeys: [L10nKey] = [moveForward, moveBackward, turnLeft, turnRight, strafeLeft, strafeRight, jumpFlyUp, crouchFlyDown, toggleFly, toggleRun, toggleMouselook, resetCamera, zoomIn, zoomOut, orbitUp, orbitDown, orbitLeft, orbitRight, interactReticle, sitOrStand, toggleVoiceMute, focusChat, toggleHud, openQuickMenu, toggleHighlightTransparent, toggleBeacons]
    }

    public enum WorldActionCategory {
        public static let movement = L10nKey(rawValue: "typed.world_action_category.movement")
        public static let camera = L10nKey(rawValue: "typed.world_action_category.camera")
        public static let interaction = L10nKey(rawValue: "typed.world_action_category.interaction")
        public static let interface = L10nKey(rawValue: "typed.world_action_category.interface")
        public static let allKeys: [L10nKey] = [movement, camera, interaction, interface]
    }

    public enum Controls {
        public static let primaryKey = L10nKey(rawValue: "typed.controls.primary_key")
        public static let alternateKey = L10nKey(rawValue: "typed.controls.alternate_key")
        public static let primary = L10nKey(rawValue: "typed.controls.primary")
        public static let alternate = L10nKey(rawValue: "typed.controls.alternate")
        public static let notBound = L10nKey(rawValue: "typed.controls.not_bound")
        public static let allKeys: [L10nKey] = [primaryKey, alternateKey, primary, alternate, notBound]
    }

    public enum RadarBand {
        public static let whisperRing = L10nKey(rawValue: "typed.radar_band.whisper_ring")
        public static let chatRing = L10nKey(rawValue: "typed.radar_band.chat_ring")
        public static let shoutRing = L10nKey(rawValue: "typed.radar_band.shout_ring")
        public static let outOfRangeRing = L10nKey(rawValue: "typed.radar_band.out_of_range_ring")
        public static let whisper = L10nKey(rawValue: "typed.radar_band.whisper")
        public static let chat = L10nKey(rawValue: "typed.radar_band.chat")
        public static let shout = L10nKey(rawValue: "typed.radar_band.shout")
        public static let outOfRange = L10nKey(rawValue: "typed.radar_band.out_of_range")
        public static let allKeys: [L10nKey] = [whisperRing, chatRing, shoutRing, outOfRangeRing, whisper, chat, shout, outOfRange]
    }

    public enum RadarCopy {
        public static let ringLegendAccessibility = L10nKey(rawValue: "typed.radar_copy.ring_legend_accessibility")
        public static let moderationBarShow = L10nKey(rawValue: "typed.radar_copy.moderation_bar_show")
        public static let moderationBarHide = L10nKey(rawValue: "typed.radar_copy.moderation_bar_hide")
        public static let nearbyObjectsHeading = L10nKey(rawValue: "typed.radar_copy.nearby_objects_heading")
        public static let noNearbyObjectsHint = L10nKey(rawValue: "typed.radar_copy.no_nearby_objects_hint")
        public static let trackWaypointSetPrefix = L10nKey(rawValue: "typed.radar_copy.track_waypoint_set_prefix")
        public static let reportSubmittedPrefix = L10nKey(rawValue: "typed.radar_copy.report_submitted_prefix")
        public static let focusPrefix = L10nKey(rawValue: "typed.radar_copy.focus_prefix")
        public static let derenderedPrefix = L10nKey(rawValue: "typed.radar_copy.derendered_prefix")
        public static let mutedPrefix = L10nKey(rawValue: "typed.radar_copy.muted_prefix")
        public static let touchedPrefix = L10nKey(rawValue: "typed.radar_copy.touched_prefix")
        public static let allKeys: [L10nKey] = [ringLegendAccessibility, moderationBarShow, moderationBarHide, nearbyObjectsHeading, noNearbyObjectsHint, trackWaypointSetPrefix, reportSubmittedPrefix, focusPrefix, derenderedPrefix, mutedPrefix, touchedPrefix]
    }

    public enum WearableSlot {
        public static let shape = L10nKey(rawValue: "typed.wearable_slot.shape")
        public static let skin = L10nKey(rawValue: "typed.wearable_slot.skin")
        public static let hair = L10nKey(rawValue: "typed.wearable_slot.hair")
        public static let eyes = L10nKey(rawValue: "typed.wearable_slot.eyes")
        public static let shirt = L10nKey(rawValue: "typed.wearable_slot.shirt")
        public static let pants = L10nKey(rawValue: "typed.wearable_slot.pants")
        public static let shoes = L10nKey(rawValue: "typed.wearable_slot.shoes")
        public static let socks = L10nKey(rawValue: "typed.wearable_slot.socks")
        public static let jacket = L10nKey(rawValue: "typed.wearable_slot.jacket")
        public static let gloves = L10nKey(rawValue: "typed.wearable_slot.gloves")
        public static let undershirt = L10nKey(rawValue: "typed.wearable_slot.undershirt")
        public static let underpants = L10nKey(rawValue: "typed.wearable_slot.underpants")
        public static let skirt = L10nKey(rawValue: "typed.wearable_slot.skirt")
        public static let alpha = L10nKey(rawValue: "typed.wearable_slot.alpha")
        public static let tattoo = L10nKey(rawValue: "typed.wearable_slot.tattoo")
        public static let physics = L10nKey(rawValue: "typed.wearable_slot.physics")
        public static let universal = L10nKey(rawValue: "typed.wearable_slot.universal")
        public static let allKeys: [L10nKey] = [shape, skin, hair, eyes, shirt, pants, shoes, socks, jacket, gloves, undershirt, underpants, skirt, alpha, tattoo, physics, universal]
    }

    public enum ToolHub {
        public static let settings = L10nKey(rawValue: "typed.tool_hub.settings")
        public static let controlsAndCamera = L10nKey(rawValue: "typed.tool_hub.controls_and_camera")
        public static let diagnosticsAndTools = L10nKey(rawValue: "typed.tool_hub.diagnostics_and_tools")
        public static let logsAndAutomation = L10nKey(rawValue: "typed.tool_hub.logs_and_automation")
        public static let cameraTitle = L10nKey(rawValue: "typed.tool_hub.camera_title")
        public static let cameraSubtitle = L10nKey(rawValue: "typed.tool_hub.camera_subtitle")
        public static let directorTitle = L10nKey(rawValue: "typed.tool_hub.director_title")
        public static let directorSubtitle = L10nKey(rawValue: "typed.tool_hub.director_subtitle")
        public static let aoTitle = L10nKey(rawValue: "typed.tool_hub.ao_title")
        public static let aoSubtitle = L10nKey(rawValue: "typed.tool_hub.ao_subtitle")
        public static let chatLogsTitle = L10nKey(rawValue: "typed.tool_hub.chat_logs_title")
        public static let chatLogsSubtitle = L10nKey(rawValue: "typed.tool_hub.chat_logs_subtitle")
        public static let automationTitle = L10nKey(rawValue: "typed.tool_hub.automation_title")
        public static let automationSubtitle = L10nKey(rawValue: "typed.tool_hub.automation_subtitle")
        public static let mcpAgentTitle = L10nKey(rawValue: "typed.tool_hub.mcp_agent_title")
        public static let mcpAgentSubtitle = L10nKey(rawValue: "typed.tool_hub.mcp_agent_subtitle")
        public static let scriptDebugTitle = L10nKey(rawValue: "typed.tool_hub.script_debug_title")
        public static let scriptDebugSubtitle = L10nKey(rawValue: "typed.tool_hub.script_debug_subtitle")
        public static let scriptInfoTitle = L10nKey(rawValue: "typed.tool_hub.script_info_title")
        public static let scriptInfoSubtitle = L10nKey(rawValue: "typed.tool_hub.script_info_subtitle")
        public static let allKeys: [L10nKey] = [settings, controlsAndCamera, diagnosticsAndTools, logsAndAutomation, cameraTitle, cameraSubtitle, directorTitle, directorSubtitle, aoTitle, aoSubtitle, chatLogsTitle, chatLogsSubtitle, automationTitle, automationSubtitle, mcpAgentTitle, mcpAgentSubtitle, scriptDebugTitle, scriptDebugSubtitle, scriptInfoTitle, scriptInfoSubtitle]
    }

    public enum EnumLabel {
        public static let muteTabMuted = L10nKey(rawValue: "typed.enum_label.mute_tab_muted")
        public static let muteTabBlacklist = L10nKey(rawValue: "typed.enum_label.mute_tab_blacklist")
        public static let parcelAccessAllowed = L10nKey(rawValue: "typed.enum_label.parcel_access_allowed")
        public static let parcelAccessBanned = L10nKey(rawValue: "typed.enum_label.parcel_access_banned")
        public static let bugReportCrash = L10nKey(rawValue: "typed.enum_label.bug_report_crash")
        public static let bugReportError = L10nKey(rawValue: "typed.enum_label.bug_report_error")
        public static let bugReportManual = L10nKey(rawValue: "typed.enum_label.bug_report_manual")
        public static let outfitWearReplace = L10nKey(rawValue: "typed.enum_label.outfit_wear_replace")
        public static let outfitWearAdd = L10nKey(rawValue: "typed.enum_label.outfit_wear_add")
        public static let notifTabAll = L10nKey(rawValue: "typed.enum_label.notif_tab_all")
        public static let notifTabActionable = L10nKey(rawValue: "typed.enum_label.notif_tab_actionable")
        public static let notifTabLinks = L10nKey(rawValue: "typed.enum_label.notif_tab_links")
        public static let notifTabAlerts = L10nKey(rawValue: "typed.enum_label.notif_tab_alerts")
        public static let notifStatusUnread = L10nKey(rawValue: "typed.enum_label.notif_status_unread")
        public static let notifStatusRead = L10nKey(rawValue: "typed.enum_label.notif_status_read")
        public static let notifStatusResolved = L10nKey(rawValue: "typed.enum_label.notif_status_resolved")
        public static let notifStatusDismissed = L10nKey(rawValue: "typed.enum_label.notif_status_dismissed")
        public static let notifStatusExpired = L10nKey(rawValue: "typed.enum_label.notif_status_expired")
        public static let areaSearchAll = L10nKey(rawValue: "typed.enum_label.area_search_all")
        public static let areaSearchObjects = L10nKey(rawValue: "typed.enum_label.area_search_objects")
        public static let areaSearchAvatars = L10nKey(rawValue: "typed.enum_label.area_search_avatars")
        public static let areaSearchAnimesh = L10nKey(rawValue: "typed.enum_label.area_search_animesh")
        public static let directorStateIdle = L10nKey(rawValue: "typed.enum_label.director_state_idle")
        public static let directorStateDelay = L10nKey(rawValue: "typed.enum_label.director_state_delay")
        public static let directorStatePlaying = L10nKey(rawValue: "typed.enum_label.director_state_playing")
        public static let directorStateStopHold = L10nKey(rawValue: "typed.enum_label.director_state_stop_hold")
        public static let directorStateEndHold = L10nKey(rawValue: "typed.enum_label.director_state_end_hold")
        public static let directorLockAvatar = L10nKey(rawValue: "typed.enum_label.director_lock_avatar")
        public static let directorLockObject = L10nKey(rawValue: "typed.enum_label.director_lock_object")
        public static let directorJointHead = L10nKey(rawValue: "typed.enum_label.director_joint_head")
        public static let directorJointNeck = L10nKey(rawValue: "typed.enum_label.director_joint_neck")
        public static let directorJointChest = L10nKey(rawValue: "typed.enum_label.director_joint_chest")
        public static let directorJointPelvis = L10nKey(rawValue: "typed.enum_label.director_joint_pelvis")
        public static let directorJointHandLeft = L10nKey(rawValue: "typed.enum_label.director_joint_hand_left")
        public static let directorJointHandRight = L10nKey(rawValue: "typed.enum_label.director_joint_hand_right")
        public static let directorFormat16x9 = L10nKey(rawValue: "typed.enum_label.director_format_16_9")
        public static let directorFormat185x1 = L10nKey(rawValue: "typed.enum_label.director_format_185_1")
        public static let directorFormat2x1 = L10nKey(rawValue: "typed.enum_label.director_format_2_1")
        public static let directorFormat239x1 = L10nKey(rawValue: "typed.enum_label.director_format_239_1")
        public static let directorFormat4x3 = L10nKey(rawValue: "typed.enum_label.director_format_4_3")
        public static let directorFormat1x1 = L10nKey(rawValue: "typed.enum_label.director_format_1_1")
        public static let directorFormat9x16 = L10nKey(rawValue: "typed.enum_label.director_format_9_16")
        public static let allKeys: [L10nKey] = [muteTabMuted, muteTabBlacklist, parcelAccessAllowed, parcelAccessBanned, bugReportCrash, bugReportError, bugReportManual, outfitWearReplace, outfitWearAdd, notifTabAll, notifTabActionable, notifTabLinks, notifTabAlerts, notifStatusUnread, notifStatusRead, notifStatusResolved, notifStatusDismissed, notifStatusExpired, areaSearchAll, areaSearchObjects, areaSearchAvatars, areaSearchAnimesh, directorStateIdle, directorStateDelay, directorStatePlaying, directorStateStopHold, directorStateEndHold, directorLockAvatar, directorLockObject, directorJointHead, directorJointNeck, directorJointChest, directorJointPelvis, directorJointHandLeft, directorJointHandRight, directorFormat16x9, directorFormat185x1, directorFormat2x1, directorFormat239x1, directorFormat4x3, directorFormat1x1, directorFormat9x16]
    }

    public enum Status {
        public static let chatCommandRan = L10nKey(rawValue: "typed.status.chat_command_ran")
        public static let chatMacroRan = L10nKey(rawValue: "typed.status.chat_macro_ran")
        public static let chatNotConnected = L10nKey(rawValue: "typed.status.chat_not_connected")
        public static let parcelRequestedReturn = L10nKey(rawValue: "typed.status.parcel_requested_return")
        public static let parcelUpdatedList = L10nKey(rawValue: "typed.status.parcel_updated_list")
        public static let parcelRemovedEntry = L10nKey(rawValue: "typed.status.parcel_removed_entry")
        public static let uploadPrepareExportFailed = L10nKey(rawValue: "typed.status.upload_prepare_export_failed")
        public static let chatLogsCleared = L10nKey(rawValue: "typed.status.chat_logs_cleared")
        public static let chatLogsSavedCount = L10nKey(rawValue: "typed.status.chat_logs_saved_count")
        public static let chatLogsExportFailed = L10nKey(rawValue: "typed.status.chat_logs_export_failed")
        public static let areaSearchTouched = L10nKey(rawValue: "typed.status.area_search_touched")
        public static let eepRevertedSky = L10nKey(rawValue: "typed.status.eep_reverted_sky")
        public static let eepAppliedPreset = L10nKey(rawValue: "typed.status.eep_applied_preset")
        public static let eepApplyingParcel = L10nKey(rawValue: "typed.status.eep_applying_parcel")
        public static let eepApplyingRegion = L10nKey(rawValue: "typed.status.eep_applying_region")
        public static let eepAppliedParcel = L10nKey(rawValue: "typed.status.eep_applied_parcel")
        public static let eepAppliedRegion = L10nKey(rawValue: "typed.status.eep_applied_region")
        public static let snapshotEncodeFailed = L10nKey(rawValue: "typed.status.snapshot_encode_failed")
        public static let snapshotSavedDimensions = L10nKey(rawValue: "typed.status.snapshot_saved_dimensions")
        public static let snapshotSaveFailed = L10nKey(rawValue: "typed.status.snapshot_save_failed")
        public static let allKeys: [L10nKey] = [chatCommandRan, chatMacroRan, chatNotConnected, parcelRequestedReturn, parcelUpdatedList, parcelRemovedEntry, uploadPrepareExportFailed, chatLogsCleared, chatLogsSavedCount, chatLogsExportFailed, areaSearchTouched, eepRevertedSky, eepAppliedPreset, eepApplyingParcel, eepApplyingRegion, eepAppliedParcel, eepAppliedRegion, snapshotEncodeFailed, snapshotSavedDimensions, snapshotSaveFailed]
    }

    public enum Sheet {
        public static let lodSettings = L10nKey(rawValue: "typed.sheet.lod_settings")
        public static let graphicsAndQuality = L10nKey(rawValue: "typed.sheet.graphics_and_quality")
        public static let localAssetUploadStudio = L10nKey(rawValue: "typed.sheet.local_asset_upload_studio")
        public static let buildStudioTitle = L10nKey(rawValue: "typed.sheet.build_studio_title")
        public static let allKeys: [L10nKey] = [lodSettings, graphicsAndQuality, localAssetUploadStudio, buildStudioTitle]
    }

    public enum BuildStudio {
        public static let selectTexture = L10nKey(rawValue: "typed.build_studio.select_texture")
        public static let hideUuid = L10nKey(rawValue: "typed.build_studio.hide_uuid")
        public static let manualUuid = L10nKey(rawValue: "typed.build_studio.manual_uuid")
        public static let textureUuid = L10nKey(rawValue: "typed.build_studio.texture_uuid")
        public static let invalidUuid = L10nKey(rawValue: "typed.build_studio.invalid_uuid")
        public static let allKeys: [L10nKey] = [selectTexture, hideUuid, manualUuid, textureUuid, invalidUuid]
    }

    public static var allKeys: [L10nKey] { [WorldAction.allKeys, WorldActionCategory.allKeys, Controls.allKeys, RadarBand.allKeys, RadarCopy.allKeys, WearableSlot.allKeys, ToolHub.allKeys, EnumLabel.allKeys, Status.allKeys, Sheet.allKeys, BuildStudio.allKeys].flatMap { $0 } }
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

// MARK: - GridConsoleSeverityLabels (c897)

/// Android d936b623 GridConsoleSeverity copy
/// (dest_grid_console_severity_* x11): the console row
/// badge / VoiceOver severity word. Export format keeps
/// the raw enum name on Android; only the on-screen
/// label localizes, and so here. Per-field English
/// degradation on blank / raw-key / Android-key /
/// placeholder / control / U+FFFD values.
enum GridConsoleSeverity: Equatable, Sendable {
    case info
    case warn
    case error
}

struct GridConsoleSeverityLabels: Equatable {
    var info = "INFO"
    var warn = "WARN"
    var error = "ERROR"

    static let english = GridConsoleSeverityLabels()

    func label(
        for severity: GridConsoleSeverity
    ) -> String {
        switch severity {
        case .info: return info
        case .warn: return warn
        case .error: return error
        }
    }

    static func localized(
        in locale: Locale
    ) -> GridConsoleSeverityLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> GridConsoleSeverityLabels {
        func field(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            plain(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey) ?? fallback
        }
        let e = english
        return GridConsoleSeverityLabels(
            info: field(
                L10n.GridConsole.severityInfo,
                "dest_grid_console_severity_info",
                e.info
            ),
            warn: field(
                L10n.GridConsole.severityWarn,
                "dest_grid_console_severity_warn",
                e.warn
            ),
            error: field(
                L10n.GridConsole.severityError,
                "dest_grid_console_severity_error",
                e.error
            )
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ParcelFallbackLabels (c897)

/// Android d936b623 parcel fallbacks x11: blank parcel
/// name in Buy Land / estate tools reads the plain
/// fallback; blank name in Parcel Admin reads the
/// fallback with the parcel local id. Whitespace-only
/// counts as blank (Android ifBlank). The with-id
/// template must carry exactly one %1$lld; anything
/// else degrades to the English template.
struct ParcelFallbackLabels: Equatable {
    var fallback = "Parcel"
    var fallbackWithId = "Parcel #%1$lld"

    static let english = ParcelFallbackLabels()

    /// Buy Land / estate-tools title for a parcel name.
    func title(parcelName: String) -> String {
        let name = parcelName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return name.isEmpty ? fallback : parcelName
    }

    /// Parcel Admin display name for a parcel.
    func name(
        parcelName: String, localId: Int64
    ) -> String {
        let name = parcelName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard name.isEmpty else { return parcelName }
        return String(
            format: fallbackWithId, localId
        )
    }

    static func localized(
        in locale: Locale
    ) -> ParcelFallbackLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ParcelFallbackLabels {
        let e = english
        let fallback = plain(
            localized(L10n.Parcel.parcelFallback),
            rawKey: L10n.Parcel.parcelFallback.rawValue,
            androidKey: "settings_estate_tools_parcel_fallback"
        )
            ?? e.fallback
        let template = plain(
            localized(L10n.Parcel.parcelFallbackWithId),
            rawKey: L10n.Parcel.parcelFallbackWithId.rawValue,
            androidKey: "settings_parcel_admin_parcel"
                + "_fallback_with_id",
            allowPlaceholder: true
        )
        let withId = template.flatMap { value -> String? in
            let parts = value.components(
                separatedBy: "%1$lld"
            )
            guard parts.count == 2,
                  !parts[0].contains("%"),
                  !parts[1].contains("%"),
                  !value.contains("{")
            else { return nil }
            return value
        } ?? e.fallbackWithId
        return ParcelFallbackLabels(
            fallback: fallback, fallbackWithId: withId
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String,
        allowPlaceholder: Bool = false
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              allowPlaceholder
              || !trimmed.contains("%"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - TextureRefreshLabels (session 1739)

/// Android fd64e022 Texture Refresh copy x11: the
/// selection action, the no-textures / refreshed-count
/// status (plural), and the avatar-health title +
/// subtitle. TextureRefreshPolicy (s1737) collects the
/// texture set; this seam is the copy its selection-menu
/// and avatar-health call sites bind. Cache eviction /
/// refetch caller and those call sites are still owed,
/// disclosed; no caller claimed. Per-field English
/// degradation on blank / raw-key / Android-key /
/// placeholder / control / U+FFFD values; the refreshed
/// plural degrades to grouped-English one/other when
/// the catalog render is unusable.
struct TextureRefreshLabels: Equatable {
    var action = "Texture Refresh"
    var noTextures = "No textures to refresh"
    var avatarTitle = "Refresh Textures"
    var avatarSubtitle =
        "Reload your avatar and "
            + "worn attachment textures"

    static let english = TextureRefreshLabels()

    /// Status line after a refresh attempt: zero (or
    /// negative, clamped) reads the no-textures copy,
    /// otherwise the localized plural for `count`.
    /// Pass the same locale the labels resolved in.
    func status(count: Int, locale: Locale) -> String {
        guard count > 0 else { return noTextures }
        let rendered = AppLocalization.plural(
            L10n.World.actionStatusTexturesRefreshed
                .rawValue,
            count: count, locale: locale
        )
        let trimmed = rendered.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != L10n.World
                  .actionStatusTexturesRefreshed.rawValue,
              trimmed
              != "world_action_status_textures_refreshed",
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else {
            return count == 1
                ? "Refreshed 1 texture"
                : "Refreshed \(count) textures"
        }
        return trimmed
    }

    static func localized(
        in locale: Locale
    ) -> TextureRefreshLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> TextureRefreshLabels {
        func field(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            plain(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey) ?? fallback
        }
        let e = english
        return TextureRefreshLabels(
            action: field(
                L10n.World.actionTextureRefresh,
                "world_action_texture_refresh",
                e.action
            ),
            noTextures: field(
                L10n.World.actionStatusNoTexturesToRefresh,
                "world_action_status_no_textures_to_refresh",
                e.noTextures
            ),
            avatarTitle: field(
                L10n.Shell.AvatarHealth.refreshTextures,
                "world_avatar_health_refresh_textures_title",
                e.avatarTitle
            ),
            avatarSubtitle: field(
                L10n.Shell.AvatarHealth
                    .refreshTexturesSubtitle,
                "world_avatar_health_refresh_textures"
                    + "_subtitle",
                e.avatarSubtitle
            )
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - DirectDeliveryErrorLabels (c900)

// Mirror cycle 900 (iOS): typed DirectDelivery errors,
// Android 8a6b2179. Android replaced raw exception prose
// in the Marketplace banner with a typed error
// (unsupported grid / missing capability / HTTP failure
// with optional trimmed 200-char server detail / invalid
// response / load failed) plus a localized fallback
// listing title. iOS MarketplaceSlmError still carries
// hardcoded English descriptions and networkError(String)
// raw prose; this seam is the localized presentation
// layer for the sheet banner (single-window sheet,
// VoiceOver reads the banner text); s1743 wired
// MarketplaceSlmError.bannerMessage() onto it at
// every marketplaceSyncError assignment. Per-field
// English degradation:
// plain fields refuse placeholders, templates must carry
// exactly their specifiers.
enum DirectDeliveryFailure: Equatable {
    case unsupportedGrid
    case missingCapability
    case httpFailure(statusCode: Int, serverDetail: String?)
    case invalidResponse
    case loadFailed
}

struct DirectDeliveryErrorLabels: Equatable {
    var unsupportedGrid: String
    var missingCapability: String
    var http: String
    var httpDetail: String
    var invalidResponse: String
    var loadFailed: String
    var fallbackListingTitle: String

    static let maxErrorSnippetChars = 200

    static let english = DirectDeliveryErrorLabels(
        unsupportedGrid: "Direct Delivery Marketplace is not supported on this grid.",
        missingCapability: "Direct Delivery is not available on this region.",
        http: "Marketplace request failed (HTTP %1$lld).",
        httpDetail: "Marketplace request failed (HTTP %1$lld): %2$@",
        invalidResponse: "Received an invalid response from Marketplace.",
        loadFailed: "Failed to load Marketplace listings.",
        fallbackListingTitle: "Listing #%1$lld"
    )

    func message(for failure: DirectDeliveryFailure) -> String {
        switch failure {
        case .unsupportedGrid:
            return unsupportedGrid
        case .missingCapability:
            return missingCapability
        case .httpFailure(let statusCode, let serverDetail):
            let detail = serverDetail?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let detail, !detail.isEmpty {
                let snippet = String(
                    detail.prefix(Self.maxErrorSnippetChars)
                )
                return httpDetail
                    .replacingOccurrences(
                        of: "%1$lld", with: String(statusCode)
                    )
                    .replacingOccurrences(
                        of: "%2$@", with: snippet
                    )
            }
            return http.replacingOccurrences(
                of: "%1$lld", with: String(statusCode)
            )
        case .invalidResponse:
            return invalidResponse
        case .loadFailed:
            return loadFailed
        }
    }

    func fallbackTitle(listingId: Int) -> String {
        fallbackListingTitle.replacingOccurrences(
            of: "%1$lld", with: String(listingId)
        )
    }

    static func localized(
        in locale: Locale
    ) -> DirectDeliveryErrorLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> DirectDeliveryErrorLabels {
        func plain(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            clean(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey, specifiers: [])
                ?? fallback
        }
        func template(
            _ key: L10nKey, _ androidKey: String,
            _ specifiers: [String], _ fallback: String
        ) -> String {
            clean(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey,
                  specifiers: specifiers) ?? fallback
        }
        let e = english
        return DirectDeliveryErrorLabels(
            unsupportedGrid: plain(
                L10n.Shell.MarketplaceListings.errorUnsupportedGrid,
                "inventory_marketplace_error_unsupported_grid",
                e.unsupportedGrid
            ),
            missingCapability: plain(
                L10n.Shell.MarketplaceListings.errorMissingCapability,
                "inventory_marketplace_error_missing_capability",
                e.missingCapability
            ),
            http: template(
                L10n.Shell.MarketplaceListings.errorHttp,
                "inventory_marketplace_error_http",
                ["%1$lld"], e.http
            ),
            httpDetail: template(
                L10n.Shell.MarketplaceListings.errorHttpDetail,
                "inventory_marketplace_error_http_detail",
                ["%1$lld", "%2$@"], e.httpDetail
            ),
            invalidResponse: plain(
                L10n.Shell.MarketplaceListings.errorInvalidResponse,
                "inventory_marketplace_error_invalid_response",
                e.invalidResponse
            ),
            loadFailed: plain(
                L10n.Shell.MarketplaceListings.errorLoadFailed,
                "inventory_marketplace_error_load_failed",
                e.loadFailed
            ),
            fallbackListingTitle: template(
                L10n.Shell.MarketplaceListings.fallbackListingTitle,
                "inventory_marketplace_fallback_listing_title",
                ["%1$lld"], e.fallbackListingTitle
            )
        )
    }

    private static func clean(
        _ value: String, rawKey: String,
        androidKey: String, specifiers: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        var rest = trimmed
        for specifier in specifiers {
            let parts = rest.components(separatedBy: specifier)
            guard parts.count == 2 else { return nil }
            rest = parts.joined()
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

// Session 1762 (iOS): typed terrain RAW xfer failures.
// Android ddbbe67c split core failures into typed
// objects with localized mappers (terrain Xfer half
// here; studio-plan half still owed). iOS had no
// TerrainRawXfer surface at all (code search 0), so
// this lands the typed failure vocabulary verbatim
// from core TerrainRawXferFailure plus the localized
// labels seam over the 13 settings_estate_admin_
// terrain_* catalog keys (x11, Android-localized).
// Caller wiring (estate terrain tab RAW download /
// upload over Xfer) is still owed -- no packet path
// is invented here. Per-field English degradation:
// plain fields refuse placeholders, templates must
// carry exactly their specifiers.
enum TerrainRawXferFailure: Equatable {
    case downloadInitiateTimeout
    case downloadPacketTimeout
    case uploadTimeout
    case invalidFileSize(actualBytes: Int, expectedBytes: Int)
    case truncatedHeaderPacket
    case downloadSizeExceeded(declaredBytes: Int?, maxBytes: Int)
    case simulatorAbortedDownload(abortCode: Int)
    case simulatorAbortedUpload(abortCode: Int)
    case sessionDisconnected
    case uploadPacketStalled(packetNumber: Int)
}

struct TerrainRawXferErrorLabels: Equatable {
    var errorReadSelectedFile: String
    var errorWriteSelectedFile: String
    var downloadInitTimeout: String
    var downloadPacketTimeout: String
    var downloadSizeExceeded: String
    var downloadSizeExceededBytes: String
    var invalidFileSize: String
    var sessionDisconnected: String
    var simulatorAbortedDownload: String
    var simulatorAbortedUpload: String
    var truncatedHeaderPacket: String
    var uploadPacketStalled: String
    var uploadTimeout: String

    static let english = TerrainRawXferErrorLabels(
        errorReadSelectedFile: "Unable to read the selected file.",
        errorWriteSelectedFile: "Unable to write to the selected file.",
        downloadInitTimeout: "Timed out waiting for the simulator to start "
            + "the RAW terrain download.",
        downloadPacketTimeout: "Timed out receiving RAW terrain transfer "
            + "packets from the simulator.",
        downloadSizeExceeded: "RAW terrain download exceeded the maximum "
            + "allowed size.",
        downloadSizeExceededBytes: "RAW terrain download exceeded the maximum "
            + "allowed size (%1$lld bytes).",
        invalidFileSize: "RAW terrain file must be exactly %1$lld "
            + "bytes (got %2$lld bytes).",
        sessionDisconnected: "Session disconnected during the RAW terrain "
            + "transfer.",
        simulatorAbortedDownload: "Simulator aborted the RAW terrain download "
            + "(code %1$lld).",
        simulatorAbortedUpload: "Simulator aborted the RAW terrain upload "
            + "(code %1$lld).",
        truncatedHeaderPacket: "RAW terrain transfer header packet was "
            + "truncated.",
        uploadPacketStalled: "RAW terrain upload stalled waiting for "
            + "confirmation of packet %1$lld.",
        uploadTimeout: "Timed out uploading the RAW terrain file "
            + "to the simulator."
    )

    func message(for failure: TerrainRawXferFailure) -> String {
        switch failure {
        case .downloadInitiateTimeout:
            return downloadInitTimeout
        case .downloadPacketTimeout:
            return downloadPacketTimeout
        case .uploadTimeout:
            return uploadTimeout
        case .invalidFileSize(let actualBytes, let expectedBytes):
            // Android mapper passes (expected, actual):
            // %1 is the required size, %2 what arrived.
            return invalidFileSize
                .replacingOccurrences(
                    of: "%1$lld", with: String(expectedBytes)
                )
                .replacingOccurrences(
                    of: "%2$lld", with: String(actualBytes)
                )
        case .truncatedHeaderPacket:
            return truncatedHeaderPacket
        case .downloadSizeExceeded(let declaredBytes, _):
            // Android parity: byte count shown only when
            // the simulator declared one; maxBytes is
            // carried for callers, not rendered.
            if let declaredBytes {
                return downloadSizeExceededBytes
                    .replacingOccurrences(
                        of: "%1$lld",
                        with: String(declaredBytes)
                    )
            }
            return downloadSizeExceeded
        case .simulatorAbortedDownload(let abortCode):
            return simulatorAbortedDownload
                .replacingOccurrences(
                    of: "%1$lld", with: String(abortCode)
                )
        case .simulatorAbortedUpload(let abortCode):
            return simulatorAbortedUpload
                .replacingOccurrences(
                    of: "%1$lld", with: String(abortCode)
                )
        case .sessionDisconnected:
            return sessionDisconnected
        case .uploadPacketStalled(let packetNumber):
            return uploadPacketStalled
                .replacingOccurrences(
                    of: "%1$lld", with: String(packetNumber)
                )
        }
    }

    static func localized(
        in locale: Locale
    ) -> TerrainRawXferErrorLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> TerrainRawXferErrorLabels {
        func plain(
            _ key: L10nKey, _ fallback: String
        ) -> String {
            clean(localized(key), rawKey: key.rawValue,
                  specifiers: []) ?? fallback
        }
        func template(
            _ key: L10nKey, _ specifiers: [String],
            _ fallback: String
        ) -> String {
            clean(localized(key), rawKey: key.rawValue,
                  specifiers: specifiers) ?? fallback
        }
        let e = english
        return TerrainRawXferErrorLabels(
            errorReadSelectedFile: plain(
                L10n.Settings.estateTerrainErrorReadSelectedFile,
                e.errorReadSelectedFile
            ),
            errorWriteSelectedFile: plain(
                L10n.Settings.estateTerrainErrorWriteSelectedFile,
                e.errorWriteSelectedFile
            ),
            downloadInitTimeout: plain(
                L10n.Settings.estateTerrainXferDownloadInitTimeout,
                e.downloadInitTimeout
            ),
            downloadPacketTimeout: plain(
                L10n.Settings.estateTerrainXferDownloadPacketTimeout,
                e.downloadPacketTimeout
            ),
            downloadSizeExceeded: plain(
                L10n.Settings.estateTerrainXferDownloadSizeExceeded,
                e.downloadSizeExceeded
            ),
            downloadSizeExceededBytes: template(
                L10n.Settings.estateTerrainXferDownloadSizeExceededBytes,
                ["%1$lld"], e.downloadSizeExceededBytes
            ),
            invalidFileSize: template(
                L10n.Settings.estateTerrainXferInvalidFileSize,
                ["%1$lld", "%2$lld"], e.invalidFileSize
            ),
            sessionDisconnected: plain(
                L10n.Settings.estateTerrainXferSessionDisconnected,
                e.sessionDisconnected
            ),
            simulatorAbortedDownload: template(
                L10n.Settings.estateTerrainXferSimulatorAbortedDownload,
                ["%1$lld"], e.simulatorAbortedDownload
            ),
            simulatorAbortedUpload: template(
                L10n.Settings.estateTerrainXferSimulatorAbortedUpload,
                ["%1$lld"], e.simulatorAbortedUpload
            ),
            truncatedHeaderPacket: plain(
                L10n.Settings.estateTerrainXferTruncatedHeaderPacket,
                e.truncatedHeaderPacket
            ),
            uploadPacketStalled: template(
                L10n.Settings.estateTerrainXferUploadPacketStalled,
                ["%1$lld"], e.uploadPacketStalled
            ),
            uploadTimeout: plain(
                L10n.Settings.estateTerrainXferUploadTimeout,
                e.uploadTimeout
            )
        )
    }

    private static func clean(
        _ value: String, rawKey: String,
        specifiers: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        var rest = trimmed
        for specifier in specifiers {
            let parts = rest.components(separatedBy: specifier)
            guard parts.count == 2 else { return nil }
            rest = parts.joined()
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

// Mirror cycle 916 (iOS): studio-plan typed failures.
// Studio-plan half of Android ddbbe67c (s1762 landed
// the terrain half). Vocabulary + mapper arguments
// verbatim from Android LocalizedCoreMessages.kt
// @89544f1b; templates verbatim from strings_world.xml
// x11 (%1$d -> %1$lld, %1$s -> %1$@). Plural quantity
// args match Android: root-index primCount, after-
// prims totalPrims, before-linking rezzedCount.
// Count-aware plural selection lives in the
// message(for:locale:) overloads (s1763); resolve()
// one/other fields are the fallback and guard the
// template per-field to English.
// Caller wiring (Rez Studio Plan wizard outcomes) is
// still owed -- no rez packet path invented here.
enum StudioPlanParseFailure: Equatable, Error {
    case emptyFile
    case invalidJson
    case unsupportedSchemaVersion(
        version: Int, expectedVersion: Int
    )
    case rootIndexOutOfRange(rootIndex: Int, primCount: Int)
    case invalidLocalTextureId
}

enum StudioPlanRezInterruption: Equatable {
    case disconnectedBeforeTextureUpload(
        textureIndex: Int, totalTextures: Int
    )
    case disconnectedAfterRezzingPrims(
        rezzedCount: Int, totalPrims: Int
    )
    case disconnectedAwaitingObjectUpdate(primName: String)
    case disconnectedAfterRezzingPrim(primName: String)
    case disconnectedBeforeLinking(rezzedCount: Int)
    case connectionLost
}

enum StudioPlanRezFailure: Equatable {
    /// Session 1844 (Android 47573f03): bundled-asset
    /// upload requested but referenced payloads cannot
    /// resolve; rez fails before any upload fee or prim
    /// instead of rezzing sanitized faces. iOS plans
    /// carry local textures only (no material ids), so
    /// only texture ids are listed. Upload opt-out
    /// still rezzes sanitized.
    case missingBundledAssetPayload(
        missingTextureIds: [UUID]
    )
    case rezBlockedBySession(primName: String)
    case objectUpdateTimedOut(primName: String)
    case unexpectedError
}

struct StudioPlanFailureLabels: Equatable {
    var parseEmptyFile: String
    var parseInvalidJson: String
    var parseUnsupportedVersion: String
    var parseRootIndexOutOfRangeOne: String
    var parseRootIndexOutOfRangeOther: String
    var parseInvalidLocalTextureId: String
    var interruptedBeforeTextureUpload: String
    var interruptedAfterPrimsOne: String
    var interruptedAfterPrimsOther: String
    var interruptedAwaitingObjectUpdate: String
    var interruptedAfterPrim: String
    var interruptedBeforeLinkingOne: String
    var interruptedBeforeLinkingOther: String
    var interruptedConnectionLost: String
    var failedMissingAssetPayload: String
    var failedBlockedBySession: String
    var failedObjectUpdateTimeout: String
    var failedUnexpected: String

    static let english = StudioPlanFailureLabels(
        parseEmptyFile: "Studio plan file is empty.",
        parseInvalidJson: "Invalid .pfs studio plan JSON.",
        parseUnsupportedVersion: "Unsupported .pfs schema version %1$lld "
            + "(expected %2$lld).",
        parseRootIndexOutOfRangeOne: "Root prim index %1$lld is out of range "
            + "for %2$lld prim.",
        parseRootIndexOutOfRangeOther: "Root prim index %1$lld is out of range "
            + "for %2$lld prims.",
        parseInvalidLocalTextureId: "A local texture entry is missing a valid "
            + "localTextureId UUID.",
        interruptedBeforeTextureUpload: "Disconnected before texture upload "
            + "%1$lld of %2$lld.",
        interruptedAfterPrimsOne: "Disconnected after rezzing %1$lld "
            + "of %2$lld prim.",
        interruptedAfterPrimsOther: "Disconnected after rezzing %1$lld "
            + "of %2$lld prims.",
        interruptedAwaitingObjectUpdate: "Disconnected while waiting for simulator "
            + "ObjectUpdate for \"%1$@\".",
        interruptedAfterPrim: "Disconnected after rezzing prim \"%1$@\".",
        interruptedBeforeLinkingOne: "Disconnected before linking %1$lld "
            + "rezzed prim.",
        interruptedBeforeLinkingOther: "Disconnected before linking %1$lld "
            + "rezzed prims.",
        interruptedConnectionLost: "Connection lost during rez.",
        failedMissingAssetPayload: "Rez stopped before any upload or prim: "
            + "%1$lld referenced bundled asset payloads are missing. "
            + "Re-export the plan with its assets, or turn off "
            + "bundled-asset upload.",
        failedBlockedBySession: "Rezzing prim \"%1$@\" was blocked by "
            + "the viewer session.",
        failedObjectUpdateTimeout: "Timed out waiting for simulator "
            + "ObjectUpdate for \"%1$@\".",
        failedUnexpected: "Failed to rez the studio plan."
    )

    private func fill(
        _ template: String, _ values: [String]
    ) -> String {
        var out = template
        for (index, value) in values.enumerated() {
            out = out.replacingOccurrences(
                of: "%\(index + 1)$lld", with: value
            )
            out = out.replacingOccurrences(
                of: "%\(index + 1)$@", with: value
            )
        }
        return out
    }

    func message(for failure: StudioPlanParseFailure) -> String {
        switch failure {
        case .emptyFile:
            return parseEmptyFile
        case .invalidJson:
            return parseInvalidJson
        case .unsupportedSchemaVersion(
            let version, let expectedVersion
        ):
            return fill(parseUnsupportedVersion,
                        [String(version),
                         String(expectedVersion)])
        case .rootIndexOutOfRange(
            let rootIndex, let primCount
        ):
            return fill(
                primCount == 1
                    ? parseRootIndexOutOfRangeOne
                    : parseRootIndexOutOfRangeOther,
                [String(rootIndex), String(primCount)]
            )
        case .invalidLocalTextureId:
            return parseInvalidLocalTextureId
        }
    }

    func message(
        for interruption: StudioPlanRezInterruption
    ) -> String {
        switch interruption {
        case .disconnectedBeforeTextureUpload(
            let textureIndex, let totalTextures
        ):
            return fill(interruptedBeforeTextureUpload,
                        [String(textureIndex),
                         String(totalTextures)])
        case .disconnectedAfterRezzingPrims(
            let rezzedCount, let totalPrims
        ):
            return fill(
                totalPrims == 1
                    ? interruptedAfterPrimsOne
                    : interruptedAfterPrimsOther,
                [String(rezzedCount), String(totalPrims)]
            )
        case .disconnectedAwaitingObjectUpdate(let primName):
            return fill(interruptedAwaitingObjectUpdate,
                        [primName])
        case .disconnectedAfterRezzingPrim(let primName):
            return fill(interruptedAfterPrim, [primName])
        case .disconnectedBeforeLinking(let rezzedCount):
            return fill(
                rezzedCount == 1
                    ? interruptedBeforeLinkingOne
                    : interruptedBeforeLinkingOther,
                [String(rezzedCount)]
            )
        case .connectionLost:
            return interruptedConnectionLost
        }
    }

    func message(for failure: StudioPlanRezFailure) -> String {
        switch failure {
        case .missingBundledAssetPayload(let missingIds):
            return fill(
                failedMissingAssetPayload,
                [String(missingIds.count)]
            )
        case .rezBlockedBySession(let primName):
            return fill(failedBlockedBySession, [primName])
        case .objectUpdateTimedOut(let primName):
            return fill(failedObjectUpdateTimeout, [primName])
        case .unexpectedError:
            return failedUnexpected
        }
    }

    /// Locale-aware rendering: the three plural cases
    /// select their CLDR category from the quantity
    /// argument (primCount / totalPrims / rezzedCount,
    /// matching Android) instead of the one/other fields
    /// above, which resolve() can only fill from a single
    /// localized() read. Pass the same locale the labels
    /// resolved in. Any catalog miss or malformed render
    /// falls back to the one/other message(for:).
    func message(
        for failure: StudioPlanParseFailure,
        locale: Locale
    ) -> String {
        switch failure {
        case .rootIndexOutOfRange(
            let rootIndex, let primCount
        ):
            return pluralMessage(
                key: L10n.World
                    .buildRezStudioPlanParseRootIndexOutOfRange,
                quantity: primCount,
                leading: rootIndex,
                locale: locale,
                fallback: message(for: failure)
            )
        default:
            return message(for: failure)
        }
    }

    func message(
        for interruption: StudioPlanRezInterruption,
        locale: Locale
    ) -> String {
        switch interruption {
        case .disconnectedAfterRezzingPrims(
            let rezzedCount, let totalPrims
        ):
            return pluralMessage(
                key: L10n.World
                    .buildRezStudioPlanInterruptedAfterPrims,
                quantity: totalPrims,
                leading: rezzedCount,
                locale: locale,
                fallback: message(for: interruption)
            )
        case .disconnectedBeforeLinking(let rezzedCount):
            return pluralMessage(
                key: L10n.World
                    .buildRezStudioPlanInterruptedBeforeLinking,
                quantity: rezzedCount,
                leading: nil,
                locale: locale,
                fallback: message(for: interruption)
            )
        default:
            return message(for: interruption)
        }
    }

    private func pluralMessage(
        key: L10nKey, quantity: Int, leading: Int?,
        locale: Locale, fallback: String
    ) -> String {
        // Template order is leading %1$lld, quantity
        // %2$lld (before-linking: quantity %1$lld alone),
        // so the quantity selects the category from
        // position 2, never by swapping the numbers.
        let rendered = AppLocalization.plural(
            key.rawValue, count: quantity, locale: locale,
            additionalArguments: leading.map {
                [Int64($0)]
            } ?? [],
            countPosition: leading == nil ? 1 : 2
        )
        let trimmed = rendered.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return fallback }
        return trimmed
    }

    static func localized(
        in locale: Locale
    ) -> StudioPlanFailureLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> StudioPlanFailureLabels {
        func plain(
            _ key: L10nKey, _ fallback: String
        ) -> String {
            clean(localized(key), rawKey: key.rawValue,
                  specifiers: []) ?? fallback
        }
        func template(
            _ key: L10nKey, _ specifiers: [String],
            _ fallback: String
        ) -> String {
            clean(localized(key), rawKey: key.rawValue,
                  specifiers: specifiers) ?? fallback
        }
        let e = english
        return StudioPlanFailureLabels(
            parseEmptyFile: plain(
                L10n.World.buildRezStudioPlanParseEmptyFile,
                e.parseEmptyFile
            ),
            parseInvalidJson: plain(
                L10n.World.buildRezStudioPlanParseInvalidJson,
                e.parseInvalidJson
            ),
            parseUnsupportedVersion: template(
                L10n.World.buildRezStudioPlanParseUnsupportedVersion,
                ["%1$lld", "%2$lld"],
                e.parseUnsupportedVersion
            ),
            parseRootIndexOutOfRangeOne: template(
                L10n.World.buildRezStudioPlanParseRootIndexOutOfRange,
                ["%1$lld", "%2$lld"],
                e.parseRootIndexOutOfRangeOne
            ),
            parseRootIndexOutOfRangeOther: template(
                L10n.World.buildRezStudioPlanParseRootIndexOutOfRange,
                ["%1$lld", "%2$lld"],
                e.parseRootIndexOutOfRangeOther
            ),
            parseInvalidLocalTextureId: plain(
                L10n.World.buildRezStudioPlanParseInvalidLocalTextureId,
                e.parseInvalidLocalTextureId
            ),
            interruptedBeforeTextureUpload: template(
                L10n.World.buildRezStudioPlanInterruptedBeforeTextureUpload,
                ["%1$lld", "%2$lld"],
                e.interruptedBeforeTextureUpload
            ),
            interruptedAfterPrimsOne: template(
                L10n.World.buildRezStudioPlanInterruptedAfterPrims,
                ["%1$lld", "%2$lld"],
                e.interruptedAfterPrimsOne
            ),
            interruptedAfterPrimsOther: template(
                L10n.World.buildRezStudioPlanInterruptedAfterPrims,
                ["%1$lld", "%2$lld"],
                e.interruptedAfterPrimsOther
            ),
            interruptedAwaitingObjectUpdate: template(
                L10n.World.buildRezStudioPlanInterruptedAwaitingObjectUpdate,
                ["%1$@"], e.interruptedAwaitingObjectUpdate
            ),
            interruptedAfterPrim: template(
                L10n.World.buildRezStudioPlanInterruptedAfterPrim,
                ["%1$@"], e.interruptedAfterPrim
            ),
            interruptedBeforeLinkingOne: template(
                L10n.World.buildRezStudioPlanInterruptedBeforeLinking,
                ["%1$lld"], e.interruptedBeforeLinkingOne
            ),
            interruptedBeforeLinkingOther: template(
                L10n.World.buildRezStudioPlanInterruptedBeforeLinking,
                ["%1$lld"], e.interruptedBeforeLinkingOther
            ),
            interruptedConnectionLost: plain(
                L10n.World.buildRezStudioPlanInterruptedConnectionLost,
                e.interruptedConnectionLost
            ),
            failedMissingAssetPayload: template(
                L10n.World
                    .buildRezStudioPlanFailedMissingAssetPayload,
                ["%1$lld"], e.failedMissingAssetPayload
            ),
            failedBlockedBySession: template(
                L10n.World.buildRezStudioPlanFailedBlockedBySession,
                ["%1$@"], e.failedBlockedBySession
            ),
            failedObjectUpdateTimeout: template(
                L10n.World.buildRezStudioPlanFailedObjectUpdateTimeout,
                ["%1$@"], e.failedObjectUpdateTimeout
            ),
            failedUnexpected: plain(
                L10n.World.buildRezStudioPlanFailedUnexpected,
                e.failedUnexpected
            )
        )
    }

    private static func clean(
        _ value: String, rawKey: String,
        specifiers: [String]
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              !trimmed.contains("{"),
              !trimmed.contains("\u{FFFD}"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        var rest = trimmed
        for specifier in specifiers {
            let parts = rest.components(separatedBy: specifier)
            guard parts.count == 2 else { return nil }
            rest = parts.joined()
        }
        guard !rest.contains("%") else { return nil }
        return trimmed
    }
}

// MARK: - Studio plan preflight (mirror cycle 922)

/// Why a `.pfs` studio plan cannot be rezzed on the current
/// parcel right now — Android `StudioPlanPreflightBlocker`
/// (StudioPlanRezzer.kt:523-530 @04e4f759), case for case.
/// Blockers accumulate in Android's order; the sheet renders
/// them top-down, so order is part of the contract.
enum StudioPlanPreflightBlocker: Equatable {
    case notConnected
    case rlvaRezRestricted
    case emptyPlan
    case parcelUnavailable
    case parcelCreateDenied
    case insufficientPrimCapacity(required: Int, available: Int)
}

/// The parcel as preflight sees it: a value snapshot the
/// wizard sheet can build on the main actor from whatever
/// parcel state it already holds. No wire type is invented;
/// `parcelFlags` is the raw SL bitmask, `maxPrims` /
/// `totalPrims` are nil when the grid has not reported them.
struct StudioPlanPreflightParcel: Equatable {
    let localId: Int
    let name: String
    let ownerId: UUID?
    let groupId: UUID?
    let isGroupOwned: Bool
    let parcelFlags: Int64
    let maxPrims: Int?
    let totalPrims: Int?
}

/// One group the agent belongs to, with its raw powers
/// bitmask (`AgentGroupDataUpdate` powers, as Android's
/// `GroupInfo.powers`).
struct StudioPlanPreflightGroup: Equatable {
    let id: UUID
    let powers: Int64
}

/// Android `StudioPlanPreflightResult` (:533-541):
/// `canRez` is exactly "no blockers", never a separate
/// judgement the sheet could disagree with.
struct StudioPlanPreflightResult: Equatable {
    let parcelName: String?
    let canCreateObjects: Bool
    let remainingPrims: Int?
    let requiredPrims: Int
    let blockers: [StudioPlanPreflightBlocker]

    var canRez: Bool { blockers.isEmpty }
}

/// Pure preflight gate for the Rez Studio Plan wizard,
/// translated from Android `evaluateStudioPlanPreflight` +
/// `canCreateObjectsOnParcel` (:549-641 @04e4f759). The
/// wizard surface, `.pfs` file picker, and rez coordinator
/// do not exist on iOS yet and are not invented here; this
/// is the gating seam they will call, in iOS parameters
/// (value snapshots in, typed blockers out, no session or
/// view dependency).
enum StudioPlanPreflightPolicy {
    /// `ParcelFlags.CREATE_OBJECTS` (Models.kt:3376).
    static let createObjectsFlag: Int64 = 0x0000_0080
    /// `ParcelFlags.CREATE_GROUP_OBJECTS` (Models.kt:3387).
    static let createGroupObjectsFlag: Int64 = 0x0400_0000
    /// `ParcelGroupPowers.LAND_ALLOW_CREATE` (Models.kt:3075).
    static let landAllowCreatePower: Int64 = 1 << 25

    private static let nullUuid = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    static func evaluate(
        isConnected: Bool,
        parcel: StudioPlanPreflightParcel?,
        selfId: UUID?,
        activeGroupId: UUID?,
        groups: [StudioPlanPreflightGroup],
        rlvaAllowsRez: Bool,
        requiredPrims: Int,
        isGodlike: Bool = false
    ) -> StudioPlanPreflightResult {
        var blockers: [StudioPlanPreflightBlocker] = []
        if !isConnected {
            blockers.append(.notConnected)
        }
        if !rlvaAllowsRez {
            blockers.append(.rlvaRezRestricted)
        }
        if requiredPrims <= 0 {
            blockers.append(.emptyPlan)
        }
        guard let parcel, parcel.localId >= 0 else {
            // Android returns early here: no create/capacity
            // verdict is fabricated for an unknown parcel.
            blockers.append(.parcelUnavailable)
            return StudioPlanPreflightResult(
                parcelName: nil,
                canCreateObjects: false,
                remainingPrims: nil,
                requiredPrims: requiredPrims,
                blockers: blockers
            )
        }
        let canCreate = canCreateObjects(
            parcel: parcel, selfId: selfId,
            activeGroupId: activeGroupId, groups: groups,
            isGodlike: isGodlike
        )
        if !canCreate {
            blockers.append(.parcelCreateDenied)
        }
        let remainingPrims: Int?
        if let maxPrims = parcel.maxPrims,
           let totalPrims = parcel.totalPrims {
            remainingPrims = max(maxPrims - totalPrims, 0)
        } else {
            remainingPrims = nil
        }
        if let remainingPrims, requiredPrims > remainingPrims {
            blockers.append(.insufficientPrimCapacity(
                required: requiredPrims,
                available: remainingPrims
            ))
        }
        let trimmedName = parcel.name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return StudioPlanPreflightResult(
            // Android `takeIf { isNotBlank }`: a blank name
            // is nil, a padded name is kept verbatim.
            parcelName: trimmedName.isEmpty ? nil : parcel.name,
            canCreateObjects: canCreate,
            remainingPrims: remainingPrims,
            requiredPrims: requiredPrims,
            blockers: blockers
        )
    }

    static func canCreateObjects(
        parcel: StudioPlanPreflightParcel,
        selfId: UUID?,
        activeGroupId: UUID?,
        groups: [StudioPlanPreflightGroup],
        isGodlike: Bool
    ) -> Bool {
        if isGodlike { return true }
        let validSelf = selfId != nil && selfId != nullUuid
        if validSelf, !parcel.isGroupOwned,
           parcel.ownerId == selfId {
            return true
        }
        if parcel.parcelFlags & createObjectsFlag != 0 {
            return true
        }
        if parcel.parcelFlags & createGroupObjectsFlag != 0 {
            let parcelGroup = parcel.groupId
                ?? (parcel.isGroupOwned ? parcel.ownerId : nil)
            if let parcelGroup, parcelGroup != nullUuid,
               parcelGroup == activeGroupId
               || groups.contains(where: { $0.id == parcelGroup }) {
                return true
            }
        }
        if parcel.isGroupOwned, let ownerId = parcel.ownerId,
           let owningGroup = groups.first(
               where: { $0.id == ownerId }
           ),
           owningGroup.powers & landAllowCreatePower != 0 {
            return true
        }
        return false
    }
}

// MARK: - Studio plan envelope (session 1771)

// Typed `.pfs` parse failures are the single
// `StudioPlanParseFailure` above with the c916 failure
// labels (Android StudioPlanRezzer.kt:114-120); the
// envelope/prim codecs return it directly so the wizard
// renders labels, never raw parser prose. (s1773 removed
// a duplicate definition that broke compilation.)

/// Embedded local texture payload inside a `.pfs` plan —
/// Android `StudioPlanLocalTexture` (kt:47-63).
struct StudioPlanLocalTexture: Equatable {
    let localTextureId: UUID
    let name: String
    let imageBytes: Data
}

/// The validated envelope of a `.pfs` studio plan: name,
/// prim count, root index, and embedded local textures.
/// This is NOT a full plan decode — prim bodies
/// (params/textures/light/flexible) are not parsed here
/// and remain owed before any rez; the envelope is what
/// the wizard needs to name the plan, feed
/// `StudioPlanPreflightPolicy` its required prim count,
/// and quote local-texture uploads. A plan whose prim
/// entries are malformed passes the envelope and must
/// still fail at prim decode, never rez on envelope
/// success alone.
struct StudioPlanEnvelope: Equatable {
    let name: String
    let primCount: Int
    let rootIndex: Int
    let localTextures: [StudioPlanLocalTexture]
}

/// Envelope half of Android `StudioPlanCodec.parse`
/// (kt:141-183 + parseLocalTexture kt:351-358), same
/// validation order: empty, invalid JSON, schema
/// version, name default, root range, local textures —
/// so a file failing both root and texture checks
/// reports the root first, as Android does.
enum StudioPlanEnvelopeCodec {
    static let currentSchemaVersion = 1

    static func parse(
        _ rawJson: String
    ) -> Result<StudioPlanEnvelope, StudioPlanParseFailure> {
        let trimmed = rawJson.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty else { return .failure(.emptyFile) }
        guard let data = trimmed.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(
                  with: data
              )) as? [String: Any]
        else { return .failure(.invalidJson) }
        // Android intOrNull: a missing or non-integer
        // version (string, bool, fraction) defaults to
        // the current schema instead of failing —
        // preserved and flagged; a future schema bump
        // must revisit string versions.
        let version = jsonInt(root["version"])
            ?? currentSchemaVersion
        guard version == currentSchemaVersion else {
            return .failure(.unsupportedSchemaVersion(
                version: version,
                expectedVersion: currentSchemaVersion
            ))
        }
        let rawName = (root["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false)
            ? rawName! : "Studio Plan"
        // Android `.jsonArray` on a non-array throws
        // uncaught; iOS fails closed as invalidJson
        // instead of crashing the wizard (flagged
        // tightening, same for localTextures below).
        let prims: [Any]
        if let rawPrims = root["prims"] {
            guard let array = rawPrims as? [Any] else {
                return .failure(.invalidJson)
            }
            prims = array
        } else {
            prims = []
        }
        let rootIndex = jsonInt(root["rootIndex"]) ?? 0
        if !prims.isEmpty,
           !(0 ..< prims.count).contains(rootIndex) {
            return .failure(.rootIndexOutOfRange(
                rootIndex: rootIndex, primCount: prims.count
            ))
        }
        var localTextures: [StudioPlanLocalTexture] = []
        if let rawTextures = root["localTextures"] {
            guard let array = rawTextures as? [Any] else {
                return .failure(.invalidJson)
            }
            for entry in array {
                guard let obj = entry as? [String: Any] else {
                    return .failure(.invalidJson)
                }
                switch parseLocalTexture(obj) {
                case .success(let texture):
                    localTextures.append(texture)
                case .failure(let failure):
                    return .failure(failure)
                }
            }
        }
        return .success(StudioPlanEnvelope(
            name: name,
            primCount: prims.count,
            // Android: an empty plan's root is 0
            // whatever the file claimed.
            rootIndex: prims.isEmpty ? 0 : rootIndex,
            localTextures: localTextures
        ))
    }

    private static func parseLocalTexture(
        _ obj: [String: Any]
    ) -> Result<StudioPlanLocalTexture, StudioPlanParseFailure> {
        let rawId = (obj["localTextureId"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rawId, !rawId.isEmpty,
              let id = UUID(uuidString: rawId)
        else { return .failure(.invalidLocalTextureId) }
        let rawName = (obj["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (rawName?.isEmpty == false)
            ? rawName! : "Studio Texture"
        let bytes: Data
        if let rawEncoded = obj["imageBytesBase64"] {
            guard let encoded = rawEncoded as? String else {
                return .failure(.invalidJson)
            }
            if encoded.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty {
                bytes = Data()
            } else if let decoded = Data(
                base64Encoded: encoded
            ) {
                bytes = decoded
            } else {
                // Android's Base64 decoder throws
                // uncaught here; fail closed typed.
                return .failure(.invalidJson)
            }
        } else {
            bytes = Data()
        }
        return .success(StudioPlanLocalTexture(
            localTextureId: id, name: name, imageBytes: bytes
        ))
    }

    /// JSON integer or nil: booleans and fractions are
    /// not integers (Android `intOrNull` parity).
    private static func jsonInt(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber,
              String(cString: number.objCType) != "c"
        else { return nil }
        let double = number.doubleValue
        guard double == double.rounded(),
              double >= Double(Int.min),
              double <= Double(Int.max)
        else { return nil }
        return number.intValue
    }
}

// MARK: - Studio plan prim bodies (mirror cycle 923)

/// Android `PrimPreset` (Models.kt @cf4a328b), in
/// Android declaration order — inference scans this
/// order, so the order is load-bearing.
enum StudioPlanPrimPreset: CaseIterable, Equatable {
    case box
    case cylinder
    case prism
    case sphere
    case torus
    case tube
    case ring

    var androidName: String {
        switch self {
        case .box: return "BOX"
        case .cylinder: return "CYLINDER"
        case .prism: return "PRISM"
        case .sphere: return "SPHERE"
        case .torus: return "TORUS"
        case .tube: return "TUBE"
        case .ring: return "RING"
        }
    }

    var pathCurve: Int {
        switch self {
        case .box, .cylinder, .prism: return 16
        case .sphere, .torus, .tube, .ring: return 32
        }
    }

    var profileCurve: Int {
        switch self {
        case .box, .tube: return 1
        case .cylinder, .torus: return 0
        case .prism, .ring: return 2
        case .sphere: return 5
        }
    }
}

/// Android `PrimParams` (Objects.kt) with its defaults;
/// `parsePrimParams` (StudioPlanRezzer.kt:285-304)
/// fills each field independently, so a partial
/// `params` object keeps defaults elsewhere.
struct StudioPlanPrimParams: Equatable {
    var pathCurve: Int = 0x10
    var profileCurve: Int = 1
    var pathBegin: Float = 0
    var pathEnd: Float = 1
    var pathScaleX: Float = 1
    var pathScaleY: Float = 1
    var shearX: Float = 0
    var shearY: Float = 0
    var twist: Float = 0
    var twistBegin: Float = 0
    var radiusOffset: Float = 0
    var taperX: Float = 0
    var taperY: Float = 0
    var revolutions: Float = 1
    var skew: Float = 0
    var profileBegin: Float = 0
    var profileEnd: Float = 1
    var profileHollow: Float = 0
}

struct StudioPlanVec3: Equatable {
    var x: Float = 0
    var y: Float = 0
    var z: Float = 0
    static let zero = StudioPlanVec3()
}

struct StudioPlanQuat: Equatable {
    var x: Float = 0
    var y: Float = 0
    var z: Float = 0
    var w: Float = 1
    static let identity = StudioPlanQuat()
}

/// Android `StudioPlanFlags` (kt:39-44).
struct StudioPlanPrimFlags: Equatable {
    var usePhysics: Bool = false
    var isTemporary: Bool = false
    var isPhantom: Bool = false
    var castShadows: Bool = false
}

/// Android `LightParams` defaults as used by
/// `parsePrim` (StudioPlanRezzer.kt:238-248):
/// white, intensity 1, radius 10, falloff 0.75,
/// cutoff 0 — the plan codec's defaults, not the
/// wire `LIGHT_DEFAULT_*` constants.
struct StudioPlanLight: Equatable {
    var colorR: Float = 1
    var colorG: Float = 1
    var colorB: Float = 1
    var intensity: Float = 1
    var radius: Float = 10
    var falloff: Float = 0.75
    var cutoff: Float = 0
}

/// Android `LightImageParams` (kt:249-257): a
/// missing/blank/invalid texture UUID decodes to
/// the nil UUID, represented here as `nil` so
/// `isSpotlight` is exactly Android's non-nil
/// check. FOV defaults to `DEFAULT.fov` (pi/2).
struct StudioPlanLightImage: Equatable {
    var texture: UUID?
    var fov: Float = Float.pi / 2
    var focus: Float = 0
    var ambiance: Float = 0
    var isSpotlight: Bool { texture != nil }
}

/// Android `FlexibleParams` (kt:258-267).
struct StudioPlanFlexible: Equatable {
    var softness: Int = 2
    var gravity: Float = 0.3
    var drag: Float = 2
    var wind: Float = 0
    var tension: Float = 1
    var force: StudioPlanVec3 = .zero
}

/// Android `FaceAppearance` (kt:319-349).
/// `textureId` falls back to `BLANK_ID`
/// (5748decc-f629-461c-9a36-a35a221fe21f);
/// `materialId` falls back to the nil UUID,
/// represented as `nil`. `color` is RGBA, white
/// unless the file carries at least 4 components.
struct StudioPlanFaceAppearance: Equatable {
    static let blankTextureId = UUID(uuid: (
        0x57, 0x48, 0xDE, 0xCC, 0xF6, 0x29, 0x46, 0x1C,
        0x9A, 0x36, 0xA3, 0x5A, 0x22, 0x1F, 0xE2, 0x1F
    ))
    var textureId: UUID = blankTextureId
    var color: [Float] = [1, 1, 1, 1]
    var repeatU: Float = 1
    var repeatV: Float = 1
    var glow: Float = 0
    var offsetU: Float = 0
    var offsetV: Float = 0
    var rotation: Float = 0
    var fullbright: Bool = false
    var materialId: UUID?
    var bumpiness: Int = 0
    var shininess: Int = 0
    var texGen: Int = 0
    var hasMedia: Bool = false
    var mediaReservedFlags: Int = 0
}

/// Android `TextureEntry` (kt:306-317): a default
/// face plus per-face overrides keyed by
/// non-negative face index; non-integer or
/// negative keys are skipped, as on Android.
struct StudioPlanTextureEntry: Equatable {
    var defaultFace: StudioPlanFaceAppearance =
        StudioPlanFaceAppearance()
    var faces: [Int: StudioPlanFaceAppearance] = [:]
}

/// One decoded prim body — Android `parsePrim`
/// (kt:219-283) in full, including the light /
/// lightImage / flexible / textures appearance
/// sections (absent section = nil, as on Android).
struct StudioPlanPrimBody: Equatable {
    let name: String
    let description: String
    let preset: StudioPlanPrimPreset
    let params: StudioPlanPrimParams
    let positionOffset: StudioPlanVec3
    let rotation: StudioPlanQuat
    let scale: StudioPlanVec3
    let flags: StudioPlanPrimFlags
    let light: StudioPlanLight?
    let lightImage: StudioPlanLightImage?
    let flexible: StudioPlanFlexible?
    let textures: StudioPlanTextureEntry?
}

/// Prim-body half of Android `StudioPlanCodec.parse`:
/// same empty/invalid/version gate as the envelope
/// codec, then `parsePrim` per entry in file order.
/// Root-index and local-texture validation stay with
/// `StudioPlanEnvelopeCodec`; both must pass before
/// any rez. Android throws uncaught on a non-object
/// prim/params/flags/section or non-array vector;
/// iOS fails closed as `.invalidJson` (flagged
/// tightening, same as the envelope codec).
enum StudioPlanPrimBodyCodec {
    static func parse(
        _ rawJson: String
    ) -> Result<[StudioPlanPrimBody], StudioPlanParseFailure> {
        let trimmed = rawJson.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty else { return .failure(.emptyFile) }
        guard let data = trimmed.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(
                  with: data
              )) as? [String: Any]
        else { return .failure(.invalidJson) }
        let version = jsonInt(root["version"])
            ?? StudioPlanEnvelopeCodec.currentSchemaVersion
        guard version
            == StudioPlanEnvelopeCodec.currentSchemaVersion
        else {
            return .failure(.unsupportedSchemaVersion(
                version: version,
                expectedVersion: StudioPlanEnvelopeCodec
                    .currentSchemaVersion
            ))
        }
        let prims: [Any]
        if let rawPrims = root["prims"] {
            guard let array = rawPrims as? [Any] else {
                return .failure(.invalidJson)
            }
            prims = array
        } else {
            prims = []
        }
        var bodies: [StudioPlanPrimBody] = []
        for (index, entry) in prims.enumerated() {
            guard let obj = entry as? [String: Any] else {
                return .failure(.invalidJson)
            }
            switch parsePrim(obj, index: index) {
            case .success(let body): bodies.append(body)
            case .failure(let failure): return .failure(failure)
            }
        }
        return .success(bodies)
    }

    private static func parsePrim(
        _ obj: [String: Any], index: Int
    ) -> Result<StudioPlanPrimBody, StudioPlanParseFailure> {
        // Android: name truncated to 63, blank/missing
        // falls back to "Prim <index+1>", never trimmed
        // otherwise. Swift counts graphemes where
        // Kotlin counts UTF-16 units (flagged); a
        // non-string name defaults here where Android
        // reads the primitive's raw content.
        let rawName = (obj["name"] as? String)
            .map { String($0.prefix(63)) }
        let name: String
        if let rawName,
           !rawName.trimmingCharacters(
               in: .whitespacesAndNewlines
           ).isEmpty {
            name = rawName
        } else {
            name = "Prim \(index + 1)"
        }
        let description = (obj["description"] as? String)
            .map { String($0.prefix(127)) } ?? ""
        let params: StudioPlanPrimParams
        if let rawParams = obj["params"] {
            guard let paramsObj = rawParams as? [String: Any]
            else { return .failure(.invalidJson) }
            params = parsePrimParams(paramsObj)
        } else {
            params = StudioPlanPrimParams()
        }
        // Preset: case-insensitive name match, else
        // inferred from params (kt:224-226, 381-386) —
        // profile hole nibble masked off, first preset
        // in Android order wins, box is the floor.
        let presetName = obj["preset"] as? String
        let preset = StudioPlanPrimPreset.allCases.first {
            $0.androidName.lowercased()
                == presetName?.lowercased()
        } ?? StudioPlanPrimPreset.allCases.first {
            $0.pathCurve == params.pathCurve
                && $0.profileCurve
                == (params.profileCurve & 0x0F)
        } ?? .box
        let positionOffset: StudioPlanVec3
        switch parseVec3(obj["positionOffset"],
                         default: .zero) {
        case .success(let value): positionOffset = value
        case .failure(let failure): return .failure(failure)
        }
        let rotation: StudioPlanQuat
        switch parseQuat(obj["rotation"]) {
        case .success(let value): rotation = value
        case .failure(let failure): return .failure(failure)
        }
        let scale: StudioPlanVec3
        switch parseVec3(
            obj["scale"],
            default: StudioPlanVec3(x: 0.5, y: 0.5, z: 0.5)
        ) {
        case .success(let value): scale = value
        case .failure(let failure): return .failure(failure)
        }
        var flags = StudioPlanPrimFlags()
        if let rawFlags = obj["flags"] {
            guard let flagsObj = rawFlags as? [String: Any]
            else { return .failure(.invalidJson) }
            flags.usePhysics =
                jsonBool(flagsObj["usePhysics"]) ?? false
            flags.isTemporary =
                jsonBool(flagsObj["isTemporary"]) ?? false
            flags.isPhantom =
                jsonBool(flagsObj["isPhantom"]) ?? false
            flags.castShadows =
                jsonBool(flagsObj["castShadows"]) ?? false
        }
        let light: StudioPlanLight?
        switch parseLight(obj["light"]) {
        case .success(let value): light = value
        case .failure(let failure): return .failure(failure)
        }
        let lightImage: StudioPlanLightImage?
        switch parseLightImage(obj["lightImage"]) {
        case .success(let value): lightImage = value
        case .failure(let failure): return .failure(failure)
        }
        let flexible: StudioPlanFlexible?
        switch parseFlexible(obj["flexible"]) {
        case .success(let value): flexible = value
        case .failure(let failure): return .failure(failure)
        }
        let textures: StudioPlanTextureEntry?
        switch parseTextureEntry(obj["textures"]) {
        case .success(let value): textures = value
        case .failure(let failure): return .failure(failure)
        }
        return .success(StudioPlanPrimBody(
            name: name,
            description: description,
            preset: preset,
            params: params,
            positionOffset: positionOffset,
            rotation: rotation,
            scale: scale,
            flags: flags,
            light: light,
            lightImage: lightImage,
            flexible: flexible,
            textures: textures
        ))
    }

    private static func parsePrimParams(
        _ obj: [String: Any]
    ) -> StudioPlanPrimParams {
        var params = StudioPlanPrimParams()
        params.pathCurve =
            jsonInt(obj["pathCurve"]) ?? params.pathCurve
        params.profileCurve =
            jsonInt(obj["profileCurve"]) ?? params.profileCurve
        params.pathBegin =
            jsonFloat(obj["pathBegin"]) ?? params.pathBegin
        params.pathEnd =
            jsonFloat(obj["pathEnd"]) ?? params.pathEnd
        params.pathScaleX =
            jsonFloat(obj["pathScaleX"]) ?? params.pathScaleX
        params.pathScaleY =
            jsonFloat(obj["pathScaleY"]) ?? params.pathScaleY
        params.shearX =
            jsonFloat(obj["shearX"]) ?? params.shearX
        params.shearY =
            jsonFloat(obj["shearY"]) ?? params.shearY
        params.twist =
            jsonFloat(obj["twist"]) ?? params.twist
        params.twistBegin =
            jsonFloat(obj["twistBegin"]) ?? params.twistBegin
        params.radiusOffset = jsonFloat(obj["radiusOffset"])
            ?? params.radiusOffset
        params.taperX =
            jsonFloat(obj["taperX"]) ?? params.taperX
        params.taperY =
            jsonFloat(obj["taperY"]) ?? params.taperY
        params.revolutions =
            jsonFloat(obj["revolutions"]) ?? params.revolutions
        params.skew = jsonFloat(obj["skew"]) ?? params.skew
        params.profileBegin = jsonFloat(obj["profileBegin"])
            ?? params.profileBegin
        params.profileEnd =
            jsonFloat(obj["profileEnd"]) ?? params.profileEnd
        params.profileHollow = jsonFloat(obj["profileHollow"])
            ?? params.profileHollow
        return params
    }

    /// Android `parseVec3` (kt:360-365): a present
    /// array's missing/non-numeric components are 0 —
    /// the caller's default applies only when the
    /// whole key is absent.
    private static func parseVec3(
        _ raw: Any?, default fallback: StudioPlanVec3
    ) -> Result<StudioPlanVec3, StudioPlanParseFailure> {
        guard let raw else { return .success(fallback) }
        guard let array = raw as? [Any] else {
            return .failure(.invalidJson)
        }
        func component(_ index: Int) -> Float {
            index < array.count
                ? (jsonFloat(array[index]) ?? 0) : 0
        }
        return .success(StudioPlanVec3(
            x: component(0), y: component(1), z: component(2)
        ))
    }

    /// Android `parseQuat` (kt:367-373): w defaults to
    /// 1, then normalized with a 1e-6 length floor
    /// falling back to identity (Math.kt `normalized`).
    private static func parseQuat(
        _ raw: Any?
    ) -> Result<StudioPlanQuat, StudioPlanParseFailure> {
        guard let raw else { return .success(.identity) }
        guard let array = raw as? [Any] else {
            return .failure(.invalidJson)
        }
        func component(_ index: Int, _ fallback: Float) -> Float {
            index < array.count
                ? (jsonFloat(array[index]) ?? fallback)
                : fallback
        }
        let quat = StudioPlanQuat(
            x: component(0, 0), y: component(1, 0),
            z: component(2, 0), w: component(3, 1)
        )
        let length = (quat.x * quat.x + quat.y * quat.y
            + quat.z * quat.z + quat.w * quat.w).squareRoot()
        guard length > 1e-6 else { return .success(.identity) }
        return .success(StudioPlanQuat(
            x: quat.x / length, y: quat.y / length,
            z: quat.z / length, w: quat.w / length
        ))
    }

    /// Android light section (kt:238-248): absent
    /// key = nil; per-field float defaults.
    private static func parseLight(
        _ raw: Any?
    ) -> Result<StudioPlanLight?, StudioPlanParseFailure> {
        guard let raw else { return .success(nil) }
        guard let obj = raw as? [String: Any] else {
            return .failure(.invalidJson)
        }
        var light = StudioPlanLight()
        light.colorR = jsonFloat(obj["colorR"]) ?? light.colorR
        light.colorG = jsonFloat(obj["colorG"]) ?? light.colorG
        light.colorB = jsonFloat(obj["colorB"]) ?? light.colorB
        light.intensity =
            jsonFloat(obj["intensity"]) ?? light.intensity
        light.radius = jsonFloat(obj["radius"]) ?? light.radius
        light.falloff =
            jsonFloat(obj["falloff"]) ?? light.falloff
        light.cutoff = jsonFloat(obj["cutoff"]) ?? light.cutoff
        return .success(light)
    }

    /// Android lightImage section (kt:249-257).
    private static func parseLightImage(
        _ raw: Any?
    ) -> Result<StudioPlanLightImage?, StudioPlanParseFailure> {
        guard let raw else { return .success(nil) }
        guard let obj = raw as? [String: Any] else {
            return .failure(.invalidJson)
        }
        var image = StudioPlanLightImage(
            texture: parseUuid(obj["texture"])
        )
        image.fov = jsonFloat(obj["fov"]) ?? image.fov
        image.focus = jsonFloat(obj["focus"]) ?? image.focus
        image.ambiance =
            jsonFloat(obj["ambiance"]) ?? image.ambiance
        return .success(image)
    }

    /// Android flexible section (kt:258-267);
    /// `force` follows `parseVec3` component rules.
    private static func parseFlexible(
        _ raw: Any?
    ) -> Result<StudioPlanFlexible?, StudioPlanParseFailure> {
        guard let raw else { return .success(nil) }
        guard let obj = raw as? [String: Any] else {
            return .failure(.invalidJson)
        }
        var flexible = StudioPlanFlexible()
        flexible.softness =
            jsonInt(obj["softness"]) ?? flexible.softness
        flexible.gravity =
            jsonFloat(obj["gravity"]) ?? flexible.gravity
        flexible.drag = jsonFloat(obj["drag"]) ?? flexible.drag
        flexible.wind = jsonFloat(obj["wind"]) ?? flexible.wind
        flexible.tension =
            jsonFloat(obj["tension"]) ?? flexible.tension
        switch parseVec3(obj["force"], default: .zero) {
        case .success(let value): flexible.force = value
        case .failure(let failure): return .failure(failure)
        }
        return .success(flexible)
    }

    /// Android `parseTextureEntry` (kt:306-317).
    /// A non-object default/faces section or face
    /// value throws uncaught on Android; iOS fails
    /// closed as `.invalidJson` (flagged).
    private static func parseTextureEntry(
        _ raw: Any?
    ) -> Result<StudioPlanTextureEntry?, StudioPlanParseFailure> {
        guard let raw else { return .success(nil) }
        guard let obj = raw as? [String: Any] else {
            return .failure(.invalidJson)
        }
        var entry = StudioPlanTextureEntry()
        if let rawDefault = obj["default"] {
            guard let defaultObj = rawDefault as? [String: Any]
            else { return .failure(.invalidJson) }
            switch parseFaceAppearance(defaultObj) {
            case .success(let face): entry.defaultFace = face
            case .failure(let failure):
                return .failure(failure)
            }
        }
        if let rawFaces = obj["faces"] {
            guard let facesObj = rawFaces as? [String: Any]
            else { return .failure(.invalidJson) }
            for key in facesObj.keys.sorted() {
                guard let index = Int(key), index >= 0
                else { continue }
                guard let faceObj =
                    facesObj[key] as? [String: Any]
                else { return .failure(.invalidJson) }
                switch parseFaceAppearance(faceObj) {
                case .success(let face):
                    entry.faces[index] = face
                case .failure(let failure):
                    return .failure(failure)
                }
            }
        }
        return .success(entry)
    }

    /// Android `parseFaceAppearance` (kt:319-349).
    /// `color` needs at least 4 components or the
    /// whole colour is white; a non-array colour
    /// throws uncaught on Android, fails closed
    /// here (flagged).
    private static func parseFaceAppearance(
        _ obj: [String: Any]
    ) -> Result<StudioPlanFaceAppearance, StudioPlanParseFailure> {
        var face = StudioPlanFaceAppearance()
        face.textureId = parseUuid(obj["textureId"])
            ?? StudioPlanFaceAppearance.blankTextureId
        if let rawColor = obj["color"] {
            guard let colorArr = rawColor as? [Any] else {
                return .failure(.invalidJson)
            }
            if colorArr.count >= 4 {
                face.color = (0 ..< 4).map {
                    jsonFloat(colorArr[$0]) ?? 1
                }
            }
        }
        face.repeatU = jsonFloat(obj["repeatU"]) ?? face.repeatU
        face.repeatV = jsonFloat(obj["repeatV"]) ?? face.repeatV
        face.glow = jsonFloat(obj["glow"]) ?? face.glow
        face.offsetU = jsonFloat(obj["offsetU"]) ?? face.offsetU
        face.offsetV = jsonFloat(obj["offsetV"]) ?? face.offsetV
        face.rotation =
            jsonFloat(obj["rotation"]) ?? face.rotation
        face.fullbright =
            jsonBool(obj["fullbright"]) ?? face.fullbright
        face.materialId = parseUuid(obj["materialId"])
        face.bumpiness =
            jsonInt(obj["bumpiness"]) ?? face.bumpiness
        face.shininess =
            jsonInt(obj["shininess"]) ?? face.shininess
        face.texGen = jsonInt(obj["texGen"]) ?? face.texGen
        face.hasMedia = jsonBool(obj["hasMedia"]) ?? face.hasMedia
        face.mediaReservedFlags =
            jsonInt(obj["mediaReservedFlags"])
                ?? face.mediaReservedFlags
        return .success(face)
    }

    /// Android `parseUuid` (kt:375-379): blank or
    /// unparseable = nil, and the nil UUID itself
    /// also reads as nil here (callers substitute
    /// their Android fallback). Kotlin's
    /// `UUID.fromString` is more lenient about
    /// component widths than `UUID(uuidString:)`
    /// (flagged).
    private static func parseUuid(_ raw: Any?) -> UUID? {
        guard let text = raw as? String else { return nil }
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              let uuid = UUID(uuidString: trimmed),
              uuid != UUID(uuid: (
                  0, 0, 0, 0, 0, 0, 0, 0,
                  0, 0, 0, 0, 0, 0, 0, 0
              ))
        else { return nil }
        return uuid
    }

    /// JSON integer or nil: booleans, fractions, and
    /// strings are not integers (`intOrNull` parity).
    private static func jsonInt(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber,
              String(cString: number.objCType) != "c"
        else { return nil }
        let double = number.doubleValue
        guard double == double.rounded(),
              double >= Double(Int.min),
              double <= Double(Int.max)
        else { return nil }
        return number.intValue
    }

    /// JSON float or nil: booleans and strings are not
    /// floats (`floatOrNull` parity).
    private static func jsonFloat(_ value: Any?) -> Float? {
        guard let number = value as? NSNumber,
              String(cString: number.objCType) != "c"
        else { return nil }
        return Float(number.doubleValue)
    }

    /// JSON boolean or nil: numbers and strings are
    /// not booleans (`booleanOrNull` parity).
    private static func jsonBool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber,
              String(cString: number.objCType) == "c"
        else { return nil }
        return number.boolValue
    }
}

// MARK: - Studio plan full decode (session 1773)

/// A fully decoded `.pfs` studio plan — Android
/// `StudioPlan` (StudioPlanRezzer.kt:82-111): envelope
/// name/root/local textures plus every prim body. This
/// is the value the wizard preflights and the rez
/// coordinator consumes; neither half alone may rez.
struct StudioPlan: Equatable {
    let name: String
    let prims: [StudioPlanPrimBody]
    let rootIndex: Int
    let localTextures: [StudioPlanLocalTexture]

    /// Distinct synthetic local texture UUIDs referenced
    /// across all prim faces and spotlights, in first-
    /// reference order — Android
    /// `referencedLocalTextureIds()` (kt:89-110): per
    /// prim, default face, explicit faces, then the
    /// spotlight texture. Android iterates its face map
    /// in insertion order; the iOS dictionary has lost
    /// that order, so explicit faces scan ascending by
    /// index (same set, deterministic order — flagged).
    func referencedLocalTextureIds() -> [UUID] {
        var seen: [UUID] = []
        func note(_ id: UUID) {
            if LocalTextureRegistry.isLocalTextureId(id),
               !seen.contains(id) {
                seen.append(id)
            }
        }
        for prim in prims {
            if let textures = prim.textures {
                note(textures.defaultFace.textureId)
                for faceIndex in textures.faces.keys.sorted() {
                    if let face = textures.faces[faceIndex] {
                        note(face.textureId)
                    }
                }
            }
            if let spotlight = prim.lightImage?.texture {
                note(spotlight)
            }
        }
        return seen
    }
}

/// Full `.pfs` decode — Android `StudioPlanCodec.parse`
/// (kt:141-183) assembled from the envelope and prim-
/// body halves. Android parses prim bodies before the
/// root-index and local-texture checks, so a file
/// failing both a prim body and the root/textures
/// reports the prim failure first; that order is kept
/// here by running the prim codec first.
enum StudioPlanCodec {
    static func parse(
        _ rawJson: String
    ) -> Result<StudioPlan, StudioPlanParseFailure> {
        let prims: [StudioPlanPrimBody]
        switch StudioPlanPrimBodyCodec.parse(rawJson) {
        case .success(let bodies):
            prims = bodies
        case .failure(let failure):
            return .failure(failure)
        }
        switch StudioPlanEnvelopeCodec.parse(rawJson) {
        case .success(let envelope):
            return .success(StudioPlan(
                name: envelope.name,
                prims: prims,
                rootIndex: envelope.rootIndex,
                localTextures: envelope.localTextures
            ))
        case .failure(let failure):
            return .failure(failure)
        }
    }
}

// MARK: - Studio plan wizard gating (mirror cycle 924)

/// Live rez stage — Android `StudioPlanRezPhase`
/// (StudioPlanRezzer.kt:651-656 @78917dd9), case for case.
enum StudioPlanRezPhase: Equatable {
    case preflight
    case uploadingTextures
    case rezzingPrims
    case linking
}

/// Live progress snapshot for the wizard sheet — Android
/// `StudioPlanRezProgress` (kt:659-668), field for field
/// including the zero/empty defaults.
struct StudioPlanRezProgress: Equatable {
    let phase: StudioPlanRezPhase
    let currentStep: Int
    let totalSteps: Int
    let rezzedPrimsCount: Int
    let totalPrimsCount: Int
    var uploadedTexturesCount: Int = 0
    var totalTexturesCount: Int = 0
    var activeLabel: String = ""
}

/// Terminal rez outcome — Android `StudioPlanRezOutcome`
/// (kt:688-718). The `cause: Throwable?` fields are not
/// carried: iOS renders the typed interruption/failure
/// through `StudioPlanFailureLabels`, never raw error prose.
enum StudioPlanRezOutcome: Equatable {
    case completed(
        rezzedCount: Int, linked: Bool,
        uploadedTexturesCount: Int, localIds: [Int64]
    )
    case cancelled(rezzedCount: Int, localIds: [Int64])
    case interrupted(
        rezzedCount: Int, localIds: [Int64],
        interruption: StudioPlanRezInterruption
    )
    case blocked(preflight: StudioPlanPreflightResult)
    case failed(
        rezzedCount: Int, localIds: [Int64],
        failure: StudioPlanRezFailure
    )

    /// Prims actually rezzed; nil when blocked, where
    /// Android shows the first blocker instead of a count
    /// (RezStudioPlanWizardDialog.kt:758-769).
    var rezzedCount: Int? {
        switch self {
        case .completed(let count, _, _, _),
             .cancelled(let count, _),
             .interrupted(let count, _, _),
             .failed(let count, _, _):
            return count
        case .blocked:
            return nil
        }
    }
}

/// Value snapshot of everything the wizard sheet's gating
/// reads. The sheet itself (single-window iOS sheet, touch,
/// safe areas) and the `.pfs` document picker do not exist
/// on iOS yet and are not invented here; this is the seam
/// they will call, translated from
/// RezStudioPlanWizardDialog.kt:116-343 @78917dd9.
struct StudioPlanWizardState: Equatable {
    var hasPlan: Bool = false
    var preflight: StudioPlanPreflightResult?
    var isRunning: Bool = false
    var hasProgress: Bool = false
    var hasOutcome: Bool = false
    var isQuoting: Bool = false
    var isConnected: Bool = false
    var referencedLocalTextureCount: Int = 0
}

enum StudioPlanWizardSection: Equatable {
    case progress
    case outcome
    case preflight
    case none
}

enum StudioPlanWizardPolicy {
    /// While a rez runs the sheet cannot be dismissed and
    /// shows no close button; the dismiss slot becomes
    /// Cancel instead (kt:238-268). On iOS this maps to
    /// `interactiveDismissDisabled(isRunning)`.
    static func canDismiss(
        _ state: StudioPlanWizardState
    ) -> Bool { !state.isRunning }

    static func showsCancelButton(
        _ state: StudioPlanWizardState
    ) -> Bool { state.isRunning }

    /// The Rez confirm button exists only before a run and
    /// before any outcome (kt:270); after an outcome the
    /// sheet is read-and-close, never re-rez in place.
    static func showsRezButton(
        _ state: StudioPlanWizardState
    ) -> Bool { !state.isRunning && !state.hasOutcome }

    /// Enabled exactly when a plan is loaded, preflight
    /// has no blockers, and no texture quote is in flight
    /// (kt:275). A missing preflight never enables rez.
    static func rezEnabled(
        _ state: StudioPlanWizardState
    ) -> Bool {
        state.hasPlan && state.preflight?.canRez == true
            && !state.isQuoting
    }

    /// Android's `startRez` guard itself is weaker than
    /// the button gate: plan present and not already
    /// running (kt:188-190); the coordinator re-checks
    /// preflight and returns `.blocked`. Both layers are
    /// kept distinct so neither is silently strengthened.
    static func canStartRez(
        _ state: StudioPlanWizardState
    ) -> Bool { state.hasPlan && !state.isRunning }

    /// The picker section hides while running (kt:291).
    static func pickerVisible(
        _ state: StudioPlanWizardState
    ) -> Bool { !state.isRunning }

    /// Section precedence (kt:299-341): live progress
    /// beats outcome, outcome beats preflight, preflight
    /// needs both a plan and a verdict.
    static func section(
        _ state: StudioPlanWizardState
    ) -> StudioPlanWizardSection {
        if state.isRunning && state.hasProgress {
            return .progress
        }
        if state.hasOutcome { return .outcome }
        if state.hasPlan && state.preflight != nil {
            return .preflight
        }
        return .none
    }

    /// The textures/quote section appears only inside
    /// preflight and only when the plan references local
    /// textures (kt:307-340).
    static func texturesVisible(
        _ state: StudioPlanWizardState
    ) -> Bool {
        section(state) == .preflight
            && state.referencedLocalTextureCount > 0
    }

    /// Quoting needs a live connection and no quote
    /// already in flight (kt:319).
    static func canQuote(
        _ state: StudioPlanWizardState
    ) -> Bool { state.isConnected && !state.isQuoting }

    /// First snapshot `startRez` publishes before the
    /// coordinator streams its own (kt:193-200): step 0,
    /// total floored at 1 so the bar never divides by a
    /// zero-prim plan.
    static func initialProgress(
        planName: String, primCount: Int
    ) -> StudioPlanRezProgress {
        StudioPlanRezProgress(
            phase: .preflight, currentStep: 0,
            totalSteps: max(primCount, 1),
            rezzedPrimsCount: 0, totalPrimsCount: primCount,
            activeLabel: planName
        )
    }

    /// Progress-bar fraction (kt:602-606): clamped to
    /// 0...1, and exactly 0 when total is not positive.
    static func progressFraction(
        _ progress: StudioPlanRezProgress
    ) -> Double {
        guard progress.totalSteps > 0 else { return 0 }
        return min(max(
            Double(progress.currentStep)
                / Double(progress.totalSteps), 0
        ), 1)
    }

    /// "Step X of Y" display counts (kt:679-681): both
    /// floored at 1 even for the step-0 preflight snapshot.
    static func displayStep(
        _ progress: StudioPlanRezProgress
    ) -> (current: Int, total: Int) {
        (max(progress.currentStep, 1),
         max(progress.totalSteps, 1))
    }

    /// Phase-line counts (kt:607-631): uploading/rezzing
    /// show the NEXT item (count + 1) capped at the
    /// floored total; preflight/linking carry no counts.
    static func phaseCounts(
        _ progress: StudioPlanRezProgress
    ) -> (current: Int, total: Int)? {
        switch progress.phase {
        case .uploadingTextures:
            let total = max(progress.totalTexturesCount, 1)
            return (min(progress.uploadedTexturesCount + 1,
                        total), total)
        case .rezzingPrims:
            let total = max(progress.totalPrimsCount, 1)
            return (min(progress.rezzedPrimsCount + 1,
                        total), total)
        case .preflight, .linking:
            return nil
        }
    }
}

/// What a document-picker result does to wizard state,
/// from the picker callback (kt:147-182) plus the
/// quote-reset effect on plan change (kt:142-145).
enum StudioPlanPickerEvent: Equatable {
    /// Picker dismissed with no file: strict no-op, the
    /// previous plan/outcome/error all survive.
    case cancelled
    /// A file was chosen and loading began: load error
    /// and any prior outcome clear immediately, the old
    /// plan stays until the load resolves.
    case loadStarted
    /// Load decoded: plan replaced, quote summary/error
    /// reset for the new selection.
    case loaded
    /// Load failed (unreadable or parse failure): plan
    /// cleared, quote reset, load error shown.
    case loadFailed
}

struct StudioPlanPickerEffects: Equatable {
    var clearsLoadError: Bool = false
    var clearsOutcome: Bool = false
    var clearsPlan: Bool = false
    var resetsQuote: Bool = false
}

enum StudioPlanPickerPolicy {
    static func effects(
        for event: StudioPlanPickerEvent
    ) -> StudioPlanPickerEffects {
        switch event {
        case .cancelled:
            return StudioPlanPickerEffects()
        case .loadStarted:
            return StudioPlanPickerEffects(
                clearsLoadError: true, clearsOutcome: true
            )
        case .loaded:
            return StudioPlanPickerEffects(resetsQuote: true)
        case .loadFailed:
            return StudioPlanPickerEffects(
                clearsPlan: true, resetsQuote: true
            )
        }
    }
}

// MARK: - Studio plan texture quote (session 1774)

/// Fee quote summary for local textures referenced by a
/// plan — Android `StudioPlanTextureQuoteSummary`
/// (StudioPlanRezzer.kt:643-648 @9004eb7b), field for
/// field. The quote value is the iOS step-1 quote type
/// (`NewFileAgentInventoryQuote`, the `AssetUploadQuote`
/// analogue); `totalUploadPrice` is what the wizard's
/// quote-total row renders, and `quotesByLocalId` is
/// handed to the rez as prequoted uploads so quoting
/// never charges twice.
struct StudioPlanTextureQuoteSummary: Equatable {
    let quotesByLocalId: [UUID: NewFileAgentInventoryQuote]
    let totalUploadPrice: Int
    let missingPayloadIds: [UUID]
}

/// Session-local texture entry the quoter may fall back
/// to — the fields Android reads off
/// `session.localTextures.get(id)` in
/// `resolveLocalTexturePayload` (kt:1142-1148). The
/// caller snapshots its registry into this shape; the
/// policy never reaches into a live registry itself.
struct StudioPlanSessionTextureEntry: Equatable {
    let displayName: String
    let pngBytes: Data
}

/// Local-texture upload quoting — Android
/// `quoteLocalTextureUploads` + `resolveLocalTexturePayload`
/// (StudioPlanRezzer.kt:851-887,1137-1149 @9004eb7b).
/// No texture bytes are uploaded and no L$ is charged
/// during quoting; the session quote call itself is
/// injected (`requestQuote`) because iOS has no
/// `requestTextureUploadQuote` session seam yet — the
/// wizard/coordinator wiring that supplies it is owed,
/// disclosed, and must not invent a wire path here.
enum StudioPlanQuotePolicy {
    /// Embedded payload wins when its bytes are
    /// non-empty; otherwise the session entry, renamed
    /// "Studio Texture" when its display name is blank
    /// (Kotlin `ifBlank`: empty or whitespace-only).
    /// Empty bytes on both sides resolve to nil, which
    /// the quoter records as missing, never quotes.
    static func resolvePayload(
        localTextureId: UUID,
        embeddedById: [UUID: StudioPlanLocalTexture],
        sessionEntries: [UUID: StudioPlanSessionTextureEntry]
    ) -> StudioPlanLocalTexture? {
        if let embedded = embeddedById[localTextureId],
           !embedded.imageBytes.isEmpty {
            return embedded
        }
        guard let entry = sessionEntries[localTextureId],
              !entry.pngBytes.isEmpty else {
            return nil
        }
        let blank = entry.displayName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        return StudioPlanLocalTexture(
            localTextureId: localTextureId,
            name: blank ? "Studio Texture" : entry.displayName,
            imageBytes: entry.pngBytes
        )
    }

    /// Session 1844: referenced ids whose payload
    /// resolves on neither side, in referenced order --
    /// the pre-upload fail-closed check (Android
    /// 47573f03 resolves every payload before Phase 1).
    static func missingPayloadIds(
        plan: StudioPlan,
        sessionEntries: [UUID: StudioPlanSessionTextureEntry] = [:]
    ) -> [UUID] {
        var embeddedById: [UUID: StudioPlanLocalTexture] = [:]
        for texture in plan.localTextures {
            embeddedById[texture.localTextureId] = texture
        }
        return plan.referencedLocalTextureIds().filter {
            resolvePayload(
                localTextureId: $0,
                embeddedById: embeddedById,
                sessionEntries: sessionEntries
            ) == nil
        }
    }

    /// Quote every referenced local texture in
    /// referenced order, sequentially as Android does:
    /// cancellation is checked before each id, missing
    /// payloads are collected (not quoted, not fatal),
    /// each request is named for its payload with
    /// description "Uploaded from <plan name>", and the
    /// total sums `uploadPrice` over quoted ids only.
    /// A throwing quote aborts the whole summary —
    /// Android propagates it to the wizard's quote-error
    /// banner; no partial summary is returned.
    static func quoteLocalTextureUploads(
        plan: StudioPlan,
        sessionEntries: [UUID: StudioPlanSessionTextureEntry] = [:],
        requestQuote: (String, String) async throws
            -> NewFileAgentInventoryQuote
    ) async throws -> StudioPlanTextureQuoteSummary {
        let referenced = plan.referencedLocalTextureIds()
        if referenced.isEmpty {
            return StudioPlanTextureQuoteSummary(
                quotesByLocalId: [:],
                totalUploadPrice: 0,
                missingPayloadIds: []
            )
        }
        // Kotlin associateBy: a later duplicate embedded
        // id replaces the earlier one.
        var embeddedById: [UUID: StudioPlanLocalTexture] = [:]
        for texture in plan.localTextures {
            embeddedById[texture.localTextureId] = texture
        }
        var quotes: [UUID: NewFileAgentInventoryQuote] = [:]
        var missing: [UUID] = []
        var totalPrice = 0
        for localTextureId in referenced {
            try Task.checkCancellation()
            guard let payload = resolvePayload(
                localTextureId: localTextureId,
                embeddedById: embeddedById,
                sessionEntries: sessionEntries
            ) else {
                missing.append(localTextureId)
                continue
            }
            let quote = try await requestQuote(
                payload.name, "Uploaded from \(plan.name)"
            )
            quotes[localTextureId] = quote
            totalPrice += quote.uploadPrice
        }
        return StudioPlanTextureQuoteSummary(
            quotesByLocalId: quotes,
            totalUploadPrice: totalPrice,
            missingPayloadIds: missing
        )
    }
}

// MARK: - DesktopChromeLabels (s1776)

//
// Android shell_desktop_* (1cd1e08b: translated x11,
// ellipsis placeholder, desktop mode gated). The
// s1775 desktop chrome model carries English labels
// verbatim; this seam is what menu-bar/taskbar views
// will read. Per-field English degradation: a blank,
// raw-key, placeholder-bearing, or control-character
// catalog value falls back for that field only.
// UNVERIFIED-ON-APPLE.

struct DesktopChromeLabels: Equatable {
    var camHud: String
    var floaterOpen: String
    var nearbyChatPlaceholder: String
    var sayButton: String
    var themeStudio: String

    static let english = DesktopChromeLabels(
        camHud: "CAM HUD",
        floaterOpen: "Open",
        nearbyChatPlaceholder: "Nearby Chat\u{2026}",
        sayButton: "SAY",
        themeStudio: "Theme Studio"
    )

    static func localized(
        in locale: Locale
    ) -> DesktopChromeLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> DesktopChromeLabels {
        func plain(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            let trimmed = localized(key)
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            guard !trimmed.isEmpty,
                  trimmed != key.rawValue,
                  trimmed != androidKey,
                  !trimmed.contains("{"),
                  !trimmed.contains("%"),
                  !trimmed.contains("\u{FFFD}"),
                  trimmed.unicodeScalars.allSatisfy({
                      !CharacterSet.controlCharacters
                          .contains($0)
                  })
            else { return fallback }
            return trimmed
        }
        let e = english
        return DesktopChromeLabels(
            camHud: plain(
                L10n.Shell.Desktop.camHud, "shell_desktop_cam_hud", e.camHud
            ),
            floaterOpen: plain(
                L10n.Shell.Desktop.floaterOpen, "shell_desktop_floater_open",
                e.floaterOpen
            ),
            nearbyChatPlaceholder: plain(
                L10n.Shell.Desktop.nearbyChatPlaceholder,
                "shell_desktop_nearby_chat_placeholder",
                e.nearbyChatPlaceholder
            ),
            sayButton: plain(
                L10n.Shell.Desktop.sayButton, "shell_desktop_say_button",
                e.sayButton
            ),
            themeStudio: plain(
                L10n.Shell.Desktop.themeStudio, "shell_desktop_theme_studio",
                e.themeStudio
            )
        )
    }
}

// MARK: - Studio plan wizard labels (mirror cycle 931)

/// Wizard sheet copy, translated from Android
/// RezStudioPlanWizardDialog.kt @91fa27ef +
/// strings_world.xml `world_build_rez_studio_plan_*`.
/// Templates keep the `%1$lld` / `%1$@` placeholder
/// shape `StudioPlanFailureLabels` already uses, so a
/// localised label set drops in without code changes.
/// Plural pairs pick one/other on count == 1 exactly
/// as Android plurals do for English.
struct StudioPlanWizardLabels: Equatable {
    var title: String
    var subtitle: String
    var sectionPlan: String
    var sectionPreflight: String
    var sectionTextures: String
    var emptyHint: String
    var pickFile: String
    var changeFile: String
    var primCountOne: String
    var primCountOther: String
    var loadError: String
    var errorOpenFile: String
    var parcelLabel: String
    var unknownValue: String
    var permissionAllowed: String
    var permissionDenied: String
    var capacityLabel: String
    var capacityUnknown: String
    var blockerDisconnected: String
    var blockerRlva: String
    var blockerEmpty: String
    var blockerNoParcel: String
    var blockerCreateDenied: String
    var blockerCapacity: String
    var localTextureCountOne: String
    var localTextureCountOther: String
    var uploadToggle: String
    var uploadToggleSummary: String
    var quoteButton: String
    var quoting: String
    var quoteTotal: String
    var quoteError: String
    var phaseUploading: String
    var phaseRezzing: String
    var phaseLinking: String
    var progressStep: String
    var completedLinkedOne: String
    var completedLinkedOther: String
    var completedUnlinkedOne: String
    var completedUnlinkedOther: String
    var completedTexturesOne: String
    var completedTexturesOther: String
    var cancelledOne: String
    var cancelledOther: String
    var interruptedOne: String
    var interruptedOther: String
    var failedOne: String
    var failedOther: String
    var rezButton: String
    var cancelButton: String
    var closeButton: String

    static let english = StudioPlanWizardLabels(
        title: "Rez Studio Plan Here",
        subtitle: "Stream a local .pfs plan directly "
            + "to this parcel",
        sectionPlan: "Selected Plan",
        sectionPreflight: "Parcel Preflight",
        sectionTextures: "Local Textures",
        emptyHint: "Select a saved PrimForge Studio (.pfs) "
            + "file to inspect parcel eligibility "
            + "and upload fees before rezzing.",
        pickFile: "Choose .pfs Plan",
        changeFile: "Change Plan",
        primCountOne: "%1$lld prim",
        primCountOther: "%1$lld prims",
        loadError: "Could not read .pfs plan: %1$@",
        errorOpenFile: "Unable to open the selected file.",
        parcelLabel: "Parcel: %1$@",
        unknownValue: "—",
        permissionAllowed: "Object creation: Allowed",
        permissionDenied: "Object creation: Denied",
        capacityLabel: "Prim capacity: %1$lld required / "
            + "%2$lld remaining",
        capacityUnknown: "Prim capacity: %1$lld required / "
            + "— remaining",
        blockerDisconnected: "Reconnect to a region before rezzing "
            + "a studio plan.",
        blockerRlva: "Rezzing objects is currently "
            + "restricted by RLVa.",
        blockerEmpty: "This studio plan contains no prims "
            + "to rez.",
        blockerNoParcel: "Waiting for active parcel details "
            + "from the simulator.",
        blockerCreateDenied: "This parcel does not allow you to "
            + "create objects here.",
        blockerCapacity: "Not enough prim capacity: plan needs "
            + "%1$lld, parcel has %2$lld remaining.",
        localTextureCountOne: "%1$lld local texture referenced",
        localTextureCountOther: "%1$lld local textures referenced",
        uploadToggle: "Upload referenced local textures",
        uploadToggleSummary: "Promote local textures to grid assets "
            + "before rezzing; otherwise synthetic "
            + "local UUIDs are stripped.",
        quoteButton: "Quote Upload Fees",
        quoting: "Quoting texture upload fees…",
        quoteTotal: "Estimated upload fee: L$%1$lld",
        quoteError: "Could not quote upload fees: %1$@",
        phaseUploading: "Uploading texture %1$lld of %2$lld: %3$@",
        phaseRezzing: "Rezzing prim %1$lld of %2$lld: %3$@",
        phaseLinking: "Linking linkset: %1$@",
        progressStep: "Step %1$lld of %2$lld",
        completedLinkedOne: "Rezzed and linked %1$lld prim.",
        completedLinkedOther: "Rezzed and linked %1$lld prims.",
        completedUnlinkedOne: "Rezzed %1$lld prim.",
        completedUnlinkedOther: "Rezzed %1$lld prims.",
        completedTexturesOne: "Uploaded %1$lld local texture.",
        completedTexturesOther: "Uploaded %1$lld local textures.",
        cancelledOne: "Rezzing canceled. %1$lld prim was "
            + "already rezzed in-world. Delete any "
            + "partial prims in-world before retrying.",
        cancelledOther: "Rezzing canceled. %1$lld prims were "
            + "already rezzed in-world. Delete any "
            + "partial prims in-world before retrying.",
        interruptedOne: "Connection lost (%2$@). %1$lld prim was "
            + "already rezzed in-world. Delete any "
            + "partial prims in-world before retrying.",
        interruptedOther: "Connection lost (%2$@). %1$lld prims were "
            + "already rezzed in-world. Delete any "
            + "partial prims in-world before retrying.",
        failedOne: "Rez failed (%2$@). %1$lld prim was "
            + "already rezzed in-world.",
        failedOther: "Rez failed (%2$@). %1$lld prims were "
            + "already rezzed in-world.",
        rezButton: "Rez Plan",
        cancelButton: "Cancel",
        closeButton: "Close"
    )

    private func fill(
        _ template: String, _ values: [String]
    ) -> String {
        var out = template
        for (index, value) in values.enumerated() {
            out = out.replacingOccurrences(
                of: "%\(index + 1)$lld", with: value
            )
            out = out.replacingOccurrences(
                of: "%\(index + 1)$@", with: value
            )
        }
        return out
    }

    private func plural(
        _ one: String, _ other: String, _ count: Int,
        extra: [String] = []
    ) -> String {
        fill(count == 1 ? one : other,
             [String(count)] + extra)
    }

    func primCount(_ count: Int) -> String {
        plural(primCountOne, primCountOther, count)
    }

    func localTextureCount(_ count: Int) -> String {
        plural(localTextureCountOne,
               localTextureCountOther, count)
    }

    func loadErrorMessage(detail: String) -> String {
        fill(loadError, [detail])
    }

    func quoteErrorMessage(detail: String) -> String {
        fill(quoteError, [detail])
    }

    func quoteTotalMessage(price: Int) -> String {
        fill(quoteTotal, [String(price)])
    }

    func parcelMessage(name: String?) -> String {
        fill(parcelLabel, [name ?? unknownValue])
    }

    func capacityMessage(
        required: Int, remaining: Int?
    ) -> String {
        if let remaining {
            return fill(capacityLabel,
                        [String(required),
                         String(remaining)])
        }
        return fill(capacityUnknown, [String(required)])
    }

    /// Android `preflightBlockerMessage` (kt:460-482),
    /// case for case.
    func blockerMessage(
        _ blocker: StudioPlanPreflightBlocker
    ) -> String {
        switch blocker {
        case .notConnected:
            return blockerDisconnected
        case .rlvaRezRestricted:
            return blockerRlva
        case .emptyPlan:
            return blockerEmpty
        case .parcelUnavailable:
            return blockerNoParcel
        case .parcelCreateDenied:
            return blockerCreateDenied
        case .insufficientPrimCapacity(
            let required, let available
        ):
            return fill(blockerCapacity,
                        [String(required),
                         String(available)])
        }
    }

    /// Android progress phase line (kt:602-631):
    /// preflight reuses the preflight section title,
    /// uploading/rezzing show the next item capped at
    /// the floored total via the wizard policy.
    func phaseMessage(
        _ progress: StudioPlanRezProgress
    ) -> String {
        switch progress.phase {
        case .preflight:
            return sectionPreflight
        case .uploadingTextures:
            let counts = StudioPlanWizardPolicy
                .phaseCounts(progress) ?? (1, 1)
            return fill(phaseUploading,
                        [String(counts.current),
                         String(counts.total),
                         progress.activeLabel])
        case .rezzingPrims:
            let counts = StudioPlanWizardPolicy
                .phaseCounts(progress) ?? (1, 1)
            return fill(phaseRezzing,
                        [String(counts.current),
                         String(counts.total),
                         progress.activeLabel])
        case .linking:
            return fill(phaseLinking,
                        [progress.activeLabel])
        }
    }

    func progressStepMessage(
        _ progress: StudioPlanRezProgress
    ) -> String {
        let step = StudioPlanWizardPolicy
            .displayStep(progress)
        return fill(progressStep,
                    [String(step.current),
                     String(step.total)])
    }

    /// Completed summary the caller posts as status
    /// (kt:206-220): linked vs unlinked plural.
    func completedMessage(
        rezzedCount: Int, linked: Bool
    ) -> String {
        linked
            ? plural(completedLinkedOne,
                     completedLinkedOther, rezzedCount)
            : plural(completedUnlinkedOne,
                     completedUnlinkedOther, rezzedCount)
    }

    /// Outcome banner lines (kt:697-786): primary
    /// message, plus the uploaded-textures line only
    /// for a completion that uploaded any. Blocked
    /// shows the first blocker, falling back to the
    /// create-denied line when there is none.
    func outcomeMessages(
        _ outcome: StudioPlanRezOutcome,
        failureLabels: StudioPlanFailureLabels
    ) -> [String] {
        switch outcome {
        case .completed(
            let count, let linked, let uploaded, _
        ):
            var lines = [completedMessage(
                rezzedCount: count, linked: linked
            )]
            if uploaded > 0 {
                lines.append(plural(
                    completedTexturesOne,
                    completedTexturesOther, uploaded
                ))
            }
            return lines
        case .cancelled(let count, _):
            return [plural(cancelledOne,
                           cancelledOther, count)]
        case .interrupted(
            let count, _, let interruption
        ):
            return [plural(
                interruptedOne, interruptedOther, count,
                extra: [failureLabels.message(
                    for: interruption
                )]
            )]
        case .blocked(let preflight):
            if let first = preflight.blockers.first {
                return [blockerMessage(first)]
            }
            return [blockerCreateDenied]
        case .failed(let count, _, let failure):
            return [plural(
                failedOne, failedOther, count,
                extra: [failureLabels.message(
                    for: failure
                )]
            )]
        }
    }
}
