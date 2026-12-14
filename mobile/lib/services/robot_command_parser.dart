import 'michael_persian_speech.dart';
import '../plugins/michael_plugin_registry.dart';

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
  followLine,
  footballMode,
  pluginSkill,
}

class MichaelCommand {
  const MichaelCommand(
    this.type, {
    this.degrees,
    this.pluginId,
    this.pluginCommandId,
    this.pluginSkill,
  });
  final MichaelCommandType type;
  final int? degrees;
  final String? pluginId;
  final String? pluginCommandId;
  final String? pluginSkill;
}

class MichaelCommandParser {
  static MichaelCommand? parse(
    String input, {
    MichaelPluginRegistry? pluginRegistry,
  }) {
    var text = MichaelPersianSpeech.normalize(input)
        .replaceAll('۰', '0').replaceAll('۱', '1').replaceAll('۲', '2')
        .replaceAll('۳', '3').replaceAll('۴', '4').replaceAll('۵', '5')
        .replaceAll('۶', '6').replaceAll('۷', '7').replaceAll('۸', '8')
        .replaceAll('۹', '9')
        .replaceAll(RegExp(r'[،.!؟?]+'), ' ')
        .replaceAll(RegExp(r'\\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;

    text = text.replaceFirst(
      RegExp(r'^(مایکل|مایکال|مایک|میکائیل)[، ]*'), '').trim();
    if (text.isEmpty) return null;

    // Negation always wins: never move on a prohibited action.
    if (RegExp(
      r'(نرو|نچرخ|نپیچ|حرکت نکن|حرکت نده|بالا نبر|پایین نبر|'
      r'نمی ?خوام.*(حرکت|بچرخ|بپیچ)|لازم نیست.*(حرکت|بچرخ|بپیچ))',
    ).hasMatch(text)) return null;

    // STOP has highest priority, including compound utterances.
    if (RegExp(
      r'(^| )(توقف|ایست|بایست|وایسا|وایستا|استپ|صبر کن|نگه دار)( |$)',
    ).hasMatch(text) || _matches(text, const [
      'همین جا بمان', 'حرکت را متوقف کن', 'موتورها را قطع کن',
    ])) {
      return const MichaelCommand(MichaelCommandType.stop);
    }

    final pluginMatch = pluginRegistry?.resolveCommand(text);
    if (pluginMatch != null) {
      return MichaelCommand(
        MichaelCommandType.pluginSkill,
        pluginId: pluginMatch.pluginId,
        pluginCommandId: pluginMatch.commandId,
        pluginSkill: pluginMatch.skill,
      );
    }

    if (_matches(text, const [
      'دنبال من بگرد', 'دنبالم بگرد', 'شخص را پیدا کن', 'آدم پیدا کن',
      'یک شخص پیدا کن', 'یه نفر پیدا کن', 'دنبال شخص بگرد',
    ])) return const MichaelCommand(MichaelCommandType.searchPerson);

    if (_matches(text, const [
      'چی می بینی', 'چه چیزهایی می بینی', 'محیط را بررسی کن',
      'اشیا را شناسایی کن', 'اشیا را پیدا کن', 'شیء را پیدا کن',
      'چه چیزی اینجاست', 'اطراف را بررسی کن',
    ])) return const MichaelCommand(MichaelCommandType.identifyScene);

    if (_matches(text, const [
      'خط رو دنبال کن', 'خط را دنبال کن', 'دنبال خط برو',
      'مسیر خطی را دنبال کن', 'مسیر رو دنبال کن', 'دنبال کردن خط',
    ])) return const MichaelCommand(MichaelCommandType.followLine);

    if (_matches(text, const [
      'فوتبالیست شو', 'ربات فوتبالیست شو', 'برو فوتبال بازی کن',
      'توپ را دنبال کن', 'توپ رو دنبال کن', 'دنبال توپ برو',
    ])) return const MichaelCommand(MichaelCommandType.footballMode);

    if (_matches(text, const [
      'بازو بالا', 'دست بالا', 'بازو را بالا', 'بازوتو بالا',
      'بازو رو بالا ببر', 'بازو را بالا ببر', 'دستت رو بالا ببر',
    ])) return const MichaelCommand(MichaelCommandType.armUp);

    if (_matches(text, const [
      'بازو پایین', 'دست پایین', 'بازو را پایین',
      'بازو رو پایین بیار', 'دستت رو پایین بیار',
    ])) return const MichaelCommand(MichaelCommandType.armDown);

    final rotationVerb = RegExp(r'(بچرخ|بچرخون|چرخش|دور خودت)').hasMatch(text);
    if (rotationVerb) {
      final number = RegExp(r'(?<![0-9])[0-9]+(?![0-9])').firstMatch(text);
      final valid = RegExp(r'(?<![0-9])(45|90|180|360)(?![0-9])').firstMatch(text);
      if (number != null && valid == null) return null;
      final degrees = valid != null ? int.parse(valid.group(1)!) :
          text.contains('یه دور') || text.contains('یک دور') || text.contains('دور کامل') ? 360 :
          text.contains('نیم دور') ? 180 : 90;
      final isClearRotation = valid != null ||
          text.contains('نیم دور') || text.contains('ربع دور') ||
          text.contains('دور کامل') || text.contains('یه دور') ||
          text.contains('یک دور') ||
          RegExp(r'^(بچرخ|بچرخون|چرخش|دور خودت)( سمت (چپ|راست))?$').hasMatch(text);
      if (isClearRotation) {
        return MichaelCommand(MichaelCommandType.rotate, degrees: degrees);
      }
      return null;
    }

    if (_matches(text, const [
      'برو جلو', 'بیا جلو', 'حرکت به جلو', 'حرکت کن', 'راه بیفت',
      'یه کم برو جلو', 'کمی برو جلو', 'یه کم حرکت به جلو', 'کمی حرکت به جلو', 'به جلو حرکت کن',
    ])) return const MichaelCommand(MichaelCommandType.moveForward);

    if (_matches(text, const [
      'برو عقب', 'برگرد عقب', 'حرکت به عقب', 'یه کم برو عقب',
      'کمی برو عقب', 'یه کم حرکت به عقب', 'کمی حرکت به عقب', 'به عقب حرکت کن',
    ])) return const MichaelCommand(MichaelCommandType.moveBackward);

    if (_matches(text, const [
      'به چپ بپیچ', 'به چپ بچرخ', 'بپیچ چپ', 'برو سمت چپ',
      'به چپ حرکت کن', 'به چپ',
    ])) return const MichaelCommand(MichaelCommandType.turnLeft);

    if (_matches(text, const [
      'به راست بپیچ', 'به راست بچرخ', 'بپیچ راست', 'برو سمت راست',
      'به راست حرکت کن', 'به راست',
    ])) return const MichaelCommand(MichaelCommandType.turnRight);

    return null;
  }

  static bool _matches(String text, List<String> phrases) =>
      phrases.any((phrase) => text == phrase ||
          text == '$phrase لطفا' || text == 'لطفا $phrase');
}
