import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/plugins/michael_model_engine_registry.dart';

class _FakeEngine implements MichaelModelEnginePlugin {
  _FakeEngine(this.id, {this.available = true, this.answer = 'سلام'});
  @override
  final String id;
  @override
  String get displayName => id;
  final bool available;
  final String answer;
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<String> generate({required String prompt, required List<Map<String, String>> history}) async => answer;
}

void main() {
  test('no model plugin is selected by default', () async {
    final registry = MichaelModelEngineRegistry();
    expect(registry.activeEngine, isNull);
    expect(await registry.generate(prompt: 'سلام', history: const []), isNull);
  });

  test('registered engine can be activated and used', () async {
    final registry = MichaelModelEngineRegistry();
    registry.register(_FakeEngine('local.test'));
    await registry.activate('local.test');
    expect(await registry.generate(prompt: 'سلام', history: const []), 'سلام');
  });

  test('unavailable engine cannot be activated', () async {
    final registry = MichaelModelEngineRegistry();
    registry.register(_FakeEngine('offline', available: false));
    await expectLater(registry.activate('offline'), throwsStateError);
    expect(registry.activeEngine, isNull);
  });

  test('unregistering active engine clears selection', () async {
    final registry = MichaelModelEngineRegistry();
    registry.register(_FakeEngine('local.test'));
    await registry.activate('local.test');
    expect(registry.unregister('local.test'), isTrue);
    expect(registry.activeId, isNull);
  });

  test('empty model response is rejected', () async {
    final registry = MichaelModelEngineRegistry();
    registry.register(_FakeEngine('empty', answer: '  '));
    await registry.activate('empty');
    await expectLater(
      registry.generate(prompt: 'سلام', history: const []),
      throwsStateError,
    );
  });
}
