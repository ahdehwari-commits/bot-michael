# Michael Model Provider Plugin Contract 1.0 (Draft)

Status: contract proposal; host implementation is not yet complete.

## Goal

A separately installed, valid Michael plugin can contribute one or more model providers to the appropriate model selector without publishing or installing a new Michael application build. The host discovers providers from installed plugin manifests and refreshes selectors after install, upgrade, enable, disable, or removal.

This contract is additive to Plugin Host API 1.2. Existing plugins that omit `contributions.models` remain valid.

## Manifest contribution

Add an optional `models` array under `contributions`:

```json
{
  "contributions": {
    "models": [
      {
        "id": "com.example.local-qwen.provider",
        "displayName": "Local Qwen",
        "description": "Local GGUF model provider",
        "role": "general",
        "adapter": {
          "kind": "michael.model-provider",
          "protocolVersion": "1.0",
          "entrypoint": "adapters/qwen-provider.js"
        },
        "runtime": {
          "engine": "llama.cpp",
          "format": ["gguf"],
          "execution": "on-device"
        },
        "capabilities": ["chat.completions", "streaming"],
        "modelIds": ["qwen-local-7b"]
      }
    ]
  }
}
```

### Field rules

- `id`: globally unique reverse-domain identifier; stable across plugin updates and display-name changes.
- `displayName`: user-facing name; never used as an identity key.
- `role`: one of `general`, `knowledge`, or `training`. A provider is shown only in the matching selector. Training providers are additionally gated by the owning training plugin being enabled.
- `adapter.kind`: must be `michael.model-provider`.
- `adapter.protocolVersion`: semantic API version. Host rejects unsupported major versions.
- `adapter.entrypoint`: safe relative path inside the signed plugin package.
- `runtime.engine` and `runtime.format`: declarative requirements, not permission to load arbitrary native code.
- `runtime.execution`: `on-device` or `host-service`. Offline-only providers must declare `on-device`.
- `capabilities`: bounded identifiers supported by the host, such as `chat.completions`, `streaming`, `embeddings`, and `reranking`.
- `modelIds`: one or more stable model identifiers supplied by this provider.

## Adapter callback contract

The adapter entrypoint registers:

```js
globalThis.MichaelModelProvider = {
  describe() {
    return {
      providerId: "com.example.local-qwen.provider",
      protocolVersion: "1.0",
      models: [
        {
          id: "qwen-local-7b",
          displayName: "Qwen Local 7B",
          format: "gguf",
          requiredRuntime: "llama.cpp"
        }
      ]
    };
  },

  getStatus({ modelId, context }) {
    // Return JSON: installed, ready, running, or unavailable,
    // plus a short user-safe reason when unavailable.
    return { state: "ready" };
  },

  generate({ modelId, messages, options, context }) {
    // Host validates inputs and output size; adapter requests execution
    // through the host's approved runtime bridge.
    return { text: "..." };
  }
};
```

The adapter must not open arbitrary sockets, access private files, load native libraries, or bypass host permission checks. The host owns model file selection, path access, runtime lifecycle, cancellation, resource limits, and secrets. The adapter receives opaque model/runtime handles, not unrestricted filesystem paths.

## Discovery and selector lifecycle

1. Verify the plugin package integrity, publisher signature, compatibility range, permissions, and manifest schema.
2. Load the adapter in the plugin runtime and validate `describe()` against the manifest. Provider IDs and model IDs must be unique.
3. Ask the host Model Hub to resolve declared engine/format/capability requirements against installed host runtimes and locally installed model artifacts.
4. Publish only providers whose plugin is enabled. Show unavailable providers disabled with a clear reason; do not silently select them.
5. Refresh the matching selector after install, update, enable, disable, uninstall, model import, or runtime status change.
6. Persist the selected provider/model by stable IDs, not display names. If unavailable later, preserve the selection but show a recoverable unavailable state.
7. On plugin disable/removal, detach its providers and stop their active requests safely. Do not delete model files unless the user explicitly requests removal.
8. Never make a network request as a fallback for an `on-device` provider.

## Readiness states

- `installed`: plugin/provider metadata is valid, but model/runtime prerequisites may be missing.
- `ready`: required model files and a compatible host runtime are available.
- `running`: the provider currently owns an active generation session.
- `unavailable`: validation or runtime checks failed; include a safe diagnostic reason.

Only `ready` providers are selectable for a new request. The currently running provider may remain visible while a request is active.

## Security and compatibility

- Model adapters are untrusted plugin code and run under the existing bounded plugin runtime; signature verification is necessary but not sufficient.
- The host enforces allowlisted capabilities, input/output limits, timeouts, cancellation, and per-provider resource policies.
- A plugin cannot declare a capability that the installed host does not implement.
- Unknown contribution keys or unsupported protocol major versions are rejected.
- Existing Plugin Host API 1.2 manifests remain backward compatible when `models` is absent.

## Important runtime boundary

This contract permits new providers and adapters without an app update **when they use a runtime bridge already implemented by the installed Michael host**. A plugin cannot safely add a brand-new native execution engine, OS permission, JNI/FFI bridge, or compiled platform library to an already-installed app. Supporting a genuinely new native engine requires a host update or a previously shipped generic runtime capable of loading that engine safely. The selector must never imply otherwise.

## Required implementation and tests (not yet completed)

- Extend manifest parsing/validation with `contributions.models`.
- Add a host-owned Model Hub registry and provider lifecycle events.
- Add a versioned adapter bridge to the plugin JS runtime.
- Add dynamic General / Knowledge selectors and a Training selector contributed only by an enabled training plugin.
- Add tests for signature/compatibility rejection, duplicate IDs, unsupported engine/capability, missing model files, readiness transitions, plugin enable/disable/uninstall, stable selection persistence, adapter exceptions, cancellation, and offline enforcement.
- Add an integration test proving that installing a new signed provider plugin changes the selector without rebuilding Michael.
- Add Android runtime smoke tests; Dart compilation alone is not proof of runtime compatibility on the Samsung A55.

Until these items pass, this document is a proposed contract, not a claim that dynamic model providers are already working.
