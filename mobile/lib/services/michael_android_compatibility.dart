import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// Central Android-version policy shared by startup diagnostics and hardware
/// adapters. Keep OS-specific permission decisions here rather than scattering
/// SDK checks through plugin implementations.
class MichaelAndroidCompatibilityPolicy {
  static const int minimumSupportedSdk = 26;

  static bool isSupportedSdk(int sdkInt) => sdkInt >= minimumSupportedSdk;

  static bool usesNearbyDevicesPermissions(int sdkInt) => sdkInt >= 31;

  static bool requiresLocationForBleScan(int sdkInt) => sdkInt <= 30;

  static bool requiresNotificationRuntimePermission(int sdkInt) => sdkInt >= 33;

  static bool hasAndroid14ForegroundServiceRules(int sdkInt) => sdkInt >= 34;

  static String androidLabel(int sdkInt) => switch (sdkInt) {
        26 || 27 => 'Android 8',
        28 => 'Android 9',
        29 => 'Android 10',
        30 => 'Android 11',
        31 || 32 => 'Android 12',
        33 => 'Android 13',
        34 => 'Android 14',
        35 => 'Android 15',
        36 => 'Android 16',
        >= 37 => 'Android جدیدتر (API $sdkInt)',
        _ => 'Android قدیمی (API $sdkInt)',
      };

  /// Android 12+ uses Nearby devices permissions. On Android 8–11, BLE
  /// scanning uses foreground location permission; connecting to an already
  /// discovered device does not require the Android 12 permission pair.
  static List<Permission> bluetoothPermissions({
    required int sdkInt,
    required String capabilityId,
  }) {
    if (sdkInt >= 31) {
      if (capabilityId == 'bluetooth.scan') return [Permission.bluetoothScan];
      if (capabilityId == 'bluetooth.connect' ||
          capabilityId == 'robot.motion.request') {
        return [Permission.bluetoothConnect];
      }
      return const [];
    }
    if (capabilityId == 'bluetooth.scan') {
      return [Permission.locationWhenInUse];
    }
    return const [];
  }

  static List<Permission> permissionsToInspect(int sdkInt) => <Permission>[
        Permission.camera,
        Permission.microphone,
        if (sdkInt >= 31) ...[
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
        ] else
          Permission.locationWhenInUse,
        if (sdkInt >= 33) Permission.notification,
      ];
}

class MichaelAndroidDeviceProfile {
  const MichaelAndroidDeviceProfile({
    required this.sdkInt,
    required this.release,
    required this.manufacturer,
    required this.model,
    required this.supportedAbis,
    required this.permissionStates,
  });

  final int sdkInt;
  final String release;
  final String manufacturer;
  final String model;
  final List<String> supportedAbis;
  final Map<String, String> permissionStates;

  bool get isSupported => MichaelAndroidCompatibilityPolicy.isSupportedSdk(sdkInt);
  String get androidLabel => MichaelAndroidCompatibilityPolicy.androidLabel(sdkInt);

  String get deviceLabel => [manufacturer, model]
      .where((part) => part.trim().isNotEmpty)
      .join(' ')
      .trim();

  String get abiLabel => supportedAbis.isEmpty ? 'نامشخص' : supportedAbis.join('، ');

  String get compatibilitySummary {
    if (!isSupported) return 'این نسخه اندروید پایین‌تر از حداقل پشتیبانی مایکل است.';
    if (sdkInt >= 34) {
      return 'سیاست مجوزها و محدودیت‌های سرویس پس‌زمینه نسخه‌های جدید اندروید فعال است.';
    }
    if (sdkInt >= 33) {
      return 'مجوز اعلان و دسترسی‌های نسخه جدید اندروید بررسی می‌شوند.';
    }
    if (sdkInt >= 31) {
      return 'مجوزهای Nearby devices برای BLE بررسی می‌شوند.';
    }
    return 'مسیر سازگار BLE با مجوز مکان برای اسکن دستگاه‌ها بررسی می‌شود.';
  }
}

/// Reads the device profile and current permission state. This service never
/// requests permissions; each feature asks only when the user invokes it.
class MichaelAndroidDeviceProfileService {
  MichaelAndroidDeviceProfileService({DeviceInfoPlugin? deviceInfo})
      : _deviceInfo = deviceInfo ?? DeviceInfoPlugin();

  final DeviceInfoPlugin _deviceInfo;

  Future<MichaelAndroidDeviceProfile?> read() async {
    if (!Platform.isAndroid) return null;
    final info = await _deviceInfo.androidInfo;
    final statuses = <String, String>{};
    for (final permission
        in MichaelAndroidCompatibilityPolicy.permissionsToInspect(info.version.sdkInt)) {
      statuses[permission.toString().split('.').last] =
          (await permission.status).toString().split('.').last;
    }
    return MichaelAndroidDeviceProfile(
      sdkInt: info.version.sdkInt,
      release: info.version.release,
      manufacturer: info.manufacturer,
      model: info.model,
      supportedAbis: List<String>.unmodifiable(info.supportedAbis),
      permissionStates: Map<String, String>.unmodifiable(statuses),
    );
  }
}
