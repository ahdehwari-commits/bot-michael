import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

/// First on-device vision milestone. Images remain on the phone.
class MichaelVisionPage extends StatefulWidget {
  const MichaelVisionPage({super.key});

  @override
  State<MichaelVisionPage> createState() => _MichaelVisionPageState();
}

class _MichaelVisionPageState extends State<MichaelVisionPage> {
  CameraController? _camera;
  late final ObjectDetector _objectDetector;
  late final FaceDetector _faceDetector;
  bool _initializing = true;
  bool _working = false;
  String _status = 'دوربین آماده‌سازی می‌شود...';
  int _faceCount = 0;
  int _objectCount = 0;
  List<String> _results = const [];

  @override
  void initState() {
    super.initState();
    _objectDetector = ObjectDetector(options: ObjectDetectorOptions(
      mode: DetectionMode.single,
      classifyObjects: true,
      multipleObjects: true,
    ));
    _faceDetector = FaceDetector(options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      enableTracking: true,
    ));
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('هیچ دوربینی پیدا نشد.');
      final selected = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(selected, ResolutionPreset.medium, enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _initializing = false;
        _status = 'دوربین آماده است؛ عکس بگیر تا تحلیل شود.';
      });
    } catch (error) {
      if (mounted) setState(() {
        _initializing = false;
        _status = 'راه‌اندازی دوربین ناموفق بود: $error';
      });
    }
  }

  Future<void> _captureAndAnalyze() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _working) return;
    setState(() {
      _working = true;
      _status = 'در حال ثبت و تحلیل تصویر روی گوشی...';
      _results = const [];
      _faceCount = 0;
      _objectCount = 0;
    });
    try {
      final picture = await camera.takePicture();
      final input = InputImage.fromFilePath(picture.path);
      final objects = await _objectDetector.processImage(input);
      final faces = await _faceDetector.processImage(input);
      if (!mounted) return;
      final lines = <String>[];
      for (var i = 0; i < faces.length; i++) {
        final face = faces[i];
        final tracking = face.trackingId == null ? '' : ' · رهگیری ${face.trackingId}';
        lines.add('چهره ${i + 1}$tracking · کادر ${face.boundingBox.width.round()}×${face.boundingBox.height.round()} پیکسل');
      }
      for (var i = 0; i < objects.length; i++) {
        final labels = objects[i].labels
            .map((label) => '${label.text} (${(label.confidence * 100).round()}٪)')
            .toList();
        lines.add('ناحیه ${i + 1}: ${labels.isEmpty ? 'بدون برچسب معنایی' : labels.join('، ')}');
      }
      setState(() {
        _faceCount = faces.length;
        _objectCount = objects.length;
        _results = lines;
        _status = lines.isEmpty
            ? 'چهره یا شیء قابل گزارش پیدا نشد.'
            : 'تحلیل محلی پایان یافت؛ $_faceCount چهره و $_objectCount ناحیه/شیء.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'تحلیل تصویر ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  void dispose() {
    _camera?.dispose();
    _objectDetector.close();
    _faceDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('بینایی مایکل · دوربین و تشخیص')),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('تصویر زنده دوربین', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                AspectRatio(
                  aspectRatio: 4 / 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _initializing
                        ? const Center(child: CircularProgressIndicator())
                        : camera != null && camera.value.isInitialized
                            ? CameraPreview(camera)
                            : Center(child: Text(_status, textAlign: TextAlign.center)),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: camera == null || _working ? null : _captureAndAnalyze,
                  icon: _working
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.center_focus_strong),
                  label: Text(_working ? 'در حال تشخیص...' : 'عکس بگیر و چهره‌ها و اشیا را پیدا کن'),
                )),
                const SizedBox(height: 8),
                Text(_status, style: const TextStyle(color: Colors.lightBlueAccent)),
              ]),
            )),
            const SizedBox(height: 10),
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('نتیجه تحلیل محلی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('چهره‌های شناسایی‌شده: $_faceCount'),
                Text('اشیا/ناحیه‌های شناسایی‌شده: $_objectCount'),
                const Divider(),
                if (_results.isEmpty) const Text('پس از گرفتن عکس، نتیجه اینجا نمایش داده می‌شود.'),
                ..._results.map((line) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.visibility_outlined),
                  title: Text(line),
                )),
              ]),
            )),
            const Card(child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'حریم خصوصی و دقت: تحلیل این مرحله روی خود گوشی و بدون ارسال تصویر به اینترنت انجام می‌شود. تشخیص چهره به معنی شناسایی هویت شخص نیست. مدل پایه اشیا دسته‌بندی عمومی ارائه می‌کند؛ برای تشخیص دقیق شخصِ تمام‌قد، صندلی، بطری و موانع باید مدل COCO/مدل اختصاصی آفلاین اضافه و روی A55 آزمایش شود. فاصله واقعی از یک عکس به‌تنهایی به دست نمی‌آید.',
              ),
            )),
          ],
        ),
      ),
    );
  }
}