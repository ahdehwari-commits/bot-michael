# Balochi Brain — model selection and evaluation (2026-12-17)

## User's first test target

- Input: Persian text.
- Output: Makrani Balochi in Perso-Arabic script.
- Follow-up: user can reply in Makrani Balochi and continue the conversation.
- Runtime: fully offline on the Samsung A55; no cloud/API fallback and no usage quota.
- Learning: preserve user-confirmed corrections/examples locally. This is retrieval/memory first, not a claim that model weights are updated after each correction.
- No model weights are downloaded automatically. APK/model assets remain separate.

## Findings: candidates

### A. Best quality reference: `umairjamali/balochi-qwen-2.5-7b-instruct`

- Actual text-generation instruction-tuned adapter for Southern Balochi (`bcc`) in Perso-Arabic script.
- Base: `Qwen/Qwen2.5-7B-Instruct`; adapter trained with QLoRA, rank 16, on 1,050 instruction/response pairs.
- The model card includes native-looking Balochi sample prompts and outputs.
- Apache-2.0 according to its model card.
- Dialect target is standard Gorichani/Rochdati Southern Balochi, not verified Makrani. It is a reference baseline, not a finished Makrani brain.
- It is a LoRA adapter, not a standalone 7B model. The base model is required. A 7B quantized model is a multi-GB asset and can exceed comfortable RAM on an 8-GB phone once runtime/cache/app overhead are included.

Source: https://huggingface.co/umairjamali/balochi-qwen-2.5-7b-instruct

### B. Small experimental adapter: `shah-bakhsh/balcorpus-qwen3-0.6b-v1`

- Adapter for `Qwen/Qwen3-0.6B`, Apache-2.0.
- Small enough to investigate as a pipeline smoke-test candidate.
- Critical limitation: its own model card says this is continued-pretraining, not instruction fine-tuning; only 15 optimizer updates and 15,818 word occurrences; zero native-reviewed instruction examples.
- Its reported validation NLL change is small and explicitly not a fluency or conversational benchmark. It documents script/language-generation failures.
- Therefore do NOT present it as a capable Balochi chatbot or the selected user-facing engine. It may be useful only for technical runtime tests.

Source: https://huggingface.co/shah-bakhsh/balcorpus-qwen3-0.6b-v1

### C. Small on-device-oriented tokenizer candidate: `nassimjp/LFM2.5-2.6B-Pashto-Zi-b`

- Based on the conversational `LiquidAI/LFM2.5-2.6B` family and extends the tokenizer/embeddings with single-character tokens for Pashto, Sindhi, Balochi and related Arabic-script characters.
- It also lists Persian and Urdu coverage.
- Critical limitation: this is primarily tokenizer/embedding surgery, not a Balochi language fine-tune. The card says it is intended to improve character representation, not to prove Balochi fluency. Its custom checkpoint/quantized mobile compatibility still needs verification.
- This is a promising smaller architecture to investigate for a later Makrani fine-tune, not a proven Balochi assistant.

Sources:
- https://huggingface.co/nassimjp/LFM2.5-2.6B-Pashto-Zi-b
- https://huggingface.co/LiquidAI/LFM2.5-2.6B

### D. ZabaanAI / mT5-small

- The project describes Balochi support and a 300M-parameter mT5-small basis.
- The Hugging Face project repository currently contains training scripts, docs and deployment code, but no published trained model checkpoint/weights in its file listing. The demo repository contains only app/config files, not model weights.
- The project's own data-mixture table lists Balochi at 1.5%, and its quick-start is a training recipe, not a ready-to-download Balochi conversational checkpoint.
- Do not select it as an immediately runnable engine.

Sources:
- https://huggingface.co/shaikhsalman/zabaanai-pakistan-multilingual/tree/main
- https://huggingface.co/shaikhsalman/zabaanai-demo/tree/main

### E. Balagh

- Promising open multilingual effort with Balochi in its target language set.
- Its organization page currently reports zero public models and describes its 2B-class Balagh-nano as in training.
- Track for future releases; nothing downloadable to install now.

Source: https://huggingface.co/balagh-lm

## Selection decision

1. **Quality reference for Makrani adaptation:** Balochi Qwen2.5-7B Instruct LoRA. It is the strongest concrete conversational Balochi artifact found so far, but its target dialect is not confirmed as Makrani and the 7B base is large.
2. **Do not choose the 0.6B BalCorpus adapter as the user's conversational engine:** its own evidence shows it is an experimental continued-pretraining run with no instruction SFT and no native-reviewed examples.
3. **Investigate LFM2.5-2.6B-Pashto-Zi-b as the possible mobile-sized host model:** it has chat post-training and improved Balochi-script tokenization, but needs Makrani data adaptation and a verified Android-compatible quantized build before use.
4. **ZabaanAI is not a ready model download at present:** repository code and a model card are not equivalent to published weights.

No candidate is yet validated for Persian-in/Makrani-out multi-turn dialogue. The first practical experiment should compare candidates on the same user-approved Makrani test prompts, with the user judging naturalness and corrections.

## Test protocol (text first, voice later)

Use a fixed set of 20–30 prompts, each with:
- Persian input;
- desired Makrani response supplied/approved by the user;
- model output;
- user rating: correct / understandable but unnatural / wrong;
- corrected version and optional dialect note.

Include greetings, everyday conversation, question-answer follow-ups, simple explanations, requests, negation, pronouns, tense, local vocabulary and code-switching. Do not fabricate reference translations; user-approved native examples are the gold set.

Pass criteria for a first trial:
- no network requests during inference;
- Persian prompt understood;
- answer generated in Balochi script, not Persian/Urdu by default;
- follow-up context retained for at least 3 turns;
- user corrections stored locally and used in subsequent responses;
- no false claim that memory updates model weights.

## Android/runtime constraints

- Current plugin package v1 cannot contain native `.so`, `.jar`, `.dex`, or APK payloads. A JS-only plugin cannot host llama.cpp or another native LLM runtime.
- A genuine on-device LLM therefore requires a native host APK update once, plus model files installed separately. Model weights must not be bundled into the APK.
- Sherpa-ONNX remains for supported speech models (ASR/TTS); it is not the text-generating LLM.
- Before choosing a model download, verify the exact A55 RAM variant, free storage, supported runtime/architecture and model quantization. Do not download multi-GB assets without the user's explicit approval.
- Keep cloud/API fallback disabled for this feature.
