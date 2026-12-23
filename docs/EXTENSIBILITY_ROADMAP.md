# Michael: extensibility roadmap

## Goal
Keep personality, conversation, permissions and lifecycle in the host. Add domain features through signed, independently updatable packages. A plugin can change its own JavaScript, assets, settings and declared contributions; it cannot rewrite the installed APK or add arbitrary native code. New native capabilities require a host release once. Do not promise universal compatibility with unknown native APIs.

## Current source state (not device verification)
- Plugin host API 1.3: commands, settings, home cards, conversation callbacks, local knowledge, model providers, hardware, Aura overlay and voice pitch. See PLUGIN_HOST_API_1.3.md.
- Training providers support built-in tasks and namespaced task IDs (for example org.example.pronunciation). Lower priority number wins automatic selection; explicit user selection is validated. A task ID does not itself create a new screen or implement inference.
- Model hub/bridge exists; actual native drivers must be registered. A JS adapter prepares requests, not native inference. llama.cpp.android is not implemented.
- Balochi teacher workflow: word, Persian meaning, optional pronunciation, explicit confirmation; review, practice and test commands. Example only; signed distributable and real model not supplied.
- Voice: local PCM pitch path and host control exist; per-engine end-to-end testing outstanding.
- Aura: locally drawn face and overlay adapter; plugin-driven presentation requires host 1.3.
- Camera: object, face, pose and local label adapters; one dominant pose, not multi-person tracking. Door/wall model assets absent. Scene labels do not imply segmentation or depth.
- BLE robot: existing broker, limited follow-up motion, not continuous following; bounding box distance is a heuristic. Physical testing and emergency stop validation outstanding.
- Camera NV21 changes require dependency and device verification; adding camera_android alone is not proof of implementation selection.
- No APK build, Flutter test or device test is claimed by this document.

## In-app development updater
The supported extension route is the existing signed `.mplugin` installer and
sandboxed JavaScript runtime. It already handles signature/hash checks,
compatibility, versioned storage, settings preservation and activation rollback.
Plugins can add commands, workflows, settings, home cards, knowledge and use
existing host capability brokers. They cannot add arbitrary native code.

The experimental `.mdev`/DEX loader has been removed from the stable path.
Do not reintroduce dynamic DEX loading, a custom MainActivity, JNI bridges or
native class loaders as a shortcut for plugin extensibility. A new Android
permission, platform dependency, native inference backend or hardware driver
requires a deliberate host APK change, tested separately from plugin packages.
See `docs/MICHAEL_IN_APP_DEVELOPMENT_UPDATER.md`.

## Remaining work, in order
1. Establish reproducible Flutter analysis, tests and Android build in CI; verify camera backend selection, NV21, rotation, ML Kit API compatibility and A55 startup. Preserve previous working baseline.
2. Build and test a real local llama.cpp Android runtime driver behind the existing bridge, with explicit model import, memory limits, cancellation and no network fallback. Model files must be separately supplied with license and checksum; never auto-download.
3. Complete plugin contribution registry: dynamically discover task descriptors, engine choices and settings; render task selection and priority reordering in the main UI. Namespaced IDs alone do not provide this UI.
4. Complete declarative contribution discovery and main-screen integration using the existing signed `.mplugin` lifecycle. Keep native host changes separate and only add them for capabilities that cannot be expressed through the current host API.
5. Declarative UI and workflow extensions: bounded forms, menus, actions, state transitions and main-screen contributions. Expose host capabilities through versioned contracts, not arbitrary source modification. Keep stable IDs and defaults; no repeated permission prompts after valid consent.
6. Balochi: vocabulary, pronunciation, grammar, translation, dialogue and review; approved local records; task-specific routing and lightweight local models. Add tests for corrections, persistence and recovery. No trained Balochi model is supplied.
7. Model Hub: discover installed providers, runtime readiness, model compatibility, per-task priorities, timeouts and clear failure diagnostics. No cloud fallback. Local model files and signed plugin packages are separate.
8. Voice: Google Android, Ganji, Amir, Gyro priority and text fallback; verify offline availability and global pitch on each supported local PCM engine. Do not claim Android system TTS supports the same PCM path.
9. Vision and robot: local door/wall models, validation, continuous tracking only with bounded supervision, stop on lost target/disconnect, manual emergency stop, BLE ESP32 and line following. Verify on hardware with wheels lifted first.
10. Aura and personality: full-screen/quarter-panel interaction, configurable face and personality; test persistence and plugin disable behavior.
11. Distribution: signed packages, documented SDK/examples, permissions, offline install and reproducible acceptance tests. No paid services required.

## Boundaries
Plugin scripts may be updated independently within the existing API. Host changes require a new APK before they work on the phone. Unknown native capabilities, new platform libraries and new hardware protocols require host implementation or an explicitly designed runtime. Do not execute arbitrary source patches on a user's phone. A future source-patch workflow should operate on a development branch with review, tests and rollback, never silently modify production code.

## Acceptance
For each feature record source commit, automated test results, APK build status, device result, required assets and permissions separately. Missing drivers or models must be reported as unavailable, not as successful execution.
