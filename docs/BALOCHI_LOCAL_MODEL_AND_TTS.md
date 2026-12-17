# Local Makrani Balochi model and voice pipeline

## Goal

Add two independent, fully offline assets to Michael in later phases:

1. **Balochi Brain language model** — learns from the human teacher and helps Michael ask, interpret, clarify and reuse teacher-confirmed Makrani examples.
2. **Makrani Balochi TTS voice** — reads Michael's Balochi responses aloud locally.

These are separate models and separate tasks. The text model does not synthesize audio; the TTS model does not replace the text model. Both are optional model packs installed separately from the base APK and only after explicit user approval.

## Sherpa-ONNX integration

The mobile project already depends on `sherpa_onnx` and the current Persian offline voice service already creates a Sherpa `OfflineTts` VITS engine. This gives Michael a native offline TTS runtime foundation.

Sherpa-ONNX is an inference/runtime engine, not a ready-made Balochi voice and not an automatic Balochi phonemizer. A future Makrani voice must be trained or adapted and exported in a Sherpa-supported TTS architecture (initial candidate: VITS/Piper-compatible ONNX). The package must contain:

- `model.onnx`: trained acoustic/TTS model exported for the selected Sherpa architecture;
- `tokens.txt`: token/phoneme inventory matching the exported model;
- `phoneme_map.json`: a versioned Makrani grapheme-to-phoneme mapping (G2P) or equivalent frontend data;
- `metadata.json`: language, dialect, script, architecture, runtime, model version, sample rate, license, training-data provenance and hashes;
- optional lexicon / pronunciation overrides and any architecture-specific supporting files.

For the initial VITS route, Michael should convert normalized Makrani text to the model's phoneme/token sequence locally, then pass pre-phonemized input to Sherpa's offline TTS API. Do not feed Balochi text into the existing Persian `piper_phonemize(... voice: 'fa')` path: that would apply Persian pronunciation rules and is not a Balochi solution.

Sherpa supports multiple offline TTS families (including VITS, Matcha, Kokoro, Kitten, ZipVoice, Pocket and Supertonic in current documentation). The actual family must be chosen based on a real Makrani model export and compatibility testing; the existing VITS implementation makes VITS the first candidate, not a guaranteed final choice.

## Voice behavior in Michael

- Keep Ganji / Persian as Michael's normal default voice.
- Makrani Balochi TTS is an optional voice profile activated only in Balochi Brain sessions or when the user explicitly requests it.
- Never replace the Persian voice preference globally.
- Load the Balochi ONNX model only when needed; unload it after the Balochi session or memory-pressure event.
- If the local Balochi voice is absent or fails its self-test, show text only. Do not use cloud TTS or silently substitute a Persian voice while claiming it is Balochi.
- Voice model pack is stored separately under app-private model storage, hash-checked and manually installed. It is not embedded in every APK.

## Text model and speech model are separate

The compact Balochi Brain model uses a local text-generation / text-to-text runtime through Model Hub. The TTS profile uses Sherpa-ONNX's OfflineTts interface. They have separate manifests, files, resource limits, versioning and acceptance tests. Future local ASR (speech-to-text) is another independent model task; Sherpa may host it too, but it is not included in this TTS profile.

## Training and acceptance gates

1. Collect Makrani speech/text only with the speaker's informed permission; document dialect, speaker consent, license and redistribution rights.
2. Normalize both Arabic-Persian and Latin scripts while preserving teacher-confirmed dialect forms.
3. Build a Makrani G2P/phoneme inventory with the teacher/native speaker; record difficult sounds and minimal pairs.
4. Train/adapt a small TTS model and export the selected Sherpa-compatible ONNX architecture plus matching tokens and frontend assets.
5. Verify exact model files, checksums, license and provenance before packaging.
6. Test pronunciation with native Makrani speakers, including names, numbers, questions, commands and long sentences.
7. Measure cold-start, synthesis latency and peak PSS/RAM on the actual Samsung A55.
8. Verify airplane-mode operation and confirm no network request is made.
9. Only then mark the profile as ready. File presence alone is not a successful TTS self-test.

## Current implementation status

- Sherpa-ONNX dependency and a Persian VITS/Piper TTS path already exist in the app.
- A typed future profile for `bal` / `makrani` using Sherpa-ONNX has been added to the host-side speech model catalog.
- The profile validator checks required files and matching metadata without downloading or executing them.
- No Makrani TTS weights, phoneme map, training corpus, trained voice, or model pack has been created or downloaded.
- The profile is **planned / not ready** until real model assets exist and pass Sherpa runtime and native-speaker tests.
- The existing Persian phonemizer must not be reused as a substitute for Makrani G2P.

## Technical references

- Sherpa-ONNX offline TTS API and model-family configuration: https://k2-fsa.github.io/sherpa/onnx/c-api/html/tts.html
- Sherpa-ONNX C API definitions for VITS and pre-phonemized generation input: https://github.com/k2-fsa/sherpa-onnx/blob/master/sherpa-onnx/c-api/c-api.h

These references describe engine capabilities; they do not establish that a Makrani model or phonemizer already exists.
