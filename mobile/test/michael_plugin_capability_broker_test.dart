import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_capability_broker.dart';
import 'package:michael_mobile/plugins/michael_plugin_manifest.dart';

const _manifestJson = '''
{
  "schemaVersion": 1,
  "id": "com.michael.test.camera",
  "name": "Camera test",
  "version": "1.0.0",
      "publisher": {"id": "org.michael.test", "keyId": "test-key-1"},
  "host": {"minVersion": "0.3.0"},
  "api": {"min": "1.0.0"},
  "platforms": {"android": {"support": "full"}, "web": {"support": "partial"}, "ios": {"support": "full"}},
  "hardware": {
    "required": ["camera.capture"],
    "optional": ["sensors.gyroscope"],
    "useCases": {
      "camera.capture": "تحلیل تصویر برای تشخیص اشیا",
      "sensors.gyroscope": "تخمین جهت حرکت"
    }
  },
  "entrypoint": "main.js",
  "permissions": [],
  "contributions": {}
}
''';

class _FakeAdapter implements MichaelHardwareCapabilityAdapter {
  @override
  String platform = 'android';
  MichaelCapabilityState nextState = MichaelCapabilityState.available;
  String? inspected;
  String? requested;
  String? releasedPlugin;

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async {
    inspected = capabilityId;
    return nextState;
  }

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) async {
    requested = capabilityId;
    return nextState;
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    releasedPlugin = pluginId;
  }
}

class _FakeConsent implements MichaelPluginCapabilityConsent {
  bool granted = false;
  bool approve = true;
  String? requestedUseCase;
  String? revokedPlugin;

  @override
  Future<bool> isGranted(String pluginId, String capabilityId) async => granted;

  @override
  Future<bool> requestGrant({
    required String pluginId,
    required String capabilityId,
    required String useCase,
  }) async {
    requestedUseCase = useCase;
    granted = approve;
    return approve;
  }

  @override
  Future<void> revokePluginGrants(String pluginId) async {
    revokedPlugin = pluginId;
  }
}

void main() {
  late MichaelPluginManifest manifest;
  late _FakeAdapter adapter;
  late _FakeConsent consent;
  late MichaelHardwareCapabilityBroker broker;

  setUp(() {
    manifest = MichaelPluginManifest.decode(_manifestJson);
    adapter = _FakeAdapter();
    consent = _FakeConsent();
    broker = MichaelHardwareCapabilityBroker(adapter: adapter, consent: consent);
  });

  test('blocks activation when the plugin does not support the host platform', () async {
    adapter.platform = 'desktop';
    final check = await broker.checkRequiredCapabilities(manifest);
    expect(check.canActivate, isFalse);
    expect(check.platformSupported, isFalse);
    expect(adapter.inspected, isNull);
  });

  test('blocks activation when a required capability is unavailable', () async {
    adapter.nextState = MichaelCapabilityState.unavailable;
    final check = await broker.checkRequiredCapabilities(manifest);
    expect(check.canActivate, isFalse);
    expect(check.states['camera.capture'], MichaelCapabilityState.unavailable);
    expect(adapter.inspected, 'camera.capture');
    expect(adapter.requested, isNull);
    expect(consent.requestedUseCase, isNull);
  });

  test('allows activation when required capabilities are available', () async {
    final check = await broker.checkRequiredCapabilities(manifest);
    expect(check.canActivate, isTrue);
    expect(check.states['camera.capture'], MichaelCapabilityState.available);
  });

  test('rejects a host platform not declared by the plugin', () async {
    adapter.platform = 'desktop';
    final result = await broker.request(
      manifest: manifest,
      capabilityId: 'camera.capture',
    );
    expect(result.code, MichaelCapabilityResultCode.unsupported);
    expect(consent.requestedUseCase, isNull);
    expect(adapter.requested, isNull);
  });

  test('requires declaration and user consent before platform request', () async {
    final result = await broker.request(
      manifest: manifest,
      capabilityId: 'location.precise',
    );
    expect(result.code, MichaelCapabilityResultCode.notDeclared);
    expect(adapter.requested, isNull);
  });

  test('passes declared use case through consent and adapter', () async {
    final result = await broker.request(
      manifest: manifest,
      capabilityId: 'camera.capture',
    );
    expect(result.code, MichaelCapabilityResultCode.available);
    expect(consent.requestedUseCase, 'تحلیل تصویر برای تشخیص اشیا');
    expect(adapter.requested, 'camera.capture');
  });

  test('does not invoke adapter when user denies consent', () async {
    consent.approve = false;
    final result = await broker.request(
      manifest: manifest,
      capabilityId: 'camera.capture',
    );
    expect(result.code, MichaelCapabilityResultCode.userConsentDenied);
    expect(adapter.requested, isNull);
  });

  test('preserves unsupported and restricted platform states', () async {
    consent.granted = true;
    adapter.nextState = MichaelCapabilityState.unsupported;
    final unsupported = await broker.request(
      manifest: manifest,
      capabilityId: 'camera.capture',
    );
    expect(unsupported.code, MichaelCapabilityResultCode.unsupported);

    adapter.nextState = MichaelCapabilityState.restricted;
    final restricted = await broker.request(
      manifest: manifest,
      capabilityId: 'camera.capture',
    );
    expect(restricted.code, MichaelCapabilityResultCode.restricted);
  });

  test('releases resources and revokes grants through host interfaces', () async {
    await broker.releasePluginResources(manifest.id);
    await broker.revokePluginGrants(manifest.id);
    expect(adapter.releasedPlugin, manifest.id);
    expect(consent.revokedPlugin, manifest.id);
  });
}
