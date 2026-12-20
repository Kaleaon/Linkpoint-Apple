# Mirror cycle 806 (iOS) — landed cycle 809

Android 68b42f63 parcel stream status labels 6x11, staged cycle 806 under the s1624 lock, landed cycle 809 on eb5b93b8 (s1628 complete, lock clear). ParcelStreamStatusLabels + localizedStatusLabel mirror Android precedence (disabled first, error message wins, loading=connecting); SoundSettingsView resolves the six keys in the view locale with enabled = parcelStreamEnabled && !mainMuted; Data-Saver branch unchanged. Ducked/detailed pausedByFocus keep English detail (no Android string) — queued. Apple ba46bc63..eb5b93b8 (Experiences UI/a11y) is iOS-origin, nothing mirrored out. Android a9d51b36..6d03a6f5 clipboard-paste i18n / AO reconnect queued behind c808 buy-land stage.

UNVERIFIED-ON-APPLE (no Xcode; disk 50 GB below floor, in-memory only).
