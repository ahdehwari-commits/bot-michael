import 'package:shared_preferences/shared_preferences.dart';
import 'michael_startup_diagnostics.dart';
class MichaelPersianSpeech {
 static final Map<String,String> _customPhrases = <String,String>{};
 static const _phraseKey = 'michael_local_command_phrases_v1';
 static Future<void> loadCustomPhrases() async {
  await MichaelStartupDiagnostics.mark('WAKE-PREF-411', 'Before SharedPreferences for custom command phrases');
  final p=await SharedPreferences.getInstance();
  await MichaelStartupDiagnostics.mark('WAKE-PREF-412', 'SharedPreferences ready for custom command phrases');
  final stored=p.getStringList(_phraseKey)??const <String>[];
  _customPhrases.clear();
  for(final row in stored){final parts=row.split('|');if(parts.length==2)_customPhrases[parts[0]]=parts[1];}
 }
 static Map<String,String> get customPhrases=>Map.unmodifiable(_customPhrases);
 static Future<void> addCustomPhrase(String phrase,String canonical) async {
  final key=normalize(phrase);if(key.isEmpty||key.length>60)throw ArgumentError('عبارت تمرینی معتبر نیست.');
  _customPhrases[key]=canonical;await _saveCustomPhrases();
 }
 static Future<void> removeCustomPhrase(String phrase) async { _customPhrases.remove(normalize(phrase));await _saveCustomPhrases(); }
 static Future<void> _saveCustomPhrases() async {
  await MichaelStartupDiagnostics.mark('WAKE-PREF-413', 'Before SharedPreferences save for custom command phrases');
  final p=await SharedPreferences.getInstance();
  await MichaelStartupDiagnostics.mark('WAKE-PREF-414', 'SharedPreferences ready for custom command phrase save');
  await p.setStringList(_phraseKey,_customPhrases.entries.map((e)=>'${e.key}|${e.value}').toList());
 }
 static String normalize(String value) {
  var t=value.replaceAll('ي','ی').replaceAll('ك','ک').replaceAll(RegExp(r'[\u064B-\u065F\u0670]'),'').replaceAll('‌',' ').replaceAll(RegExp(r'\s+'),' ').trim().toLowerCase();
  if(_customPhrases.containsKey(t))return _customPhrases[t]!;
  const m={'بازو رو بالا':'بازو را بالا','بازو رو پایین':'بازو را پایین','وایسا':'توقف','وایستا':'توقف','نگه دار':'توقف','نگهش دار':'توقف','برو جلو':'حرکت به جلو','بیا جلو':'حرکت به جلو','برو عقب':'حرکت به عقب','راه بیفت':'حرکت به جلو','بزن بریم':'حرکت به جلو','نیم دور':'چرخش ۱۸۰ درجه','یه دور کامل':'چرخش ۳۶۰ درجه','یه ربع دور':'چرخش ۹۰ درجه'};
  for(final e in m.entries){t=t.replaceAll(e.key,e.value);} return t.replaceAll(RegExp(r'\s+'),' ').trim();
 }
}
class MichaelWakePhraseProfile {
 static const _key='michael_wake_aliases_v1';
 final Set<String> _aliases={'مایکل','مایکال','مایک','میکائیل'};
 List<String> get aliases=>_aliases.toList()..sort();
 Future<void> load() async {
  await MichaelStartupDiagnostics.mark('WAKE-PREF-421', 'Before SharedPreferences for wake aliases');
  final p=await SharedPreferences.getInstance();
  await MichaelStartupDiagnostics.mark('WAKE-PREF-422', 'SharedPreferences ready for wake aliases');
  _aliases.addAll((p.getStringList(_key)??[]).map(MichaelPersianSpeech.normalize));
 }
 Future<void> addAlias(String phrase) async {final v=MichaelPersianSpeech.normalize(phrase);if(v.isEmpty||v.length>40)throw ArgumentError('عبارت باید بین ۱ تا ۴۰ نویسه باشد.');_aliases.add(v);await _save();}
 Future<void> removeAlias(String phrase) async {final v=MichaelPersianSpeech.normalize(phrase);if(!{'مایکل','مایکال','مایک','میکائیل'}.contains(v)){_aliases.remove(v);await _save();}}
 String? remainderAfterWakeWord(String input) {
  final t=MichaelPersianSpeech.normalize(input);final a=_aliases.toList()..sort((x,y)=>y.length.compareTo(x.length));
  for(final alias in a){final pattern='(?:^|[\\s،,.!؟?])('+RegExp.escape(alias)+')(?=\$|[\\s،,.!؟?])';final m=RegExp(pattern).firstMatch(t);if(m!=null)return t.substring(m.end).replaceFirst(RegExp(r'^[،,.!؟?\s]+'),'').trim();}
  return null;
 }
 Future<void> _save() async {
  await MichaelStartupDiagnostics.mark('WAKE-PREF-423', 'Before SharedPreferences save for wake aliases');
  final p=await SharedPreferences.getInstance();
  await MichaelStartupDiagnostics.mark('WAKE-PREF-424', 'SharedPreferences ready for wake alias save');
  await p.setStringList(_key,_aliases.where((a)=>!{'مایکل','مایکال','مایک','میکائیل'}.contains(a)).toList()..sort());
 }
}