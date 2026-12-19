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

The offline Persian Piper/Sherpa TTS adapter is connected to the manager.
It registers one interactive heavy-engine entry, acquires a lease for each
utterance, and releases it after playback; the manager invokes the adapter's
load/unload callbacks and will not evict it while the lease is active. Ganji,
Amir and Gyro share this one runtime slot, so switching voice does not create
three simultaneously loaded model entries. The adapter currently uses a
256 MB estimated footprint; this is a planning estimate, not measured Android
PSS/RSS, and must be calibrated on real devices.

Android on-device speech recognition sessions are also represented as a
managed heavy-engine lease. The lease is acquired only for `onDevice: true`
sessions and released on stop, cancel, recognizer completion/error or service
disposal. This coordinates ASR and TTS so a low-resource device does not run
both heavy paths concurrently. Android still owns the recognizer implementation
and language-pack loading; Michael does not unload the OS speech model itself.

Remaining limitation: a production local LLM and dedicated local ASR model
runtime (for example, Sherpa ASR) and vision inference are not yet registered.
Android's native recognizer is session-managed, not a separately loaded model
adapter. Android system TTS is also a platform service, not managed here.
Do not claim adaptive model loading for those paths until their own adapters
register a `MichaelEngineSpec` and use leases.

## Local LLM integration boundary

`mobile/lib/services/michael_local_llm_host.dart` now defines the local inference adapter contract and a managed host. A concrete adapter must report availability, load/unload its local model, expose an estimated memory footprint and generate from prompt/history. The host registers each adapter with `MichaelEngineResourceManager`, acquires a lease before inference, and releases it in `finally`. It never performs a cloud fallback. `main.dart` routes offline chat to this host before returning the no-runtime message, so once a real adapter is installed and registered, offline chat can use it without changing the chat UI.

The host is deliberately an adapter boundary, not a language model. **No concrete LLM backend is registered yet**, so this commit does not make generative offline chat operational by itself. The next implementation step is to select and integrate a supported native inference backend that fits the minimum Android/API 26 and device-memory tiers, then add model installation/verification and device tests. No model download, network access, or paid API is triggered by this change.

### Backend selection notes (18 Dec 2026)

The first candidate review found:

- `flutter_gguf` advertises Android API 24+ and `arm64-v8a`, `armeabi-v7a` and `x86_64`, which matches the universal ABI goal. However, its current 0.1.0 release is very new, its GitHub repository has one star and no forks, and pub.dev lists an unverified publisher. It is not accepted as a production dependency until its native binaries, build reproducibility, model lifecycle, and real ARM32/ARM64 device behavior are independently tested.
- `llamadart` has a richer maintained API surface, but its published Android support matrix currently lists arm64 and x64, not ARM32; its current release also requires Dart 3.10.7 / Flutter 3.38.6. It therefore cannot yet serve every ABI in the one universal APK.

For now the repository keeps the backend-neutral host contract and does not add either dependency. This avoids silently excluding ARM32 devices or putting an unverified native library into every APK. The host can accept a tested backend later without changing chat UI or resource policy.
