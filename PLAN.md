# Real-time on-device translator plan

## Product goal

Make translation feel continuous. The speaker should see recognition begin in
under a second and should never need to stop for 10–20 seconds before work
starts.

## Experience

1. Download the private Moonshine and translation models once, then listen automatically.
2. Show the current source hypothesis immediately.
3. Visually distinguish a stable phrase from words that may still change.
4. Translate stable phrases in order, even during a long monologue.
5. Keep the newest work when the device falls behind; never build a long stale
   partial-ASR queue.
6. Keep the target translation dominant, with source text and timing as
   secondary information.
7. Make language switching the most prominent control after the microphone.
8. Keep history, privacy, loading, and failure details available without
   competing with the live translation.

## Minimal interaction model

- Tap either large language pill to change it.
- The picker opens with English, Spanish, French, Portuguese, Korean, and
  Japanese as one-tap choices; search handles the full list.
- Selection applies immediately and dismisses the picker.
- Swap is one tap and is enabled only when the target language has an on-device
  ASR route.
- The main screen contains only the language pair, translated caption, live
  source text, microphone, privacy state, and optional conversation history.
- The active recognition engine appears as quiet secondary text under the
  spoken language, so capability is transparent without becoming UI clutter.

## Latency budget

| Stage | Policy | Target |
| --- | --- | --- |
| Microphone | 16 kHz mono, 20 ms frames | 20 ms |
| Speech start | Adaptive RMS VAD, 3 voiced frames | ~60 ms |
| ASR update | 640 ms hop, latest partial wins | <1 s cadence |
| Long speech | Force a stable phrase without silence | 1.8 s maximum |
| Apple ASR languages | Commit the newest stable phrase periodically | 1.4 s cadence |
| End of phrase | 700 ms VAD hangover | ~700 ms |
| Translation | Bounded two-item stable-phrase queue | No stale backlog |

These are scheduling targets. Actual encoder, decoder, and LLM inference time
depends on the iPhone and the selected Melange artifact.

## Architecture

```text
AVAudioEngine
  -> language router
     -> English: 16 kHz frames -> VAD -> Moonshine Streaming
     -> Other configured locales: Apple on-device streaming recognition
  -> partial/stable/final transcript reconciler
  -> bounded phrase commits without waiting for long silence
  -> bounded Tencent Hy-MT2 queue
  -> live caption + conversation history
```

## Language strategy

Moonshine is not one multilingual streaming model. Current official coverage is:

| Speech language | Moonshine model | App route |
| --- | --- | --- |
| English | Tiny/Small/Medium Streaming available | Private Zetic Moonshine pair |
| Spanish | Base available, not streaming | Apple on-device streaming |
| Arabic, Japanese, Korean, Mandarin, Ukrainian, Vietnamese | Language-specific non-streaming models available | Apple on-device streaming where supported |
| French, Portuguese, German, Italian | No Moonshine ASR model currently | Apple on-device streaming where supported |

Apple routes always set `requiresOnDeviceRecognition = true`; the app will not
silently fall back to cloud recognition. Exact locale availability depends on
the iPhone and installed iOS version, and the app reports an unavailable locale
clearly.

This hybrid keeps the key promise—fast, private, incremental recognition—while
using Moonshine where it actually has a streaming model. New language-specific
Zetic Moonshine deployments can replace an Apple route by changing the
corresponding `ASRModelProfile`.

## Production checks

- Confirm the private encoder/decoder tensor signatures against
  `MoonshineModelContract`.
- Test every Apple locale on the oldest supported iPhone; hide a language at
  runtime if `supportsOnDeviceRecognition` is false.
- Run a physical-device golden-audio test for short phrases, continuous speech,
  background noise, Bluetooth microphones, interruptions, and thermal pressure.
- Record P50/P95 time-to-first-text, phrase-commit latency, translation latency,
  dropped partial count, peak memory, and real-time factor.
- Add signed model/version compatibility metadata before distributing the app.
- Keep translation requests coalesced so Tencent Hy-MT2 does not compete with
  Moonshine for CPU during rapid speech.
