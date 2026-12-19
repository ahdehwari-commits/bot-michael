# Michael Model Hub: multi-format, multi-runtime architecture

## Product goal
Model Hub is a general local model manager, not a GGUF-only launcher. It identifies model families, task types, weight formats and compatible runtime adapters. Discovering a file is not the same as proving that it can run.

## Model families and task routing

| Family / task | Common checkpoint formats | Preferred runtime path | Important note |
|---|---|---|---|
| Llama causal LMs | GGUF; Transformers safetensors / PyTorch | llama.cpp for compatible GGUF; a dedicated Transformers runtime for original HF checkpoints | GGUF architecture support must be verified by the selected llama.cpp build |
| Qwen causal LMs | GGUF; Transformers safetensors / PyTorch | llama.cpp for supported GGUF; dedicated Transformers runtime for HF checkpoints | Qwen model generations are not interchangeable; check model_type and architecture |
| mT5 / T5 | Transformers safetensors / PyTorch; exported ONNX | ONNX Runtime for a compatible encoder + decoder export, or dedicated Transformers runtime | Encoder-decoder text-to-text model; do not route it as a causal chat LLM |
| Other encoder-decoder models | Transformers checkpoints; ONNX | ONNX Runtime / dedicated architecture adapter | Requires tokenizer and task-specific generation logic |
| Embedding / reranker / vision / audio | ONNX or native model-specific formats | Task-specific adapters | Do not send non-chat tasks to text-generation API |

## File format semantics
- **GGUF** packages tensors and metadata and commonly carries quantized weights. It is the first-choice route for llama.cpp where the architecture is supported.
- **ONNX** is an executable graph format only when the required graph(s), operators, tokenizer/pre/post-processing and runtime support are present. For encoder-decoder models, a complete export may contain separate encoder and decoder graphs.
- **Safetensors / PyTorch .bin/.pt/.pth** are checkpoint storage formats, not standalone Android inference engines. They require a compatible model runtime or conversion/export.
- Model directories should include configuration and tokenizer assets. The catalog must report missing metadata and unsupported architectures rather than guessing.

## Runtime adapters
1. `llama.cpp`: GGUF causal generation for supported architectures.
2. `ONNX Runtime`: task-specific ONNX graphs; seq2seq requires encoder/decoder orchestration.
3. `Transformers native adapter`: optional future runtime for model families not supported by llama.cpp; heavier and not assumed available on Android.
4. Future adapters can be added without changing plugin UI or the main chat interface.

## Safety and offline requirements
- Model discovery is read-only; no network access, auto-download, auto-conversion or execution during scanning.
- User imports local model directories/files manually. Every file is hashed before any future load/install action.
- Runtime loading requires an explicit user action and a compatible, registered native adapter.
- No model is marked ready until a runtime self-test succeeds.
- Model Hub and Offline Policy must share a single host-level network gate. Model installation/update remains manual and verified.
- Do not load arbitrary shared libraries, executable code or native plugins from model packages.

## Current implementation status
- A read-only local catalog and runtime-adapter contract are introduced.
- The catalog detects GGUF, ONNX, safetensors and PyTorch checkpoint extensions, reads bounded `config.json` metadata and classifies common causal vs encoder-decoder tasks.
- Runtime adapters are interfaces only at this stage. No llama.cpp or ONNX native runtime is bundled or registered yet. Therefore models are detected and classified but not yet executable in this app.
- Tests cover Qwen GGUF routing, mT5 classification and the distinction between raw checkpoints and runnable models.


## Speech models are a separate Model Hub task family

Do not classify TTS/ASR as causal chat models. Michael has a separate speech-model catalog for task-specific offline speech assets. The first planned speech profile is Makrani Balochi offline TTS (`bal` + dialect `makrani`) through Sherpa-ONNX OfflineTts. It is not a ready model: the ONNX graph, matching tokens and Makrani G2P frontend must be created, licensed and validated separately. The existing Persian VITS/Piper route is only a runtime reference; its Persian phonemizer cannot be reused for Balochi.

See `docs/BALOCHI_LOCAL_MODEL_AND_TTS.md` for package structure, voice behavior, training and acceptance gates.
