# iOS host bridge preparation source

The current repository does not contain a generated Flutter ios/ Runner project. The Swift source in this directory is therefore a preparation file and is not compiled or registered by the current app.

## Integration after generating the iOS Runner

1. Generate the Flutter iOS project (flutter create --platforms=ios ...) on a machine with Flutter; Xcode is required to build and sign it.
2. Move PluginCapabilityBridge.swift into ios/Runner/ and register it from AppDelegate with the Flutter binary messenger.
3. Add the required privacy strings to Info.plist before requesting protected resources:
   - NSCameraUsageDescription
   - NSMicrophoneUsageDescription
   - NSLocationWhenInUseUsageDescription
   - NSBluetoothAlwaysUsageDescription
   - NSFaceIDUsageDescription when Face ID is used.
4. Add lifecycle handling so streams are stopped when the plugin is disabled, the app backgrounds, or permission is revoked.
5. Implement actual camera, sensor, location and CoreBluetooth data services behind the host API. This bridge only reports availability and requests permission; it does not stream raw hardware data to plugins.

## Safety boundary

- Plugin code never receives AVCaptureDevice, CLLocationManager, CBCentralManager, CMMotionManager, or LAContext instances.
- Robot BLE characteristics and motor commands remain behind the robot safety supervisor.
- Missing Info.plist usage descriptions return restricted rather than triggering a protected API call.
- No background sensor or BLE operation is promised.
- Validate on physical iPhone devices and supported iOS versions before advertising capabilities.
