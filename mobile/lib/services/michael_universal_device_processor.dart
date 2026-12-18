import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

/// Coarse resource classes used to select safe defaults, not to judge
/// whether a device is generally capable of running Michael.
enum MichaelDeviceTier { entry, balanced, capable, high }

/// Permission categories are intentionally descriptive. The processor never
/// requests permissions; a feature asks for its permission at point of use.
enum MichaelPermissionGroup { camera, microphone, nearbyDevices, location }

class MichaelAndroidSnapshot {
  const MichaelAndroidSnapshot({
    required this.sdkInt,
    required this.model,
    required this.manufacturer,
    required this.hardware,
    required this.supportedAbis,
    required this.totalRamMb,
    required this.cpuCores,
    required this.systemFeatures,
    required this.isPhysicalDevice,
  });

  final int sdkInt;
  final String model;
  final String manufacturer;
  final String hardware;
  final List<String> supportedAbis;
  final int totalRamMb;
  final int cpuCores;
  final Set<String> systemFeatures;
  final bool isPhysicalDevice;
}

class MichaelDeviceProfile {
  const MichaelDeviceProfile({
    required this.sdkInt,
    required this.model,
    required this.manufacturer,
    required this.hardware,
    required this.supportedAbis,
    required this.totalRamMb,
    required this.cpuCores,
    required this.tier,
    required this.isPhysicalDevice,
    required this.hasArm32,
    required this.hasArm64,
    required this.hasCamera,
    required this.hasMicrophone,
    required this.hasBluetooth,
    required this.hasBluetoothLe,
    required this.recommendedMemoryBudgetMb,
    required this.maxConcurrentHeavyEngines,
  });

  final int sdkInt;
  final String model;
  final String manufacturer;
  final String hardware;
  final List<String> supportedAbis;
  final int totalRamMb;
  final int cpuCores;
  final MichaelDeviceTier tier;
  final bool isPhysicalDevice;
  final bool hasArm32;
  final bool hasArm64;
  final bool hasCamera;
  final bool hasMicrophone;
  final bool hasBluetooth;
  final bool hasBluetoothLe;
  final int recommendedMemoryBudgetMb;
  final int maxConcurrentHeavyEngines;

  bool get supportsMinimumAndroid => sdkInt >= 26;

  /// Reports which permission group a feature should request when invoked.
  /// Android 12+ uses Nearby Devices for BLE; older Android uses location.
  MichaelPermissionGroup? permissionFor(String feature) {
    switch (feature) {
      case 'camera':
        return hasCamera ? MichaelPermissionGroup.camera : null;
      case 'microphone':
        return hasMicrophone ? MichaelPermissionGroup.microphone : null;
      case 'bluetooth':
      case 'ble':
        if (!hasBluetooth && !hasBluetoothLe) return null;
        return sdkInt >= 31
            ? MichaelPermissionGroup.nearbyDevices
            : MichaelPermissionGroup.location;
      default:
        return null;
    }
  }

  bool supportsFeature(String feature) {
    switch (feature) {
      case 'camera':
        return hasCamera;
      case 'microphone':
        return hasMicrophone;
      case 'bluetooth':
        return hasBluetooth || hasBluetoothLe;
      case 'ble':
        return hasBluetoothLe;
      case 'local_speech':
        return totalRamMb >= 2048;
      case 'local_llm':
        return totalRamMb >= 4096;
      case 'vision_analysis':
        return hasCamera && totalRamMb >= 3072;
      default:
        return false;
    }
  }

  static MichaelDeviceProfile fromSnapshot(MichaelAndroidSnapshot s) {
    final ram = s.totalRamMb < 0 ? 0 : s.totalRamMb;
    final cores = s.cpuCores < 1 ? 1 : s.cpuCores;
    final tier = ram >= 8192 && cores >= 8
        ? MichaelDeviceTier.high
        : ram >= 4096
            ? MichaelDeviceTier.capable
            : ram >= 2048
                ? MichaelDeviceTier.balanced
                : MichaelDeviceTier.entry;
    final budget = (ram * 0.25).round().clamp(256, 2048).toInt();
    return MichaelDeviceProfile(
      sdkInt: s.sdkInt,
      model: s.model,
      manufacturer: s.manufacturer,
      hardware: s.hardware,
      supportedAbis: List.unmodifiable(s.supportedAbis),
      totalRamMb: ram,
      cpuCores: cores,
      tier: tier,
      isPhysicalDevice: s.isPhysicalDevice,
      hasArm32: s.supportedAbis.any((abi) => abi == 'armeabi-v7a' || abi == 'armeabi'),
      hasArm64: s.supportedAbis.contains('arm64-v8a'),
      hasCamera: s.systemFeatures.any((f) => f == 'android.hardware.camera' || f == 'android.hardware.camera.any'),
      hasMicrophone: s.systemFeatures.contains('android.hardware.microphone'),
      hasBluetooth: s.systemFeatures.contains('android.hardware.bluetooth'),
      hasBluetoothLe: s.systemFeatures.contains('android.hardware.bluetooth_le'),
      recommendedMemoryBudgetMb: budget,
      maxConcurrentHeavyEngines: ram >= 8192 && cores >= 8 ? 2 : 1,
    );
  }
}

class MichaelUniversalDeviceProcessor {
  MichaelUniversalDeviceProcessor({DeviceInfoPlugin? deviceInfo})
      : _deviceInfo = deviceInfo ?? DeviceInfoPlugin();

  final DeviceInfoPlugin _deviceInfo;

  Future<MichaelDeviceProfile?> detect() async {
    if (!Platform.isAndroid) return null;
    final info = await _deviceInfo.androidInfo;
    return MichaelDeviceProfile.fromSnapshot(MichaelAndroidSnapshot(
      sdkInt: info.version.sdkInt,
      model: info.model,
      manufacturer: info.manufacturer,
      hardware: info.hardware,
      supportedAbis: info.supportedAbis,
      totalRamMb: info.physicalRamSize,
      cpuCores: Platform.numberOfProcessors,
      systemFeatures: info.systemFeatures.toSet(),
      isPhysicalDevice: info.isPhysicalDevice,
    ));
  }
}
