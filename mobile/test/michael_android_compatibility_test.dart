import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:michael_mobile/services/michael_android_compatibility.dart';

void main() {
  group('Android version compatibility policy', () {
    test('supports Android 8 baseline and rejects older API levels', () {
      expect(MichaelAndroidCompatibilityPolicy.isSupportedSdk(25), isFalse);
      expect(MichaelAndroidCompatibilityPolicy.isSupportedSdk(26), isTrue);
      expect(MichaelAndroidCompatibilityPolicy.isSupportedSdk(36), isTrue);
    });

    test('uses location permission for BLE scan on Android 8 through 11', () {
      for (final sdk in [26, 27, 28, 29, 30]) {
        expect(
          MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
            sdkInt: sdk,
            capabilityId: 'bluetooth.scan',
          ),
          [Permission.locationWhenInUse],
          reason: 'Android API $sdk uses the legacy BLE scan permission path',
        );
        expect(
          MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
            sdkInt: sdk,
            capabilityId: 'bluetooth.connect',
          ),
          isEmpty,
        );
      }
    });

    test('uses Nearby devices permissions from Android 12 onward', () {
      expect(
        MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
          sdkInt: 31,
          capabilityId: 'bluetooth.scan',
        ),
        [Permission.bluetoothScan],
      );
      expect(
        MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
          sdkInt: 31,
          capabilityId: 'bluetooth.connect',
        ),
        [Permission.bluetoothConnect],
      );
      expect(
        MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
          sdkInt: 34,
          capabilityId: 'robot.motion.request',
        ),
        [Permission.bluetoothConnect],
      );
    });

    test('maps notification and foreground-service policy by API level', () {
      expect(MichaelAndroidCompatibilityPolicy.requiresNotificationRuntimePermission(32), isFalse);
      expect(MichaelAndroidCompatibilityPolicy.requiresNotificationRuntimePermission(33), isTrue);
      expect(MichaelAndroidCompatibilityPolicy.hasAndroid14ForegroundServiceRules(33), isFalse);
      expect(MichaelAndroidCompatibilityPolicy.hasAndroid14ForegroundServiceRules(34), isTrue);
    });

    test('labels known and future Android releases without an upper cap', () {
      expect(MichaelAndroidCompatibilityPolicy.androidLabel(26), 'Android 8');
      expect(MichaelAndroidCompatibilityPolicy.androidLabel(31), 'Android 12');
      expect(MichaelAndroidCompatibilityPolicy.androidLabel(36), 'Android 16');
      expect(MichaelAndroidCompatibilityPolicy.androidLabel(37), contains('API 37'));
    });
  });
}
