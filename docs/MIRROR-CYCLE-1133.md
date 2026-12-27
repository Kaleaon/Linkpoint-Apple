# Mirror cycle 1133 (iOS): offer banner label alignment

Queued from c1132: the drawer card adopted the s2045
RlvaOfferNameRedactionPolicy, but the pending-offers
banner still anonymised through shownamesDisplaySender
(hardcoded "Resident", blank sender "Unknown") while
its body used a dash fallback.

Landed: PendingOffersBannerView.displaySender and
PendingOfferBodyView.displaySender both route through
RlvaOfferNameRedactionPolicy.offerDisplaySender with
the localized system_dialog_anonymous_resident label
(catalog key from c1132) and the view's Environment
locale. A scripted-object (task) inventory sender
keeps its object name; a blank/whitespace sender now
shows the policy dash in banner and body alike.
Banner, body, VoiceOver announcement and drawer card
therefore show one anonymous label under
@shownames=n. Touch targets, single-window layout
and safe areas unchanged. shownamesDisplaySender
remains for group-notice meta lines, which are not
offers. Stale policy comment (no catalog key) fixed.

UNVERIFIED-ON-APPLE (no Xcode on this host).
