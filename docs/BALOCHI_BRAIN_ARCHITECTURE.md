# Michael Balochi Brain — implementation contract

## Goal

A genuinely independent, offline Makrani Balochi generative engine inside Michael. Do not substitute a dictionary, a TTS voice, ASR, or the host/cloud LLM and call it a language brain.

## Component boundaries

- Plugin `org.michael.plugins.balochibrain`: conversation ownership, dialect/script settings, teacher-confirmed local examples, retrieval, and user-facing status.
- Native Android inference service: owns model loading, tokenization, generation, cancellation, memory checks, and model status. The JS plugin sandbox cannot load native model weights.
- Model pack: optional separately installed asset; never downloaded automatically and never embedded in the base APK by default.
- ASR: separate offline speech-to-text model and service.
- TTS: separate offline Makrani speech synthesis model and service; Balochi voice is scoped to the Balochi session and must not replace Michael's normal Ganji voice.
- Offline Core: system-wide network policy belongs in the native host, not in a normal JS plugin.

## Required native host API

A future host API should expose a narrow, capability-gated interface equivalent to:

- `localModel.status()` → installed model ID, version, license, asset size, runtime, memory estimate, readiness.
- `localModel.generate({modelId, prompt, history, knowledge, maxTokens, temperature})` → generated text and timing/usage diagnostics.
- `localModel.cancel(requestId)`.
- `localModel.installVerifiedAsset({assetId, source, sha256, signature})` only after explicit user confirmation and trusted signature verification.
- `localModel.removeAsset({assetId})` with confirmation.
- No arbitrary URL, shell, filesystem path, or network access from plugin JavaScript.

The current plugin API does not expose these methods. Do not simulate their success or silently call the remote chat endpoint.

## Model acceptance gates

Before selecting or shipping a model, verify:
1. Model card, exact base model, architecture, tokenizer and chat template.
2. License permits the user's intended use and redistribution of quantized weights.
3. Real quantized artifact and exact download size.
4. Android ARM64 runtime compatibility and native library size.
5. Peak RAM and cold-start time on the actual target Galaxy A55 variant.
6. Makrani dialect quality on a held-out set, with script-specific evaluation.
7. Fully offline operation after install, including no telemetry or update checks.

A 7B label or a model card mentioning Balochi is not sufficient evidence of mobile suitability or dialect quality.

## Current delivery boundary

The plugin workflow and manifest are implemented in this branch. The native inference runtime, model weights, ASR/TTS models, signed installable package and APK are not yet delivered. No download or paid service is started by this branch.
