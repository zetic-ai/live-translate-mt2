# Live Translate MT2

An on-device Hy-MT2 translation demo for iOS and Android. Both apps use the
platform speech-recognition service for streaming transcription and Melange
`1.10.0` for `SJ_zetic/Hy-MT2-1.8B` translation.

## Language and privacy notes

- The speak-language picker defaults to the device's preferred language and
  can be changed independently from the translation target.
- Hy-MT2 exposes its complete 38-language target catalogue.
- Apple Speech and Android `SpeechRecognizer` support, availability, and
  whether recognition stays on-device depend on the OS, device, installed
  language packs, and selected speech service. The app checks availability and
  shows an actionable status when a selected language is unavailable.
- Translation runs through the configured Melange model. Speech recognition is
  not represented as guaranteed on-device or offline.

## UX

- The current translation card and source text both scroll instead of clipping
  long utterances.
- Confirmed utterances are added once to recent history; revisable partials
  update only the current translation.
- The UI uses a white background, high-contrast foreground content, and the
  iOS safe area / Android system bars.

## Setup

Set a Melange personal key locally. Never commit it.

### iOS

```bash
cp PersonalKey.xcconfig.example PersonalKey.xcconfig
xcodegen generate
```

Build with a physical iPhone selected for microphone and speech testing:

```bash
xcodebuild build -project LiveTranslateHyMT2.xcodeproj \
  -scheme LiveTranslateHyMT2 -destination generic/platform=iOS \
  CODE_SIGNING_ALLOWED=NO
```

### Android

Add `MLANGE_PERSONAL_KEY` to your user Gradle properties, then run:

```bash
cd android
./gradlew :app:assembleDebug
```
