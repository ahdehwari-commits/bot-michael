import 'michael_persian_speech.dart';
enum MichaelCommandType {moveForward,moveBackward,turnLeft,turnRight,stop,armUp,armDown,rotate,searchPerson,identifyScene}
class MichaelCommand {const MichaelCommand(this.type,{this.degrees});final MichaelCommandType type;final int? degrees;}
class MichaelCommandParser {
 static MichaelCommand? parse(String input){
  final t=MichaelPersianSpeech.normalize(input).replaceAll('۰','0').replaceAll('۱','1').replaceAll('۲','2').replaceAll('۳','3').replaceAll('۴','4').replaceAll('۵','5').replaceAll('۶','6').replaceAll('۷','7').replaceAll('۸','8').replaceAll('۹','9').replaceAll(RegExp(r'[،.!؟?]+'),' ').trim();
  if(t.isEmpty)return null;
  if(_has(t,['نرو','نچرخ','حرکت نکن','حرکت نده','نکن','انجام نده','لازم نیست حرکت']))return null;
  if(_has(t,['توقف','ایست','بایست','استپ','صبر کن','همین جا بمان','حرکت را متوقف کن','موتورها را قطع کن']))return const MichaelCommand(MichaelCommandType.stop);
  if(_has(t,['دنبال من بگرد','دنبالم بگرد','شخص را پیدا کن','آدم پیدا کن','یک شخص پیدا کن','یه نفر پیدا کن','دنبال شخص بگرد']))return const MichaelCommand(MichaelCommandType.searchPerson);
  if(_has(t,['چی می بینی','چه چیزهایی می بینی','محیط را بررسی کن','اشیا را شناسایی کن','اشیا را پیدا کن','شیء را پیدا کن','چه چیزی اینجاست','اطراف را بررسی کن']))return const MichaelCommand(MichaelCommandType.identifyScene);
  if(_has(t,['بازو بالا','دست بالا','بازو را بالا','بازوتو بالا']))return const MichaelCommand(MichaelCommandType.armUp);
  if(_has(t,['بازو پایین','دست پایین','بازو را پایین','بازوتو پایین']))return const MichaelCommand(MichaelCommandType.armDown);
  if(_has(t,['چرخش','بچرخ','دور خودت','به راست بچرخ','به چپ بچرخ','یه دور','نیم دور','ربع دور'])){
   var d=90;if(t.contains('360')||t.contains('یک دور')||t.contains('دور کامل'))d=360;else if(t.contains('180')||t.contains('نیم دور'))d=180;else if(t.contains('45'))d=45;else if(t.contains('90')||t.contains('ربع دور'))d=90;return MichaelCommand(MichaelCommandType.rotate,degrees:d);
  }
  if(_has(t,['جلو','حرکت به جلو','حرکت کن','برو','راه بیفت']))return const MichaelCommand(MichaelCommandType.moveForward);
  if(_has(t,['عقب','حرکت به عقب','برگرد عقب']))return const MichaelCommand(MichaelCommandType.moveBackward);
  if(_has(t,['چپ','به چپ']))return const MichaelCommand(MichaelCommandType.turnLeft);
  if(_has(t,['راست','به راست']))return const MichaelCommand(MichaelCommandType.turnRight);
  return null;
 }
 static bool _has(String t,List<String> p)=>p.any((v)=>t==v||t.contains(v));
}