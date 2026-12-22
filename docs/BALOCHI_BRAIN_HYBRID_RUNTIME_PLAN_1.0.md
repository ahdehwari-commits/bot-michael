# Balochi Brain Hybrid — Runtime Plan 1.0

Status: plugin workflow scaffold and host integration plan. Not a signed installable package and not proof that native inference exists in the installed APK.

## Target device

Samsung Galaxy A55, 8 GB RAM. One quantized 0.5B–1.5B GGUF model is a plausible inference target, but latency, thermal behavior, memory pressure and Android lifecycle must be measured on the phone. Never promise simultaneous loading of several models.

## Memory and routing policy

- Keep one generative model loaded at a time.
- Load an encoder specialist only for its task and unload promptly.
- Use conservative context and output limits.
- Monitor Android memory pressure and cancel/unload cleanly.
- Store models in app-private storage; verify SHA-256, tokenizer, architecture and license before loading.
- Mark a model ready only after real load + inference smoke test.
- No network or cloud fallback.

| Task | Candidate | Runtime | Status |
|---|---|---|---|
| Dialogue and lesson orchestration | Qwen2.5-0.5B-Instruct Q4_K_M GGUF | llama.cpp Android | First candidate; Makrani quality unverified |
| Balochi language analysis | BalBERT 278M | ONNX/mobile transformer | Encoder only, not a chat generator |
| POS / syntax | Defer | ONNX/mobile transformer | Convert/quantize and benchmark first |
| Balochi free-text generation | gpt2-balochi-results 0.1B | GPT-2 mobile runtime | Experimental; dataset undocumented |
| Dictionary and approved lessons | SQLite/Room local store | Host service | Deterministic authoritative knowledge |
| Speech | Defer | Android speech runtime | Need Makrani quality and license verification |

## Host work required

The existing template states there is no Balochi inference driver. Plugin JS cannot load JNI/FFI libraries, access arbitrary files or download weights. The following requires a host APK update unless an already-installed compatible runtime is verified:

1. Android llama.cpp native driver for GGUF with load/unload, cancellation, bounded generation and streaming.
2. Runtime registry for engines, formats, model IDs, checksums and hardware requirements.
3. Task router for dialogue, lexical analysis, POS, dictionary lookup, exercise grading and speech.
4. Memory-aware lifecycle, defaulting to one generative model resident at a time.
5. Versioned local knowledge service using Room/SQLite: dialect, script, meaning, pronunciation/audio, examples, teacher approval, provenance and revisions.
6. Model Hub import/download manager: explicit user action, resumable downloads, checksum verification, license notice, storage checks and offline package import.
7. Export pipeline for future named model: JSONL dataset export, LoRA/QLoRA training on a capable computer, evaluation, then optional merge/conversion/quantization for Android.

The plugin supplies commands, prompts and workflow; it cannot provide native inference or permanent database storage alone.

## Candidate model sources

- Qwen GGUF: https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF — Q4_K_M about 491 MB; Apache-2.0. Arabic is listed among supported languages; Balochi is not claimed.
- BalBERT: https://huggingface.co/shah-bakhsh/BalBERT — 278,295,186 parameters, XLM-RoBERTa encoder, Apache-2.0. Encoder-only; safetensors requires a separate mobile runtime/conversion.
- Balochi GPT-2 experiment: https://huggingface.co/Soho77/gpt2-balochi-results — about 0.1B parameters, MIT; model card does not document dataset or intended use sufficiently for production.
- POS tagger: https://huggingface.co/shah-bakhsh/balochi-pos-tagger-v1 — published checkpoint file about 1.11 GB; not in first A55 download set.

## Named model later

Keep the teacher-approved corpus separate from weights. Store approved records plus JSONL export and dataset manifest. Train a LoRA/QLoRA adapter on a capable computer, evaluate against a teacher-approved Makrani test set, then convert/quantize only if compatible. A SQLite dictionary update is not model training.

## Release gates

- No model marked ready before A55 testing.
- No unapproved Balochi answer marked correct.
- No automatic internet or cloud fallback.
- No APK install without explicit user approval.
- No signed .mplugin release until real publisher identity and signing are verified.
