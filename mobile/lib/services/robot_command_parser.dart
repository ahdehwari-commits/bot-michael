enum MichaelCommandType {
  moveForward,
  moveBackward,
  turnLeft,
  turnRight,
  stop,
  armUp,
  armDown,
  rotate,
}

class MichaelCommand {
  const MichaelCommand(this.type, {this.degrees});

  final MichaelCommandType type;
  final int? degrees;
}

class MichaelCommandParser {
  static MichaelCommand? parse(String input) {
    var text = input
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('‌', ' ')
        .trim()
        .replaceAll(RegExp(r'[،.!؟?]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');

    text = text
        .replaceAll('۰', '0')
        .replaceAll('۱', '1')
        .replaceAll('۲', '2')
        .replaceAll('۳', '3')
        .replaceAll('۴', '4')
        .replaceAll('۵', '5')
        .replaceAll('۶', '6')
        .replaceAll('۷', '7')
        .replaceAll('۸', '8')
        .replaceAll('۹', '9');
    if (text.isEmpty) return null;

    final rotate = RegExp(r'(?:چرخش|بچرخ|دور خودت بچرخ)\\s*(\\d{1,3})?\\s*(?:درجه)?')
        .firstMatch(text);
    if (rotate != null) {
      final degrees = int.tryParse(rotate.group(1) ?? '');
      if (degrees == null || degrees == 45 || degrees == 90 || degrees == 180) {
        return MichaelCommand(MichaelCommandType.rotate, degrees: degrees ?? 90);
      }
    }

    if (_containsAny(text, ['توقف', 'ایست', 'بایست', 'وایسا', 'استپ'])) {
      return const MichaelCommand(MichaelCommandType.stop);
    }
    if (_containsAny(text, ['بازو بالا', 'دست بالا', 'بازو را بالا'])) {
      return const MichaelCommand(MichaelCommandType.armUp);
    }
    if (_containsAny(text, ['بازو پایین', 'دست پایین', 'بازو را پایین'])) {
      return const MichaelCommand(MichaelCommandType.armDown);
    }
    if (_containsAny(text, ['جلو', 'حرکت به جلو', 'برو جلو'])) {
      return const MichaelCommand(MichaelCommandType.moveForward);
    }
    if (_containsAny(text, ['عقب', 'حرکت به عقب', 'برو عقب'])) {
      return const MichaelCommand(MichaelCommandType.moveBackward);
    }
    if (_containsAny(text, ['چپ', 'به چپ'])) {
      return const MichaelCommand(MichaelCommandType.turnLeft);
    }
    if (_containsAny(text, ['راست', 'به راست'])) {
      return const MichaelCommand(MichaelCommandType.turnRight);
    }

    final rotate = RegExp(r'(?:چرخش|بچرخ|دور خودت بچرخ)\s*(\d{1,3})?\s*(?:درجه)?')
        .firstMatch(text);
    if (rotate != null) {
      final degrees = int.tryParse(rotate.group(1) ?? '');
      if (degrees == null || degrees == 45 || degrees == 90 || degrees == 180) {
        return MichaelCommand(MichaelCommandType.rotate, degrees: degrees ?? 90);
      }
    }
    return null;
  }

  static bool _containsAny(String text, List<String> phrases) =>
      phrases.any((phrase) => text == phrase || text.contains(phrase));
}
