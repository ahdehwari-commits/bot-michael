# Balochi Brain — model/runtime evaluation (2026-12-17)

## Candidate Balochi language model

**Candidate:** `umairjamali/balochi-qwen-2.5-7b-instruct`

- Model card identifies it as Southern Balochi (`bcc`) in Perso-Arabic script.
- Base model: Qwen2.5-7B-Instruct.
- Fine-tune: QLoRA, trained on approximately 1,050 instruction/response examples.
- The repository currently contains a LoRA adapter, including a GGUF adapter file of about 162 MB. This is **not** a complete standalone model: it still requires the 7B base model and a compatible adapter-loading or merge workflow.
- License stated on the model card: Apache-2.0.
- Its stated dialect target is standard Gorichani/Rochdati Southern Balochi. This does not prove it speaks the user's Makrani variety accurately. Treat it as a research baseline, not a final Makrani model.

Sources:
- https://huggingface.co/umairjamali/balochi-qwen-2.5-7b-instruct
- https://huggingface.co/umairjamali/balochi-qwen-2.5-7b-instruct/tree/main

## Base model size implication

The official Qwen2.5-7B GGUF repository lists Q4_K_M as a split model around 4.68 GB total (two files). That is before runtime memory, KV cache, tokenizer/runtime overhead, and the Balochi adapter. A 7B Q4 model is therefore not the sensible first download for a phone with an unconfirmed RAM variant. Do not download it automatically.

Source:
- https://huggingface.co/Qwen/Qwen2.5-7B-Instruct-GGUF/tree/main

## Android runtime candidate

**Candidate runtime:** `llama_flutter_android` 0.2.6, MIT license, backed by llama.cpp.

Documented capabilities include local GGUF loading, token streaming, cancellation, chat templates, ARM64 optimizations and optional Vulkan GPU detection. Documented requirements: Flutter 3.24+, Dart 3.3+, Android API 26+, and NDK r27+. Its publisher is marked unverified on pub.dev, so inspect source/release provenance and run a security/build review before adoption.

Sources:
- https://pub.dev/packages/llama_flutter_android
- https://pub.dev/documentation/llama_flutter_android/latest/llama_flutter_android/

## Decision

- Keep the plugin's cloud/API fallback disabled.
- Do not download any model yet.
- Do not bundle model weights in the APK.
- First verify the target A55 RAM variant, app ABI, minSdk/NDK settings, runtime source and license.
- Then run a small-model runtime smoke test before choosing the full Balochi adapter/base pair.
- Build a Makrani held-out test set and compare outputs with the user/other native speakers. Do not label standard Southern Balochi as Makrani without this evaluation.

## Why the native host must change

The current `.mplugin` v1 packager explicitly rejects native `.so`, `.jar`, `.dex`, and APK payloads. A JavaScript plugin cannot ship llama.cpp or execute native model inference in its sandbox. Therefore a true on-device LLM requires a host APK update (native runtime integration) plus a separately installed model asset. This cannot be solved by a JavaScript-only plugin package.
