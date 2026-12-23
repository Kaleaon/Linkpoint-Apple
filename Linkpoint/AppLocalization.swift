// Linkpoint for iOS — Locale-aware localization helper and
// placeholder substitution (pure Swift, LinkpointCore-safe).
//
// Resolves catalog keys from `Localizable.xcstrings` using the
// active SwiftUI `@Environment(\.locale)` or `bridge.appLocale`
// instead of the OS process locale (`Locale.current`), so live
// language switching works across all core surfaces without
// restarting the app.
//
// Kept free of UIKit and `linkpoint_base` dependencies so
// `LinkpointCore` and `swift test` continue to build and pass
// on both Linux and macOS.

import Foundation

/// Shared locale-aware lookup and placeholder substitution for
/// `Localizable.xcstrings`.
enum AppLocalization {
    /// Shipped catalog locales verified for 100% parity across all keys,
    /// derived from `LocalePackCatalogPolicy`.
    static var supportedLocales: [String] {
        LocalePackCatalogPolicy.bundledBundleLocalizations
    }

    /// All placeholder token names present across the U-63
    /// catalog (`{name}`, `{reason}`, `{status}`, `{destination}`,
    /// `{state}`, `{amount}`, `{target}`).
    static let catalogPlaceholderNames: [String] = [
        "name",
        "reason",
        "status",
        "destination",
        "state",
        "amount",
        "target",
    ]

    /// Typed keys referenced by the migrated core surfaces
    /// (LanguageSettingsView, LoginView, ConnectedView,
    /// BalanceAndPaymentsView, and GroupChatView). Every case is
    /// verified by `AppLocalizationTests` to exist in
    /// `Linkpoint/Localizable.xcstrings` with non-empty `en`,
    /// `fr`, and `ja` translations.
    enum CoreKey: String, CaseIterable {
        // MARK: - Common

        case commonAll = "common.all"
        case commonAvailable = "common.available"
        case commonBack = "common.back"
        case commonCancel = "common.cancel"
        case commonCenter = "common.center"
        case commonClear = "common.clear"
        case commonClose = "common.close"
        case commonDetails = "common.details"
        case commonDirectory = "common.directory"
        case commonDismiss = "common.dismiss"
        case commonDone = "common.done"
        case commonFilter = "common.filter"
        case commonForward = "common.forward"
        case commonFriend = "common.friend"
        case commonInspect = "common.inspect"
        case commonItem = "common.item"
        case commonMember = "common.member"
        case commonMode = "common.mode"
        case commonMove = "common.move"
        case commonOff = "common.off"
        case commonOffline = "common.offline"
        case commonOn = "common.on"
        case commonOnline = "common.online"
        case commonReady = "common.ready"
        case commonRemove = "common.remove"
        case commonRequired = "common.required"
        case commonResident = "common.resident"
        case commonSave = "common.save"
        case commonSearch = "common.search"
        case commonSend = "common.send"
        case commonStatusLabel = "common.status_label"
        case commonTrash = "common.trash"
        case commonUnknown = "common.unknown"

        // MARK: - Screens

        case screenCache = "screen.cache"
        case screenDiagnostics = "screen.diagnostics"
        case screenGroups = "screen.groups"
        case screenInventory = "screen.inventory"
        case screenOutfits = "screen.outfits"
        case screenSettings = "screen.settings"
        case screenTeleport = "screen.teleport"

        // MARK: - Settings

        case settingsMarkRead = "settings.mark_read"
        case settingsRecent = "settings.recent"

        // MARK: - Language settings sheet

        case shellLanguageTitle = "shell.language.title"
        case shellLanguageSystemDefault = "shell.language.system_default"
        case shellLanguageShareWithScripts = "shell.language.share_with_scripts"
        case shellLanguageShareExplainer = "shell.language.share_explainer"
        case shellLanguageSavedChoiceExplainer = "shell.language.saved_choice_explainer"
        case shellLanguageApply = "shell.language.apply"
        case shellLanguageApplyA11y = "shell.language.apply_a11y"
        case shellLanguageUsingResolved = "shell.language.using_resolved"
        case shellLanguagePurgeCacheNotice = "shell.language.purge_cache_notice"
        case shellLanguageStatusSavedConnected = "shell.language.status.saved_connected"
        case shellLanguageStatusSavedOffline = "shell.language.status.saved_offline"
        case shellLanguageStatusSaveFailed = "shell.language.status.save_failed"
        case shellLanguageStatusRefused = "shell.language.status.refused"
        case shellLanguagePushPushed = "shell.language.push.pushed"
        case shellLanguagePushSending = "shell.language.push.sending"
        case shellLanguagePushNoCap = "shell.language.push.no_cap"
        case shellLanguagePushFailed = "shell.language.push.failed"
        case shellLanguagePushNoSession = "shell.language.push.no_session"

        // MARK: - Shared shell / appearance

        case shellAppearanceTitle = "shell.appearance.title"

        // MARK: - Login screen

        case loginAvatarName = "login.avatar_name"
        case loginPassword = "login.password"
        case loginSavedProfile = "login.saved_profile"
        case loginGrid = "login.grid"
        case loginSavedAccounts = "login.saved_accounts"
        case loginCustomProfile = "login.custom_profile"
        case loginAuthenticatorCode = "login.authenticator_code"
        case loginCreateAccount = "login.create_account"
        case loginForgotPassword = "login.forgot_password"
        case loginStartAt = "login.start_at"
        case loginStartLastLocation = "login.start.last_location"
        case loginStartHome = "login.start.home"
        case loginStartCustom = "login.start.custom"
        case loginStartCustomEllipsis = "login.start.custom_ellipsis"
        case loginStartCustomPlaceholder = "login.start.custom_placeholder"
        case loginStartRegion = "login.start.region"
        case loginStartDestination = "login.start.destination"
        case loginStartInvalid = "login.start.invalid"
        case loginRememberName = "login.remember_name"
        case loginTosReadLink = "login.tos.read_link"
        case loginTosReadWebsite = "login.tos.read_website"
        case loginTosAgree = "login.tos.agree"
        case loginLoggingIn = "login.logging_in"
        case loginLogIn = "login.log_in"
        case loginBugReportSend = "login.bug_report.send"
        case loginBugReportSendWithCount = "login.bug_report.send_with_count"
        case loginPasswordNotice = "login.password_notice"

        // MARK: - Connected shell actions

        case shellActionAutomation = "shell.action.automation"
        case shellActionTextMode = "shell.action.text_mode"
        case shellActionGestures = "shell.action.gestures"
        case shellActionMinimap = "shell.action.minimap"
        case shellActionCamera = "shell.action.camera"
        case shellActionQuickPrefs = "shell.action.quick_prefs"
        case shellActionDirector = "shell.action.director"
        case shellActionLod = "shell.action.lod"
        case shellActionVoiceModeration = "shell.action.voice_moderation"
        case shellActionPrivacy = "shell.action.privacy"
        case shellActionMotionSmoothing = "shell.action.motion_smoothing"
        case shellActionAccessibility = "shell.action.accessibility"
        case shellActionControls = "shell.action.controls"
        case shellActionAnimationOverrider = "shell.action.animation_overrider"
        case shellActionShadowDetail = "shell.action.shadow_detail"
        case shellActionGraphics = "shell.action.graphics"
        case shellActionGlowBloom = "shell.action.glow_bloom"
        case shellActionAssetStreaming = "shell.action.asset_streaming"
        case shellActionMessageRules = "shell.action.message_rules"
        case shellActionBugReports = "shell.action.bug_reports"
        case shellActionLocalRegion = "shell.action.local_region"
        case shellActionDockedLayout = "shell.action.docked_layout"
        case shellActionUpdates = "shell.action.updates"
        case shellActionSavedAccounts = "shell.action.saved_accounts"
        case shellActionChatLogs = "shell.action.chat_logs"
        case shellActionUpload = "shell.action.upload"
        case shellActionLogOut = "shell.action.log_out"
        case shellActionOpenGraphicsSettings = "shell.action.open_graphics_settings"
        case shellBalanceWithAmount = "shell.balance.with_amount"
        case shellBalanceUnknown = "shell.balance.unknown"
        case shellBlacklistTitle = "shell.blacklist.title"
        case shellBlacklistScope = "shell.blacklist.scope"
        case shellBlacklistTemporary = "shell.blacklist.temporary"
        case shellBlacklistPermanent = "shell.blacklist.permanent"
        case shellBlacklistAllTypes = "shell.blacklist.all_types"
        case shellBlacklistEmptyTitle = "shell.blacklist.empty_title"
        case shellBlacklistEmptyDescription = "shell.blacklist.empty_description"
        case shellBlacklistRestore = "shell.blacklist.restore"
        case shellBlacklistDerenderedCount = "shell.blacklist.derendered_count"
        case shellBlacklistOmnifilter = "shell.blacklist.omnifilter"
        case shellBlacklistSearchPrompt = "shell.blacklist.search_prompt"
        case shellBlacklistClearTemporary = "shell.blacklist.clear_temporary"

        // MARK: - Login

        case loginDeleteCustomGridHint = "login.delete_custom_grid_hint"

        // MARK: - Payments & Balance sheet

        case paymentBalanceTitle = "payment.balance.title"
        case paymentBalanceCurrent = "payment.balance.current"
        case paymentBalanceRefresh = "payment.balance.refresh"
        case paymentBalanceNoticesHeader = "payment.balance.notices_header"
        case paymentBalanceNoPayments = "payment.balance.no_payments"
        case paymentStatusSent = "payment.status.sent"
        case paymentStatusConfirmed = "payment.status.confirmed"
        case paymentStatusReceived = "payment.status.received"
        case paymentStatusFailed = "payment.status.failed"
        case paymentNoticeSummaryStatusOnly = "payment.notice.summary.status_only"
        case paymentNoticeSummaryStatusOwner = "payment.notice.summary.status_owner"
        case paymentNoticeSummaryStatusBalance = "payment.notice.summary.status_balance"
        case paymentNoticeSummaryStatusOwnerBalance = "payment.notice.summary.status_owner_balance"

        // MARK: - Group chat

        case groupChatNameSnoozed = "group.chat.name_snoozed"
        case groupChatNoticeCount = "group.chat.notice_count"
        case groupChatNoticeCountA11y = "group.chat.notice_count_a11y"
        case groupChatLiveBadge = "group.chat.live_badge"
        case groupChatLiveBadgeA11y = "group.chat.live_badge_a11y"
        case groupChatSessionInvitations = "group.chat.session_invitations"
        case groupChatEmptyList = "group.chat.empty_list"

        // MARK: - Local chat & Messages

        case chatLocalEmptyState = "chat.local.empty_state"
        case chatSenderSystem = "chat.sender.system"
        case chatSenderObject = "chat.sender.object"
        case chatSenderObjectA11y = "chat.sender.object_a11y"
        case chatSenderOpenProfileA11y = "chat.sender.open_profile_a11y"
        case chatMentionBanner = "chat.mention.banner"
        case chatMentionBannerA11y = "chat.mention.banner_a11y"
        case chatMentionBadgeA11y = "chat.mention.badge_a11y"
        case chatMentionInsertA11y = "chat.mention.insert_a11y"
        case chatMessagesTitle = "chat.messages.title"
        case chatMessagesEmptyList = "chat.messages.empty_list"
        case chatMessagesYouPrefix = "chat.messages.you_prefix"
        case chatMessagesPreviewRow = "chat.messages.preview_row"
        case chatMessagesTapToSend = "chat.messages.tap_to_send"
        case chatMessagesDetached = "chat.messages.detached"
        case chatMessagesDetach = "chat.messages.detach"
        case chatMessagesDetachedInSheet = "chat.messages.detached_in_sheet"
        case chatMessagesTapNameForProfile = "chat.messages.tap_name_for_profile"
        case chatMessagesBackA11y = "chat.messages.back_a11y"
        case chatMessagesEmptyThread = "chat.messages.empty_thread"
        case chatMessagesComposerPlaceholder = "chat.messages.composer_placeholder"

        // MARK: - Friends & People

        case friendsTitle = "friends.title"
        case friendsSearchPlaceholder = "friends.search.placeholder"
        case friendsSectionFriendsCount = "friends.section.friends_count"
        case friendsSectionNearbyCount = "friends.section.nearby_count"
        case friendsEmptyNoFriends = "friends.empty.no_friends"
        case friendsEmptyNoFriendsMatching = "friends.empty.no_friends_matching"
        case friendsEmptyNoNearby = "friends.empty.no_nearby"
        case friendsEmptyNoNearbyMatching = "friends.empty.no_nearby_matching"
        case friendsActionCallA11y = "friends.action.call_a11y"
        case friendsActionMessageA11y = "friends.action.message_a11y"
        case friendsActionProfileA11y = "friends.action.profile_a11y"
        case friendsNearbyLabel = "friends.nearby_label"

        // MARK: - Inventory

        case inventoryClearSearch = "inventory.clear_search"
        case inventoryBreadcrumbInside = "inventory.breadcrumb.inside"
        case inventoryDeleteConfirmItem = "inventory.delete.confirm_item"
        case inventoryDeleteConfirmEmptyTrash = "inventory.delete.confirm_empty_trash"
        case inventoryBulkDeleteConfirm = "inventory.bulk.delete_confirm"
        case inventoryBulkMoveToTrashConfirm = "inventory.bulk.move_to_trash_confirm"
        case inventoryBulkShare = "inventory.bulk.share"
        case inventoryBulkNoCopyShareConfirm = "inventory.bulk.no_copy_share_confirm"
        case inventoryBulkSelectAll = "inventory.bulk.select_all"
        case inventoryBulkShareTitle = "inventory.bulk.share_title"
        case inventoryEmptyTrash = "inventory.empty_trash"
        case inventoryEmptyTrashEllipsis = "inventory.empty_trash_ellipsis"
        case inventoryRefreshFolderA11y = "inventory.refresh_folder_a11y"
        case inventoryDeepSearchProgress = "inventory.deep_search.progress"
        case inventoryDeepSearchCancelA11y = "inventory.deep_search.cancel_a11y"
        case inventorySearchUnloadedFoldersA11y = "inventory.search.unloaded_folders_a11y"
        case inventoryBulkSelectedCount = "inventory.bulk.selected_count"
        case inventoryBulkMoveA11y = "inventory.bulk.move_a11y"
        case inventoryBulkTrashA11y = "inventory.bulk.trash_a11y"
        case inventoryBulkDeleteA11y = "inventory.bulk.delete_a11y"
        case inventoryModePicker = "inventory.mode.picker"
        case inventoryRecentUnloadedFoldersNotice = "inventory.recent.unloaded_folders_notice"
        case inventoryFilterTabA11y = "inventory.filter.tab_a11y"
        case inventoryActionWear = "inventory.action.wear"
        case inventoryActionTakeOff = "inventory.action.take_off"
        case inventoryActionAttach = "inventory.action.attach"
        case inventoryActionDetach = "inventory.action.detach"
        case inventoryActionGiveEllipsis = "inventory.action.give_ellipsis"
        case inventoryActionGiveTitle = "inventory.action.give_title"
        case inventoryActionTpDestination = "inventory.action.tp_destination"
        case inventoryAttachModePicker = "inventory.attach.mode_picker"
        case inventoryAttachBodyPoints = "inventory.attach.body_points"
        case inventoryAttachHudPoints = "inventory.attach.hud_points"
        case inventoryAttachTitle = "inventory.attach.title"
        case inventoryGiveSelectRecipient = "inventory.give.select_recipient"
        case inventoryGiveNoRecipients = "inventory.give.no_recipients"
        case inventoryGiveDeliveryCheck = "inventory.give.delivery_check"
        case inventorySearchResultsTitle = "inventory.search.results_title"
        case inventorySelect = "inventory.select"
        case inventorySelectDoneA11y = "inventory.select.done_a11y"
        case inventorySelectItemsA11y = "inventory.select.items_a11y"
        case inventorySortAz = "inventory.sort.az"
        case inventorySortNewest = "inventory.sort.newest"
        case inventorySortAzA11y = "inventory.sort.az_a11y"
        case inventorySortNewestA11y = "inventory.sort.newest_a11y"
        case inventoryActionFavourite = "inventory.action.favourite"
        case inventoryActionRemoveFavourite = "inventory.action.remove_favourite"
        case inventoryActionActivateGesture = "inventory.action.activate_gesture"
        case inventoryActionDeactivateGesture = "inventory.action.deactivate_gesture"
        case inventoryMyInventory = "inventory.my_inventory"
        case inventoryMoveCurrentFolderSuffix = "inventory.move.current_folder_suffix"
        case inventoryNotecardEmpty = "inventory.notecard.empty"
        case inventoryGiveButtonDefault = "inventory.give.button_default"
        case inventoryGiveButtonToName = "inventory.give.button_to_name"
        case inventoryGiveNoCopyTitle = "inventory.give.no_copy_title"
        case inventoryGiveNoCopyMessage = "inventory.give.no_copy_message"
        case inventoryGiveThisResident = "inventory.give.this_resident"

        // MARK: - Outfits

        case outfitsEmptyWearables = "outfits.empty.wearables"
        case outfitsSectionCurrentlyWornCount = "outfits.section.currently_worn_count"
        case outfitsSectionAttachmentsCount = "outfits.section.attachments_count"
        case outfitsEmptyAttachments = "outfits.empty.attachments"
        case outfitsSectionMyOutfitsCount = "outfits.section.my_outfits_count"
        case outfitsEmptyMyOutfits = "outfits.empty.my_outfits"
        case outfitsActionRenameOutfit = "outfits.action.rename_outfit"
        case outfitsActionDeleteOutfit = "outfits.action.delete_outfit"
        case outfitsSectionBodyShape = "outfits.section.body_shape"
        case outfitsUpdatingA11y = "outfits.updating_a11y"
        case outfitsRefreshA11y = "outfits.refresh_a11y"
        case outfitsSaveCurrentA11y = "outfits.save_current_a11y"
        case outfitsFieldOutfitName = "outfits.field.outfit_name"
        case outfitsSaveMessage = "outfits.save.message"
        case outfitsRenameMessage = "outfits.rename.message"
        case outfitsDeleteMessage = "outfits.delete.message"
        case outfitsBadgeBom = "outfits.badge.bom"
        case outfitsActionEditShapeA11y = "outfits.action.edit_shape_a11y"
        case outfitsActionTakeOffSlotA11y = "outfits.action.take_off_slot_a11y"
        case outfitsLabelAttachment = "outfits.label.attachment"
        case outfitsReplaceDescription = "outfits.replace.description"
        case outfitsWearDescription = "outfits.wear.description"
        case outfitsSectionManageFolder = "outfits.section.manage_folder"
        case outfitsWearableMandatoryHint = "outfits.wearable.mandatory_hint"
        case outfitsWearableRemoveFromSlot = "outfits.wearable.remove_from_slot"

        // MARK: - Voice mixer

        case voiceMixerTitle = "voice.mixer.title"
        case voiceSectionChannel = "voice.section.channel"
        case voiceStatusNotConnected = "voice.status.not_connected"
        case voiceBadgeListenOnly = "voice.badge.listen_only"
        case voiceBadgeMuted = "voice.badge.muted"
        case voiceBadgeSpeaking = "voice.badge.speaking"
        case voiceBadgeSilent = "voice.badge.silent"
        case voiceActionCancelJoin = "voice.action.cancel_join"
        case voiceActionLeave = "voice.action.leave"
        case voiceActionJoinSpatial = "voice.action.join_spatial"
        case voiceMicMuted = "voice.mic.muted"
        case voiceMicLive = "voice.mic.live"
        case voiceActionUnmute = "voice.action.unmute"
        case voiceActionMute = "voice.action.mute"
        case voicePermissionDeniedNotice = "voice.permission.denied_notice"
        case voiceSectionGroup = "voice.section.group"
        case voiceSectionIncomingCall = "voice.section.incoming_call"
        case voiceActionAccept = "voice.action.accept"
        case voiceActionReject = "voice.action.reject"
        case voiceSectionOneOnOneCalls = "voice.section.one_on_one_calls"
        case voiceActionCall = "voice.action.call"
        case voiceSectionNearbySpeakers = "voice.section.nearby_speakers"
        case voiceEmptyNoSpeakers = "voice.empty.no_speakers"
        case voiceEmptyJoinPrompt = "voice.empty.join_prompt"
        case voiceSectionModeration = "voice.section.moderation"
        case voiceActionAllSoundSettings = "voice.action.all_sound_settings"

        // MARK: - Minimap & World Map

        case mapMinimapStatusA11y = "map.minimap.status_a11y"
        case mapMinimapZoomA11y = "map.minimap.zoom_a11y"
        case mapWaypointLabelA11y = "map.waypoint.label_a11y"
        case mapWaypointTeleportA11y = "map.waypoint.teleport_a11y"
        case mapWaypointTeleportUnavailableA11y = "map.waypoint.teleport_unavailable_a11y"
        case mapWaypointRegionRequired = "map.waypoint.region_required"
        case mapWaypointNoneA11y = "map.waypoint.none_a11y"
        case mapWaypointSetByCoords = "map.waypoint.set_by_coords"
        case mapWaypointCoordX = "map.waypoint.coord_x"
        case mapWaypointCoordXA11y = "map.waypoint.coord_x_a11y"
        case mapWaypointCoordY = "map.waypoint.coord_y"
        case mapWaypointCoordYA11y = "map.waypoint.coord_y_a11y"
        case mapWaypointSetButton = "map.waypoint.set_button"
        case mapWaypointInvalidCoords = "map.waypoint.invalid_coords"
        case mapSlurlGoInvalidA11y = "map.slurl.go_invalid_a11y"
        case mapDestinationLabel = "map.destination.label"
        case mapNoticeA11y = "map.notice_a11y"
        case mapWaypointSetHereA11y = "map.waypoint.set_here_a11y"
        case mapWorldSearchA11y = "map.world.search_a11y"
        case mapWorldViewTabA11y = "map.world.view_tab_a11y"
        case mapWorldTeleportBackA11y = "map.world.teleport_back_a11y"
        case mapWorldTeleportForwardA11y = "map.world.teleport_forward_a11y"
        case mapWorldCenterA11y = "map.world.center_a11y"
        case mapWorldZoomOutA11y = "map.world.zoom_out_a11y"
        case mapWorldZoomInA11y = "map.world.zoom_in_a11y"
        case mapWorldOpenDirectoryA11y = "map.world.open_directory_a11y"
        case mapRegionAgentsOnline = "map.region.agents_online"
        case mapTeleportToA11y = "map.teleport_to_a11y"
        case mapWorldDestinationPlaceholder = "map.world.destination_placeholder"
        case mapWorldDestinationA11y = "map.world.destination_a11y"
        case mapWorldGoA11y = "map.world.go_a11y"
        case mapLandmarksCreateHere = "map.landmarks.create_here"
        case mapLandmarksNameDefaultPlaceholder = "map.landmarks.name_default_placeholder"
        case mapLandmarksDescriptionA11y = "map.landmarks.description_a11y"
        case mapLandmarksCreateA11y = "map.landmarks.create_a11y"
        case mapLandmarksSavedSection = "map.landmarks.saved_section"
        case mapLandmarksEmpty = "map.landmarks.empty"
        case mapLandmarksEmptyHint = "map.landmarks.empty_hint"
        case mapLandmarksTeleportA11y = "map.landmarks.teleport_a11y"
        case mapGuideUnavailableTitle = "map.guide.unavailable_title"
        case mapGuideUnavailableBody = "map.guide.unavailable_body"
        case mapGuideCategoryA11y = "map.guide.category_a11y"
        case mapHistoryQuickNav = "map.history.quick_nav"
        case mapHistoryTeleportBackA11y = "map.history.teleport_back_a11y"
        case mapHistoryTeleportForwardA11y = "map.history.teleport_forward_a11y"
        case mapHistoryVisitedSection = "map.history.visited_section"
        case mapHistoryEmpty = "map.history.empty"
        case mapHistoryEmptyHint = "map.history.empty_hint"

        // MARK: - Grid Search

        case searchTitle = "search.title"
        case searchCategoryA11y = "search.category_a11y"
        case searchClearTextA11y = "search.clear_text_a11y"
        case searchTabButtonA11y = "search.tab_button_a11y"
        case searchSearchingProgress = "search.searching_progress"
        case searchEmptyPlaces = "search.empty.places"
        case searchEmptyPeople = "search.empty.people"
        case searchEmptyEvents = "search.empty.events"
        case searchEmptyGroups = "search.empty.groups"
        case searchEmptyClassifieds = "search.empty.classifieds"
        case searchEmptyLandSales = "search.empty.land_sales"
        case searchMaturityRestrictedA11y = "search.maturity.restricted_a11y"
        case searchFiltersButton = "search.filters.button"
        case searchFiltersButtonActive = "search.filters.button_active"
        case searchFiltersButtonA11y = "search.filters.button_a11y"
        case searchFiltersButtonActiveA11y = "search.filters.button_active_a11y"
        case searchFiltersTitle = "search.filters.title"
        case searchFiltersReset = "search.filters.reset"
        case searchFiltersApply = "search.filters.apply"
        case searchFiltersCategory = "search.filters.category"
        case searchFiltersDate = "search.filters.date"
        case searchFiltersLandType = "search.filters.land_type"
        case searchFiltersSortBy = "search.filters.sort_by"
        case searchFiltersSortAscending = "search.filters.sort_ascending"
        case searchFiltersMaxPrice = "search.filters.max_price"
        case searchFiltersMinArea = "search.filters.min_area"
        case searchFiltersNoLimit = "search.filters.no_limit"
        case searchPaginationPrevious = "search.pagination.previous"
        case searchPaginationNext = "search.pagination.next"
        case searchPaginationPageIndicator = "search.pagination.page_indicator"
        case searchPaginationPreviousA11y = "search.pagination.previous_a11y"
        case searchPaginationNextA11y = "search.pagination.next_a11y"
        case searchGroupMembersCount = "search.group.members_count"
        case searchGroupFeeLabel = "search.group.fee_label"
        case searchGroupFreeToJoin = "search.group.free_to_join"
        case searchGroupInviteOnly = "search.group.invite_only"
        case searchGroupSummaryRow = "search.group.summary_row"
        case searchInspectorPlaceTitle = "search.inspector.place_title"
        case searchInspectorPersonTitle = "search.inspector.person_title"
        case searchInspectorEventTitle = "search.inspector.event_title"
        case searchInspectorGroupTitle = "search.inspector.group_title"
        case searchInspectorClassifiedTitle = "search.inspector.classified_title"
        case searchInspectorLandTitle = "search.inspector.land_title"
        case searchInspectorRegion = "search.inspector.region"
        case searchInspectorRating = "search.inspector.rating"
        case searchInspectorLandingPoint = "search.inspector.landing_point"
        case searchInspectorArea = "search.inspector.area"
        case searchInspectorPrice = "search.inspector.price"
        case searchInspectorPricePerSqm = "search.inspector.price_per_sqm"
        case searchInspectorListingFee = "search.inspector.listing_fee"
        case searchInspectorParcel = "search.inspector.parcel"
        case searchInspectorSaleType = "search.inspector.sale_type"
        case searchInspectorAuction = "search.inspector.auction"
        case searchInspectorForSale = "search.inspector.for_sale"
        case searchInspectorUsername = "search.inspector.username"
        case searchInspectorStatus = "search.inspector.status"
        case searchInspectorRelationship = "search.inspector.relationship"
        case searchInspectorCategory = "search.inspector.category"
        case searchInspectorTime = "search.inspector.time"
        case searchInspectorDuration = "search.inspector.duration"
        case searchInspectorDurationMinutes = "search.inspector.duration_minutes"
        case searchInspectorCoverCharge = "search.inspector.cover_charge"
        case searchActionTeleportToPlace = "search.action.teleport_to_place"
        case searchActionTeleportToPlaceA11y = "search.action.teleport_to_place_a11y"
        case searchActionViewProfile = "search.action.view_profile"
        case searchActionViewProfileA11y = "search.action.view_profile_a11y"
        case searchActionTeleportToEvent = "search.action.teleport_to_event"
        case searchActionTeleportToEventA11y = "search.action.teleport_to_event_a11y"
        case searchActionTeleportToClassified = "search.action.teleport_to_classified"
        case searchActionTeleportToClassifiedA11y = "search.action.teleport_to_classified_a11y"
        case searchActionTeleportToLand = "search.action.teleport_to_land"
        case searchActionTeleportToLandA11y = "search.action.teleport_to_land_a11y"

        // MARK: - Chrome, Docked Session & Shell Extras

        case chromeTopbarBalanceA11y = "chrome.topbar.balance_a11y"
        case chromeTopbarAppearanceA11y = "chrome.topbar.appearance_a11y"
        case chromeTopbarAccountMenuA11y = "chrome.topbar.account_menu_a11y"
        case chromeTopbarMoreActionsA11y = "chrome.topbar.more_actions_a11y"
        case shellCommonAdd = "shell.common.add"
        case shellCommonDelete = "shell.common.delete"
        case shellCommonEdit = "shell.common.edit"
        case shellCommonGo = "shell.common.go"
        case shellCameraReplace = "shell.camera.replace"
        case shellGroupsJoin = "shell.groups.join"
        case shellInventoryRename = "shell.inventory.rename"
        case shellInventoryMoveToTrash = "shell.inventory.move_to_trash"
        case shellInventoryDeletePermanently = "shell.inventory.delete_permanently"
        case shellTextModeLandmarkName = "shell.text_mode.landmark_name"
        case shellTextModeDescriptionOptional = "shell.text_mode.description_optional"
        case shellDockedPanelUnavailable = "shell.docked.panel_unavailable"
        case shellDockedPanelUnavailableReason = "shell.docked.panel_unavailable_reason"
        case shellDockedClosePanel = "shell.docked.close_panel"
        case shellDockedPanelsA11y = "shell.docked.panels_a11y"
        case shellDockedZen = "shell.docked.zen"
        case shellDockedEnterZen = "shell.docked.enter_zen"
        case shellDockedExitZen = "shell.docked.exit_zen"
        case shellDockedLayoutPackA11y = "shell.docked.layout_pack_a11y"
        case shellDockedMorePanelsA11y = "shell.docked.more_panels_a11y"
        case shellDockedSessionOptionsA11y = "shell.docked.session_options_a11y"
        case shellDockedZenLayoutA11y = "shell.docked.zen_layout_a11y"
        case shellDockedGroupsButton = "shell.docked.groups_button"
        case shellDockedIm = "shell.docked.im"
        case shellDockedNotAvailableSection = "shell.docked.not_available_section"
        case shellDockedNotWiredReason = "shell.docked.not_wired_reason"
        case shellDockedUnavailableRowA11y = "shell.docked.unavailable_row_a11y"
        case shellActionTeleportHome = "shell.action.teleport_home"
        case shellSectionLayoutSession = "shell.section.layout_session"
        case shellSectionGraphicsRendering = "shell.section.graphics_rendering"
        case shellSectionControlsWorld = "shell.section.controls_world"
        case shellSectionChatPrivacy = "shell.section.chat_privacy"
        case shellSectionSystemDiagnostics = "shell.section.system_diagnostics"
        case shellSectionAppearanceInterface = "shell.section.appearance_interface"
        case shellSectionWorldAvatar = "shell.section.world_avatar"
        case shellSectionCommunicationPrivacy = "shell.section.communication_privacy"
        case shellSectionToolsAutomation = "shell.section.tools_automation"
        case shellSectionAccountCommerce = "shell.section.account_commerce"
        case shellNotificationsTitle = "shell.notifications.title"
        case shellNotificationsSectionCount = "shell.notifications.section_count"
        case shellNotificationsMarkAllRead = "shell.notifications.mark_all_read"
        case shellNotificationsLiveProtocolNotice = "shell.notifications.live_protocol_notice"
        case shellSettingsToolsTitle = "shell.settings_tools.title"
        case shellNotAvailableYet = "shell.not_available_yet"
    }

    private static let missingSentinel = "\u{FFFF}__LP_MISSING_L10N_KEY__\u{FFFF}"

    /// Raw `Localizable.xcstrings` contents, loaded once. Only
    /// reachable under SwiftPM, where `Package.swift` copies the
    /// catalog into the `LinkpointCore` resource bundle; in the
    /// Xcode app target the compiled catalog in `Bundle.main`
    /// always resolves first and this stays nil/unused.
    private static let rawCatalogStrings: [String: Any]? = {
        #if SWIFT_PACKAGE
            guard let url = Bundle.module.url(
                      forResource: "Localizable", withExtension: "xcstrings"
                  ),
                  let data = try? Data(contentsOf: url),
                  let root = try? JSONSerialization.jsonObject(with: data)
                  as? [String: Any],
                  let strings = root["strings"] as? [String: Any]
            else { return nil }
            return strings
        #else
            return nil
        #endif
    }()

    /// Extracts `key` for `locale` from the raw catalog copy,
    /// walking the same candidates as the `.lproj` lookup and
    /// ending at `"en"`. Handles plain `stringUnit` entries and
    /// plural variations (`other` preferred). Nil when the raw
    /// catalog is unavailable (app target) or the key is absent.
    static func rawCatalogString(_ key: String, locale: Locale) -> String? {
        guard let entry = rawCatalogStrings?[key] as? [String: Any],
              let localizations = entry["localizations"] as? [String: Any]
        else { return nil }
        for candidate in localizationCandidates(for: locale) {
            guard let node = localizations[candidate] as? [String: Any]
            else { continue }
            if let unit = node["stringUnit"] as? [String: Any],
               let value = unit["value"] as? String {
                return value
            }
            if let variations = node["variations"] as? [String: Any],
               let plural = variations["plural"] as? [String: Any] {
                for category in ["other", "one"] {
                    if let branch = plural[category] as? [String: Any],
                       let unit = branch["stringUnit"] as? [String: Any],
                       let value = unit["value"] as? String {
                        return value
                    }
                }
            }
        }
        return nil
    }

    /// Extracts the plural variation of `key` for `count` from
    /// the raw catalog copy, selecting the CLDR category for the
    /// language of the localization actually found (candidate
    /// walk as in `rawCatalogString`), then `other` and the
    /// remaining categories as fallbacks. Nil when the raw
    /// catalog is unavailable (app target: the compiled
    /// `.stringsdict` selects the category) or the entry has no
    /// plural variations.
    private static func rawCatalogPluralString(
        _ key: String, locale: Locale, count: Int
    ) -> String? {
        guard let entry = rawCatalogStrings?[key] as? [String: Any],
              let localizations = entry["localizations"] as? [String: Any]
        else { return nil }
        for candidate in localizationCandidates(for: locale) {
            guard let node = localizations[candidate] as? [String: Any],
                  let variations = node["variations"] as? [String: Any],
                  let plural = variations["plural"] as? [String: Any]
            else { continue }
            let category = pluralCategory(
                for: count, localeIdentifier: candidate
            )
            var order = [category, "other", "one", "few", "many", "two", "zero"]
            order = order.enumerated().filter {
                order.firstIndex(of: $0.element) == $0.offset
            }.map(\.element)
            for name in order {
                if let branch = plural[name] as? [String: Any],
                   let unit = branch["stringUnit"] as? [String: Any],
                   let value = unit["value"] as? String {
                    return value
                }
            }
        }
        return nil
    }

    /// Resolves the `.lproj` sub-bundle matching `locale` inside
    /// `bundle`, walking exact identifier -> hyphenated form ->
    /// primary language subtag -> `"en"` -> `bundle`.
    static func localizedBundle(for locale: Locale, in bundle: Bundle = .main) -> Bundle {
        for candidate in localizationCandidates(for: locale) {
            if let path = bundle.path(forResource: candidate, ofType: "lproj"),
               let subBundle = Bundle(path: path) {
                return subBundle
            }
        }
        return bundle
    }

    /// Candidate `.lproj` directory names in priority order for
    /// `locale`, always ending with `"en"` as the base fallback.
    static func localizationCandidates(for locale: Locale) -> [String] {
        let raw = locale.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.replacingOccurrences(of: "_", with: "-")
        var candidates: [String] = []
        func appendUnique(_ value: String) {
            guard !value.isEmpty, !candidates.contains(value) else { return }
            candidates.append(value)
        }
        appendUnique(raw)
        appendUnique(normalized)
        if case .canonical(let canonicalTag) = LocalePackCatalogPolicy.normalize(normalized) {
            appendUnique(LocalePackCatalogPolicy.bundleLocalization(forCanonicalTag: canonicalTag))
        }
        let parts = normalized.split(separator: "-").map(String.init)
        if parts.count > 1 {
            var prefix = parts
            while prefix.count > 1 {
                prefix.removeLast()
                appendUnique(prefix.joined(separator: "-"))
            }
        }
        if let first = parts.first {
            appendUnique(first.lowercased())
        }
        appendUnique("en")
        return candidates
    }

    /// Resolves a typed `CoreKey` using the supplied SwiftUI or
    /// bridge `Locale`, then applies `{placeholder}` substitutions.
    static func string(
        _ key: CoreKey,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        string(key.rawValue, locale: locale, bundle: bundle, placeholders: placeholders)
    }

    /// Resolves a catalog key string using `locale` (never the OS
    /// process locale), then applies `{placeholder}` substitutions.
    static func string(
        _ key: String,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        var resolved: String
        let lprojBundle = localizedBundle(for: locale, in: bundle)
        let fromLproj = lprojBundle.localizedString(
            forKey: key,
            value: missingSentinel,
            table: nil
        )
        if fromLproj != missingSentinel {
            resolved = fromLproj
        } else {
            #if canImport(Darwin)
                resolved = String(
                    localized: String.LocalizationValue(key),
                    table: nil,
                    bundle: bundle,
                    locale: locale
                )
            #else
                resolved = bundle.localizedString(forKey: key, value: key, table: nil)
            #endif
        }
        if resolved == key,
           let raw = rawCatalogString(key, locale: locale) {
            // Bundle lookup missed (SwiftPM test runner: no
            // compiled catalog in Bundle.main) — resolve from
            // the copied raw catalog instead of returning the key.
            resolved = raw
        }
        if placeholders.isEmpty {
            return resolved
        }
        return substitutePlaceholders(resolved, values: placeholders)
    }

    /// Resolves a String Catalog plural variation key for `count`
    /// using `locale` (never the OS process locale).
    static func plural(
        _ key: CoreKey,
        count: Int,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        plural(key.rawValue, count: count, locale: locale, bundle: bundle, placeholders: placeholders)
    }

    /// Resolves a String Catalog plural variation key string for
    /// `count` using `locale`, formatting `%lld` / `%1$lld` via
    /// the `.lproj` `.stringsdict` table compiled from
    /// `Localizable.xcstrings`.
    static func plural(
        _ key: String,
        count: Int,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:],
        additionalArguments: [Int64] = [],
        stringArguments: [String] = [],
        countPosition: Int = 1
    ) -> String {
        let template: String
        if let raw = rawCatalogPluralString(
            key, locale: locale, count: count
        ) {
            // SwiftPM test runner: no compiled catalog, so the
            // `.lproj` stringsdict lookup below cannot select a
            // plural category; resolve the CLDR category from
            // the copied raw catalog instead (the plain
            // `string(...)` fallback always prefers `other`,
            // which rendered "1 seconds" — simulator CI on
            // 8bc0c57e, 4725 tests / 1 failure).
            template = raw
        } else {
            let lprojBundle = localizedBundle(for: locale, in: bundle)
            let format = lprojBundle.localizedString(
                forKey: key,
                value: missingSentinel,
                table: nil
            )
            if format != missingSentinel {
                template = format
            } else {
                template = string(key, locale: locale, bundle: bundle)
            }
        }
        // `additionalArguments` feeds positional specifiers
        // past the plural count (e.g. cache bucket
        // hits/misses: `%lld` hits, `%2$lld` misses);
        // `stringArguments` feeds the `%@` specifiers after
        // those (e.g. chat announcement sender/body:
        // `%1$lld` count, `%2$@` sender, `%3$@` body).
        // Positional order: count, numeric extras, strings
        // by default. countPosition > 1 keeps template
        // order when the quantity is not %1$lld (studio-
        // plan plurals: leading %1$lld, quantity %2$lld);
        // the count still selects the plural category.
        var numericArguments = additionalArguments
        numericArguments.insert(
            Int64(count),
            at: min(max(countPosition - 1, 0),
                    numericArguments.count)
        )
        var formatArguments: [CVarArg] =
            numericArguments.map { $0 as CVarArg }
        formatArguments += stringArguments.map { $0 as CVarArg }
        let formatted = String(
            format: template,
            locale: locale,
            arguments: formatArguments
        )
        if placeholders.isEmpty {
            return formatted
        }
        return substitutePlaceholders(formatted, values: placeholders)
    }

    /// CLDR cardinal plural category for all 11 canonical locales
    /// declared in `LocalePackCatalogPolicy`:
    /// - `ja`, `ko`, `zh` (`zh-CN`, `zh-Hans`): `"other"`
    /// - `en`, `de`: `1` -> `"one"`, otherwise `"other"`
    /// - `fr`, `pt` (`pt-BR`): `0, 1` -> `"one"`, non-zero multiples of 1,000,000 -> `"many"`, otherwise `"other"`
    /// - `es`, `it`: `1` -> `"one"`, non-zero multiples of 1,000,000 -> `"many"`, otherwise `"other"`
    /// - `ru`: `one` (`%10==1 && %100!=11`), `few` (`%10 in 2...4 && %100 not in 12...14`),
    ///   `many` (`%10==0 || %10 in 5...9 || %100 in 11...14`), otherwise `"other"`
    /// - `ar`: `0` -> `"zero"`, `1` -> `"one"`, `2` -> `"two"`, `%100 in 3...10` -> `"few"`,
    ///   `%100 in 11...99` -> `"many"`, otherwise `"other"`
    static func pluralCategory(for count: Int, localeIdentifier: String) -> String {
        let primary = localeIdentifier
            .replacingOccurrences(of: "_", with: "-")
            .split(separator: "-")
            .first?
            .lowercased() ?? "en"
        let n = abs(count)
        switch primary {
        case "ja", "ko", "zh":
            return "other"
        case "fr", "pt":
            if n == 0 || n == 1 {
                return "one"
            }
            if n % 1_000_000 == 0 {
                return "many"
            }
            return "other"
        case "es", "it":
            if n == 1 {
                return "one"
            }
            if n != 0, n % 1_000_000 == 0 {
                return "many"
            }
            return "other"
        case "ru":
            let mod10 = n % 10
            let mod100 = n % 100
            if mod10 == 1, mod100 != 11 {
                return "one"
            }
            if (2 ... 4).contains(mod10), !(12 ... 14).contains(mod100) {
                return "few"
            }
            if mod10 == 0 || (5 ... 9).contains(mod10) || (11 ... 14).contains(mod100) {
                return "many"
            }
            return "other"
        case "ar":
            if n == 0 {
                return "zero"
            }
            if n == 1 {
                return "one"
            }
            if n == 2 {
                return "two"
            }
            let mod100 = n % 100
            if (3 ... 10).contains(mod100) {
                return "few"
            }
            if (11 ... 99).contains(mod100) {
                return "many"
            }
            return "other"
        default:
            return n == 1 ? "one" : "other"
        }
    }

    /// Formats the System default picker row with balanced
    /// parentheses: `"<System language> (<Native name> (<code>))"`.
    static func systemDefaultRowLabel(
        systemDefaultText: String,
        nativeName: String,
        code: String
    ) -> String {
        "\(systemDefaultText) (\(nativeName) (\(code)))"
    }

    /// Single-pass `{token}` placeholder substitution.
    ///
    /// Replaces `{key}` with `values[key]` whenever `key` is
    /// present in `values`. Unknown placeholders stay literal
    /// (never blank, never dropped), and replacement values are
    /// never re-scanned so a user string containing `{status}` or
    /// `{name}` cannot trigger recursive substitution.
    static func substitutePlaceholders(
        _ template: String,
        values: [String: String]
    ) -> String {
        guard !values.isEmpty, template.contains("{") else {
            return template
        }
        var result = ""
        result.reserveCapacity(template.count)
        var index = template.startIndex
        while index < template.endIndex {
            let ch = template[index]
            if ch == "{" {
                let nameStart = template.index(after: index)
                if let closeIndex = template[nameStart...].firstIndex(of: "}") {
                    let tokenName = String(template[nameStart ..< closeIndex])
                    if !tokenName.isEmpty,
                       !tokenName.contains("{"),
                       let replacement = values[tokenName] {
                        result.append(replacement)
                        index = template.index(after: closeIndex)
                        continue
                    }
                }
            }
            result.append(ch)
            index = template.index(after: index)
        }
        return result
    }
}

/// Render-time placeholder substitution helpers for all catalog
/// tokens (`{name}`, `{reason}`, `{status}`, `{destination}`,
/// `{state}`, `{amount}`, `{target}`).
/// Note: `String.substitutingPlaceholders(_:)` is defined as `public` in
/// `Linkpoint/LocalizedStrings.swift`.
extension String {
    /// Typed convenience for substituting one or more standard
    /// catalog placeholders safely at render time.
    func substituting(
        name: String? = nil,
        reason: String? = nil,
        status: String? = nil,
        destination: String? = nil,
        state: String? = nil,
        amount: String? = nil,
        target: String? = nil
    ) -> String {
        var values: [String: String] = [:]
        if let name { values["name"] = name }
        if let reason { values["reason"] = reason }
        if let status { values["status"] = status }
        if let destination { values["destination"] = destination }
        if let state { values["state"] = state }
        if let amount { values["amount"] = amount }
        if let target { values["target"] = target }
        return substitutingPlaceholders(values)
    }

    func substitutingName(_ name: String) -> String {
        substitutingPlaceholders(["name": name])
    }

    func substitutingReason(_ reason: String) -> String {
        substitutingPlaceholders(["reason": reason])
    }

    func substitutingStatus(_ status: String) -> String {
        substitutingPlaceholders(["status": status])
    }

    func substitutingDestination(_ destination: String) -> String {
        substitutingPlaceholders(["destination": destination])
    }

    func substitutingState(_ state: String) -> String {
        substitutingPlaceholders(["state": state])
    }

    func substitutingAmount(_ amount: String) -> String {
        substitutingPlaceholders(["amount": amount])
    }

    func substitutingTarget(_ target: String) -> String {
        substitutingPlaceholders(["target": target])
    }
}
