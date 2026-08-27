# Live Translate MT2 for iOS

A minimal, on-device real-time speech translator for iPhone. This edition uses
the Melange deployment `SJ_zetic/Hy-MT2-1.8B` version `1` for translation.

![Live Translate MT2 icon](Design/AppIcon-HyMT2-Master.png)

## Model pipeline

- English ASR: `realtonypark/Moonshine-Streaming-ASR-Encoder`
- English ASR decoder: `realtonypark/Moonshine-Streaming-ASR-Decoder`
- Translation: `SJ_zetic/Hy-MT2-1.8B`, version `1`
- Other configured source languages: Apple on-device speech recognition
- Runtime: ZeticMLange iOS 1.10.0

English audio is processed in streaming windows rather than waiting for a long
silence-delimited recording. Translation requests use a latest-result-wins
queue so stale partial captions do not delay newer speech.

The original HY-MT1.5 app is a separate project and bundle. This repository
contains only the Hy-MT2 edition.

## Requirements

- Xcode with iOS 16.6 or later SDK support
- A physical iPhone for microphone and representative on-device testing
- XcodeGen
- A Melange personal key with access to the three deployments listed above

## One-time setup

Generate the Xcode project and create a local key configuration:

```bash
cp PersonalKey.xcconfig.example PersonalKey.xcconfig
xcodegen generate
```

Replace the placeholder in `PersonalKey.xcconfig` with your Melange personal
key. That file is ignored by Git and must never be committed.

Open `LiveTranslateHyMT2.xcodeproj`, select your development team and physical
iPhone, then run the `LiveTranslateHyMT2` scheme. Model artifacts download into
the app's private data container on first launch.

## Build check

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild build \
  -project LiveTranslateHyMT2.xcodeproj \
  -scheme LiveTranslateHyMT2 \
  -destination generic/platform=iOS \
  CODE_SIGNING_ALLOWED=NO
```

## Speech model contract

The two Moonshine deployments use a fixed-shape contract isolated in:

- `RealTimeTranslator/Streaming/MoonshineModelContract.swift`
- `RealTimeTranslator/Streaming/ZeticMoonshineBackend.swift`

The current bridge expects:

- Encoder input: Float32 waveform, `[1, 160000]`
- Encoder output: Float32 hidden states, `[1, 500, 768]`
- Decoder inputs: Int64 token IDs `[1, 64]` and encoder hidden states
- Decoder output: Float32 logits, `[1, 64, vocabulary]`

If the deployments change, verify these shapes in Melange before updating the
contract. The audio capture, transcript stabilization, translation queue and UI
are independent of those export dimensions.

## Language routing

- English uses Moonshine Streaming ASR.
- Spanish, French, Portuguese, German, Italian, Korean, Japanese and Mandarin
  use Apple speech recognition with `requiresOnDeviceRecognition = true`.
- Hy-MT2 exposes its complete 38-language translation catalogue in
  `RealTimeTranslator/Models/Language.swift`. The spoken-language picker only
  offers languages that currently have an on-device ASR route.

Apple on-device recognition availability varies by locale and iOS installation.
The app surfaces an error instead of intentionally falling back to cloud speech
recognition when an on-device recognizer is unavailable.

## UX

- Tap either language card to switch languages.
- Use one-tap chips or search the complete language list.
- Swap languages when both directions have a local ASR route.
- Pause or resume with the central microphone control.
- Live source text and translated captions remain visible together.

See [PLAN.md](PLAN.md) for the latency budget, architecture and production
checklist.

The bundled Moonshine `tokenizer.json` originates from
`UsefulSensors/moonshine-streaming-tiny` and is used under its MIT license.

## Android

`android/` is a debug-buildable Android companion using
`com.zeticai.mlange:mlange:1.10.0` and
`ai.moonshine:moonshine-voice:0.1.5`. It uses Moonshine's official Android
`MicTranscriber` with the published English Streaming model, then sends only
completed lines to the same Hy-MT2 deployment. Hy-MT2 exposes all 38 supported
target languages. Moonshine currently publishes streaming ASR only for English,
so Android's spoken-language control is intentionally fixed to English.
