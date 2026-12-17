# Balochi Brain — model selection and evaluation (2026-12-17)

## Confirmed product scope

The user confirmed that this model is **only for language education**. It is not a general-purpose assistant.

Required learning tasks:
- Persian prompt -> natural Makrani Balochi answer.
- Balochi user answer -> understand it and continue the lesson/conversation.
- Explain or translate a Balochi phrase into Persian when the learner asks.
- Correct learner mistakes, explain the correction simply, and retain teacher-approved examples.
- Keep a short multi-turn lesson context.
- Run fully offline after installation, with no cloud/API fallback, telemetry, quota use, or automatic downloads.

Out of scope: general knowledge, coding, general assistant tasks, broad reasoning, web search, and unrelated chat.

## New engineering target: compact task-specific model

The first target is a **small encoder-decoder / text-to-text model**, not a multi-billion-parameter general chat model.

- Initial research target: roughly 50M–150M parameters, subject to quality tests. This is a target range, not a claim that a capable Makrani checkpoint already exists.
- A 300M-class model may be retained only as a comparison baseline if a smaller model fails quality checks.
- The 0.6B and 1.7B Qwen models are not the default phone deployment target. Qwen3-1.7B may be used as an optional teacher on a stronger Windows computer, only if already available and without downloading anything.
- Use distillation or supervised training to transfer only the language-teaching behavior into the compact student. The teacher is not shipped to the phone.
- Do not claim the compact model is ready until native Makrani speakers approve held-out outputs.

A compact model may be less fluent than a large chat model. We will trade general-purpose ability for speed and a smaller footprint, but not silently accept poor Makrani quality.

## Training design

Train one text model for the language-learning tasks using task tags, for example:
- `<fa_to_bcc>`: Persian to Makrani.
- `<bcc_to_fa>`: Makrani to Persian meaning.
- `<bcc_reply>`: understand a learner's Balochi message and produce a natural continuation.
- `<correct_bcc>`: correct a learner sentence and provide a concise explanation.

Conversation history is passed as a short, bounded context. Teacher-approved corrections are stored locally and retrieved as examples; they are not described as immediate weight updates. Periodic model training can happen separately on a stronger Windows machine, then a verified model asset can be manually installed.

## Candidate status and previous research

The following are research references, not the chosen phone model:

- `umairjamali/balochi-qwen-2.5-7b-instruct`: strongest concrete conversational Balochi reference found, but it requires a 7B base and its dialect is not confirmed as Makrani. Do not ship it to the A55.
- `shah-bakhsh/balcorpus-qwen3-0.6b-v1`: continued-pretraining experiment, not instruction-tuned; not a user-facing conversational model.
- `Qwen/Qwen3-1.7B`: possible teacher/reference on Windows if already downloaded, not the phone target and not a Balochi-specialized model.
- ZabaanAI/mT5-small: possible comparison baseline, but repository availability of training code is not proof of a ready Makrani checkpoint.
- LFM2.5 2.6B tokenizer adaptation: larger than the new target and not evidence of Makrani fluency.

No existing candidate has yet been demonstrated to meet Persian-in/Makrani-out multi-turn teaching quality at the proposed compact size. The first task is to build and evaluate a small supervised dataset, not to download a large model.

## Evaluation protocol

Create 100–300 initial teacher-approved examples, then expand based on errors. Split by topic/sentence so near-duplicate examples do not leak between training and test sets. Cover:
- greetings and everyday conversation;
- questions and multi-turn answers;
- pronouns, tense, negation, requests and simple explanations;
- learner mistakes and corrected forms;
- common Makrani vocabulary and natural phrasing;
- Perso-Arabic script and spelling preferences;
- Persian meaning explanations.

The user/native reviewer approves reference answers. Never invent native reference translations. Evaluate exact task success, naturalness, dialect fidelity, script, latency, model size, peak RAM and cold-start time on the actual A55.

## Acceptance gates

1. All inference is local; verify no outbound request in airplane mode.
2. Persian input is understood and the answer is genuinely Makrani, not Persian/Urdu paraphrase.
3. Learner Balochi input is interpreted and a relevant next turn is generated.
4. At least 3 turns remain coherent with bounded context.
5. Teacher-approved corrections persist after restart and can be used in later lessons.
6. Native reviewer rates outputs acceptable on a held-out set.
7. Model loads and responds quickly enough on the actual Samsung A55 without memory pressure.
8. License, tokenizer, runtime, quantization and exact asset size are verified before any download.

## Android/runtime constraints

- Current plugin package v1 cannot contain native `.so`, `.jar`, `.dex`, or APK payloads. A JS-only plugin cannot host a native model runtime.
- Genuine on-device generation requires a native host API/runtime update once, plus model weights as a separate managed asset. Do not bundle weights into the base APK by default.
- Sherpa-ONNX is for supported speech models, not text generation. Speech is a later, separate phase; text education comes first.
- No model weights are downloaded automatically. No paid services or cloud fallback.
- The current PR is a foundation only; it does not yet include trained weights, native inference, a packaged installable plugin, or a tested APK.
