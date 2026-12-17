# Michael — Universal Android Compatibility

## Product decision

Michael is distributed as one universal APK rather than separate APKs for each Android release or CPU architecture. The build includes the Flutter-supported Android ABIs in one package; the installer does not ask users to choose an ARM variant.

## Android support baseline

- Minimum Android version: Android 8.0 (API 26).
- Compile SDK: API 36 in the current CI build.
- Newer Android releases are detected at runtime. Unknown future releases use conservative capability checks rather than assuming every feature is available.
- The minimum version is a product baseline, not a promise that every optional feature works on every device.

## First-run and ongoing device adaptation

At startup and whenever the app resumes from the background, the device profile should be refreshed:

1. Read Android API level, release, manufacturer, model, and supported CPU ABIs.
2. Inspect current permission grants without requesting permissions unexpectedly.
3. Derive a capability profile for camera, microphone, BLE scanning/connection, notifications, and background execution.
4. Ask for a permission only when the user starts the feature that needs it, with a clear explanation.
5. Re-check permission state after returning from Android Settings; users can revoke permissions at any time.
6. Keep the main chat and unrelated plugins available when an optional capability is denied or unavailable.

## Android permission policy

- Android 12+ (API 31+): use BLUETOOTH_SCAN and BLUETOOTH_CONNECT runtime permissions.
- Android 11 and older: use the legacy Bluetooth/location permission path required by the OS and BLE scanning implementation.
- Android 13+ (API 33+): request POST_NOTIFICATIONS only when Michael needs to show notifications.
- Camera and microphone permissions are requested only when the corresponding feature is invoked.
- Background microphone/wake-word operation is not promised merely because a permission exists. It requires a compliant foreground-service design, notification, platform-specific restrictions, and real-device validation.

## Compatibility and safety

- Hardware plugins must query the host capability profile before attempting camera, microphone, sensor, or BLE access.
- A missing permission or unsupported API disables only the affected capability; it must not crash or disable the main conversation.
- BLE motor commands remain blocked unless the ESP32 connection and safety interlocks are confirmed.
- TTS engine availability and language support are queried on the device; fallback remains Ganji, then Google on-device TTS, then Amir.
- The app must not silently enable permissions, bypass Android restrictions, or send device/customer data to an external service for compatibility checks.

## Build output

The CI pipeline builds one universal debug APK (without `--split-per-abi`) and uploads it as `michael-android-universal-debug-apk`. The current branch pins minSdk to API 26. The artifact is a test build, not a Play Store release.

## Validation matrix

Before declaring compatibility, test at least:
- Android 8.x / ARM32 where hardware is available.
- Android 8.x / ARM64 where hardware is available.
- Android 11 / ARM64.
- Android 12 or 13 / ARM64.
- Android 14 or newer / ARM64, including the Samsung A55 target.
- Permission denied, revoked in Settings, and granted flows for camera, microphone, and BLE.
- TTS with Ganji installed, Google TTS available/unavailable, and Amir installed/uninstalled.

CI compilation and widget tests do not replace physical-device tests. A device/OS combination is marked validated only after installation, startup, permission, BLE, camera, microphone, and TTS checks on that device.
