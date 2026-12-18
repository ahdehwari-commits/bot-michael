# Michael Universal Device Processor

The universal processor is an adaptive Android runtime inside one Michael APK.
It is not the plugin SDK and it is not a hardware CPU.

## Detection
At startup, `MichaelUniversalDeviceProcessor` reads Android API level, model,
manufacturer, hardware identifier, supported ABIs, physical RAM and declared
system features through the open-source `device_info_plus` package.

## Adaptation
The immutable `MichaelDeviceProfile` classifies memory into entry, balanced,
capable and high tiers; exposes ARM32/ARM64 and camera/microphone/Bluetooth/BLE
availability; and provides conservative memory/concurrency defaults. Features
such as local speech, local LLM and vision are gated separately so unsupported
capabilities can be disabled without crashing the rest of Michael.

## Permission safety
Detection does not request permissions. The feature requesting camera,
microphone or BLE asks for its permission only when the user invokes it.
Android 12+ BLE maps to Nearby Devices; Android 8–11 maps to location.

## Universal APK
The CI build targets Android ARM32, ARM64 and x86_64 together and emits one APK.
The minimum supported Android API is 26. This build configuration does not
certify every OEM device; install and hardware tests are still required.

## Runtime resource limits

The home runtime now applies the detected profile to
`MichaelEngineResourceManager.configureForDevice`. Its estimated memory ceiling
is set from the profile's conservative budget and its concurrent-heavy-engine
ceiling from the CPU/RAM tier. Active engine leases are not interrupted when
the profile is applied; new acquisitions obey the updated ceiling.

Important limitation: this is the resource-management contract and adaptive
limit wiring. The current branch does not yet register a production local LLM,
ASR, TTS or vision model adapter with this manager. Therefore it does not
truthfully claim to dynamically load/unload those models yet. Each engine
adapter must register a `MichaelEngineSpec` and acquire/release a lease before
its model lifecycle is controlled by the manager.
