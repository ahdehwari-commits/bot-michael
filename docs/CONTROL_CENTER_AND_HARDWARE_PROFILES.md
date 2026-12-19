# Michael Control Center and Hardware Profiles

## Runtime policy

The mobile host now has a versioned MichaelRuntimePolicy persisted in
SharedPreferences. It contains ordered preferences for:

- chat LLM: local, cloud, text
- TTS: Android Google, Ganji, Amir, Gyro, Makrani Sherpa, cloud, text
- ASR: Android, Sherpa-ONNX, cloud, text
- cloud permission and strict-offline mode
- preferred maximum simultaneous heavy engines (1 or 2; persisted but not yet enforced by a shared engine resource manager)

The Control Center is reachable from the main app bar. It saves settings on
this device without changing the APK. TTS playback in the main conversation
reads the policy on each response and attempts the configured engines in
order. Strict-offline mode blocks the chat HTTP endpoint and recorded-audio upload,
requests on-device recognition for the wake listener, and checks that a Google
Persian voice is marked as not network-required before using it; otherwise it
skips that engine. The Makrani Sherpa entry is currently a not-installed
placeholder. Missing models are skipped; cloud TTS is only attempted when both
allowCloud is true and strictOffline is false. Language-coach sessions and
the existing Offline Policy lock continue to use the local-only path.

Important current boundary: LLM and ASR priorities are persisted and exposed
in the UI, but the current app does not yet have a registered local LLM runtime
or a unified ASR engine registry. Therefore those two priority lists are not
yet connected to execution. The existing chat client still uses its configured
HTTP chat endpoint. The strict-offline switch now gates the chat HTTP endpoint, the manual recorded
audio upload, and TTS. The Android wake listener requests on-device recognition
when strict offline is enabled. There is still no local generative LLM runtime,
no Sherpa ASR adapter, and no local transcription adapter for the manual audio
recorder. When cloud ASR is not allowed, manual recording is not started (or an
already-started recording is cancelled); the app asks the user to use on-device
wake recognition or type. Do not interpret a saved preference
as proof that a model or provider is installed or active.

## Hardware profile contract

MichaelHardwareProfile is a declarative, bounded JSON description. It may
declare:

- stable device/profile identity and hardware revision
- transport (ble, usb_serial, local_wifi, host)
- driver ID, protocol ID/version and minimum host API
- named capabilities
- actuator IDs, kinds, units, numeric bounds and command names

Profiles contain no executable code. They cannot load native libraries, call
platform channels, grant OS permissions, or bypass user consent. The
MichaelHardwareDriverRegistry resolves a profile only when the host has
explicitly registered the matching driver ID and protocol version.

An example for the existing Michael ESP32 BLE protocol is in
examples/hardware/esp32-michael-robot.v1.json. A complete example plugin is
provided in examples/plugins/esp32-hardware; it includes manifest.json,
main.js and the signed-package input file hardware-profile.json. The plugin
can connect, query telemetry, send bounded low-speed drive/arm commands, and
send STOP or a latched emergency-stop through the existing BLE host. The host
still enforces firmware telemetry, mapping verification, E-stop and speed
limits before drive/arm commands. This example has not been tested on a real
ESP32 or motor assembly.

A plugin can carry a profile and request the capabilities already exposed by
the host. A new hardware type that needs an unknown transport, native driver,
new Android permission, or new platform API still needs that missing host
capability implemented. The architecture deliberately reports this as a
missing driver rather than pretending any JSON profile can control arbitrary
electronics.

## Resource and safety rules

- Keep one heavy engine active by default.
- Load model/voice packages only on demand.
- Keep model weights separate from the host APK.
- Hardware commands must pass through a registered driver and the host's
  safety checks; profiles do not directly execute motor commands.
- Firmware watchdog and physical emergency stop remain independent of the
  phone, plugin runtime, and language model.
