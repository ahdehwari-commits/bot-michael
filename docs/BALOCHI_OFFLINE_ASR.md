# Michael — Offline Makrani Balochi speech plan

## Current implementation

- The active Language Coach conversation is detected by the native host.
- While that conversation is active, the Android microphone button uses `speech_to_text` with `onDevice: true`.
- The host accepts only device-reported locale IDs whose language code is `bcc` (Southern Balochi, used for Makrani) or `bal` (Balochi).
- The app does not call `/api/transcribe`, Groq Whisper, Gemini, or any other remote recognizer in this path.
- If no matching device locale exists, the app stops with an explicit message and typed input remains available.
- Continuous wake listening is stopped during the active Balochi lesson so the general recognizer cannot silently resume in a possibly network-backed mode.

## Device-dependent limitation

`onDevice: true` requests/forces the platform's on-device recognition path. It does not ship an ASR model in the APK. The Android recognizer must expose a Balochi offline language pack. If the A55 or another phone does not expose `bcc` or `bal`, spoken Balochi cannot yet be transcribed locally on that phone; no cloud fallback is attempted.

The locale selector is unit-tested, but actual speech recognition must be tested on the target Android device with its installed offline language packs.

## Model research and selection

Candidate models were reviewed but are not automatically downloaded or bundled:

- `umairjamali/balochi-whisper-small-v3`: includes Makrani/Southern Balochi speech, but the published held-out Makrani WER is about 45.6%. This is draft transcription quality, not reliable enough to silently teach the vocabulary database. It would also require a mobile-compatible Whisper runtime and model conversion/quantization.
- `Aynkader/Balochi_STT`: a Whisper-small fine-tune whose model card describes Latin-script output; dialect/script coverage must be validated before use for Makrani Persian-Arabic script.
- `shehzadkhalid04/balochi-whisper-medium`: Arabic-script adapter based on Whisper-medium; the base model is comparatively large and the adapter alone is not a complete mobile inference package.

Model cards:
- https://huggingface.co/umairjamali/balochi-whisper-small-v3
- https://huggingface.co/Aynkader/Balochi_STT
- https://huggingface.co/shehzadkhalid04/balochi-whisper-medium

No weights are downloaded by this change. No model download, network inference, paid API, or background update is started.

## Next offline model milestone

1. Obtain a legally redistributable Makrani speech corpus with speaker consent.
2. Build a verified evaluation set from the user's own confirmed pronunciations and independent speakers.
3. Evaluate the available models on Makrani and the desired script; record WER/CER and dialect-specific errors.
4. Convert a selected model to a mobile runtime format (for example, ONNX suitable for sherpa-onnx or a compatible Whisper runtime), then quantize and benchmark on Galaxy A55.
5. Package the model as an optional, checksum-verified offline asset; never include it in the base APK unless the user explicitly chooses it.
6. Keep every ASR transcript untrusted until the human teacher confirms it. Never auto-add ASR output to the lexicon.

## Privacy and quota guarantee

For the active Balochi teacher workflow, voice input is device-only or unavailable. There is no automatic fallback to cloud transcription. Text-based teaching, confirmation, local secure conversation state, and JSON lexicon export remain offline and consume no API quota.
