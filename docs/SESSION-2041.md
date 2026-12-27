# Session 2041 - Winamp LED header EQ reserve

Android 883c9968..4de06470 (ahead 31, merge-heavy):
384a2ad3 reserves the Winamp spectrum-EQ width ahead
of the header row, trims the readout end padding to
micro spacing, and uppercases title/subtitle in the
active UI locale. iOS had no reserved-leading-width
or LED-header policy (search 0).

Landed: WinampLedHeaderLayoutPolicy in
SheetPaneTitlePolicy.swift - EQ 24/52 pt by compact
strip, end padding 4/8, reserved leading width
28/60 pt and zero at ultra-compact width, inner
start padding 6/8, readout end padding = sanitised
micro spacing, title/subtitle text uppercased with
an explicit locale (blank subtitle falls back to
the status string). Winamp shell host adoption
(reserved width feed, Environment locale) queued.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
