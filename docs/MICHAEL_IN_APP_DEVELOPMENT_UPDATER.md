# Michael in-app plugin updates — stable path

## Rule: no runtime DEX loading

The Android DEX loader and the `.mdev` prototype have been removed from this branch.
They are not part of the supported architecture. Michael will not load arbitrary
DEX/JAR/native code into its process. This avoids introducing a second Android
class-loading and lifecycle surface while the existing app already has a
working signed-plugin architecture.

No custom `MainActivity`, JNI bridge, native module loader, or package-installer
fallback is needed for ordinary feature updates.

## Supported update mechanism: signed `.mplugin`

The existing plugin system is the default delivery mechanism. It supports:
- local offline import of signed ZIP packages;
- Ed25519 publisher signature verification and SHA-256 file checks;
- safe ZIP path validation, duplicate-path rejection and bounded extraction;
- host version, host API and platform compatibility checks;
- app-private versioned plugin storage;
- preserving plugin settings when upgrading;
- runtime activation and rollback to a prior installed version when activation
  or migration fails;
- JavaScript plugin execution in a bounded interpreter without direct Android
  channels, fetch/XHR or arbitrary native access;
- host-mediated permissions and hardware capabilities;
- manifest contributions for commands, settings, home cards, knowledge,
  conversations, model-provider metadata and UI actions.

A plugin can add features only through the host API already implemented in the
installed app. The manifest and JavaScript runtime are the extension contract;
they do not patch Dart/Flutter source code or add new Android permissions.

## What can be updated without an APK

If the installed host already exposes the required capability, a signed
`.mplugin` can add or update:
- conversational skills and workflows;
- command phrases and command handlers;
- plugin settings with stable IDs and defaults;
- home-screen cards and bounded interactive components;
- knowledge records and context contributions;
- model-provider declarations and JavaScript request adapters for existing
  model runtimes;
- voice, Aura, camera, microphone, motion and BLE requests through existing
  host capability brokers;
- plugin assets and local knowledge files.

The plugin cannot create a new native inference engine merely by declaring a
model provider. A compatible runtime driver must already exist in the host.

## When an APK is genuinely required

An in-place host APK update is required only when the feature needs something
the current host does not expose, for example:
- a new Android permission or exported platform component;
- a new Flutter/native dependency or platform-channel implementation;
- a new native inference backend or hardware driver;
- a change to the host's built-in UI or safety boundary.

The Android package installer must perform any APK update with the user's
approval. Ordinary plugin updates must never be routed through this mechanism.

## Safety and compatibility rules

1. Never execute arbitrary DEX, JAR, Kotlin, Java or native libraries from a plugin.
2. Keep every plugin sandboxed in the existing JavaScript runtime.
3. Validate every returned intent against the manifest, capability grants and
   host safety supervisor.
4. Unknown capabilities fail closed with a clear "host update required" result.
5. Keep stable numeric/string setting IDs and migrate plugin-owned settings
   transactionally.
6. Keep the last known-good plugin version until the replacement activates.
7. Do not fetch plugin code or customer data from the network. Package import
   and model/asset provisioning remain explicit local operations.

## Acceptance and reporting

Report these statuses separately:
- package signature and checksum validation;
- plugin installation;
- plugin activation;
- automated test results;
- Android APK build result;
- device result.

A source commit is not a successful build, and a successful build is not a
successful phone test. Do not ask the user to install a new APK until CI has
produced a build and the changes are reviewed against the last known-good A55
baseline.
