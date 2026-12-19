# Michael Engine Resource Manager

The host now has a lifecycle coordinator for optional local engines. Adapters register an engine ID, an estimated memory footprint, whether it is a heavy engine, a priority, and load/unload callbacks. Plugins never receive native handles.

## Guarantees

- Serializes load, unload, acquire, release, unregister and close operations.
- Enforces a configurable estimated-memory budget before loading.
- Enforces the maximum number of concurrently leased heavy engines.
- Never evicts an engine with an active lease.
- Evicts idle engines by priority (background first) and then least-recently-used.
- Makes lease release idempotent and exposes a read-only snapshot for diagnostics.

## Integration boundary

This manager is a host service, not an automatic process-memory monitor. Engine adapters must provide realistic estimates and register their lifecycle callbacks. The default budget is 512 MB and one concurrent heavy engine; tune these values after profiling on the Samsung A55. Actual Android PSS, native allocations and camera buffers must be measured separately. This change does not claim to fix all hangs until integrated into each model, ASR, TTS and vision adapter and tested on-device.
