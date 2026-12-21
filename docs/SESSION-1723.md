# Session 1723 - contact delete affordance i18n

CI f74af075 Lint completed/failure, Swift Lint queued,
Appetize pending; 502deeac Lint+Swift Lint
completed/failure, Appetize queued. Android
9c445c10..8c738082 (122, mostly Stitch merges; one
i18n e32c4bef contact delete content description).

Mirrored e32c4bef: catalog
shell.contacts.delete_contact_name_a11y 1 key x11
verbatim Android social_contacts_delete_cd
(%1$s -> {name}, 6187 -> 6188, pre-existing
unchanged), typed
L10n.Shell.Contacts.deleteContactNameA11y + allKeys,
ContactsDeleteLabels seam (English degradation).
iOS local-only contacts were swipe-delete only
(onDelete) with no visible delete affordance; the
row now also carries a 44 pt trash button for
exactly that scope (local-only, never grid friends
whose local entry is just a note), labelled with
the name-specific localized description in the
in-app locale, identifier contact_delete_<id>
(Android contact_delete_<id>). Swipe-delete stays.

UNVERIFIED-ON-APPLE (no Xcode here).
