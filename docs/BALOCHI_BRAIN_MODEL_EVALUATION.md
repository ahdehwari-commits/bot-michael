# Balochi Brain — compact model selection and evaluation (2026-12-17)

## Confirmed product scope and role

This feature is **only for helping the user teach Makrani Balochi to Michael**. The human user is the teacher; Michael is the learner. It must not teach Balochi lessons to the user.

Michael needs to:
- ask the user focused questions about words, phrases, sentence patterns, meaning, pronunciation and context;
- understand the teacher's Balochi answer and any Persian explanation;
- ask concise clarifying questions where needed;
- summarize what it learned and request confirmation/correction;
- store confirmed knowledge locally and reuse it in later conversation;
- identify unknowns and ask the teacher instead of hallucinating.

Out of scope: student-facing quizzes/curriculum, general knowledge, coding, web search, broad reasoning and unrelated chat.

All processing must be offline after installation, with no cloud/API fallback, telemetry, quota use or automatic downloads.

## Compact-model direction

Prioritize a small task-specific text-to-text model, not a multi-billion-parameter general chat model.

- Initial engineering target: approximately 50M–150M parameters. This is a target to test, not a claim that a ready Makrani checkpoint exists.
- Keep confirmation, record state, question queue and local persistence deterministic in plugin/host logic. Use the model only for language understanding, useful question generation, clarification, confirmation summaries and Makrani generation.
- A 300M-class model may be retained only as a comparison baseline if the smaller model fails teacher-reviewed quality checks.
- A larger model may be used as an optional Windows-side helper or distillation teacher only if already available; no download is authorized and it is not the phone target.
- No model is selected until it can support teacher-led acquisition and reliable reuse of confirmed Makrani knowledge.

## Training behavior

Use task tags such as:
- `<ask_teacher>`: ask for a missing Makrani word/phrase/form or usage.
- `<interpret_teacher>`: understand the teacher's Balochi/Persian response.
- `<clarify>`: ask one focused follow-up about meaning, dialect, register, script or context.
- `<confirm>`: summarize the proposed knowledge and ask teacher to approve/correct it.
- `<makrani_response>`: use confirmed knowledge to respond in Makrani.
- `<identify_gap>`: detect uncertainty and ask the teacher rather than inventing an answer.

The deterministic workflow controls pending/confirmed/corrected records. Confirmed examples are retrieved locally; this is not instant neural weight training.

## Candidate status

Previously researched models are references only, not selected deployment models:
- Balochi Qwen2.5 7B: too large for the phone target and not confirmed as Makrani.
- BalCorpus Qwen3-0.6B: experimental continued pretraining, not a validated teacher-learning model.
- Qwen3-1.7B: optional Windows-side helper only if already present; not the phone target.
- mT5-small: possible baseline, not a ready Makrani checkpoint.
- LFM2.5 2.6B: too large for the target and not proof of Makrani capability.

No existing candidate has been demonstrated to meet the teacher-led requirements at the proposed compact size. First build a teacher-approved data collection/evaluation set; do not download large weights.

## Evaluation protocol

Create 100–300 initial teacher-approved interaction examples. Include:
- Michael asking for a word/phrase and interpreting the teacher's answer;
- clarifying ambiguity of meaning, dialect, politeness, spelling or context;
- confirmation and correction loops;
- handling alternative valid Makrani variants;
- detecting unknown vocabulary and asking the teacher instead of guessing;
- reusing confirmed items in later conversation;
- short multi-turn teaching sessions.

Never fabricate native reference translations. The user/native teacher approves references. Measure question usefulness, interpretation accuracy, confirmation correctness, retrieval accuracy, Makrani naturalness, model size, peak RAM, cold-start time and latency on the actual A55.

## Acceptance gates

1. Michael asks relevant questions that help the user teach him.
2. It accurately interprets the user's Makrani answers and Persian explanations.
3. It asks only necessary, focused clarifying questions.
4. It does not mark a lesson learned until the user confirms.
5. Confirmed records persist after restart and are reused later.
6. Conflicting variants remain distinct and traceable.
7. Airplane-mode test confirms no outbound request.
8. It responds fast enough on the actual Samsung A55 without memory pressure.
9. License, tokenizer, runtime and exact model size are checked before any download.

## Android/runtime constraints

The current plugin packager rejects native `.so`, `.jar`, `.dex` and APK binaries. A JS-only plugin cannot run native model weights. Real on-device generation requires a native host runtime/API update once, plus a separately managed model asset. Sherpa-ONNX is for supported speech models, not text generation. ASR/TTS are separate later phases.

No model weights are downloaded automatically. No paid services or cloud fallback. The current PR is a foundation only; no trained weights, native inference, signed installable package or tested APK are delivered.
