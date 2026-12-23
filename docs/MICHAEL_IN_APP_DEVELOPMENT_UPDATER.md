# Michael in-app development and update architecture

## Objective
Make future capabilities installable from inside Michael without replacing the whole APK for every feature. The installed host becomes a small, stable runtime; signed development packages add independently versioned capabilities.

## What already exists
- `.mplugin` packages can be selected from local storage and installed into app-private storage.
- Packages are checked for publisher Ed25519 signatures, file hashes, safe ZIP paths, size limits and host/API compatibility.
- Plugin upgrades keep the previous version on disk, preserve plugin settings, and restore the old runtime/registry if activation or migration fails.
- The host loads the newest valid installed plugin version and can fall back to an older valid version at startup.

These are real plugin capabilities, not a general Android host self-update mechanism.

## Two package layers

### 1. `.mplugin` — ordinary capability package
Use for JS plugins, UI contributions, workflows, settings, knowledge, model adapters implemented against existing host APIs, and assets. This should remain the default and smallest update.

### 2. `.mdev` — signed development bundle
A single offline bundle can contain:
- one or more independently signed `.mplugin` packages;
- optional native extension modules (DEX/APK-independent code) that implement a published, versioned native-module interface;
- optional model/voice/assets as separately hashed payloads;
- a signed bundle manifest declaring component IDs, versions, SHA-256 hashes, required host API, required capabilities and migration/rollback policy.

The outer signature authenticates the bundle; each plugin keeps its own publisher signature. No network is required: the user can import the bundle from local storage. The first implemented `.mdev` schema currently installs native DEX modules only; bundling `.mplugin` packages, model assets and host APK payloads is a later extension.

## Offline .mdev package builder

The repository now includes `tools/mdev/build_mdev.py`, a local Python CLI
that builds the currently supported native-DEX bundle format. It creates the
manifest, SHA-256 checksum map and detached Ed25519 signature expected by the
Dart installer. The private key is read from a local PEM file and is never
placed in the archive. Setup and usage are documented in
`tools/mdev/README.md`; its only third-party dependency is the free
`cryptography` Python package.

A separate GitHub Actions workflow,
`.github/workflows/test-mdev-builder.yml`, runs tests for package contents,
hash verification, Ed25519 signature compatibility, invalid DEX input and
unsafe identifiers. The workflow file and tests are committed, but no
successful run has yet been observed; do not treat the builder as CI-verified.

## Native extension runtime
The Android host must ship a small native module loader in its initial stable APK. It may load signed DEX modules from app-private storage through a dedicated class loader. Modules must:
- implement only a published interface and register through a capability registry;
- use host-provided services rather than reaching into private app classes;
- run only after signature, hash, API, permission and compatibility checks;
- be staged in a read-only directory before loading;
- have bounded lifecycle, timeouts, resource release and crash isolation/restart policy;
- be disabled and rolled back if activation/health checks fail.

A module cannot rewrite the APK, alter the Android manifest, add permissions, add exported activities/services/receivers, change package identity, or bypass Android permission prompts. New permissions/components or unsupported platform integration still require an APK update. The design goal is to expose the common native primitives in the initial host so this exception becomes rare.

Dynamic native code is a privileged extension surface. Never load unsigned DEX, arbitrary URLs, or files from shared writable locations. Never grant a plugin unrestricted reflection or direct access to private host internals.

## Host APK update fallback
When an unavoidable host change is required, the same in-app updater can verify and stage a signed APK update, then hand it to Android's official package installer. Android still requires user approval (and may require allowing installs from this source). The update must have the same application ID and compatible signing certificate and a higher version code. This is an in-place update, not uninstall/reinstall; app-private data normally remains. The app cannot silently replace itself or bypass Android's installer.

## Transaction and recovery
1. Select a local `.mdev` file.
2. Validate ZIP limits and reject path traversal/symlinks/duplicate paths.
3. Verify bundle signature, publisher trust, every payload hash, component versions and host API compatibility.
4. Stage all payloads in a new immutable version directory.
5. Snapshot active component pointers and settings/migration state.
6. Activate one component at a time; perform health checks.
7. Commit active pointers only after all required components pass.
8. On any failure, restore previous pointers and settings; retain the failed package in quarantine for diagnostics.
9. Never delete the last known-good version during activation.

## Implementation blocker discovered in this branch
The repository intentionally generates the Flutter Android Gradle scaffold during CI with `flutter create`; those generated Gradle files are not checked in. This branch now contains a custom `MainActivity.kt` source copied into that generated scaffold by the Android build workflow, a Dart native-module bridge, a signed `.mdev` verifier/installer, startup restoration and a plugin hardware adapter using the explicit `native.module.invoke` permission and per-module plugin allowlists. This code has been committed but is not yet build- or device-verified. The Android PackageInstaller fallback for signed in-place APK updates is still a separate pending task. Verify the generated application ID, signing configuration, min/target SDK, Kotlin compilation and current A55 baseline before calling this production-ready.

## Delivery sequence
1. Build the new generated Android host scaffold with the custom `MainActivity.kt`; verify Kotlin compilation and the previous A55 baseline.
2. Test the versioned native-module contract, module-to-plugin allowlists and permission/consent path.
3. Test `.mdev` signature verification, publisher key pinning, staging, transactional activation, startup restore and rollback.
4. Add `.mplugin` payloads and model/voice assets to `.mdev` bundles.
5. Add PackageInstaller fallback for signed in-place APK updates.
6. Add tests for invalid signatures, tampering, downgrade, incompatible API, partial failure, rollback and data preservation.
7. Test on the Samsung A55 before treating the updater as production-ready.

## Acceptance rule
Report plugin package installation, native module activation, APK update handoff, successful APK installation, build success and phone validation as separate statuses. One must never be reported as another.
