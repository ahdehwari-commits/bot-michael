# Michael Model Provider Plugin Contract 1.0

Status: implemented host contract and adapter bridge; native inference engines and
device validation are still outstanding.

## Manifest and discovery

A signed plugin may declare `contributions.models`. Each provider has a stable
reverse-domain ID, a role (`general`, `knowledge`, or `training`), a versioned
`michael.model-provider` adapter, a runtime engine/format/execution declaration,
allowlisted capabilities, and stable model IDs.

The host verifies the signed package, checksums, compatibility and permissions,
validates the adapter path, then registers the contribution in the host-owned
Model Hub. Existing plugins without model contributions remain compatible.
Provider IDs, not display names, are used for persistence and lifecycle updates.

## Adapter and execution boundary

See [MICHAEL_MODEL_PROVIDER_ADAPTER_PROTOCOL_1.0.md](MICHAEL_MODEL_PROVIDER_ADAPTER_PROTOCOL_1.0.md)
for the exact JavaScript adapter contract.

The signed adapter exports a synchronous `MichaelModelAdapter.prepare(input)`
function. It transforms bounded JSON only. It cannot fetch network resources,
open files, call platform channels, load native libraries, or receive a native
runtime object.

The host validates the adapter's output and routes the request to a registered
`MichaelModelRuntimeDriver`. That driver is trusted host code and streams text
chunks back through the bridge. An explicitly selected local model is never
silently replaced with a remote model if local execution fails.

## Selector and readiness rules

- `installed`: signed provider metadata is valid, but a compatible engine is
  not currently available.
- `ready`: a compatible host engine is registered for the declared engine,
  format, and execution mode.
- `running`: reserved for an active generation session.
- `unavailable`: a provider has failed a host validation or readiness check.

Only enabled and ready providers are selectable. General and Knowledge selectors
are host-owned; the Training selector is shown only when an enabled plugin
contributes a training provider. Selection is persisted by stable provider ID.

## What is implemented now

- Manifest parsing, validation, and backward compatibility.
- Signed-package adapter file validation.
- Host-owned Model Hub registry and provider lifecycle synchronization.
- Role-based selectors and secure selection persistence.
- Versioned host execution bridge, adapter loading and JSON preparation.
- Typed runtime-driver contract, request validation, limits, and token streaming.
- Main chat routing through an explicitly selected local General provider.
- Unit tests using a fake runtime driver.

## What is not implemented yet

There is no concrete llama.cpp or ONNX Runtime driver registered in the app.
Consequently, this change does not yet run a real local model, load GGUF/ONNX
weights, or make a provider ready on the Samsung A55. Providers remain installed
and non-selectable until a compatible native driver reports readiness.

A new adapter can be added without rebuilding Michael only when it targets a
runtime already supported by the installed host. A new native engine, JNI/FFI
bridge, or native dependency still requires an app update. APK build success
does not replace an on-device inference test.


## Balochi Brain training-provider template

A source template is available at
`examples/plugins/balochi-brain/`, with the authoring guide in
`MICHAEL_BALOCHI_BRAIN_PLUGIN_AUTHORING_1.0.md`. It declares a `training`
provider, teacher-controlled settings and a protocol 1.0 adapter. The user is
the teacher and Michael is the student. Its `balochi.runtime` declaration is a
future runtime identifier only; no such native driver or validated model is
included, so this provider must remain non-selectable until a real host driver
passes readiness checks.
