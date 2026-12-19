import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../lib/plugins/michael_hardware_profile.dart';
import '../lib/plugins/michael_plugin_hardware_host.dart';
import '../lib/plugins/michael_plugin_capability_broker.dart';

class _FakeBleAdapter extends MichaelPluginHardwareAdapter {
  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {
        'bluetooth.scan',
        'bluetooth.connect',
        'robot.motion.request',
      };

  @override
  Map<String, int> get driverProtocols => const {
        'michael.ble.gatt.v1': 1,
      };

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async =>
      MichaelCapabilityState.available;

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) async =>
      MichaelCapabilityState.available;

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async =>
      <String, dynamic>{'ok': true};

  @override
  Future<void> releasePluginResources(String pluginId) async {}
}

void main() {
  test('hardware host resolves only profiles backed by a registered driver', () {
    final host = MichaelPluginHardwareHost(
      adapters: [_FakeBleAdapter()],
      requestConsent: ({
        required String pluginId,
        required String capabilityId,
        required String useCase,
      }) async =>
          true,
      persistConsent: false,
      hostPlatform: 'android',
    );
    final profile = <String, dynamic>{
      'id': 'org.michael.hardware.test-esp32',
      'displayName': 'ESP32 Test Controller',
      'vendor': 'Michael',
      'model': 'ESP32',
      'revision': 'test',
      'transport': 'ble',
      'driverId': 'michael.ble.gatt.v1',
      'protocolId': 'michael.robot.v1',
      'protocolVersion': 1,
      'minimumHostApi': 1,
      'capabilities': [
        'bluetooth.scan',
        'bluetooth.connect',
        'robot.motion.request',
      ],
      'actuators': [
        {
          'id': 'left',
          'kind': 'dc_motor',
          'unit': 'percent',
          'minimum': -100,
          'maximum': 100,
          'command': 'drive.left',
        },
      ],
    };
    final result = host.registerHardwareProfile(jsonEncode(profile));
    expect(result['ok'], isTrue);
    expect(host.hardwareProfile(profile['id'] as String), isNotNull);
    expect(host.registeredHardwareProfiles, contains(profile['id']));
    host.unregisterHardwareProfile(profile['id'] as String);
    expect(host.registeredHardwareProfiles, isEmpty);
  });

  test('hardware host rejects a profile whose driver is not registered', () {
    final host = MichaelPluginHardwareHost(
      adapters: [_FakeBleAdapter()],
      requestConsent: ({
        required String pluginId,
        required String capabilityId,
        required String useCase,
      }) async =>
          true,
      persistConsent: false,
      hostPlatform: 'android',
    );
    final profile = <String, dynamic>{
      'id': 'org.michael.hardware.unknown-driver',
      'displayName': 'Unknown',
      'vendor': 'Test',
      'model': 'Board',
      'revision': '1',
      'transport': 'ble',
      'driverId': 'vendor.unknown.native',
      'protocolId': 'vendor.protocol',
      'protocolVersion': 1,
      'minimumHostApi': 1,
      'capabilities': ['bluetooth.connect'],
      'actuators': [],
    };
    final result = host.registerHardwareProfile(jsonEncode(profile));
    expect(result['ok'], isFalse);
    expect(result['error'], 'driver_unavailable');
  });
}
