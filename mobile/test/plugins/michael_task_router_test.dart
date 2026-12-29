import 'package:flutter_test/flutter_test.dart';
import '../../lib/plugins/michael_task_router.dart';

void main() {
  const router = MichaelTaskRouter();
  test('routes Balochi translation with target', () {
    final route = router.classify('این متن را به بلوچی ترجمه کن');
    expect(route.kind, MichaelTaskKind.translation);
    expect(route.targetLanguage, 'balochi-makrani');
  });
  test('routes lessons separately', () {
    expect(router.classify('شروع آموزش بلوچی').kind, MichaelTaskKind.balochiLesson);
  });
  test('routes review separately from lessons', () {
    expect(router.classify('مرور بلوچی').kind, MichaelTaskKind.balochiReview);
    expect(router.classify('آزمون بلوچی').kind, MichaelTaskKind.balochiReview);
  });
  test('does not guess unspecified target', () {
    final route = router.classify('این متن را ترجمه کن');
    expect(route.kind, MichaelTaskKind.translation);
    expect(route.targetLanguage, isNull);
  });
  test('asks for clarification on empty input', () {
    expect(router.classify(' ').kind, MichaelTaskKind.clarify);
  });
  test('recognizes explicit Makrani targets', () {
    for (final text in [
      'این جمله را به مکرانی ترجمه کن',
      'به زبان بلوچی مکرانی ترجمه کن',
      'translate this into Makrani',
    ]) {
      final route = router.classify(text);
      expect(route.kind, MichaelTaskKind.translation);
      expect(route.targetLanguage, 'balochi-makrani');
    }
  });
}
