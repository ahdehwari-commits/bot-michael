# Michael Balochi Brain — implementation contract

## Goal and scope

A genuinely independent, offline Makrani Balochi **language-teaching** engine inside Michael. The user confirmed that this feature is only for language education, not general-purpose chat.

The model must:
- translate/express Persian prompts naturally in Makrani Balochi;
- understand learner-written Balochi and continue a short lesson conversation;
- explain Balochi meanings in Persian when requested;
- identify and correct learner mistakes using teacher-approved examples;
- retain approved teaching examples locally.

Do not substitute a dictionary, TTS voice, ASR, or host/cloud LLM and call it a language brain.

## Compact-model strategy

- Prioritize a task-specific encoder-decoder/text-to-text model over a multi-billion-parameter general chat model.
- Initial parameter target: approximately 50M–150M, treated as an experimental engineering target, not a proven quality guarantee.
- A larger model may be used as a Windows-only teacher for distillation if already available; never require it on the phone.
- Train with explicit task prefixes for Persian-to-Makrani, Makrani-to-Persian, Balochi learner replies, and correction/explanation.
- If the compact model fails native-review quality gates, compare a somewhat larger baseline rather than shipping bad language output.
- Keep the model's scope narrow: no coding, general knowledge, web search, or unrelated assistant abilities.

## Component boundaries

- Plugin `org.michael.plugins.balochibrain`: owns the language-learning conversation, lesson modes, dialect/script settings, teacher-confirmed local examples, retrieval and user-facing status.
- Native Android inference service: owns model loading, tokenization, generation, cancellation, memory checks and model status. The JS plugin sandbox cannot load native model weights.
- Model pack: optional separately installed asset; never downloaded automatically and never embedded in the base APK by default.
- ASR: separate offline speech-to-text model/service, deferred until text learning works.
- TTS: separate offline Makrani speech synthesis model/service, deferred until text learning works. The Balochi voice is scoped to the Balochi lesson session and must not replace Michael's normal Ganji voice.
- Offline Core: system-wide network policy belongs in the native host, not in a normal JS plugin.

## Required native host API

A future host API should expose a narrow, capability-gated interface equivalent to:

- `localModel.status()` → installed model ID, version, license, asset size, runtime, memory estimate, readiness.
- `localModel.generate({modelId, task, prompt, history, examples, maxTokens, temperature})` → generated text and timing/usage diagnostics.
- `localModel.cancel(requestId)`.
- `localModel.installVerifiedAsset({assetId, source, sha256, signature})` only after explicit user confirmation and trusted signature verification.
- `localModel.removeAsset({assetId})` with confirmation.
- No arbitrary URL, shell, filesystem path, or network access from plugin JavaScript.

The current plugin API does not expose these methods. Do not simulate their success or silently call the remote chat endpoint.

## Teaching-data lifecycle

- User corrections are stored locally with dialect, script, task, prompt, model answer, approved answer, timestamp and provenance.
- Only user-approved examples enter retrieval/training datasets.
- Keep conflicting dialect variants as separate attributed examples; do not overwrite them silently.
- The runtime may retrieve approved examples immediately. Updating model weights is a separate, explicit training/release process.
- Export/import of teaching data must remain local and user-controlled.

## Model acceptance gates

Before selecting or shipping a model, verify:
1. Model card, exact architecture, tokenizer and task format.
2. License permits intended use and redistribution of quantized weights.
3. Real model artifact and exact download size.
4. Android ARM64 runtime compatibility and native library size.
5. Peak RAM, cold-start time and generation latency on the actual Galaxy A55.
6. Makrani dialect quality on a held-out set approved by a native reviewer.
7. Fully offline operation after installation, including no telemetry or update checks.

## Current delivery boundary

The plugin workflow and manifest are implemented in this branch. The compact trained model, native inference runtime/API, model weights, offline ASR/TTS models, signed installable package and APK are not yet delivered. No model download or paid service is started by this branch.
