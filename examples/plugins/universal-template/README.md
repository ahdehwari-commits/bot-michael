# Universal Michael Plugin Template

This is a starter for a small plugin that contributes a command and a multi-turn flow to Michael's existing main conversation.

## Files

- `manifest.json`: identity, host/API compatibility, permissions, platform support, and command registration.
- `main.js`: synchronous JSON callbacks executed by the host's isolated JavaScript runtime.

## Before packaging

1. Replace the example plugin ID, publisher ID, and key ID with values owned by the publisher.
2. Set each platform to `full`, `partial`, or `unsupported` based on actual host support.
3. Declare only the permissions the plugin needs.
4. Add tests for malformed input, state restoration, and upgrade migration.
5. Generate checksums and an Ed25519 signature using the canonical format implemented by `MichaelPluginInstaller`. Never ship a private signing key in the package or repository.

This directory is a source template, **not an installable signed .mplugin package**. The sample publisher key ID is a placeholder.
See [Universal Plugin SDK](../../../docs/UNIVERSAL_PLUGIN_SDK.md) for the current host contract and limitations.
