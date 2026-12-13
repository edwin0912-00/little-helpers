# tinyVoice

Keep the cursor in your draft and dictate a sentence. A small display around the MacBook notch shows when tinyVoice is listening, processing or polishing the wording.

![tinyVoice runtime overlay animation using synthetic fixture text](demo/overlay-runtime.gif)

*The [overlay renderer](Resources/OverlayRenderer/runtime.html) is driven by sample levels and text. The demo adjusts the backdrop and caption size for readability. It does not record audio.*

## During a call or while writing

- **Hold-to-dictate into any focused macOS field**: press the configured hotkey, speak a sentence, and paste cleaned text back without switching windows.
- **Speaker-grouped meeting notes**: capture meeting turns, apply custom glossary/term fixes, and export structured notes or reminders.
- **Notch status feedback**: show live audio energy and phase transitions (`recording`, `processing`, `refining`, `meeting`, `learning`) around the MacBook notch via `WKWebView` + canvas.

## Compare overlay styles

![tinyVoice three-style overlay dashboard](demo/overlay-styles.gif)

*Captured from [`Resources/OverlayRenderer/preview.html`](Resources/OverlayRenderer/preview.html) cycling between `Listening` and `Processing` with its built-in synthetic voice curve (`Liquid Shadow`, `Tide Mark`, `Elements`).*

## What is included

- Included: Swift source (`Sources/WhisperType`), `Package.swift`, `Package.resolved`, third-party license notices (`Notices/`, `Resources/THIRD_PARTY_NOTICES.txt`), and the standalone canvas overlay renderer (`Resources/OverlayRenderer/`).
- Excluded: audio recordings, model weights (Parakeet TDT v3 / Smart Turn / Silero VAD), sound assets, and signed release bundles.
- Optional network paths exist in code for external transcription/refinement; review endpoints before sending private audio.

## Try the overlay renderer locally

Open either file in a browser (no server or model download required):

```sh
open tinyVoice/Resources/OverlayRenderer/preview.html
open tinyVoice/Resources/OverlayRenderer/runtime.html
```

Static keyframes: [overlay-runtime.png](demo/overlay-runtime.png) · [overlay-styles.png](demo/overlay-styles.png)
