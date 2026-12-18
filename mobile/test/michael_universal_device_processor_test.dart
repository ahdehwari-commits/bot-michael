import 'package:flutter_test/flutter_test.dart';

import '../lib/services/michael_universal_device_processor.dart';

void main() {
  group('MichaelDeviceProfile', () {
    MichaelAndroidSnapshot snapshot({
      int sdk = 35,
      int ram = 6144,
      List<String> abis = const ['arm64-v8a', 'armeabi-v7a'],
      Set<String> features = const {
        'android.hardware.camera.any',
        'android.hardware.microphone',
        'android.hardware.bluetooth',
        'android.hardware.bluetooth_le',
      },
    }) => MichaelAndroidSnapshot(
      sdkInt: sdk,
      model: 'Test device',
      manufacturer: 'Test',
      hardware: 'test-hw',
      supportedAbis: abis,
      totalRamMb: ram,
      cpuCores: 8,
      systemFeatures: features,
      isPhysicalDevice: true,
    );

    test('detects ARM32 and ARM64 and assigns balanced defaults', () {
      final profile = MichaelDeviceProfile.fromSnapshot(snapshot());
      expect(profile.hasArm32, isTrue);
      expect(profile.hasArm64, isTrue);
      expect(profile.tier, MichaelDeviceTier.capable);
      expect(profile.maxConcurrentHeavyEngines, 1);
      expect(profile.supportsFeature('local_llm'), isTrue);
    });

    test('high resource profile requires RAM and CPU cores', () {\n      final profile = MichaelDeviceProfile.fromSnapshot(snapshot(ram: 8192));\n      expect(profile.tier, MichaelDeviceTier.high);\n      expect(profile.cpuCores, 8);\n      expect(profile.maxConcurrentHeavyEngines, 2);\n    });\n\n    test('entry device disables memory-heavy features gracefully', () {
      final profile = MichaelDeviceProfile.fromSnapshot(snapshot(ram: 1536));
      expect(profile.tier, MichaelDeviceTier.entry);
      expect(profile.supportsFeature('local_speech'), isFalse);
      expect(profile.supportsFeature('local_llm'), isFalse);
      expect(profile.recommendedMemoryBudgetMb, 384);
    });

    test('BLE permission group adapts to Android release', () {
      final modern = MichaelDeviceProfile.fromSnapshot(snapshot(sdk: 35));
      final legacy = MichaelDeviceProfile.fromSnapshot(snapshot(sdk: 30));
      expect(modern.permissionFor('ble'), MichaelPermissionGroup.nearbyDevices);
      expect(legacy.permissionFor('ble'), MichaelPermissionGroup.location);
    });

    test('does not claim unavailable hardware', () {
      final profile = MichaelDeviceProfile.fromSnapshot(snapshot(
        features: const {'android.hardware.microphone'},
        abis: const ['armeabi-v7a'],
      ));
      expect(profile.hasCamera, isFalse);
      expect(profile.hasBluetoothLe, isFalse);
      expect(profile.permissionFor('camera'), isNull);
      expect(profile.supportsFeature('vision_analysis'), isFalse);
    });

    test('never considers Android below API 26 supported', () {
      final profile = MichaelDeviceProfile.fromSnapshot(snapshot(sdk: 25));
      expect(profile.supportsMinimumAndroid, isFalse);
    });
  });
}
