import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_capability_broker.dart';
import 'package:michael_mobile/plugins/michael_plugin_ios_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.michael.robot/plugin_capabilities');
  late MichaelIosCapabilityAdapter adapter;

  setUp(() {
    adapter = MichaelIosCapabilityAdapter(channel: channel);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('maps native capability states to broker states', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => 'permission_required');
    expect(
      await adapter.inspectCapability('camera.capture'),
      MichaelCapabilityState.permissionRequired,
    );
  });

  test('sends the requested capability through the host channel', () async {
    String? requested;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      requested = (call.arguments as Map)['capabilityId'] as String;
      return 'available';
    });
    expect(
      await adapter.requestCapability('camera.capture'),
      MichaelCapabilityState.available,
    );
    expect(requested, 'camera.capture');
  });

  test('fails closed when the iOS native bridge is absent', () async {
    expect(
      await adapter.inspectCapability('bluetooth.scan'),
      MichaelCapabilityState.unavailable,
    );
  });
}
