# Mirror cycle 870 (iOS): object sale-type label i18n

Android 06d02979..1aa3f431 localized the object
sale-type label (Original/Copy/Contents/Not for sale)
in the buy subtitle and world action sheet, reusing
the inventory_properties_sale_* resources already in
all 11 locales; the core English label stays as
debug/fallback. Apple df3c6d19..e962147d was s1703
region rating; s1704 then landed region flags
539df3e5 and queued these raw iOS sites.

- ObjectSaleTypeLabels appended to
  ShoppingSheetsPolicy.swift: resolves the existing
  typed L10n.Shell.BuildStudio.saleNone/saleOriginal/
  saleCopy/saleContents keys (catalog x11 since
  s1687, no new keys), English defaults byte-identical
  to ObjectBuySheetLogic.saleTypeLabel, per-field
  degradation, unknown codes take not-for-sale.
- DockedPanelHostViews binds it in the in-app locale:
  buy-sheet subtitle (object interaction + area
  search) and object-details sale row (saleMetadata /
  effectiveMetadata / properties branches).
- Queued, disclosed: WorldPickActionPolicy /
  WorldViewportHostView resolved label and
  CapabilityGateways / WorldToolsBridgeModels model
  labels carry no locale; localize at their view
  binding. Android else-branch key
  inventory_properties_for_sale has no iOS catalog
  entry and is unreachable at the guarded sites;
  not-for-sale reuses sale_none as in s1687.
- 4 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
