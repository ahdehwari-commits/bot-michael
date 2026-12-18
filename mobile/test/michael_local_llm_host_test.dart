import 'package:flutter_test/flutter_test.dart';

import '../lib/services/michael_engine_resource_manager.dart';
import '../lib/services/michael_local_llm_host.dart';

class _FakeLlm implements MichaelLocalLlmAdapter {
  _FakeLlm(this.id, {this.available = true, this.response = 'پاسخ محلی'});
  @override
  final String id;
  @override
  String get displayName => id;
  @override
  int get estimatedMemoryMb => 120;
  @override
  bool get isHeavy => true;
  final bool available;
  final String response;
  int loads = 0;
  int unloads = 0;
  int calls = 0;
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<void> load() async { loads++; }
  @override
  Future<void> unload() async { unloads++; }
  @override
  Future<String> generate({required String prompt, required List<Map<String, String>> history, String pluginContext = ''}) async {
    calls++;
    return '$response|$prompt|$pluginContext|${history.length}';
  }
}

void main() {
  group('MichaelLocalLlmHost', () {
    test('loads adapter under a lease, generates locally and releases lease', () async {
      final resources = MichaelEngineResourceManager(maxEstimatedMemoryMb: 256, maxConcurrentHeavyEngines: 1);
      final host = MichaelLocalLlmHost(resources: resources);
      final model = _FakeLlm('local.test');
      host.register(model, preferred: true);
      final answer = await host.generate(prompt: 'سلام', history: const [{'role': 'user', 'content': 'قبلی'}], pluginContext: 'دانش افزونه');
      expect(answer, 'پاسخ محلی|سلام|دانش افزونه|1');
      expect(model.loads, 1);
      expect(model.calls, 1);
      expect(resources.snapshot.single.activeLeases, 0);
      expect(resources.snapshot.single.loaded, isTrue);
      await host.unregister(model.id);
      expect(model.unloads, 1);
      await resources.close();
    });
    test('does not call unavailable local adapter', () async {
      final resources = MichaelEngineResourceManager();
      final host = MichaelLocalLlmHost(resources: resources);
      final model = _FakeLlm('local.missing', available: false);
      host.register(model);
      expect(await host.hasAvailableRuntime(), isFalse);
      expect(await host.generate(prompt: 'hello', history: const []), isNull);
      expect(model.calls, 0);
      await host.unregister(model.id);
      await resources.close();
    });
    test('never bypasses device heavy-engine limits', () async {
      final resources = MichaelEngineResourceManager(maxEstimatedMemoryMb: 512, maxConcurrentHeavyEngines: 1);
      final host = MichaelLocalLlmHost(resources: resources);
      final model = _FakeLlm('local.blocked');
      host.register(model);
      resources.register(MichaelEngineSpec(id: 'busy.asr', estimatedMemoryMb: 80, heavy: true, onLoad: () async {}, onUnload: () async {}));
      final asrLease = await resources.acquire('busy.asr');
      await expectLater(host.generate(prompt: 'hello', history: const []), throwsA(isA<MichaelEngineResourceException>()));
      expect(model.calls, 0);
      await asrLease.release();
      await host.unregister(model.id);
      await resources.close();
    });
  });
}
