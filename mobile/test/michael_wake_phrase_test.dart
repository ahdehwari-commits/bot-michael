import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:michael_mobile/services/michael_persian_speech.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('wake phrase matches at end of input and in a sentence', () async {
    final profile = MichaelWakePhraseProfile();
    await profile.load();

    expect(profile.remainderAfterWakeWord('مایکل'), '');
    expect(profile.remainderAfterWakeWord('سلام مایکل'), '');
    expect(profile.remainderAfterWakeWord('مایکل، برو جلو'), 'حرکت به جلو');
  });

  test('wake aliases remain supported', () async {
    final profile = MichaelWakePhraseProfile();
    await profile.load();

    expect(profile.remainderAfterWakeWord('مایک'), '');
    expect(profile.remainderAfterWakeWord('میکائیل، سلام'), 'سلام');
  });
}
