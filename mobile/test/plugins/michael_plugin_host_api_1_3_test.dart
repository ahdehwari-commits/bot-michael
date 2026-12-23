import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_plugin_hardware_host.dart';
import 'package:michael_mobile/plugins/michael_plugin_presentation_host.dart';
import 'package:michael_mobile/plugins/michael_plugin_voice_output_host.dart';
import 'package:michael_mobile/services/michael_voice_service.dart';

void main() {
  group('Plugin Host API 1.3 adapters', () {
    test('camera adapter exposes bounded live ML Kit tracking', () {
      final adapter = MichaelAndroidCameraPluginAdapter();
      expect(
        adapter.supportsOperation('camera.capture', 'trackObjects'),
        isTrue,
      );
      expect(
        adapter.supportsOperation('camera.capture', 'capture'),
        isTrue,
      );
    });

    test('Aura presentation adapter exposes only host-owned controls', () {
      final adapter = MichaelAuraPresentationAdapter(
        () => throw StateError('Context is only needed when invoked.'),
      );
      expect(adapter.capabilityIds, contains('ui.aura.overlay'));
      expect(adapter.supportsOperation('ui.aura.overlay', 'show'), isTrue);
      expect(adapter.supportsOperation('ui.aura.overlay', 'setMood'), isTrue);
      expect(adapter.supportsOperation('ui.aura.overlay', 'injectWidget'), isFalse);
    });

    test('voice output adapter exposes bounded pitch controls', () {
      final adapter = MichaelAndroidVoiceOutputPluginAdapter(
        MichaelVoiceService(),
      );
      expect(adapter.capabilityIds, contains('voice.output.control'));
      expect(
        adapter.supportsOperation('voice.output.control', 'setPitch'),
        isTrue,
      );
      expect(
        adapter.supportsOperation('voice.output.control', 'getStatus'),
        isTrue,
      );
      expect(
        adapter.supportsOperation('voice.output.control', 'rawPcm'),
        isFalse,
      );
    });
  });
}
