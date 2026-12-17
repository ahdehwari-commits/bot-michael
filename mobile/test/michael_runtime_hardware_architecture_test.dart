import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/plugins/michael_hardware_profile.dart';
import '../lib/services/michael_runtime_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MichaelRuntimePolicy', () {
    test('defaults are offline-first and keep one heavy engine', () {
      final policy = MichaelRuntimePolicy.defaults();
      expect(policy.strictOffline, isTrue);
      expect(policy.allowCloud, isFalse);
      expect(policy.maxConcurrentHeavyEngines, 1);
      expect(policy.ttsPriority.first, 'android_google');
      expect(policy.ttsPriority, contains('balochi_sherpa'));
    });

    test('rejects cloud when strict offline is enabled', () {
      expect(
        () => MichaelRuntimePolicy(
          llmPriority: const ['local'],
          ttsPriority: const ['ganji'],
          asrPriority: const ['android'],
          strictOffline: true,
          allowCloud: true,
          maxConcurrentHeavyEngines: 1,
        ),
        throwsFormatException,
      );
    });

    test('persists priorities across store instances', () async {
      SharedPreferences.setMockInitialValues({});
      final store = MichaelRuntimePolicyStore();
      final original = MichaelRuntimePolicy.defaults();
      final changed = original.copyWith(
        ttsPriority: ['ganji', 'android_google', 'amir', 'gyro', 'text', 'cloud', 'balochi_sherpa'],
        strictOffline: true,
        allowCloud: false,
      );
      await store.save(changed);
      final reloaded = await MichaelRuntimePolicyStore().load();
      expect(reloaded.ttsPriority.first, 'ganji');
      expect(reloaded.strictOffline, isTrue);
      expect(reloaded.allowCloud, isFalse);
    });
  });

  group('MichaelHardwareProfile', () {
    final validProfile = <String, dynamic>{
      'id': 'michael.esp32.v1',
      'displayName': 'Michael ESP32 Controller',
      'vendor': 'Michael',
      'model': 'ESP32',
      'revision': '1',
      'transport': 'ble',
      'driverId': 'michael.ble.gatt.v1',
      'protocolId': 'michael.robot.v1',
      'protocolVersion': 1,
      'minimumHostApi': 1,
      'capabilities': ['bluetooth.scan', 'bluetooth.connect', 'robot.motion.request'],
      'actuators': [
        {
          'id': 'left_wheel',
          'kind': 'dc_motor',
          'unit': 'percent',
          'minimum': -100,
          'maximum': 100,
          'command': 'drive.left',
        },
        {
          'id': 'right_wheel',
          'kind': 'dc_motor',
          'unit': 'percent',
          'minimum': -100,
          'maximum': 100,
          'command': 'drive.right',
        },
      ],
    };

    test('parses a declarative ESP32 profile', () {
      final profile = MichaelHardwareProfile.fromJson(validProfile);
      expect(profile.transport, 'ble');
      expect(profile.actuators, hasLength(2));
      final registry = MichaelHardwareDriverRegistry();
      registry.registerDriver('michael.ble.gatt.v1', protocolVersion: 1);
      expect(registry.canResolve(profile), isTrue);
    });

    test('does not resolve a profile without a registered driver', () {
      final profile = MichaelHardwareProfile.fromJson(validProfile);
      final registry = MichaelHardwareDriverRegistry();
      expect(registry.canResolve(profile), isFalse);
      expect(registry.missingReason(profile), contains('ثبت نشده'));
    });

    test('rejects unknown transport and invalid actuator range', () {
      final invalidTransport = Map<String, dynamic>.from(validProfile)
        ..['transport'] = 'bluetooth_classic';
      expect(
        () => MichaelHardwareProfile.fromJson(invalidTransport),
        throwsFormatException,
      );

      final invalidActuator = Map<String, dynamic>.from(validProfile)
        ..['actuators'] = [
          {
            'id': 'wheel',
            'kind': 'dc_motor',
            'unit': 'percent',
            'minimum': 100,
            'maximum': -100,
            'command': 'drive',
          }
        ];
      expect(
        () => MichaelHardwareProfile.fromJson(invalidActuator),
        throwsFormatException,
      );
    });
  });
}
