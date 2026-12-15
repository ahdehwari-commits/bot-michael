# Michael Plugin Package Contract — MPlugin v1

Status: proposed implementation contract for PR #17. This document does not claim that the full installer, trust store, host API, or manager UI is already implemented.

## 1. Goals and invariants

- A plugin adds capabilities to existing Michael surfaces; it does not create a mandatory top-level tab.
- Plugin versioning is independent from the Android host/APK version.
- Once a host release provides a compatible API, compatible plugins can be installed, updated, disabled, enabled, and removed without replacing the APK.
- A plugin cannot directly access Android platform channels, files, arbitrary network APIs, BLE, motors, or safety-critical device controls.
- Host-owned safety policy always takes precedence. STOP is never routed through a plugin.
- Unknown permissions, contribution types, schema versions, and incompatible API ranges are rejected closed.
- A plugin package is untrusted input until every validation stage succeeds.

## 2. Package layout

A `.mplugin` is a ZIP archive with this logical layout:

```text
<plugin-id>.mplugin
├── manifest.json
├── checksums.json
├── signature.ed25519
├── main.js
├── assets/
└── models/
```

Required: `manifest.json`, `checksums.json`, `signature.ed25519`, and the declared entrypoint. Empty optional directories may be omitted. Executable native payloads (DEX, JAR, SO, APK) are forbidden in v1.

Archive validation must reject:
- absolute paths, drive prefixes, traversal segments, path normalization collisions, and duplicate ZIP entries;
- symbolic links and unsupported special file types;
- encrypted entries, unsupported compression methods, excessive nesting, and malformed archives;
- packages exceeding configured compressed size, expanded size, file count, per-file size, or compression-ratio limits.

Limits must be configurable by the host and tested against ZIP-bomb fixtures. Do not trust ZIP metadata alone: count actual expanded bytes while extracting.

## 3. Manifest v1

Example:

```json
{
  "schemaVersion": 1,
  "id": "org.michael.plugins.weather",
  "name": "Weather",
  "version": "1.0.0",
  "publisher": {
    "id": "org.example",
    "keyId": "example-2026"
  },
  "host": {
    "minVersion": "1.2.0",
    "maxVersion": "2.0.0",
    "minBuild": 120
  },
  "api": {
    "min": "1.0.0",
    "max": "1.9.9"
  },
  "entrypoint": "main.js",
  "permissions": ["voice.registerCommand", "device.camera.capture"],
  "hardware": {
    "required": ["camera"],
    "optional": ["gyroscope", "accelerometer"],
    "useCases": {
      "camera": "تشخیص اشیای محیط",
      "gyroscope": "تخمین جهت حرکت گوشی"
    }
  },
  "contributions": {
    "commands": [
      {
        "id": "weather.current",
        "phrases": ["هوا چطوره", "وضعیت آب و هوا"],
        "handler": "getCurrentWeather"
      }
    ],
    "home": [],
    "settings": []
  }
}
```

### Required validation

- `schemaVersion` must equal a supported schema version.
- `id` must be lowercase reverse-domain notation and stable across releases.
- `version` must be valid SemVer. Build metadata does not change precedence.
- `publisher.id` and `publisher.keyId` identify the signing publisher and key.
- `host.minVersion` is mandatory and is the minimum Michael application/host version required by this plugin. `host.maxVersion` is optional and, when present, is an inclusive upper bound. Both use SemVer and are compared against the installed host version, not the plugin version.
- `host.minBuild` is optional and, when present, is a minimum monotonically increasing Android build/versionCode requirement. The installer must compare it with the installed package build number; it must not infer build compatibility from a display string.
- `api.min` is required; `api.max` is optional. Both are SemVer values. Reject when the host API is outside the declared inclusive range. Host app version compatibility and Host API compatibility are separate mandatory checks.
- `entrypoint` must be a normalized relative path inside the archive and must point to an allowed script file.
- Every permission must be in the host's explicit allowlist. No wildcard permissions.
- `hardware.required` and `hardware.optional` declare device capabilities needed by the plugin. Each capability must map to a known host capability identifier; unknown capabilities are rejected.
- Every requested hardware capability must have a specific use case in `hardware.useCases`. Reject declarations that request hardware without explaining its purpose.
- Required hardware means the plugin cannot activate if the device or host does not provide it. Optional hardware may be unavailable; the plugin must provide a documented degraded mode.
- A plugin may request only capabilities exposed by the installed host. If a required capability needs a new native adapter or Android permission absent from the host, the plugin is incompatible and a host update is required.
- Contribution IDs must be unique within the plugin; the registry must namespace them by plugin ID.
- Handler names must match exported functions in the entrypoint and must not be arbitrary source snippets.
- Reject unknown contribution shapes rather than silently interpreting them.
- Apply strict size and count limits to every string, array, object, and nested descriptor.

## 4. Contribution types

V1 contribution points are declarative and host-rendered:

- `commands`: phrases, intent identifiers, and exported handler names registered with the existing voice/command pipeline.
- `home`: small declarative widgets rendered inside existing home/dashboard regions. No new primary navigation tab.
- `settings`: declarative settings fields rendered in existing settings screens.
- `services` and `models` are reserved for a later schema revision; v1 validators must reject them unless explicitly implemented by the host.

No arbitrary HTML, Flutter widget construction, native view injection, or dynamic navigation is allowed in v1. The host owns layout, accessibility, localization, and visual consistency.

## 5. Phone hardware access and capability broker

Plugins may use the phone's hardware when it advances the plugin's declared purpose. Hardware access is mediated by a host-owned Capability Broker; plugin JavaScript never receives direct Android APIs, platform channels, device handles, or raw permission bypasses.

### Initial capability identifiers

- `camera`: capture still frames or short clips through host camera service.
- `microphone`: audio capture through host audio service, with visible recording state.
- `speaker`: audio playback through host audio service.
- `accelerometer`, `gyroscope`, `magnetometer`: motion/orientation sensor streams.
- `location.precise`, `location.approximate`: location only when the use case requires it.
- `bluetooth.scan`, `bluetooth.connect`: discovery and connection to external accessories, subject to Android permission and pairing flows.
- `flashlight`, `vibration`: light and haptic feedback.
- `biometric.prompt`: OS-mediated biometric confirmation only; never expose biometric templates.
- `battery.status`: read-only battery/charging state.

The host must maintain a device capability inventory at runtime. A capability may be absent, disabled, restricted by Android version, unavailable because another app owns the sensor/camera, or denied by the user. Do not assume every Android phone has the same hardware.

### Permission and use rules

- Manifest declarations are requests, not grants. The user approves sensitive capabilities at install time and Android runtime permission prompts occur at first actual use where required.
- Ask at the point of use when possible; explain the purpose in plain language. Do not request camera, microphone, location, or Bluetooth merely because they might be useful someday.
- Provide a persistent, clear in-app indicator while camera/microphone/location-sensitive capture is active, plus an immediate stop control.
- Respect Android foreground-service and background-execution limits. Do not promise continuous background sensing if the OS does not permit it.
- Stream only the minimum data needed. Prefer on-device processing; disclose when data leaves the phone. Do not store raw audio, images, or location unless the plugin's declared purpose requires it and the user consents.
- Each API call is checked against plugin identity, declared capability, granted permission, current OS permission, app lifecycle, and rate limits.
- If optional hardware is unavailable or permission is denied, the plugin must degrade gracefully. If required hardware is unavailable, installation may be retained but activation/use must be blocked with a clear explanation; do not silently pretend the feature works.
- Revoke access immediately when the user disables the plugin, revokes a permission, or uninstalls it. Stop active streams and release camera/sensor/Bluetooth resources.
- Never expose raw biometric data or unrestricted device identifiers. Avoid persistent tracking identifiers.

### Important distinction: phone hardware vs robot hardware

Phone hardware capabilities (camera, microphone, sensors, location, Bluetooth, speaker, etc.) are separate from robot controller and motor capabilities. A plugin may use Bluetooth only through an approved host adapter. It never receives raw BLE characteristics, motor bytes, pairing secrets, or safety-control access. Robot intents must pass through the existing safety supervisor, connection checks, heartbeat/watchdog, telemetry, and emergency-stop rules.

## 6. Host API boundary

The JavaScript runtime receives a versioned, capability-limited bridge. It does not receive raw platform channels, filesystem handles, sockets, or unrestricted HTTP clients.

Candidate API namespaces (each operation must be individually implemented and permission-gated):

- `voice.registerCommand`
- `home.registerWidget`
- `settings.registerField`
- `camera.requestFrame` (requires camera permission and host-mediated camera service)
- `perception.submit` / `perception.query` (host-mediated and schema-validated)
- `memory.readScoped` / `memory.writeScoped` (explicit scopes, consent, and data minimization)
- `robot.requestIntent` (high-level intent only; safety supervisor validates it)

A plugin never receives direct motor bytes, BLE characteristics, pairing secrets, or emergency-stop controls. The host validates every request's schema, plugin identity, granted permission, rate limit, and current application state. Denied or unsupported calls return structured errors.

## 6. JavaScript execution model

- Run each plugin in an isolated interpreter context.
- Disable raw XHR/fetch and do not expose arbitrary networking or filesystem APIs.
- Bound script size, input/output JSON size, execution time, memory where supported, and invocation frequency.
- Pass data in and out using versioned JSON contracts.
- Do not allow plugin code to call native channels directly.
- On exception, timeout, malformed output, or repeated failure, stop that invocation and mark the plugin unhealthy; never crash the host.
- Runtime selection and timeout guarantees must be verified on the minimum supported Android device before production use. If the selected interpreter cannot reliably interrupt runaway scripts, do not claim a hard execution timeout.

## 7. Publisher trust and signatures

SHA-256 checksums detect accidental or package-content changes; they do not authenticate the publisher.

V1 signature design:
1. The publisher signs the exact UTF-8 bytes of `manifest.json`, followed by one LF byte (`0x0A`), followed by the exact UTF-8 bytes of `checksums.json`.
2. The `signature.ed25519` file contains the 64-byte Ed25519 signature over that payload; the signature file itself is excluded.
3. All hosts must verify the same raw-byte payload. Reformatting either JSON file changes the signed payload and requires a new signature.
4. Verify using a host-controlled trust store mapping `publisher.id` + `keyId` to public keys and key status.
5. Reject unknown, revoked, expired-by-policy, malformed, or mismatched keys. Key rotation must preserve publisher identity and be auditable.

The trust store must be shipped or updated through a trusted host-controlled mechanism. A caller-provided verifier callback is only an interim test seam; it is not a production trust model. Use a maintained cryptographic library with verified Android compatibility and published test vectors. Never implement Ed25519 primitives manually.

## 8. Installation lifecycle

1. Acquire package from local file picker or a configured catalog.
2. Inspect archive metadata and enforce compressed-size limits.
3. Extract to a private staging directory while enforcing actual expanded limits and safe paths.
4. Parse and strictly validate the manifest.
5. Verify every declared checksum.
6. Verify Ed25519 signature and publisher trust/revocation state.
7. Check installed Michael host version against `host.minVersion` and optional `host.maxVersion`; check `host.minBuild` when declared.
8. Independently check Host API compatibility against `api.min` and optional `api.max`. Reject if either compatibility check fails.
9. Resolve required permissions and show the user publisher, required Michael version, API range, requested capabilities, data scopes, and sensitive permissions.
10. Install into a versioned private directory and atomically switch the active version.
11. Activate contributions only after registration and self-check succeed.

On failure, remove staging data and leave the previously active version untouched.

## 9. Update, disable, rollback, uninstall

- Keep plugin code immutable per installed version.
- Update by staging and verifying the new version before activation.
- Preserve user settings and plugin data separately from versioned code.
- If activation/self-test fails, restore the last known-good version automatically.
- Disable must unregister contributions and stop new invocations without deleting data.
- Uninstall removes plugin code and registrations. Ask before deleting persistent plugin data; default to preserving it temporarily.
- Never silently downgrade across a security revocation or minimum-version policy.

## 10. Free distribution path

Initial distribution can use local `.mplugin` files and a static catalog JSON hosted on a repository release page. This requires no paid marketplace service. Availability, bandwidth, and provider limits still depend on the chosen hosting provider. The host must support importing a local package even when no catalog is configured.

## 11. Required tests before production

- malformed ZIP, duplicate entries, path traversal, symlink, ZIP bomb, and limit enforcement;
- checksum mismatch, signature tampering, unknown key, revoked key, key rotation, and canonicalization test vectors;
- duplicate plugin/contribution IDs, unsupported schema, invalid SemVer, minimum/maximum Michael host version failures, minimum build failures, incompatible API range, unknown permission, unknown hardware capability, missing use case, and unavailable required hardware;
- permission denial, disabled plugin, failed update, rollback, uninstall/data preservation;
- script exception, oversized input/output, malformed JSON, repeated failure, and runaway execution behavior;
- Persian phrase normalization, command collisions, plugin priority, and STOP precedence;
- regression tests confirming existing voice, camera, memory, navigation, and robot-control paths remain unchanged;
- hardware safety tests are separate. No plugin test may energize motors or bypass BLE connection, heartbeat, watchdog, telemetry, or emergency-stop checks.

## 12. Release boundary

A one-time host/APK update is required to ship the installer, interpreter, trust store, manager UI, and host APIs. After that release, a plugin can be delivered without a new APK only when the installed Michael version satisfies the plugin's declared host version range and it uses already-shipped, compatible host APIs and permissions. New native code, new Android manifest permissions, or new OS-level capabilities may require a host update and explicit user approval.


## 13. Cross-platform host contract (Android, Web, iOS)

The .mplugin archive and its signed manifest are platform-neutral. Installation, execution, permissions, and hardware access are host responsibilities and are not assumed to be identical across platforms.

### Platform declarations

A plugin may declare platform support without embedding platform-specific executable binaries:

~~~json
{
  "platforms": {
    "android": { "support": "full" },
    "web": { "support": "partial" },
    "ios": { "support": "full" }
  }
}
~~~

- Supported platform keys are exactly android, web, and ios.
- support is one of full, partial, or unsupported.
- An omitted platform is unsupported by default; the host must not infer support.
- Platform declarations are compatibility metadata, not permission grants.
- Platform-specific behavior must be selected through a versioned Host API capability, not by direct platform detection or native API access from plugin code.
- A host must reject unknown platform keys or support values.

### Shared capability identifiers

The manifest uses stable, platform-neutral capability IDs. Initial IDs include:

- camera.capture, microphone.capture, speaker.playback
- sensors.accelerometer, sensors.gyroscope, sensors.magnetometer
- location.approximate, location.precise
- bluetooth.scan, bluetooth.connect, robot.motion.request
- device.flashlight, device.vibration, device.battery.read
- security.biometric.prompt

These IDs describe requested capabilities, not an assertion that every host implements them. Each platform adapter maps only supported IDs to native/browser facilities. Do not silently map a missing capability to a different capability.

The existing Android-oriented identifiers in earlier examples (such as camera, gyroscope, and accelerometer) are legacy shorthand. New v1 manifests should use the canonical IDs above. If legacy packages have already been distributed, a documented compatibility mapping is required before changing their interpretation.

### Platform capability differences

- Android: use host-owned Android adapters and runtime permission flows. Background work is subject to Android lifecycle and foreground-service restrictions.
- Web: use browser APIs only in secure contexts where supported. Camera and microphone require user permission. Sensors, location, and Bluetooth vary by browser and device; Web Bluetooth is not universally available and must not be assumed on iOS browsers. A web host must expose an accurate runtime capability inventory.
- iOS: use host-owned native adapters (for example AVFoundation, Core Motion, Core Location, and Core Bluetooth) behind the same Host API. The host must request iOS usage descriptions and runtime permissions only for implemented features.
- A denied, unavailable, or unsupported capability must return a structured error. Required capability absence blocks activation/use; optional capability absence selects a declared degraded path.

### Runtime and package portability

- The archive contains one platform-neutral JavaScript entrypoint and declarative UI descriptors. Platform-specific source files may contain declarative configuration only; native executable payloads remain forbidden in v1.
- Each host may use a different sandbox/runtime implementation, but it must pass the same conformance tests for JSON message contracts, permissions, error handling, contribution schemas, and lifecycle.
- Do not promise byte-for-byte identical behavior or identical hardware access across platforms.
- Plugin data must use a versioned, platform-neutral JSON schema. Storage is namespaced per plugin and mediated by the host; browser storage quotas and native storage availability must be surfaced as structured limits.
- Network access is denied by default. If a future host API exposes network requests, it must be an explicit permission with destination, data disclosure, and rate-limit policy.

### iOS distribution and review boundary

The iOS host must not download or execute arbitrary native code, dynamic libraries, DEX/JAR equivalents, or plugin-supplied executable modules. Interpreted plugin behavior must remain within the host's predeclared API and declarative contribution model, and the release must be reviewed against the current Apple App Store rules. If a requested plugin capability changes native functionality, adds a new OS permission, or requires a new native framework, ship a host update rather than attempting to smuggle native code inside a plugin.

### Host adapters and conformance

The shared contract is implemented through three host adapters:

- AndroidCapabilityAdapter
- WebCapabilityAdapter
- IosCapabilityAdapter

Each adapter reports capability state as one of: available, permission_required, denied, restricted, unavailable, or unsupported. The broker checks plugin identity, declared capability, user grant, current OS/browser permission, lifecycle state, and rate limits on every call.

A shared conformance suite must run against all adapters with mocked hardware. Platform-specific integration tests must additionally verify real permission prompts, lifecycle interruption, resource release, and sensor/camera stop behavior. No test may activate robot motors.

### Current repository boundary

At the time this contract was added, PR #17 contains the Flutter mobile plugin foundation and a separate lightweight web-lab PWA. The Web Lab now contains a browser-side package verification/installation manager and a capability inventory. It verifies publisher signatures against keys explicitly trusted by the user and stores packages in browser IndexedDB, but it deliberately does not execute plugin code because an isolated execution host and the complete Host API are not yet implemented. The browser inventory detects API availability only; it does not grant permissions or prove hardware functionality. Safari on iOS does not expose Web Bluetooth, so robot BLE access requires a native iOS host. The repository now contains a Dart MethodChannel adapter and a Swift capability-bridge preparation source under mobile/ios_host. They are not wired into a Runner because the repository still does not contain a generated iOS Runner project; the Swift source is not compiled or validated by Xcode. These components must be implemented and tested before claiming full cross-platform plugin execution.


## 14. Implemented Android hardware bridge (host API 1.x)

The Android host now provides a JSON request/result bridge for software plugins. A command handler may return a bounded `hardwareRequests` array. The host validates the request against the signed manifest, registered adapter, operation allowlist, declared use case, stored per-plugin consent, current Android permission, and payload limits. Results are delivered to the optional `onHardwareResult({ context: { hardwareResults } })` callback. No native object, platform channel, GATT characteristic, or filesystem handle is passed to JavaScript.

### Android adapters currently registered

| Capability | Host operations | Boundary |
|---|---|---|
| camera.capture | capture, analyzeObjects, analyzeFaces | Still JPEG max 768 KiB or host-side ML Kit results; temporary capture file is deleted |
| microphone.capture | capture | WAV, 16 kHz mono, 250–1500 ms; maximum 512 KiB; no background recording |
| sensors.accelerometer | sample | 2–20 host-timestamped samples |
| sensors.gyroscope | sample | 2–20 host-timestamped samples |
| bluetooth.scan | status | Read-only transport status; scan permission is checked |
| bluetooth.connect | connect, disconnect, status, telemetry | Uses the existing Michael BLE transport; no raw GATT access |
| robot.motion.request | drive, arm | Drive values limited to ±30; arm values limited to ±25; host rate limit 250 ms |

Robot motion additionally requires the manifest to declare bluetooth.scan and bluetooth.connect. The transport requires a live connection, fresh heartbeat, verified hardware mapping, and released emergency stop. Switching between wheel-drive and arm modes requires a separate STOP first; the host tracks the last requested mode as well as firmware telemetry. Plugins cannot invoke STOP or release the emergency stop. STOP remains in the host's independent voice/control path.

Consent is stored per plugin and capability in secure storage. Disabling or uninstalling a plugin releases resources and revokes its grants. Android runtime permissions remain independently controlled by the operating system. Missing hardware, denied permissions, undeclared dependencies, unsupported operations, and oversized payloads return structured errors.

### Extending the hardware catalog

A new hardware integration is added by implementing `MichaelPluginHardwareAdapter`, declaring its stable capability IDs, allowed operations, dependencies, inspect/request permission behavior, bounded JSON result, and resource-release method; then registering it in the Android host. Do not add direct native access to the JS runtime. New Android manifest permissions or native frameworks still require a host/APK update. A plugin using only already-shipped adapters and capability IDs can be distributed independently as a signed `.mplugin`.

### Verification boundary

The repository includes a software-only hardware bridge example and CI packaging validation. Flutter unit tests cover request authorization, dependency checks, consent caching, and payload limits. CI compilation and tests do not prove camera, microphone, sensor, BLE, or motor behavior on a physical device. Before production use, verify permission prompts and resource release on the Galaxy A55; robot motion must remain disabled until the real controller firmware confirms the expected hardware mapping and telemetry.
