# NOTIFICATION-CENTER-IOS — Mirror cycle 434 (STAGED)

Target: Android PR76 merge `f8a07de4749c724f1da9a63821a3c71abd7771d4`
"Implement persistent notification center drawer, LoadURL, and
script debit caution modal" (parents d7d60550 + f5a69f3d, 15 files,
+2645/-58), read exactly via PAT gh.py GET GH_LIMIT=1000000
(STATUS 200, pinned android-f8a07de4-commit.json; Messages.kt blob
re-read at that ref for TYPING_START 41 / TYPING_STOP 42). Base
ecf69357 untouched (U-67); Apple remote 22510a82; Android head
953e3416 per brief.

## Mirrored (pure policy, iOS touch translation)
- Models: NotificationCategory ACTIONABLE/LINKS/ALERTS, Kind
  SCRIPT_PERMISSION/WEB_LINK/OFFER/SCRIPT_DIALOG/SIMULATOR_ALERT,
  Status UNREAD/READ/RESOLVED/DISMISSED/EXPIRED, full record
  fields/defaults, isActive=UNREAD|READ, isHistory=!isActive;
  PersistedNotifications(items, doNotDisturb); codec JSON
  ignore-unknown/encode-defaults, MAX_HISTORY 200 truncate on
  encode+decode, blank/undecodable -> nil; per-agent storage key
  `notifications_<agentId>` (iOS UserDefaults), account isolation.
- Wire: AlertMessage Low 134 (str1 message, optional u8 count of
  str1/str1 AlertInfo pairs, truncated pairs tolerated),
  AgentAlertMessage Low 135 (uuid, bool modal, str1),
  LoadURL Low 194 (objectName str1, objectId, ownerId,
  ownerIsGroup bool, message str1, url str1). ImDialog
  MESSAGE_BOX 1, GOTO_URL 28, FROM_TASK_AS_ALERT 31,
  FRIENDSHIP_OFFERED 38, TYPING_START 41, TYPING_STOP 42.
  EventQueue forms: AlertData/Message, Modal bool|number!=0,
  LoadURL Data{ObjectName,ObjectID,OwnerID,OwnerIsGroup,Message,
  URL} with NULL_UUID/false defaults; blank alert messages drop.
- LoadUrlValidator: trim; empty -> "Empty URL"; whitespace/control
  -> invalid-characters reason; missing scheme; malformed;
  only http/https ("Unsupported scheme '<s>' (only https and http
  are allowed)"); host required. GOTO_URL payload: NUL-terminated
  binaryBucket URL wins, else first https?://\S+ (trailing .,;)
  stripped, prompt = remainder trimmed), else (message, "").
- Script permissions: full 19-bit label table 0x0002..0x80000
  (note remapped Change Links 0x0080 etc. vs pre-PR76 labels),
  unknown -> "Script Permission (0x<hex>)"; requiresCaution =
  DEBIT 0x0002 | PRIVILEGED_DEBIT 0x80000; grant answers full
  bitmask, deny 0; audit system line "[Script Security Audit] "
  (caution) / "[Script Permissions] " + Granted/Denied + labels +
  object/owner fallbacks Scripted Object/Unknown.
- Record factories + system lines: alert (Object/Simulator Alert,
  subtitle=sender, modal, not session-bound), web link (title
  Web Link Request, sender fallback, host only when valid,
  invalid links still recorded, null senderId dropped), script
  permission (debit/elevated/request titles+bodies, ref
  perm:<task>:<item>:<questions>, session-bound, receivedAt
  timestamp), script dialog (ref dlg:<object>:<channel>:
  <receivedAt>, session-bound, blank-body fallback), offers
  (lure/teleport-request/friend/inventory/group titles, subtitles,
  bodies incl. group fee, id notif_offer:<offerId>, ref=offerId,
  session-bound only lure+teleport-request).
- Feed mutations: add prepends, dedupes by id, cap 200, newest
  first; markRead UNREAD->READ only; markAllRead; dismiss active
  only, summary ?? "Dismissed"; markWebLinkOpened any status ->
  RESOLVED/"Opened"; clearRead keeps only UNREAD; unread count;
  resolveByReference active only (offer accept RESOLVED/Accepted,
  decline DISMISSED/Declined, dialog RESOLVED "Selected: <label>"/
  "Replied", dialog dismiss DISMISSED/Dismissed, permission
  RESOLVED Granted/Denied). Restore: active session-bound ->
  EXPIRED/"Expired (previous session)"; logout -> EXPIRED/
  "Expired (logged out)", persist, then feed/unread/DND reset.
  DND persisted per account. Mute gates: LoadURL/GOTO_URL dropped
  when object muted or non-group owner muted; script
  question/dialog mute gates pre-existing; alerts unmuted (gap
  mirrored as-is).
- Drawer/bell/DND: filter tabs All/Actionable/Links/Alerts,
  empty "No notifications in <tab>", Clear Read, close; drawer
  88% width max 420, scrim 0.55, safe-area padding, 48pt targets
  (iOS sheet translation); bell badge nil/number/99+, a11y
  "Notifications[, N unread][, security warning pending]
  [, Do Not Disturb enabled]", DND bell variant, caution tint;
  bell in header all shells + compact Zen-mode bell; DND
  suppresses offers banner, script-dialog card, non-caution
  permission banner — caution modal/bell/drawer never suppressed.
- Caution modal: first caution prompt, error styling, Deny bold/
  emphasised, Grant outlined, dismiss = Deny, assertive
  announcement, "Requested: <labels>". LoadURL modal: sender,
  body, destination host + full URL, external-browser warning,
  blocked-unsafe reason, Open Link enabled only when valid,
  Cancel/dismiss leaves record, successful open marks Opened,
  failed open still dismisses unmarked (mirrored as-is).
- Cards: active-only actions; permission Grant/Deny (caution:
  Grant outlined + Deny error/bold; else Deny outlined + Grant
  filled), web link Open Link/Dismiss, offer Accept/Decline
  (+Block = mute-then-decline, never group invitation/null/self),
  dialog text-box Submit (non-empty)/Dismiss or button flow +
  Dismiss, alert Dismiss; dead live reference -> Dismiss only;
  history cards dimmed, resolution summary chip.
- Typing side fix: TYPING_START/STOP update typingPeers (null
  never tracked), non-group MESSAGE_FROM_AGENT clears peer,
  login/disconnect clear set, "<name> is typing…" indicator;
  friendship offer is dialog 38 (41 no longer creates one).
- Host state: drawerOpen + pendingWebLinkModal reset on
  disconnect/logout/account switch.

## Not mirrored / catch-up
G-434-1 s896 landing queue (...433 -> 434), needs Joe go-ahead.
G-434-2 Live wiring: base codecs/session/queues (U-67), SwiftUI
drawer sheet + bell + modals in safe areas, UserDefaults store,
external-browser open (UIApplication/SFSafariViewController
success semantics), mute/live-offer/dialog/permission correlation,
EventQueue LLSD parsing, background/lifecycle expiry on iOS
suspension (strict background limits — no Android service model).
G-434-3 Xcode/XCTest/on-device proof (UNVERIFIED-ON-APPLE).
Android gaps mirrored as-is: invalid links recorded, alerts
bypass mute, markWebLinkOpened overrides history status,
failed browser open dismisses modal, permission label remap.
