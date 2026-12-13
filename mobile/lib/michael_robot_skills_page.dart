import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'services/michael_color_vision.dart';
import 'services/michael_soccer_tactics.dart';

enum MichaelTrackingMode { line, football }

class MichaelRobotSkillsPage extends StatefulWidget {
  const MichaelRobotSkillsPage({super.key, this.initialMode = MichaelTrackingMode.line});
  final MichaelTrackingMode initialMode;
  @override
  State<MichaelRobotSkillsPage> createState() => _MichaelRobotSkillsPageState();
}

class _MichaelRobotSkillsPageState extends State<MichaelRobotSkillsPage> {
  static const analyzer = MichaelColorVisionAnalyzer();
  static const goalDetector = GoalPostPairDetector();
  CameraController? camera;
  List<CameraDescription> cameras = [];
  String? cameraName;
  late MichaelTrackingMode mode;
  ColorTarget? target;
  ColorTarget? goalTarget;
  GoalObservation goalObservation = GoalObservation.missing;
  ColorTrackObservation observation = ColorTrackObservation.missing;
  bool initializing = true, busyFrame = false, busy = false, testsPassed = false;
  int colorTolerance = 42;
  double hueTolerance = 20;
  int frames = 0;
  DateTime lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  String status = 'دوربین در حال آماده‌سازی است.';
  String testReport = 'آزمون داخلی اجرا نشده است.';

  @override
  void initState() { super.initState(); mode = widget.initialMode; initCamera(); }

  Future<void> initCamera() async {
    try {
      cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('هیچ دوربینی پیدا نشد.');
      final backs = cameras.where((c) => c.lensDirection == CameraLensDirection.back).toList();
      await openCamera(backs.isEmpty ? cameras.first : backs.first);
    } catch (e) {
      if (mounted) setState(() { initializing = false; status = 'خطای دوربین: ' + e.toString(); });
    }
  }

  Future<void> openCamera(CameraDescription d) async {
    setState(() { initializing = true; status = 'در حال بازکردن ' + d.name; });
    final old = camera; camera = null;
    if (old != null) { if (old.value.isStreamingImages) await old.stopImageStream(); await old.dispose(); }
    final c = CameraController(d, ResolutionPreset.medium, enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);
    try {
      await c.initialize();
      if (!mounted) { await c.dispose(); return; }
      camera = c; cameraName = d.name;
      await c.startImageStream(onFrame);
      if (mounted) setState(() { initializing = false; status = 'تصویر زنده فعال است؛ رنگ هدف را از مرکز کادر نمونه‌برداری کن.'; });
    } catch (e) {
      await c.dispose();
      if (mounted) setState(() { initializing = false; status = 'شروع جریان دوربین ناموفق: ' + e.toString(); });
    }
  }

  void onFrame(CameraImage image) {
    if (busyFrame || !mounted || (target == null && !(mode == MichaelTrackingMode.football && goalTarget != null))) return;
    if (DateTime.now().difference(lastFrame).inMilliseconds < 140) return;
    lastFrame = DateTime.now(); busyFrame = true;
    try {
      final f = toRgb(image);
      if (f == null) return;
      final o = target == null
          ? ColorTrackObservation.missing
          : mode == MichaelTrackingMode.line
              ? analyzer.analyzeLine(f, target!)
              : analyzer.analyzeBall(f, target!);
      final g = mode == MichaelTrackingMode.football && goalTarget != null
          ? goalDetector.detect(f, goalTarget!)
          : GoalObservation.missing;
      frames++;
      if (mounted) setState(() {
        observation = o;
        goalObservation = g;
        status = g.visible
          ? 'دهانه دروازه پیدا شد؛ مرکز افقی ${(g.centerX * 100).toStringAsFixed(0)}٪ · اطمینان ${(g.confidence * 100).toStringAsFixed(0)}٪.'
          : !o.found
              ? (mode == MichaelTrackingMode.line ? 'خط گم شد؛ توقف لازم است.' : target == null ? 'رنگ توپ را نمونه‌برداری کن.' : 'توپ گم شد؛ توقف و جست‌وجوی دوباره لازم است.')
              : o.offsetX < -0.12 ? 'هدف در چپ تصویر است؛ اصلاح جهت به چپ.'
              : o.offsetX > 0.12 ? 'هدف در راست تصویر است؛ اصلاح جهت به راست.'
              : 'هدف در مرکز تصویر است؛ مسیر مستقیم/نزدیک‌شدن فقط پس از بررسی مانع.';
      });
    } catch (e) { if (mounted) setState(() => status = 'خطای تحلیل: ' + e.toString()); }
    finally { busyFrame = false; }
  }

  RgbFrame? toRgb(CameraImage image) {
    const w = 96, h = 72;
    if (image.planes.isEmpty) return null;
    final out = Uint8List(w * h * 3), sx = image.width / w, sy = image.height / h;
    for (var y = 0; y < h; y++) { final py = math.min(image.height - 1, (y * sy).floor()).toInt();
      for (var x = 0; x < w; x++) { final px = math.min(image.width - 1, (x * sx).floor()).toInt(); int r,g,b;
        if (image.format.group == ImageFormatGroup.bgra8888) {
          final p=image.planes.first, i=py*p.bytesPerRow+px*(p.bytesPerPixel??4);
          if(i+2>=p.bytes.length)return null; b=p.bytes[i];g=p.bytes[i+1];r=p.bytes[i+2];
        } else if(image.format.group == ImageFormatGroup.yuv420 && image.planes.length>=3) {
          final yp=image.planes[0],up=image.planes[1],vp=image.planes[2];
          final yi=py*yp.bytesPerRow+px*(yp.bytesPerPixel??1);
          final ui=(py~/2)*up.bytesPerRow+(px~/2)*(up.bytesPerPixel??1);
          final vi=(py~/2)*vp.bytesPerRow+(px~/2)*(vp.bytesPerPixel??1);
          if(yi>=yp.bytes.length||ui>=up.bytes.length||vi>=vp.bytes.length)return null;
          final yy=yp.bytes[yi].toDouble(),u=up.bytes[ui].toDouble()-128,v=vp.bytes[vi].toDouble()-128;
          r=(yy+1.402*v).round().clamp(0,255).toInt();g=(yy-0.344136*u-0.714136*v).round().clamp(0,255).toInt();b=(yy+1.772*u).round().clamp(0,255).toInt();
        } else { return null; }
        final i=(y*w+x)*3;out[i]=r;out[i+1]=g;out[i+2]=b;
      }
    }
    return RgbFrame(width:w,height:h,pixels:out);
  }

  Future<void> sampleColor({bool forGoal = false}) async {
    final c=camera;if(c==null||!c.value.isStreamingImages||busy)return;
    setState(()=>busy=true);
    try {
      await c.stopImageStream();
      final photo=await c.takePicture(), decoded=await decodeImageFromList(await photo.readAsBytes());
      final data=await decoded.toByteData(format:ui.ImageByteFormat.rawRgba);
      if(data==null)throw StateError('خواندن رنگ تصویر ناموفق بود.');
      final rgba=data.buffer.asUint8List(),rgb=Uint8List((rgba.length~/4)*3);
      for(var i=0,j=0;i+3<rgba.length;i+=4,j+=3){rgb[j]=rgba[i];rgb[j+1]=rgba[i+1];rgb[j+2]=rgba[i+2];}
      final color=analyzer.sampleCenter(RgbFrame(width:decoded.width,height:decoded.height,pixels:rgb));
      decoded.dispose();
      if(mounted)setState(() {
        final sampled = ColorTarget(color:color, tolerance:colorTolerance, hueToleranceDegrees:hueTolerance);
        if (forGoal) { goalTarget = sampled; goalObservation = GoalObservation.missing; }
        else { target = sampled; observation = ColorTrackObservation.missing; }
      });
    } catch(e){if(mounted)setState(()=>status='نمونه‌برداری رنگ ناموفق: '+e.toString());}
    finally{if(mounted&&c.value.isInitialized&&!c.value.isStreamingImages){try{await c.startImageStream(onFrame);}catch(_){}}if(mounted)setState(()=>busy=false);}
  }

  Future<void> runTests() async {
    var passed=0;final report=<String>[];
    void check(String name,bool ok){if(ok)passed++;report.add((ok?'✓ ':'✗ ')+name);}
    const red=RgbColor(230,25,25);
    RgbFrame make(void Function(Uint8List) draw){
      final p=Uint8List(64*48*3);
      for(var i=0;i<64*48;i++){p[i*3]=18;p[i*3+1]=18;p[i*3+2]=18;}
      draw(p);return RgbFrame(width:64,height:48,pixels:p);
    }
    void rect(Uint8List p,int l,int t,int r,int b){for(var y=t;y<=b;y++){for(var x=l;x<=r;x++){final i=(y*64+x)*3;p[i]=red.r;p[i+1]=red.g;p[i+2]=red.b;}}}
    final line=analyzer.analyzeLine(make((p)=>rect(p,43,20,46,47)),const ColorTarget(color:red));
    check('تشخیص خط و انحراف',line.found&&line.offsetX>0.2);
    check('تشخیص قطع خط',!analyzer.analyzeLine(make((_){}),const ColorTarget(color:red)).found);
    final ball=analyzer.analyzeBall(make((p)=>rect(p,28,18,35,25)),const ColorTarget(color:red));
    check('تشخیص لکه توپ',ball.found&&(ball.centerX-31.5).abs()<1);
    check('رد خط کشیده به‌عنوان توپ',!analyzer.analyzeBall(make((p)=>rect(p,5,25,58,27)),const ColorTarget(color:red)).found);
    final sample=analyzer.sampleCenter(make((p)=>rect(p,31,23,33,25)),radius:0);
    check('نمونه رنگ مرکز',sample.r==red.r&&sample.g==red.g);
    final goalPair = make((p) { rect(p,10,8,13,38); rect(p,50,8,53,38); });
    check('تشخیص جفت تیرک دروازه',goalDetector.detect(goalPair,const ColorTarget(color:red)).visible);
    final onePost = make((p) { rect(p,10,8,13,38); });
    check('رد یک تیرک به‌عنوان دروازه',!goalDetector.detect(onePost,const ColorTarget(color:red)).visible);
    if(mounted)setState(() { testsPassed=passed==report.length; testReport=passed.toString()+'/'+report.length.toString()+' آزمون موفق\n'+report.join('\n'); });
  }

  @override
  void dispose(){final c=camera;if(c!=null){if(c.value.isStreamingImages)c.stopImageStream();c.dispose();}super.dispose();}

  @override
  Widget build(BuildContext context){
    final c=camera,o=observation,t=target,g=goalObservation,gt=goalTarget;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:const Text('مهارت‌های بینایی مایکل')),
      body:ListView(padding:const EdgeInsets.all(14),children:[
        Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('ردیابی زنده دوربین واقعی',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
          Text('دوربین: '+(cameraName??'نامشخص')+' · دوربین‌های موجود: '+cameras.length.toString()),
          if(cameras.length>1)DropdownButton<String>(isExpanded:true,value:cameraName,
            items:cameras.map((d)=>DropdownMenuItem(value:d.name,child:Text(d.name+' · '+d.lensDirection.name))).toList(),
            onChanged:busy?null:(name){for(final d in cameras){if(d.name==name){openCamera(d);break;}}}),
          AspectRatio(aspectRatio:4/3,child:ClipRRect(borderRadius:BorderRadius.circular(12),
            child:initializing||c==null||!c.value.isInitialized?Center(child:Text(status)):CameraPreview(c))),
          const SizedBox(height:10),
          SegmentedButton<MichaelTrackingMode>(segments:const[
            ButtonSegment(value:MichaelTrackingMode.line,label:Text('دنبال‌کردن خط'),icon:Icon(Icons.route)),
            ButtonSegment(value:MichaelTrackingMode.football,label:Text('ردیابی توپ'),icon:Icon(Icons.sports_soccer)),
          ],selected:{mode},onSelectionChanged:(v)=>setState(() { mode=v.first; observation=ColorTrackObservation.missing; goalObservation=GoalObservation.missing; }),),
          const SizedBox(height:8),
          SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:busy||c==null||!c.value.isStreamingImages?null:sampleColor,
            icon:const Icon(Icons.colorize),label:Text(mode==MichaelTrackingMode.line?'نمونه‌برداری رنگ خط از مرکز':'نمونه‌برداری رنگ توپ از مرکز'))),
          if(mode==MichaelTrackingMode.football) ...[
            const SizedBox(height:6),
            SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:busy||c==null||!c.value.isStreamingImages?null:()=>sampleColor(forGoal:true),icon:const Icon(Icons.sports_soccer),label:const Text('نمونه‌برداری رنگ تیرک‌های دروازه'))),
            if(gt!=null) Row(children:[Container(width:22,height:22,decoration:BoxDecoration(color:Color.fromARGB(255,gt.color.r,gt.color.g,gt.color.b),border:Border.all(color:Colors.white))),const SizedBox(width:8),const Text('رنگ تیرک دروازه ثبت شد'),const Spacer(),TextButton(onPressed:()=>setState(() {goalTarget=null;goalObservation=GoalObservation.missing;}),child:const Text('پاک‌کردن'))]),
            if(g.visible) Text('دهانه دروازه: مرکز X=${g.centerX.toStringAsFixed(2)} · نیم‌عرض=${g.openingHalfWidth.toStringAsFixed(2)} · اطمینان=${(g.confidence*100).toStringAsFixed(0)}٪')
            else if(gt!=null) const Text('جفت تیرک در فریم فعلی پیدا نشد؛ هر دو تیرک باید در کادر باشند.'),
          ],
          if(t!=null)Row(children:[
            Container(width:25,height:25,decoration:BoxDecoration(color:Color.fromARGB(255,t.color.r,t.color.g,t.color.b),border:Border.all(color:Colors.white))),
            const SizedBox(width:8),Text('RGB('+t.color.r.toString()+','+t.color.g.toString()+','+t.color.b.toString()+')'),
            const Spacer(),TextButton(onPressed:()=>setState(()=>target=null),child:const Text('پاک‌کردن')),
          ]),
          if(t!=null) ...[
            const SizedBox(height:8),
            Text('حساسیت رنگ: '+colorTolerance.toString()),
            Slider(value:colorTolerance.toDouble(),min:12,max:100,divisions:22,
              onChanged:(v)=>setState(() { colorTolerance=v.round(); target=ColorTarget(color:t.color,tolerance:colorTolerance,hueToleranceDegrees:hueTolerance); }),),
            Text('دامنه اختلاف فام: '+hueTolerance.toStringAsFixed(0)+' درجه'),
            Slider(value:hueTolerance,min:5,max:60,divisions:11,
              onChanged:(v)=>setState(() { hueTolerance=v; target=ColorTarget(color:t.color,tolerance:colorTolerance,hueToleranceDegrees:hueTolerance); }),),
          ],
        ]))),
        Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('تستر و نتیجه',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
          Text('فریم‌های پردازش‌شده: '+frames.toString()+' · هدف: '+(o.found?'پیدا شد':'پیدا نشد')),
          if(o.found)Text('مرکز: '+o.centerX.toStringAsFixed(1)+','+o.centerY.toStringAsFixed(1)+' · انحراف: '+(o.offsetX*100).toStringAsFixed(1)+'٪ · پیکسل: '+o.pixelCount.toString()),
          if(mode==MichaelTrackingMode.football) Text('تشخیص جفت تیرک: '+(g.visible?'پیدا شد':'پیدا نشد')+(g.visible?' · اطمینان '+(g.confidence*100).toStringAsFixed(0)+'٪':'')),
          Text(status,style:const TextStyle(color:Colors.lightBlueAccent)),
          const Divider(),
          SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:runTests,icon:const Icon(Icons.fact_check),label:const Text('اجرای ۷ آزمون داخلی'))),
          Text(testReport,style:TextStyle(color:testsPassed?Colors.greenAccent:Colors.white70)),
        ]))),
        const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('این بخش فریم واقعی و زنده دوربین را تحلیل می‌کند. تشخیص توپ و تیرک دروازه در این مرحله بر اساس رنگ نمونه‌برداری‌شده است، نه مدل معنایی آموزش‌دیده. برای تشخیص دروازه هر دو تیرک باید در تصویر دیده شوند. خروجی جهت اصلاح و توقف را محاسبه می‌کند. حرکت خودکار موتورها تا تطبیق Firmware، برد، سیم‌بندی و ایمنی موانع عمداً فعال نیست؛ پروتکل BLE فعلی با کنترلر HC-05 قدیمی یکسان نیست.'))),
      ]),
    ));
  }
}
