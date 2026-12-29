/// Deterministic, offline first-pass task classification.
/// This does not execute a task or assert that a provider is installed.
enum MichaelTaskKind { balochiLesson, balochiReview, translation, general, clarify }

class MichaelTaskRoute {
  const MichaelTaskRoute(this.kind, {this.targetLanguage});
  final MichaelTaskKind kind;
  final String? targetLanguage;
}

class MichaelTaskRouter {
  const MichaelTaskRouter();

  MichaelTaskRoute classify(String input) {
    final text = input.trim().toLowerCase()
        .replaceAll('ي', 'ی').replaceAll('ك', 'ک')
        .replaceAll('\u200c', ' ');
    if (text.isEmpty) return const MichaelTaskRoute(MichaelTaskKind.clarify);
    bool has(String pattern) => text.contains(pattern);
    final balochi = has('بلوچی') || has('مکرانی') || has('balochi') || has('makrani');
    final translate = has('ترجمه') || has('translate');
    if (translate) {
      final target = has('به بلوچی') || has('به زبان بلوچی') ||
          has('به مکرانی') || has('به زبان مکرانی') ||
          has('به زبان بلوچی مکرانی') || has('به بلوچی مکرانی') ||
          has('into balochi') || has('into makrani')
          ? 'balochi-makrani'
          : has('به فارسی') || has('into persian') ? 'fa' : null;
      return MichaelTaskRoute(MichaelTaskKind.translation, targetLanguage: target);
    }
    if (balochi && (has('مرور') || has('آزمون'))) {
      return const MichaelTaskRoute(MichaelTaskKind.balochiReview);
    }
    if (balochi && (has('آموزش') || has('یاد بگیر') || has('تمرین'))) {
      return const MichaelTaskRoute(MichaelTaskKind.balochiLesson);
    }
    if (balochi) return const MichaelTaskRoute(MichaelTaskKind.clarify);
    return const MichaelTaskRoute(MichaelTaskKind.general);
  }
}
