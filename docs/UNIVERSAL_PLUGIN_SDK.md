# Michael Universal Plugin SDK (Host API 1.2)

This document defines the stable contract for plugins that extend Michael's main assistant rather than creating isolated mini-apps.

## 1. Design goals

- One lightweight host; domain features live in signed plugins.
- A plugin can contribute commands, contextual knowledge, a multi-turn chat workflow, home widgets, and settings.
- Plugins communicate with the host through bounded JSON. They never receive native handles, filesystem access, network APIs, platform channels, or direct motor access.
- The same manifest can declare Android, Web, and iOS support independently. A platform is usable only when its host runtime and required capabilities are implemented there.
- Compatible plugin updates, settings, and data-only models must not require an APK update.

## 2. Compatibility

Every package declares:
- `schemaVersion`: manifest format version.
- `host.minVersion` / optional `host.maxVersion`: Michael app compatibility.
- `api.min` / optional `api.max`: Host API compatibility.
- `platforms`: `full`, `partial`, or `unsupported` per platform.

The current mobile registry advertises Host API `1.2.0`, Michael host version `0.3.0`, build `3`. These are the current implementation values, not promises that every feature works on every platform. A plugin must fail closed when the host or capability is missing.

## 3. Package layout

A signed `.mplugin` ZIP currently contains:
- `manifest.json` — required metadata and contributions.
- `main.js` — JavaScript entrypoint (max 1 MiB).
- `checksums.json` — SHA-256 hashes for package files.
- `signature.ed25519` — publisher signature over the installer's canonical signed payload.
- Optional data files such as dictionaries, prompts, images, model metadata, and hardware profiles. Large model weights should be separate, explicitly selected assets; never silently download them.

Package limits enforced by the current installer include 32 MiB compressed, 64 MiB expanded, 256 files, and 16 MiB per file. Check the installer before relying on or changing these limits.

## 4. Manifest contributions

The current manifest parser supports:
- `contributions.commands[]`: phrases routed from the user's normal chat/voice input to a plugin skill.
- `contributions.context[]`: topic-scoped context requested before the main AI response.
- `contributions.home[]`: declarative cards and buttons shown in Michael's shared home/chat surface.
- `contributions.settings[]`: typed plugin-owned settings rendered by the host.
- `permissions[]`: explicit capability declarations.
- `hardware.required/optional/useCases`: declared hardware capabilities and user-facing purposes.

Keep IDs stable across versions. Never reuse an ID for a different meaning. Keep commands narrow and unambiguous; plugins must not hijack general conversation.

## 5. JavaScript contract

The runtime creates a fresh interpreter per plugin and exposes only frozen `MichaelPluginContext` metadata. The plugin registers:

```js
globalThis.MichaelPlugin = {
  onCommand(input) {},
  onContext(input) {},
  onConversationMessage(input) {},
  onHardwareResult(input) {},
  onHomeAction(input) {},
  onSettingChanged(input) {},
  onUpgrade(input) {},
  onTick(input) {}
};
```

Only `onCommand` is required. Other callbacks are optional. Callbacks are synchronous and must return a JSON-serializable object or `null`; do not return Promises. Current input/output size limits are enforced by the host.

### Command response

```js
{
  message: "Text returned to the main Michael conversation",
  conversation: { active: true, state: { step: "awaiting-answer" } },
  hardwareRequests: []
}
```

- `message` is plain text. The host bounds its displayed length.
- `conversation.active=true` stores a small opaque JSON state and routes the next user message in the main chat to this plugin.
- `conversation.active=false` ends the plugin-owned turn-taking session.
- `hardwareRequests` are untrusted requests. The host validates them against manifest permissions, declared capabilities, user consent, available adapters, and safety policy. A plugin must never assume a request succeeded until `onHardwareResult` returns a result.

### Context response

```js
{ context: "Short domain facts relevant to the user's message" }
```

Context is bounded and only requested when declared topics match. It supplements, but does not override, the main assistant or its safety rules.

### Upgrade response

```js
{ settings: { difficulty: "beginner" }, conversationState: { step: "start" } }
```

The host validates migrated settings against the new manifest. Keep migrations deterministic and preserve user data.

## 6. Security and privacy

- A publisher's Ed25519 public key is pinned on first trusted install. Updates must use the same publisher identity/key and a higher version.
- Signature and checksum validation happen before execution.
- Permissions are declarations, not consent. Sensitive capabilities require host-owned consent and OS permission.
- Plugin JS must not access network, XHR, native channels, arbitrary files, secrets, or direct hardware APIs.
- Hardware commands pass through the host's capability broker and safety supervisor. Emergency stop and link-loss handling must remain host/firmware responsibilities, never plugin JavaScript.
- Offline mode is fail-closed. A plugin must not add a cloud fallback or make network requests behind the user's back.
- Never put API keys, private signing keys, personal data, or credentials in a plugin package.

## 7. Engine and model extensions

A plugin may declare model metadata and data assets for an engine already registered by the host. The plugin cannot conjure a missing native inference runtime. Adding compatible model files to an existing engine may be plugin-only; adding a new native runtime, OS permission, codec, or hardware driver may require a host update. The host must report this distinction before installation.

## 8. Cross-platform truth

The manifest can describe multiple platforms, but this does not itself create a Web or iOS runtime. Each platform needs its own host implementation for plugin execution, secure publisher keys, storage, permissions, and supported capability adapters. Until those adapters exist, mark that platform `partial` or `unsupported`; do not claim portability based only on shared JSON.

## 9. Definition of done for a universal feature

A feature is not complete until:
1. Manifest compatibility and permission checks pass.
2. Plugin logic runs without blocking the main chat.
3. All callbacks and malformed outputs are bounded and tested.
4. Settings and conversation state survive app restart and safe upgrades.
5. Offline policy is tested with network disabled.
6. Missing runtime/capability produces a clear unsupported result.
7. Hardware paths require consent and fail-safe stop behavior.
8. At least one example plugin and automated host tests cover the contract.
