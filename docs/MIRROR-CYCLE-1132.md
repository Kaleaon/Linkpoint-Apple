# Mirror cycle 1132 (iOS) - offer card redaction host

Session 2045 landed RlvaOfferNameRedactionPolicy with
host adoption owed; the offers banner already redacted
via shownamesDisplaySender (legacy "Resident" label),
but the notification drawer card rendered item.subtitle
verbatim and no anonymous-resident catalog key existed.

Landed: NotificationCardRowView.cardSubtitle routes the
drawer subtitle through
RlvaOfferNameRedactionPolicy.notificationCardSubtitle
with hideNames from RlvaUiGateDecision over
commerceInventoryStore.rlvaRestrictions (the banner's
gate source) and the localized anonymous label;
blank stays blank so the row still hides. Catalog key
system_dialog_anonymous_resident added to
Localizable.xcstrings (6528 -> 6529 keys), values
verbatim from Android strings.xml at 45bb7970 for
ar/de/en/es/fr/it/ja/ko/pt-BR/zh-Hans; ru supplied
(Один из жителей) as Android has no values-ru entry
for this key.

Still owed: banner/body label alignment to the policy
label (shownamesDisplaySender hardcodes "Resident",
banner blank fallback "Unknown" vs policy dash),
reconnect watermark host wiring (s2046), conference
invitation OfferKind, on-device proof.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica + catalog JSON checks only.
