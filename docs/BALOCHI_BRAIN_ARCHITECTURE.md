# Michael Balochi Brain — implementation contract

## Goal and role

A genuinely independent, offline Makrani Balochi learning-assistance engine inside Michael.

**The human user is the teacher; Michael is the learner.** The system must help the user teach Michael efficiently. It must not act as a Balochi tutor that teaches the user.

Michael should:
- ask the user for Makrani words, phrases, sentence forms, meanings, pronunciation and usage contexts it needs to learn;
- ask focused follow-up questions when an example is ambiguous (dialect, context, politeness, spelling, pronunciation);
- accept the teacher's Balochi answer by text, and later by offline speech input;
- show its understanding back to the teacher and request confirmation or correction;
- store only teacher-confirmed knowledge locally with provenance and dialect labels;
- retrieve learned examples in later conversations and use them when responding in Makrani;
- identify gaps or contradictions in its local knowledge and ask the teacher to resolve them.

Do not build student-facing lessons, quizzes, level tests, homework, or a teaching curriculum for the human. The learning workflow exists to train/guide Michael.

## Teacher-led interaction flow

1. Michael selects a small learning question from an identified knowledge gap, e.g. "How would you naturally say this in Makrani?"
2. The user supplies the answer, explanation, pronunciation note or usage context.
3. Michael paraphrases what it understood and asks for confirmation if needed.
4. The user confirms or edits the record.
5. Only confirmed records enter the trusted local knowledge store.
6. Michael can later use the learned item in conversation; uncertain items must be marked as uncertain and must not be presented as established facts.

The teacher must be able to initiate teaching manually too, e.g. "I want to teach you a new phrase." The system should support batches/import of teacher-curated examples as well as one-at-a-time dialogue.

## Compact-model strategy

- Prioritize a task-specific compact text-to-text model over a multi-billion-parameter general chat model.
- Initial parameter target: approximately 50M–150M, an experimental target subject to actual quality and speed tests, not a proven ready checkpoint.
- A larger model may be used only as an optional Windows-side helper/teacher for preparing draft questions or distillation if already available; it is not shipped to the phone and may not replace human approval.
- Train task behavior for question generation, answer interpretation, clarification, confirmation summaries and Makrani response generation.
- Keep the model narrowly scoped to learning Makrani from its human teacher. No general knowledge, coding, web search or unrelated assistant tasks.
- A deterministic workflow/state machine can handle confirmation, record status and persistence; the neural model is reserved for language understanding and generation. This keeps the model smaller and faster.

## Component boundaries

- Plugin `org.michael.plugins.balochibrain`: owns the teacher-led learning conversation, question queue, dialect/script settings, confirmation workflow, local knowledge records and status.
- Native Android inference service: owns model loading, tokenization, generation, cancellation, memory checks and model status. The JS plugin sandbox cannot load native model weights.
- Model pack: optional separately installed asset; never downloaded automatically and never embedded in the base APK by default.
- ASR: separate offline speech-to-text model/service, later phase; speech answers must be transcribed locally.
- TTS: separate offline Makrani speech synthesis model/service, later phase. Balochi voice is scoped to this learning session and must not replace Michael's normal Ganji voice.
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

## Teacher knowledge lifecycle

Each record should contain:
- Makrani dialect/variety label, script and optional region/context;
- teacher's source phrase/meaning/pronunciation note;
- Michael's interpretation or proposed equivalent;
- confirmation status: pending / confirmed / corrected / superseded;
- provenance and timestamp;
- optional audio/transcription reference when offline speech support exists.

Only confirmed records may influence trusted retrieval or future training. Preserve variants and disagreements rather than overwriting them. User corrections are stored locally immediately after confirmation; model weight updates are separate, explicit training/release operations. The system must never pretend that adding a memory instantly retrains neural weights.

## Model acceptance gates

Before selecting or shipping a model, verify:
1. Model card, exact architecture, tokenizer and task format.
2. License permits intended use and redistribution of quantized weights.
3. Real model artifact and exact download size.
4. Android ARM64 runtime compatibility and native library size.
5. Peak RAM, cold-start time and generation latency on the actual Galaxy A55.
6. The model asks useful, focused learning questions and accurately interprets teacher replies, reviewed by the user/native teacher.
7. Learned confirmed items are retrieved accurately in later conversations.
8. Fully offline operation after installation, including no telemetry or update checks.

## Current delivery boundary

The current plugin workflow is only a foundation. The compact trained model, native inference runtime/API, model weights, offline ASR/TTS models, signed installable package and APK are not yet delivered. No model download or paid service is started by this branch.


## Local Makrani Balochi TTS

- A separate offline TTS model pack is planned for `bal` / `makrani`, using Sherpa-ONNX OfflineTts; it is not part of the language model.
- The existing Persian VITS/Piper service is the runtime reference only. Its Persian phonemizer must not be used to pronounce Makrani.
- The Balochi voice requires a compatible ONNX TTS export, matching tokens and a Makrani-specific G2P/phoneme frontend.
- Ganji remains the default Persian voice. Balochi TTS is opt-in for Balochi sessions and is loaded/unloaded on demand.
- Until a trained pack passes native-speaker and device tests, Balochi output remains text-only. No cloud fallback is allowed.
- See `docs/BALOCHI_LOCAL_MODEL_AND_TTS.md` and `mobile/lib/ai_models/michael_speech_model_catalog.dart`.
