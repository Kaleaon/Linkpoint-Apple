# Session 1684 (iOS): teleport default messages i18n

Android 4df79d87 localized the default teleport offer
("Join me") and request ("Could you send me a teleport?")
messages, prefilling its dialogs and falling back when
blanked. iOS hardcoded both as English argument defaults
in SocialChatStore (three offer sites incl. batch, one
request site) with no message dialog.

- Localizable.xcstrings: social_teleport_default_offer_
  message + social_teleport_default_request_message x11
  verbatim Android 4df79d87 strings_social.xml, textual
  sorted insertion, pre-existing entries asserted
  semantically unchanged.
- Typed L10n.Shell.Contacts.teleportDefaultOfferMessage /
  teleportDefaultRequestMessage + allKeys.
- TeleportDefaultMessageLabels appended to
  ContactSetsStore.swift (English defaults, per-field
  degradation, nil/blank -> localized default, explicit
  message passed through unchanged).
- SocialChatStore offerTeleport (both overloads),
  dispatchBatchTeleport, and requestTeleport take
  message: String? = nil + locale: Locale = .current
  (openWebLinkCaution precedent) and resolve through the
  labels; explicit-message callers are unchanged. The
  in-app locale is not threaded to the store yet, so the
  default follows the system locale — disclosed.

Queued: slash-usage 67ace9f6, share-picker e3891584,
map destination/More back 51942e02, declutter 8/5/3/11,
Gestures aea0d64b, Chat Intelligence aeaafdbe,
tombstones 7792cb5c, MCP full-control, BuildStudio
1436e802, declutter-12, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
