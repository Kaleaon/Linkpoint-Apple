# Session 1416 — G-689-1 view half (2026-12-16)

CI/Appetize on bfe802bf/214f6f2f/443a5e55 still queued/pending
(Appetize bfe802bf cancelled/superseded); no new failure layer.

Landed the inventory-offer view half of G-689-1:

- Catalog gains `common.view` in all 11 locales (en View,
  fr Afficher, ja 表示, de Ansehen, es Ver, it Visualizza,
  ar عرض, ko 보기, pt-BR Ver, ru Просмотр, zh-Hans 查看) plus
  the typed `view` key beside `common.send` in LocalizedStrings.swift. No `common.view` existed in
  linkpoint-base or Linkpoint-Android, so this is iOS shell copy
  in the existing common.* family, not a base StringKey.
- `LocalizedMessageBannerControls` view action now carries
  `primaryLabelKey: "common.view"` (was nil); test updated.
- `ViewerNoticeBannerView` renders the view control only when a
  host supplies `onViewInventory`; tapping fires the host route
  then dismisses the banner, leaving the offer actionable in
  inventory. 44pt target, `viewer_notice_view_<id>` identifier.
- Both mounts route to inventory: docked root raises the
  `inventory` panel directly; the docked notices panel receives
  the route through `panelBuilders(onOpenInventory:)` following
  the existing onOpenVoiceControls/onOpenAreaSearch pattern.

UNVERIFIED-ON-APPLE (Linux sandbox; swift_balance + catalog JSON
parse only). Remaining G-689-1: inline transcript host.
