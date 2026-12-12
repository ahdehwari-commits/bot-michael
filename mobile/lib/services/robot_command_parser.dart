import 'michael_persian_speech.dart';

enum MichaelCommandType {
  moveForward,
  moveBackward,
  turnLeft,
  turnRight,
  stop,
  armUp,
  armDown,
  rotate,
  searchPerson,
  identifyScene,
}

class MichaelCommand {
  const MichaelCommand(this.type, {this.degrees});

  final MichaelCommandType type;
  final int? degrees;
}

class MichaelCommandParser {
  static MichaelCommand? parse(String input) {
    var text = MichaelPersianSpeech.normalize(input)
        .replaceAll('۰', '0')
        .replaceAll('۱', '1')
        .replaceAll('۲', '2')
        .replaceAll('۳', '3')
        .replaceAll('۴', '4')
        .replaceAll('۵', '5')
        .replaceAll('۶', '6')
        .replaceAll('۷', '7')
        .replaceAll('۸', '8')
        .replaceAll('۹', '9')
        .replaceAll(RegExp(r'[،.!؟?]+'), ' ')
        .replaceAll(RegExp(r'\\s+'), ' ')
        .trim();

    if (text.isEmpty) return null;

    // Strip only a leading wake word; the remaining text must still be
    // an explicit command, not merely a sentence containing a direction.
    text = text.replaceFirst(
      RegExp(r'^(مایکل|مایکال|مایک|میکائیل)[، ]*'),
      '',
    ).trim();

    if (text.isEmpty) return null;

    // A negated command must never be converted into motor movement.
    if (RegExp(
      r'(نرو|نچرخ|نپیچ|حرکت نکن|حرکت نده|بالا نبر|پایین نبر|'
      r'نمی ?خوام.*(حرکت|بچرخ|بپیچ)|لازم نیست.*(حرکت|بچرخ|بپیچ))',
    ).hasMatch(text)) {
      return null;
    }

    if (RegExp(r'(^| )(توقف|ایست|بایست|وایسا|وایستا|استپ|صبر کن|نگه دار)( |$)').hasMatch(text) ||
        _matchesCommand(text, const [
      'توقف',
      'ایست',
      'بایست',
      'وایسا',
      'وایستا',
      'استپ',
      'صبر کن',
      'نگه دار',
      'همین جا بمان',
      'حرکت را متوقف کن',
      'موتورها را قطع کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.stop);
    }

    if (_matchesCommand(text, const [
      'دنبال من بگرد',
      'دنبالم بگرد',
      'شخص را پیدا کن',
      'آدم پیدا کن',
      'یک شخص پیدا کن',
      'یه نفر پیدا کن',
      'دنبال شخص بگرد',
    ])) {
      return const MichaelCommand(MichaelCommandType.searchPerson);
    }

    if (_matchesCommand(text, const [
      'چی می بینی',
      'چه چیزهایی می بینی',
      'محیط را بررسی کن',
      'اشیا را شناسایی کن',
      'اشیا را پیدا کن',
      'شیء را پیدا کن',
      'چه چیزی اینجاست',
      'اطراف را بررسی کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.identifyScene);
    }

    if (_matchesCommand(text, const [
      'بازو بالا',
      'دست بالا',
      'بازو را بالا',
      'بازوتو بالا',
      'بازو رو بالا ببر',
      'دستت رو بالا ببر',
    ])) {
      return const MichaelCommand(MichaelCommandType.armUp);
    }

    if (_matchesCommand(text, const [
      'بازو پایین',
      'دست پایین',
      'بازو را پایین',
      'بازو رو پایین بیار',
      'دستت رو پایین بیار',
    ])) {
      return const MichaelCommand(MichaelCommandType.armDown);
    }

    final rotationVerb = RegExp(r'(بچرخ|بچرخون|چرخش|دور خودت)').hasMatch(text);
    if (rotationVerb) {
      final match = RegExp(r'(?<![0-9])(45|90|180|360)(?![0-9])').firstMatch(text);
      final hasHalfTurn = text.contains('نیم دور');
      final hasFullTurn = text.contains('یه دور') ||
          text.contains('یک دور') ||
          text.contains('دور کامل');
      final hasQuarterTurn = text.contains('ربع دور');
      final degrees = match != null
          ? int.parse(match.group(1)!)
          : hasFullTurn
              ? 360
              : hasHalfTurn
                  ? 180
                  : 90;
      if (match != null || hasHalfTurn || hasFullTurn || hasQuarterTurn ||
          RegExp(r'^(بچرخ|بچرخون|چرخش|دور خودت)( سمت (چپ|راست))?) {
        return MichaelCommand(MichaelCommandType.rotate, degrees: degrees);
      }
      return null;
    }

    if (_matchesCommand(text, const [
      'برو جلو',
      'بیا جلو',
      'حرکت به جلو',
      'حرکت کن',
      'راه بیفت',
      'یه کم برو جلو',
      'کمی برو جلو',
      'به جلو حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.moveForward);
    }

    if (_matchesCommand(text, const [
      'برو عقب',
      'برگرد عقب',
      'حرکت به عقب',
      'یه کم برو عقب',
      'کمی برو عقب',
      'به عقب حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.moveBackward);
    }

    if (_matchesCommand(text, const [
      'به چپ بپیچ',
      'به چپ بچرخ',
      'بپیچ چپ',
      'برو سمت چپ',
      'به چپ حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.turnLeft);
    }

    if (_matchesCommand(text, const [
      'به راست بپیچ',
      'به راست بچرخ',
      'بپیچ راست',
      'برو سمت راست',
      'به راست حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.turnRight);
    }

    return null;
  }

  static bool _matchesCommand(String text, List<String> phrases) {
    return phrases.any((phrase) =>
        text == phrase ||
        text == '$phrase لطفا' ||
        text == 'لطفا $phrase');
  }
}
).hasMatch(text)) {
        return MichaelCommand(MichaelCommandType.rotate, degrees: degrees);
      }
      return null;
    }

    if (_matchesCommand(text, const [
      'برو جلو',
      'بیا جلو',
      'حرکت به جلو',
      'حرکت کن',
      'راه بیفت',
      'یه کم برو جلو',
      'کمی برو جلو',
      'به جلو حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.moveForward);
    }

    if (_matchesCommand(text, const [
      'برو عقب',
      'برگرد عقب',
      'حرکت به عقب',
      'یه کم برو عقب',
      'کمی برو عقب',
      'به عقب حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.moveBackward);
    }

    if (_matchesCommand(text, const [
      'به چپ بپیچ',
      'به چپ بچرخ',
      'بپیچ چپ',
      'برو سمت چپ',
      'به چپ حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.turnLeft);
    }

    if (_matchesCommand(text, const [
      'به راست بپیچ',
      'به راست بچرخ',
      'بپیچ راست',
      'برو سمت راست',
      'به راست حرکت کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.turnRight);
    }

    return null;
  }

  static bool _matchesCommand(String text, List<String> phrases) {
    return phrases.any((phrase) =>
        text == phrase ||
        text == '$phrase لطفا' ||
        text == 'لطفا $phrase');
  }
}
