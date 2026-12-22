# Michael Model Provider Adapter Protocol 1.0

This document defines the plugin-side request adapter contract. It does not
implement or bundle an inference engine.

## Manifest contribution

A provider declares:
- a stable reverse-domain provider ID;
- one role: `general`, `knowledge`, or `training`;
- `adapter.kind = michael.model-provider` and `protocolVersion = 1.x.y`;
- a signed, package-relative adapter entrypoint;
- a host runtime engine, supported model formats, and execution mode;
- explicit capabilities and stable model IDs.

The host validates the manifest, verifies the signed package and file checksums,
and rejects unsafe adapter paths before the adapter can be loaded.

## Adapter JavaScript

The adapter entrypoint must register one synchronous JSON transformer:

```javascript
globalThis.MichaelModelAdapter = Object.freeze({
  prepare(input) {
    return {
      modelId: input.modelId,
      prompt: input.prompt,
      options: input.options
    };
  }
});
```

The host passes a bounded JSON object containing `providerId`, `modelId`,
`prompt`, `history`, and generation options. The adapter returns only
`modelId`, `prompt`, and `options`. The host validates all returned values
against the signed provider declaration and host limits.

Protocol 1.0 adapters are synchronous. Returning a Promise is rejected. The
adapter cannot fetch network resources, open files, call platform channels,
load native libraries, or receive a native runtime object.

## Host execution

The host selects a registered runtime driver only when its engine, model format,
and execution mode match the provider declaration. The driver receives a typed,
validated request and emits text chunks. Tokens are streamed back through the
host bridge; plugins never control the native driver.

A missing or incompatible driver means the provider remains installed but not
ready. It must not be shown as executable or selected as a working model.

## Runtime availability boundary

This repository currently defines the host driver interface and adapter bridge.
A concrete llama.cpp or ONNX Runtime driver is not included by this protocol
change. Therefore no model can generate a real answer until a compatible native
driver and its model-loading/readiness checks are implemented and registered.
Adding a new adapter that targets an already-supported engine can be delivered
as a signed plugin without changing Michael. Adding a new native engine or
native dependency still requires an app update.
