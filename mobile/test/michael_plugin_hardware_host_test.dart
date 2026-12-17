import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_capability_broker.dart';
import 'package:michael_mobile/plugins/michael_plugin_hardware_host.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

const _manifestJson = '''
{
  "schemaVersion": 1,
  "id": "com.michael.test.hardware",
  "name": "Hardware test",
  "version": "1.0.0",
  "publisher": {"id": "org.michael.test", "keyId": "hardware-test"},
  "host": {"minVersion": "0.3.0"},
  "api": {"min": "1.0.0"},
  "platforms": {"android": {"support": "full"}},
  "hardware": {
    "required": ["camera.capture"],
    "optional": ["bluetooth.scan", "bluetooth.connect", "robot.motion.request"],
    "useCases": {
      "camera.capture": "ثبت تصویر برای تحلیل محلی",
      "bluetooth.scan": "پیدا کردن کنترلر ربات",
      "bluetooth.connect": "خواندن تله‌متری ربات",
      "robot.motion.request": "درخواست حرکت محدود و ایمن ربات"
    }
  },
  "entrypoint": "main.js",
  "permissions": ["camera.frames.read", "bluetooth.scan", "bluetooth.connect", "robot.motion.request"],
  "contributions": {}
}
''';

class _FakeHardwareAdapter extends MichaelPluginHardwareAdapter {
  _FakeHardwareAdapter(this.capabilityIds);

  @override
  final Set<String> capabilityIds;
  @override
  String get platform => 'android';

  MichaelCapabilityState state = MichaelCapabilityState.available;
  String? invokedOperation;
  String? invokedPlugin;
  int invokeCount = 0;

  @override
  bool supportsOperation(String capabilityId, String operation) {
    if (capabilityId == 'camera.capture') return operation == 'capture';
    if (capabilityId == 'robot.motion.request') {
      return operation == 'drive' || operation == 'arm';
    }
    return true;
  }

  @override
  Set<String> dependenciesForOperation(String capabilityId, String operation) =>
      capabilityId == 'robot.motion.request'
          ? const {'bluetooth.connect', 'bluetooth.scan'}
          : const <String>{};

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async => state;

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) async => state;

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    invokeCount++;
    invokedOperation = operation;
    invokedPlugin = pluginId;
    return <String, dynamic>{'echo': arguments, 'capability': capabilityId};
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {}
}

void main() {
  test('Android camera adapter supports one-shot object and face analysis', () {
    final adapter = MichaelAndroidCameraPluginAdapter();
    expect(adapter.supportsOperation('camera.capture', 'capture'), isTrue);
    expect(adapter.supportsOperation('camera.capture', 'analyzeObjects'), isTrue);
    expect(adapter.supportsOperation('camera.capture', 'analyzeFaces'), isTrue);
  });
  late MichaelPluginManifest manifest;
  late _FakeHardwareAdapter camera;
  late _FakeHardwareAdapter bluetooth;
  late MichaelPluginHardwareHost host;
  var consentPrompts = 0;
  var approve = true;

  setUp(() {
    manifest = MichaelPluginManifest.decode(_manifestJson);
    camera = _FakeHardwareAdapter({'camera.capture'});
    bluetooth = _FakeHardwareAdapter({
      'bluetooth.scan',
      'bluetooth.connect',
      'robot.motion.request',
    });
    consentPrompts = 0;
    approve = true;
    host = MichaelPluginHardwareHost(
      adapters: [camera, bluetooth],
      persistConsent: false,
      hostPlatform: 'android',
      requestConsent: ({
        required pluginId,
        required capabilityId,
        required useCase,
      }) async {
        consentPrompts++;
        expect(pluginId, manifest.id);
        expect(useCase, isNotEmpty);
        return approve;
      },
    );
  });

  test('routes a declared camera operation through its host adapter', () async {
    final results = await host.executeRequests(
      manifest: manifest,
      requests: const [
        {
          'capability': 'camera.capture',
          'operation': 'capture',
          'arguments': {'mode': 'objects'}
        }
      ],
    );
    expect(results.single['ok'], isTrue);
    expect(camera.invokedOperation, 'capture');
    expect(camera.invokedPlugin, manifest.id);
    expect(consentPrompts, 1);
  });

  test('rejects unsupported hardware operations before prompting for consent', () async {
    final results = await host.executeRequests(
      manifest: manifest,
      requests: const [
        {'capability': 'camera.capture', 'operation': 'deleteAllPhotos'}
      ],
    );
    expect(results.single['error'], 'unsupported_operation');
    expect(consentPrompts, 0);
    expect(camera.invokeCount, 0);
  });

  test('remembers approval for the plugin session without prompting repeatedly', () async {
    final request = const {
      'capability': 'camera.capture',
      'operation': 'capture',
      'arguments': <String, dynamic>{},
    };
    await host.executeRequests(manifest: manifest, requests: [request]);
    await host.executeRequests(manifest: manifest, requests: [request]);
    expect(consentPrompts, 1);
    expect(camera.invokeCount, 2);
  });

  test('does not invoke hardware when user denies consent', () async {
    approve = false;
    final results = await host.executeRequests(
      manifest: manifest,
      requests: const [
        {'capability': 'camera.capture', 'operation': 'capture'}
      ],
    );
    expect(results.single['error'], 'user_denied');
    expect(camera.invokeCount, 0);
  });

  test('rejects a declared hardware capability without its matching manifest permission', () async {
    final noCameraPermission = MichaelPluginManifest.decode(
      _manifestJson.replaceAll('"camera.frames.read", ', ''),
    );
    final results = await host.executeRequests(
      manifest: noCameraPermission,
      requests: const [
        {'capability': 'camera.capture', 'operation': 'capture'}
      ],
    );
    expect(results.single['error'], 'permission_not_declared');
    expect(consentPrompts, 0);
    expect(camera.invokeCount, 0);
  });

  test('rejects capabilities not declared in the signed manifest', () async {
    final results = await host.executeRequests(
      manifest: manifest,
      requests: const [
        {'capability': 'location.precise', 'operation': 'read'}
      ],
    );
    expect(results.single['error'], 'not_declared');
    expect(consentPrompts, 0);
  });

  test('requires dependent Bluetooth permissions before robot intents', () async {
    final incompleteJson = _manifestJson
        .replaceAll(
          '"optional": ["bluetooth.scan", "bluetooth.connect", "robot.motion.request"],',
          '"optional": ["robot.motion.request"],',
        )
        .replaceAll(
          '"bluetooth.scan": "پیدا کردن کنترلر ربات",\n      "bluetooth.connect": "خواندن تله‌متری ربات",\n      ',
          '',
        );
    final incomplete = MichaelPluginManifest.decode(incompleteJson);
    final results = await host.executeRequests(
      manifest: incomplete,
      requests: const [
        {
          'capability': 'robot.motion.request',
          'operation': 'drive',
          'arguments': {'left': 10, 'right': 10}
        }
      ],
    );
    expect(results.single['error'], 'dependency_not_declared');
    expect(bluetooth.invokeCount, 0);
  });

  test('caps hardware requests and rejects oversized argument payloads', () async {
    final tooMany = List<dynamic>.filled(5, const {
      'capability': 'camera.capture',
      'operation': 'capture',
    });
    await expectLater(
      host.executeRequests(manifest: manifest, requests: tooMany),
      throwsFormatException,
    );
    final oversized = await host.executeRequests(
      manifest: manifest,
      requests: [
        {
          'capability': 'camera.capture',
          'operation': 'capture',
          'arguments': {'data': 'x' * 17000}
        }
      ],
    );
    expect(oversized.single['error'], 'invalid_request');
  });
}
