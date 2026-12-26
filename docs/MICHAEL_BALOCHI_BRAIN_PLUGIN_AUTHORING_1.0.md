# Balochi Brain Hybrid Plugin Guide 1.1

Status: implementation scaffold and host integration plan. This is not a signed installable package and does not claim that a native Balochi inference runtime is already present in Michael.

## Roles and target

The user is the teacher; Michael is the student. The target dialect is Makrani Balochi. Arabic and Latin are display/script options, not interchangeable pronunciations. The plugin contributes to the main Michael conversation.

## Current scaffold

- manifest.json declares a training provider and a lightweight GGUF candidate.
- main.js implements a bounded teacher-led vocabulary entry and approval conversation.
- adapters/model_adapter.js adds a conservative Makrani prompt.
- model-catalog.json records model candidates, licenses, formats and readiness status.
- docs/BALOCHI_BRAIN_HYBRID_RUNTIME_PLAN_1.0.md defines required native host work.

The JavaScript workflow keeps only the active lesson state in the conversation session. Approved vocabulary is persisted by the host-owned, permission-gated local knowledge store (`storage.localKnowledge`); the host validates fields, dialect, size limits and writes atomically inside the plugin's private storage.

## Model candidates

The first runtime candidate is Qwen2.5-0.5B-Instruct Q4_K_M GGUF (about 491 MB). It is a general instruction model; the publisher lists Arabic among supported languages but does not claim Balochi support. Makrani performance must be evaluated using teacher-approved test prompts.

BalBERT is a 278M Balochi encoder model, not a conversational text generator. It is published as safetensors and needs a separate mobile inference route or conversion. The small Balochi GPT-2 checkpoint is experimental because its model card does not adequately document the training dataset or intended use. The separate POS checkpoint is deferred because the published weights file is large and requires its own mobile runtime work.

## Runtime and APK boundary

The current host template does not contain a verified Balochi inference driver. Plugin JavaScript cannot add JNI/FFI native libraries, load arbitrary model files, or implement an engine download manager. The host therefore needs an APK update to add:
1. Android llama.cpp GGUF driver and safe load/unload/cancel/stream lifecycle.
2. Runtime registry and readiness checks with checksums and model metadata.
3. Task router and memory-aware model manager; only one generative model resident by default.
4. Versioned local Room/SQLite knowledge API with teacher approval and provenance.
5. Explicit-download Model Hub/import manager, offline package support and checksum verification.
6. Dataset export and a later LoRA/QLoRA training/export pipeline for the user's named model.

A provider must remain waiting/not-ready until a compatible driver successfully loads the exact model and completes a real inference smoke test on target hardware.

## Offline and teacher-approval rules

No cloud fallback or outbound lesson data. Model downloads are explicit user actions, not automatic. Store vocabulary, meaning, dialect, script, pronunciation/audio, examples, lesson level, corrections, approval, provenance and revisions separately. Unapproved data must never silently become authoritative.

## Signing and release

Publisher/key IDs in the sample manifest are placeholders. Do not publish a real .mplugin until the actual publisher identity and trusted public key are selected and package signing/checksum verification succeeds. Do not install a new APK without the user's explicit approval.
