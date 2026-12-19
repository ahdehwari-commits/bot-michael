import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/services/michael_identity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('defaults to the built-in Persian identity', () async {
    final store = MichaelIdentityStore();
    final profile = await store.load();
    expect(profile.id, MichaelIdentityProfile.defaultId);
    expect(profile.name, 'مایکل');
    expect(profile.wakePhrase, 'مایکل');
  });

  test('applies and reloads a plugin-provided persona', () async {
    final store = MichaelIdentityStore();
    final profile = MichaelIdentityProfile.fromJson({
      'schemaVersion': 1,
      'id': 'demo.teacher',
      'name': 'معلم بلوچی',
      'role': 'همراه تمرین زبان بلوچی',
      'wakePhrase': 'مایک',
      'greeting': 'سلام؛ آمادهٔ تمرین هستم.',
      'language': 'fa',
      'tone': 'encouraging',
      'humor': 'low',
      'answerStyle': 'step_by_step',
      'behavior': 'language_learning_companion',
    });

    await store.apply(profile);
    store.invalidateCache();
    final restored = await store.load();

    expect(restored.id, 'demo.teacher');
    expect(restored.name, 'معلم بلوچی');
    expect(restored.tone, 'encouraging');
  });

  test('rejects malformed or oversized identity fields', () {
    expect(
      () => MichaelIdentityProfile.fromJson({
        'id': 'bad id',
        'name': 'مایکل',
        'role': 'دستیار',
        'wakePhrase': 'مایکل',
        'greeting': 'سلام',
      }),
      throwsFormatException,
    );
    expect(
      () => MichaelIdentityProfile.fromJson({
        'id': 'demo.valid',
        'name': List.filled(49, 'x').join(),
        'role': 'دستیار',
        'wakePhrase': 'مایکل',
        'greeting': 'سلام',
      }),
      throwsFormatException,
    );
  });

  test('reset restores the built-in identity', () async {
    final store = MichaelIdentityStore();
    await store.apply(MichaelIdentityProfile.fromJson({
      'id': 'demo.alt',
      'name': 'مایک',
      'role': 'دستیار',
      'wakePhrase': 'مایک',
      'greeting': 'جانم',
    }));

    await store.reset();
    expect((await store.load()).name, 'مایکل');
  });
}
