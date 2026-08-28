# Live Translate MT2

The app streams the selected spoken language through the platform speech API,
translates the latest transcript with Hy-MT2, and records only confirmed
utterances in history. Translation work remains serialized so native model
calls do not overlap.

Speech recognition support and on-device behavior are supplied by the current
OS/device/service, not guaranteed by this app. The initial spoken language is
the device preference when it appears in the app catalogue; otherwise it falls
back to English with a visible status message.
