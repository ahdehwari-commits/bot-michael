import 'dart:async';
import 'package:flutter/material.dart';
import 'services/robot_command_parser.dart';
import 'services/michael_persian_speech.dart';
class MichaelRobotLabPage extends StatefulWidget {const MichaelRobotLabPage({super.key});@override State<MichaelRobotLabPage> createState()=>_MichaelRobotLabPageState();}
class _MichaelRobotLabPageState extends State<MichaelRobotLabPage>{
 final _input=TextEditingController();
 final _wakeInput=TextEditingController();
 final _phraseInput=TextEditingController();
 String _phraseTarget='حرکت به جلو';
 final _wakeProfile=MichaelWakePhraseProfile();
 Timer? _timer; bool _wakeReady=false; String _wakeMessage='عبارت‌های پیش‌فرض مایکل فعال‌اند.';double _heading=0;bool _moving=false,_person=false;String _status='مدل نرم‌افزاری؛ هیچ سخت‌افزاری متصل نیست.';final List<String> _log=[];
 @override void initState(){super.initState();_loadWakeProfile();}
 Future<void> _loadWakeProfile() async {await _wakeProfile.load();await MichaelPersianSpeech.loadCustomPhrases();if(mounted)setState(()=>_wakeReady=true);}
 Future<void> _addLocalPhrase() async {try{await MichaelPersianSpeech.addCustomPhrase(_phraseInput.text,_phraseTarget);_phraseInput.clear();if(mounted)setState(()=>_wakeMessage='عبارت تمرینی محلی ذخیره شد و در تشخیص فرمان متنی استفاده می‌شود.');}catch(e){if(mounted)setState(()=>_wakeMessage='ذخیره عبارت ناموفق بود: $e');}}
 Future<void> _removeLocalPhrase(String phrase) async {await MichaelPersianSpeech.removeCustomPhrase(phrase);if(mounted)setState(()=>_wakeMessage='عبارت تمرینی حذف شد.');}
 Future<void> _addWakeAlias() async {try{await _wakeProfile.addAlias(_wakeInput.text);_wakeInput.clear();if(mounted)setState(()=>_wakeMessage='عبارت بیدارباش روی همین گوشی ذخیره شد.');}catch(e){if(mounted)setState(()=>_wakeMessage='عبارت معتبر نیست: $e');}}
 Future<void> _removeWakeAlias(String alias) async {await _wakeProfile.removeAlias(alias);if(mounted)setState(()=>_wakeMessage='عبارت حذف شد.');}
 static const _objects=[('شخص','چپ و روبه‌رو',1.8,Icons.person),('صندلی','روبه‌رو',1.2,Icons.chair),('میز','راست',2.0,Icons.table_restaurant),('بالش','چپ',0.8,Icons.weekend),('تلویزیون','روبه‌رو',2.5,Icons.tv)];
 void _logIt(String s){setState(()=>_log.insert(0,s));}
 void _stop(){_timer?.cancel();_timer=null;setState(()=>_moving=false);_status='توقف مجازی؛ خروجی‌ها آزاد شدند.';_logIt('STOP (simulation)');}
 void _submit(){final raw=_input.text.trim();_input.clear();if(raw.isEmpty)return;final c=MichaelCommandParser.parse(raw);if(c==null){setState(()=>_status='عبارت به فرمان حرکتی تبدیل نشد.');_logIt('بدون فرمان: '+raw);return;}_logIt('فرمان: '+raw);switch(c.type){
 case MichaelCommandType.stop:_stop();return;
 case MichaelCommandType.rotate:_rotate(c.degrees??90);return;
 case MichaelCommandType.searchPerson:_search();return;
 case MichaelCommandType.identifyScene:setState(()=>_status='صحنه مجازی: شخص، میز، صندلی، بالش و تلویزیون؛ فاصله‌ها نمونه‌اند.');return;
 default:setState(()=>_status='فرمان '+c.type.name+' فقط در مدل ثبت شد؛ موتور واقعی متصل نیست.');return;
 }}
 void _rotate(int d){_timer?.cancel();final start=_heading;var n=0;final count=(d/5).ceil();setState(()=>_moving=true);_timer=Timer.periodic(const Duration(milliseconds:50),(t){if(!mounted){t.cancel();return;}n++;setState(()=>_heading=(start+d*(n/count))%360);if(n>=count){t.cancel();_timer=null;setState(()=>_moving=false);_logIt('زاویه هدف '+d.toString()+'° رسید (مجازی)');}});}
 void _search(){_timer?.cancel();var n=0;final start=_heading;setState(()=>_moving=true);_timer=Timer.periodic(const Duration(milliseconds:80),(t){if(!mounted){t.cancel();return;}n++;setState(()=>_heading=(start+n*4)%360);if((_heading-236).abs()<5){t.cancel();_timer=null;setState(()=>_moving=false);_person=true;_status='شخص در زاویه نمونه ۲۳۶° و فاصله نمونه ۱٫۸ متر پیدا شد.';_logIt('شخص پیدا شد (مجازی)');}else if(n>=90){t.cancel();_timer=null;setState(()=>_moving=false);_status='یک دور اسکن شد؛ شخص پیدا نشد.';}});}
 @override void dispose(){_timer?.cancel();_input.dispose();_wakeInput.dispose();_phraseInput.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('آزمایشگاه ربات مایکل'),actions:const[Padding(padding:EdgeInsets.all(8),child:Chip(label:Text('شبیه‌سازی')))]),body:ListView(padding:const EdgeInsets.all(14),children:[
 const Card(child:Padding(padding:EdgeInsets.all(12),child:Text('مدل نرم‌افزاری: دوربین، ژیروسکوپ، بلوتوث و موتور واقعی فعال نیستند. فاصله‌ها ساختگی‌اند.'))),
 Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[Text('زاویه مجازی: '+_heading.toStringAsFixed(0)+'°'),LinearProgressIndicator(value:_heading/360),Text(_moving?'در حال حرکت مجازی':'متوقف'),Text(_status),FilledButton.icon(onPressed:_moving?null:_search,icon:const Icon(Icons.radar),label:const Text('جست‌وجوی شخص ۳۶۰ درجه')),OutlinedButton.icon(onPressed:_moving?null:()=>_rotate(90),icon:const Icon(Icons.rotate_right),label:const Text('چرخش ۹۰ درجه')),TextButton.icon(onPressed:_moving?_stop:null,icon:const Icon(Icons.stop),label:const Text('توقف فوری'))]))),
 Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[const Text('تمرین فرمان فارسی محاوره‌ای',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),TextField(controller:_input,onSubmitted:(_)=>_submit(),decoration:InputDecoration(hintText:'مثلاً: مایکل، یه دور کامل بچرخ',border:const OutlineInputBorder(),suffixIcon:IconButton(onPressed:_submit,icon:const Icon(Icons.send)))),Wrap(spacing:6,children:['برو جلو','وایسا','۹۰ درجه به راست بچرخ','نیم دور بچرخ','یه دور کامل بچرخ','دنبال من بگرد','محیط را بررسی کن','بازو رو بالا ببر'].map((s)=>ActionChip(label:Text(s),onPressed:(){_input.text=s;_submit();})).toList())]))),
 Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
 const Text('تمرین محلی بیدارباش «مایکل»',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
 const Text('این بخش عبارت‌های جایگزین را روی گوشی ذخیره می‌کند؛ مدل صوتی را آموزش نمی‌دهد.'),
 Text(_wakeReady?_wakeMessage:'در حال خواندن عبارت‌های ذخیره‌شده...'),
 TextField(controller:_wakeInput,decoration:const InputDecoration(hintText:'مثلاً: مایکل جان',border:OutlineInputBorder())),
 FilledButton.icon(onPressed:_wakeReady?_addWakeAlias:null,icon:const Icon(Icons.add),label:const Text('افزودن عبارت بیدارباش')),
 Wrap(spacing:6,children:_wakeProfile.aliases.map((a)=>InputChip(label:Text(a),onDeleted:['مایکل','مایکال','مایک','میکائیل'].contains(a)?null:()=>_removeWakeAlias(a))).toList()),
 const Divider(),
 const Text('یاد دادن عبارت محاوره‌ای به فرمان‌ها'),
 TextField(controller:_phraseInput,decoration:const InputDecoration(hintText:'مثلاً: برو دیگه',border:OutlineInputBorder())),
 DropdownButtonFormField<String>(value:_phraseTarget,decoration:const InputDecoration(labelText:'معنی این عبارت'),items:const [
 DropdownMenuItem(value:'حرکت به جلو',child:Text('حرکت به جلو')),
 DropdownMenuItem(value:'توقف',child:Text('توقف')),
 DropdownMenuItem(value:'چرخش ۹۰ درجه',child:Text('چرخش ۹۰ درجه')),
 DropdownMenuItem(value:'دنبال من بگرد',child:Text('جست‌وجوی شخص')),
 DropdownMenuItem(value:'محیط را بررسی کن',child:Text('بررسی محیط')),
 ],onChanged:(v){if(v!=null)setState(()=>_phraseTarget=v);}),
 FilledButton.tonalIcon(onPressed:_addLocalPhrase,icon:const Icon(Icons.school),label:const Text('ذخیره عبارت تمرینی')),
 ...MichaelPersianSpeech.customPhrases.entries.map((e)=>ListTile(dense:true,title:Text(e.key),subtitle:Text('معنی: '+e.value),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>_removeLocalPhrase(e.key)))),
 ]))),
 Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('بینایی و فاصله‌یابی — صحنه نمونه',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),..._objects.map((o)=>ListTile(leading:Icon(o.$4),title:Text(o.$1),subtitle:Text('جهت: '+o.$2+' · فاصله نمونه: '+o.$3.toString()+' متر'))),const Text('این اعداد خروجی دوربین یا مدل عمق نیستند؛ فقط داده آزمایشی هستند.'),Text(_person?'شخص در صحنه مجازی پیدا شده است.':'هنوز جست‌وجوی شخص اجرا نشده است.')]))),
 Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('گزارش آزمایش'),if(_log.isEmpty)const Text('هنوز آزمایشی اجرا نشده است.'),..._log.map((s)=>Text(s,style:const TextStyle(fontSize:12))),TextButton(onPressed:()=>setState(_log.clear),child:const Text('پاک کردن گزارش'))]))),
 ])));
}