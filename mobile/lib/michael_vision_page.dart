import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'services/michael_vision_sample_store.dart';

/// Real camera capture followed by explicit on-device photo analysis.
class MichaelVisionPage extends StatefulWidget {
  const MichaelVisionPage({super.key});

  @override
  State<MichaelVisionPage> createState() => _MichaelVisionPageState();
}

class _MichaelVisionPageState extends State<MichaelVisionPage> {
  CameraController? _camera;
  CameraLensDirection _selectedLens = CameraLensDirection.back;
  List<CameraDescription> _availableCameraDescriptions = const [];
  bool _liveVisionEnabled = true;
  bool _processingLiveFrame = false;
  DateTime _lastLiveFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _liveFaceCount = 0;
  int _liveObjectCount = 0;
  List<String> _liveLabels = const [];
  final Map<int, Offset> _previousFaceCenters = {};
  final Map<int, Offset> _previousObjectCenters = {};
  String _liveVisionStatus = 'در حال آماده‌سازی تحلیل زنده...';
  late final ObjectDetector _objectDetector;
  late final FaceDetector _faceDetector;
  final _referenceWidth = TextEditingController(text: '0.20');
  final _referenceDistance = TextEditingController(text: '1.00');
  XFile? _capturedPhoto;
  bool _initializing = true;
  bool _working = false;
  String _status = 'دوربین آماده‌سازی می‌شود...';
  int _faceCount = 0;
  int _objectCount = 0;
  List<String> _results = const [];
  List<DetectedObject> _detectedObjects = const [];
  final MichaelVisionSampleStore _sampleStore = MichaelVisionSampleStore();
  final TextEditingController _sampleLabel = TextEditingController();
  Uint8List? _sampleCrop;
  int? _selectedObjectIndex;
  String? _savedSamplePath;
  String? _calibratedLabel;
  double? _focalLengthPixels;
  double? _calibratedWidthMeters;
  double? _calibrationImageWidthPx;
  String? _calibrationCameraKey;

  @override
  void initState() {
    super.initState();
    _objectDetector = ObjectDetector(options: ObjectDetectorOptions(
      mode: DetectionMode.stream,
      classifyObjects: true,
      multipleObjects: true,
    ));
    _faceDetector = FaceDetector(options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      enableLandmarks: true,
      enableContours: true,
      enableClassification: true,
      enableTracking: true,
    ));
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('هیچ دوربینی پیدا نشد.');
      _availableCameraDescriptions = cameras;
      final selected = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        selected, ResolutionPreset.medium, enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _selectedLens = selected.lensDirection;
        _initializing = false;
        _status = 'دوربین آماده است؛ تحلیل زنده فعال است.';
        _liveVisionStatus = 'در حال شروع تحلیل زنده...';
      });
      await _startLiveVision(controller);
    } catch (error) {
      if (mounted) setState(() {
        _initializing = false;
        _status = 'راه‌اندازی دوربین ناموفق بود: $error';
      });
    }
  }


  String _cameraKey(CameraDescription camera) =>
      '${camera.name}|${camera.lensDirection.name}|${camera.sensorOrientation}';

  String _cameraLabel(CameraDescription camera) {
    final direction = camera.lensDirection == CameraLensDirection.front
        ? 'جلو'
        : camera.lensDirection == CameraLensDirection.back ? 'پشت' : 'خارجی';
    return '${camera.name} · ${direction} · ${camera.sensorOrientation}°';
  }

  Future<void> _stopLiveVision(CameraController? controller) async {
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) await controller.stopImageStream();
    } catch (_) {}
    while (_processingLiveFrame) {
      await Future.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> _startLiveVision(CameraController controller) async {
    if (!_liveVisionEnabled || !controller.value.isInitialized ||
        controller.value.isStreamingImages) return;
    try {
      await controller.startImageStream(_processLiveCameraFrame);
      if (mounted) setState(() => _liveVisionStatus = 'تحلیل زنده فعال است؛ دوربین را حرکت بده.');
    } catch (error) {
      if (mounted) setState(() => _liveVisionStatus = 'شروع تحلیل زنده ناموفق بود: $error');
    }
  }

  Future<void> _processLiveCameraFrame(CameraImage image) async {
    final camera = _camera;
    if (!_liveVisionEnabled || camera == null || _processingLiveFrame) return;
    final now = DateTime.now();
    if (now.difference(_lastLiveFrameAt) < const Duration(milliseconds: 650)) return;
    _lastLiveFrameAt = now;
    _processingLiveFrame = true;
    try {
      final rotation = _liveImageRotation(camera);
      final format = InputImageFormatValue.fromRawValue(image.format.raw);
      if (rotation == null || format == null || image.planes.isEmpty) {
        if (mounted) setState(() => _liveVisionStatus =
            'قالب یا چرخش فریم دوربین پشتیبانی نمی‌شود: ${image.format.group}');
        return;
      }
      final bytes = WriteBuffer();
      for (final plane in image.planes) {
        bytes.putUint8List(plane.bytes);
      }
      final input = InputImage.fromBytes(
        bytes: bytes.done().buffer.asUint8List(),
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: image.planes.first.bytesPerRow,
        ),
      );
      final objects = await _objectDetector.processImage(input);
      final faces = await _faceDetector.processImage(input);
      final labels = <String>[];
      final isQuarterTurn = rotation == InputImageRotation.rotation90deg ||
          rotation == InputImageRotation.rotation270deg;
      final rotatedWidth = isQuarterTurn ? image.height.toDouble() : image.width.toDouble();
      final rotatedHeight = isQuarterTurn ? image.width.toDouble() : image.height.toDouble();
      for (final face in faces.take(5)) {
        final id = face.trackingId == null ? 'بدون شناسه' : 'رهگیری ${face.trackingId}';
        final centerX = (face.boundingBox.center.dx / rotatedWidth * 100).clamp(0, 100).round();
        final centerY = (face.boundingBox.center.dy / rotatedHeight * 100).clamp(0, 100).round();
        final distance = _liveDistanceForWidth(face.boundingBox.width, rotatedWidth, 'چهره');
        final distanceText = distance == null ? '' : ' · فاصله تقریبی ${distance.toStringAsFixed(2)} متر';
        final movement = _relativeMovement(_previousFaceCenters, face.trackingId, face.boundingBox.center, rotatedWidth, rotatedHeight);
        labels.add('چهره · $id · موقعیت تقریبی ${centerX}٪ افقی، ${centerY}٪ عمودی$distanceText$movement');
      }
      for (final object in objects.take(5)) {
        final label = object.labels.isEmpty ? 'شیء' : object.labels.first.text;
        final confidence = object.labels.isEmpty
            ? '' : ' ${(object.labels.first.confidence * 100).round()}٪';
        final centerX = (object.boundingBox.center.dx / rotatedWidth * 100).clamp(0, 100).round();
        final centerY = (object.boundingBox.center.dy / rotatedHeight * 100).clamp(0, 100).round();
        final distance = _liveDistanceForWidth(object.boundingBox.width, rotatedWidth, label);
        final distanceText = distance == null ? '' : ' · فاصله تقریبی ${distance.toStringAsFixed(2)} متر';
        final tracking = object.trackingId == null ? '' : ' · رهگیری شیء ${object.trackingId}';
        final movement = _relativeMovement(_previousObjectCenters, object.trackingId, object.boundingBox.center, rotatedWidth, rotatedHeight);
        labels.add('$label$confidence$tracking · موقعیت تقریبی ${centerX}٪ افقی، ${centerY}٪ عمودی$distanceText$movement');
      }
      if (!mounted) return;
      setState(() {
        _liveObjectCount = objects.length;
        _liveFaceCount = faces.length;
        _liveLabels = labels;
        _liveVisionStatus = 'تحلیل زنده: ${faces.length} چهره و ${objects.length} شیء/ناحیه';
      });
    } catch (error) {
      if (mounted) setState(() => _liveVisionStatus = 'خطای تحلیل زنده: $error');
    } finally {
      _processingLiveFrame = false;
    }
  }

  String _relativeMovement(Map<int, Offset> previous, int? id, Offset center, double width, double height) {
    if (id == null) return '';
    final old = previous[id];
    previous[id] = center;
    if (old == null) return ' · موقعیت اولیه';
    final dx = center.dx - old.dx;
    final dy = center.dy - old.dy;
    final thresholdX = width * 0.025;
    final thresholdY = height * 0.025;
    final directions = <String>[];
    if (dx.abs() >= thresholdX) directions.add(dx > 0 ? 'راست تصویر' : 'چپ تصویر');
    if (dy.abs() >= thresholdY) directions.add(dy > 0 ? 'پایین تصویر' : 'بالای تصویر');
    return directions.isEmpty ? ' · تقریباً ثابت در تصویر' : ' · جابه‌جایی در تصویر به ${directions.join(' و ')}';
  }

  double? _liveDistanceForWidth(double boxWidth, double frameWidth, String label) {
    final camera = _camera;
    if (camera == null ||
        _calibrationCameraKey != _cameraKey(camera.description) ||
        _calibrationImageWidthPx == null ||
        _calibratedWidthMeters == null ||
        _focalLengthPixels == null ||
        boxWidth <= 0 ||
        label.toLowerCase() != _calibratedLabel?.toLowerCase()) {
      return null;
    }
    final focalForFrame = _focalLengthPixels! * frameWidth / _calibrationImageWidthPx!;
    return focalForFrame * _calibratedWidthMeters! / boxWidth;
  }

  InputImageRotation? _liveImageRotation(CameraController camera) {
    final sensor = camera.description.sensorOrientation;
    final deviceDegrees = switch (camera.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final adjusted = camera.description.lensDirection == CameraLensDirection.front
        ? (sensor + deviceDegrees) % 360
        : (sensor - deviceDegrees + 360) % 360;
    return InputImageRotationValue.fromRawValue(adjusted);
  }

  Future<void> _selectCamera(String key) async {
    if (_working || _camera == null) return;
    CameraDescription? chosen;
    for (final item in _availableCameraDescriptions) {
      if (_cameraKey(item) == key) { chosen = item; break; }
    }
    if (chosen == null) return;
    setState(() {
      _working = true;
      _liveVisionStatus = 'در حال تغییر دوربین و بازراه‌اندازی تحلیل زنده...';
    });
    final previous = _camera;
    _camera = null;
    try {
      await _stopLiveVision(previous);
      await previous?.dispose();
      final controller = CameraController(
        chosen, ResolutionPreset.medium, enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _selectedLens = chosen!.lensDirection;
        _status = 'دوربین ${_cameraLabel(chosen)} فعال شد.';
        _liveFaceCount = 0;
        _liveObjectCount = 0;
        _liveLabels = const [];
        _previousFaceCenters.clear();
        _previousObjectCenters.clear();
      });
      await _startLiveVision(controller);
    } catch (error) {
      if (mounted) setState(() {
        _status = 'تغییر دوربین ناموفق بود: $error';
        _liveVisionStatus = 'تحلیل زنده متوقف شد.';
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _switchCamera() async {
    final target = _selectedLens == CameraLensDirection.back
        ? CameraLensDirection.front : CameraLensDirection.back;
    final candidates = _availableCameraDescriptions
        .where((item) => item.lensDirection == target).toList();
    if (candidates.isEmpty) {
      setState(() => _status = target == CameraLensDirection.front
          ? 'دوربین جلو روی این دستگاه پیدا نشد.'
          : 'دوربین پشت روی این دستگاه پیدا نشد.');
      return;
    }
    await _selectCamera(_cameraKey(candidates.first));
  }

  Future<void> _capturePhoto() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized || _working) return;
    setState(() {
      _working = true;
      _status = 'در حال ثبت عکس واقعی...';
      _results = const [];
      _detectedObjects = const [];
      _sampleCrop = null;
      _selectedObjectIndex = null;
      _savedSamplePath = null;
      _faceCount = 0;
      _objectCount = 0;
    });
    try {
      await _stopLiveVision(camera);
      final picture = await camera.takePicture();
      if (!mounted) return;
      setState(() {
        _capturedPhoto = picture;
        _status = 'عکس ثبت شد؛ حالا دکمه تحلیل عکس را بزن.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'ثبت عکس ناموفق بود: $error');
    } finally {
      if (mounted) {
        setState(() => _working = false);
        await _startLiveVision(camera);
      }
    }
  }

  Future<void> _analyzeCapturedPhoto() async {
    final picture = _capturedPhoto;
    if (picture == null || _working) return;
    setState(() {
      _working = true;
      _status = 'در حال تحلیل همان عکس ثبت‌شده روی گوشی...';
      _results = const [];
      _faceCount = 0;
      _objectCount = 0;
    });
    final liveCamera = _camera;
    try {
      await _stopLiveVision(liveCamera);
      final input = InputImage.fromFilePath(picture.path);
      final objects = await _objectDetector.processImage(input);
      final faces = await _faceDetector.processImage(input);
      if (!mounted) return;
      final lines = <String>[];
      for (var i = 0; i < faces.length; i++) {
        final face = faces[i];
        final yaw = face.headEulerAngleY?.toStringAsFixed(1) ?? '—';
        final roll = face.headEulerAngleZ?.toStringAsFixed(1) ?? '—';
        final smile = face.smilingProbability == null
            ? 'نامشخص'
            : '${(face.smilingProbability! * 100).round()}٪';
        final leftEye = face.leftEyeOpenProbability == null
            ? 'نامشخص'
            : '${(face.leftEyeOpenProbability! * 100).round()}٪';
        final tracking = face.trackingId == null ? '' : ' · شناسه رهگیری موقت ${face.trackingId}';
        final landmarkCount = face.landmarks.length;
        final faceDistance = _calibratedLabel == 'چهره' && _focalLengthPixels != null && _calibratedWidthMeters != null && face.boundingBox.width > 0
            ? ' · فاصله تخمینی ${(_focalLengthPixels! * _calibratedWidthMeters! / face.boundingBox.width).toStringAsFixed(2)} متر (کالیبراسیون چهره)'
            : '';
        lines.add(
          'چهره ${i + 1}$tracking · کادر ${face.boundingBox.width.round()}×${face.boundingBox.height.round()} پیکسل · زاویه افقی $yaw° · چرخش $roll° · لبخند $smile · چشم چپ باز $leftEye · تعداد نقاط کلیدی چهره: $landmarkCount$faceDistance',
        );
      }

      for (var i = 0; i < objects.length; i++) {
        final object = objects[i];
        final labels = object.labels
            .map((label) => '${label.text} (${(label.confidence * 100).round()}٪)')
            .toList();
        final label = object.labels.isEmpty ? 'شیء بدون برچسب' : object.labels.first.text;
        final boxWidth = object.boundingBox.width;
        var distance = '';
        if (_focalLengthPixels != null &&
            _calibratedLabel != null &&
            label.toLowerCase() == _calibratedLabel!.toLowerCase() &&
            boxWidth > 0 &&
            _calibratedWidthMeters != null) {
          final meters = _focalLengthPixels! * _calibratedWidthMeters! / boxWidth;
          distance = ' · فاصله تخمینی ${meters.toStringAsFixed(2)} متر (کالیبره‌شده برای همین نوع شیء)';
        }
        lines.add(
          'شیء ${i + 1}: ${labels.isEmpty ? label : labels.join('، ')} · کادر ${boxWidth.round()}×${object.boundingBox.height.round()} پیکسل$distance',
        );
      }

      setState(() {
        _faceCount = faces.length;
        _objectCount = objects.length;
        _detectedObjects = objects;
        _sampleCrop = null;
        _selectedObjectIndex = null;
        _savedSamplePath = null;
        _results = lines;
        _status = lines.isEmpty
            ? 'چهره یا شیء قابل گزارش پیدا نشد.'
            : 'تحلیل محلی پایان یافت؛ $_faceCount چهره و $_objectCount شیء/ناحیه.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'تحلیل تصویر ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }


  Future<void> _prepareObjectSample(int index) async {
    final picture = _capturedPhoto;
    if (picture == null || _working || index < 0 || index >= _detectedObjects.length) return;
    final object = _detectedObjects[index];
    setState(() {
      _working = true;
      _status = 'در حال برش پیکسلی ناحیه انتخاب‌شده از عکس اصلی...';
      _sampleCrop = null;
      _selectedObjectIndex = index;
      _savedSamplePath = null;
    });
    try {
      final crop = await _sampleStore.crop(imagePath: picture.path, box: object.boundingBox);
      if (!mounted) return;
      final suggested = object.labels.isEmpty ? 'شیء جدید' : object.labels.first.text;
      setState(() {
        _sampleCrop = crop;
        _sampleLabel.text = suggested;
        _status = 'برش واقعی آماده است؛ تصویر را بررسی و در صورت صحت تأیید کن.';
      });
    } catch (error) {
      if (mounted) setState(() {
        _sampleCrop = null;
        _status = 'ساخت برش ناموفق بود؛ مختصات تصویر نیاز به بررسی دارد: $error';
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _approveObjectSample() async {
    final picture = _capturedPhoto;
    final crop = _sampleCrop;
    final index = _selectedObjectIndex;
    final label = _sampleLabel.text.trim();
    if (picture == null || crop == null || index == null || _working) return;
    if (label.isEmpty) {
      setState(() => _status = 'برای ذخیره نمونه، نام شیء را وارد کن.');
      return;
    }
    setState(() {
      _working = true;
      _status = 'در حال ذخیره نمونه تأییدشده در حافظه محلی مایکل...';
    });
    try {
      final path = await _sampleStore.saveSample(
        pngBytes: crop,
        label: label,
        sourceLabel: _detectedObjects[index].labels.isEmpty
            ? 'unlabeled'
            : _detectedObjects[index].labels.first.text,
        sourceBox: _detectedObjects[index].boundingBox,
      );
      if (!mounted) return;
      setState(() {
        _savedSamplePath = path;
        _status = 'نمونه «$label» با موفقیت در بانک محلی ذخیره شد؛ وزن مدل تغییر نکرده است.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'ذخیره نمونه ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _calibrateFromFirstObject() async {
    final picture = _capturedPhoto;
    if (picture == null || _working) return;
    final width = double.tryParse(_referenceWidth.text.trim());
    final distance = double.tryParse(_referenceDistance.text.trim());
    if (width == null || distance == null || width <= 0 || distance <= 0) {
      setState(() => _status = 'عرض واقعی و فاصله اندازه‌گیری‌شده باید عدد مثبت باشند.');
      return;
    }
    setState(() {
      _working = true;
      _status = 'برای کالیبراسیون، اندازه کادر اولین شیء یا چهره عکس بررسی می‌شود...';
    });
    try {
      final input = InputImage.fromFilePath(picture.path);
      final objects = await _objectDetector.processImage(input);
      final faces = objects.isEmpty ? await _faceDetector.processImage(input) : const <Face>[];
      final pixelWidth = objects.isNotEmpty ? objects.first.boundingBox.width : faces.isNotEmpty ? faces.first.boundingBox.width : 0.0;
      if (pixelWidth <= 0) throw Exception('در این عکس شیء یا چهره مناسبی برای کالیبراسیون پیدا نشد.');
      final label = objects.isNotEmpty
          ? (objects.first.labels.isEmpty ? 'شیء بدون برچسب' : objects.first.labels.first.text)
          : 'چهره';
      final focal = pixelWidth * distance / width;
      final codec = await ui.instantiateImageCodec(await File(picture.path).readAsBytes());
      final decodedFrame = await codec.getNextFrame();
      final calibrationImageWidth = decodedFrame.image.width.toDouble();
      decodedFrame.image.dispose();
      codec.dispose();
      if (!mounted) return;
      setState(() {
        _calibratedLabel = label;
        _focalLengthPixels = focal;
        _calibratedWidthMeters = width;
        _calibrationImageWidthPx = calibrationImageWidth;
        _calibrationCameraKey = _camera == null ? null : _cameraKey(_camera!.description);
        _status = 'کالیبراسیون ثبت شد: $label با عرض واقعی ${width.toStringAsFixed(2)} متر و فاصله ${distance.toStringAsFixed(2)} متر.';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'کالیبراسیون ناموفق بود: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  void dispose() {
    _liveVisionEnabled = false;
    _camera?.dispose();
    _objectDetector.close();
    _faceDetector.close();
    _referenceWidth.dispose();
    _sampleLabel.dispose();
    _referenceDistance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('بینایی مایکل · آزمایش عکس واقعی')),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('مرحله ۱ · دوربین واقعی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text('دوربین فعال: ${_selectedLens == CameraLensDirection.front ? 'جلو' : _selectedLens == CameraLensDirection.back ? 'پشت' : 'خارجی'}'),
                if (_availableCameraDescriptions.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _camera == null ? null : _cameraKey(_camera!.description),
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'انتخاب دوربین / لنز فیزیکی'),
                    items: _availableCameraDescriptions.map((item) =>
                      DropdownMenuItem<String>(
                        value: _cameraKey(item),
                        child: Text(_cameraLabel(item), overflow: TextOverflow.ellipsis),
                      )).toList(),
                    onChanged: _working ? null : (value) {
                      if (value != null) _selectCamera(value);
                    },
                  ),
                ],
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
                SizedBox(width: double.infinity, child: OutlinedButton.icon(
                  onPressed: camera == null || _working ? null : _switchCamera,
                  icon: const Icon(Icons.cameraswitch),
                  label: const Text('تغییر دوربین جلو / پشت'),
                )),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: camera == null || _working ? null : _capturePhoto,
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('ثبت عکس واقعی'),
                )),
                if (_capturedPhoto != null) ...[
                  const SizedBox(height: 12),
                  const Text('عکس ثبت‌شده برای تحلیل:'),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(_capturedPhoto!.path),
                      fit: BoxFit.contain,
                      height: 260,
                      errorBuilder: (_, __, ___) => const Text('نمایش عکس ثبت‌شده ممکن نشد.'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(width: double.infinity, child: FilledButton.icon(
                    onPressed: _working ? null : _analyzeCapturedPhoto,
                    icon: _working
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.analytics_outlined),
                    label: Text(_working ? 'در حال تحلیل...' : 'مرحله ۲ · تحلیل همین عکس'),
                  )),
                ],
                const SizedBox(height: 8),
                Text(_status, style: const TextStyle(color: Colors.lightBlueAccent)),
              ]),
            )),
            const SizedBox(height: 10),
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('بینایی زنده مایکل', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text(_liveVisionStatus),
                Text('چهره‌های زنده: $_liveFaceCount · اشیای زنده: $_liveObjectCount'),
                if (_liveLabels.isNotEmpty) Text('برچسب‌ها: ${_liveLabels.join('، ')}'),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: _working ? null : () async {
                    setState(() => _liveVisionEnabled = !_liveVisionEnabled);
                    if (_liveVisionEnabled) {
                      final active = _camera;
                      if (active != null) await _startLiveVision(active);
                    } else {
                      await _stopLiveVision(_camera);
                      if (mounted) setState(() => _liveVisionStatus = 'تحلیل زنده موقتاً متوقف شد.');
                    }
                  },
                  icon: Icon(_liveVisionEnabled ? Icons.pause_circle_outline : Icons.play_circle_outline),
                  label: Text(_liveVisionEnabled ? 'توقف موقت تحلیل زنده' : 'فعال‌کردن تحلیل زنده'),
                ),
              ]),
            )),
            const SizedBox(height: 10),
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('نتیجه تحلیل چهره و اشیا', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('چهره‌های پیدا شده: $_faceCount'),
                Text('اشیا/ناحیه‌های پیدا شده: $_objectCount'),
                if (_calibratedLabel != null)
                  Text('کالیبراسیون فعال: $_calibratedLabel · عرض مرجع ${_calibratedWidthMeters!.toStringAsFixed(2)} متر'),
                const Divider(),
                if (_results.isEmpty) const Text('پس از ثبت و تحلیل عکس، جزئیات اینجا نمایش داده می‌شود.'),
                ..._results.map((line) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.visibility_outlined),
                  title: Text(line),
                )),
              ]),
            )),

            if (_detectedObjects.isNotEmpty)
              Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('مرحله ۳ · انتخاب و تأیید نمونه تصویری',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const Text('یک شیء تشخیص‌داده‌شده را انتخاب کن. مایکل همان ناحیه را از عکس اصلی به‌صورت پیکسلی برش می‌دهد؛ فقط پس از بررسی و تأیید تو ذخیره می‌شود.'),
                    const SizedBox(height: 8),
                    ...List.generate(_detectedObjects.length, (index) {
                      final item = _detectedObjects[index];
                      final label = item.labels.isEmpty
                          ? 'شیء بدون برچسب'
                          : item.labels.first.text;
                      return ListTile(
                        dense: true,
                        selected: _selectedObjectIndex == index,
                        leading: const Icon(Icons.crop),
                        title: Text('نمونه ${index + 1}: $label'),
                        subtitle: Text('اطمینان: ${item.labels.isEmpty ? 'نامشخص' : '${(item.labels.first.confidence * 100).round()}٪'}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: _working ? null : () => _prepareObjectSample(index),
                      );
                    }),
                    if (_sampleCrop != null) ...[
                      const Divider(),
                      const Text('پیش‌نمایش برش پیکسلی از عکس اصلی:'),
                      const SizedBox(height: 8),
                      Center(child: Image.memory(
                        _sampleCrop!,
                        fit: BoxFit.contain,
                        height: 220,
                        errorBuilder: (_, __, ___) => const Text('نمایش برش ممکن نشد.'),
                      )),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _sampleLabel,
                        enabled: !_working && _savedSamplePath == null,
                        decoration: const InputDecoration(
                          labelText: 'نامی که می‌خواهی مایکل یاد بگیرد',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_savedSamplePath == null)
                        SizedBox(width: double.infinity, child: FilledButton.icon(
                          onPressed: _working ? null : _approveObjectSample,
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('تأیید و ذخیره در بانک نمونه‌ها'),
                        ))
                      else
                        const ListTile(
                          leading: Icon(Icons.verified, color: Colors.green),
                          title: Text('نمونه تأیید و ذخیره شد'),
                          subtitle: Text('این مرحله یادگیری نمونه‌محور است و وزن‌های مدل را آموزش نمی‌دهد.'),
                        ),
                    ],
                  ],
                ),
              )),
            Card(child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('مرحله ۴ · کالیبراسیون فاصله با اندازه واقعی', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const Text('یک شیء مشخص یا یک چهره را در عکس بگذار. عرض واقعی همان هدف را با خط‌کش و فاصله دوربین تا آن را با متر اندازه بگیر. مایکل از اندازه پیکسلی همان هدف، فاصله تقریبی نمونه‌های بعدی از همان نوع را محاسبه می‌کند.'),
                const SizedBox(height: 8),
                TextField(
                  controller: _referenceWidth,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'عرض واقعی شیء به متر (مثلاً 0.20)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _referenceDistance,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'فاصله اندازه‌گیری‌شده تا دوربین به متر (مثلاً 1.00)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: OutlinedButton.icon(
                  onPressed: _capturedPhoto == null || _working ? null : _calibrateFromFirstObject,
                  icon: const Icon(Icons.straighten),
                  label: const Text('کالیبره‌کردن با اولین شیء عکس'),
                )),
              ]),
            )),
            const Card(child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'حریم خصوصی و محدودیت دقت: پردازش عکس روی خود گوشی انجام می‌شود و تصویر به اینترنت ارسال نمی‌شود. این بخش چهره را پیدا می‌کند، نقاط کلیدی، زاویه سر و حالت‌هایی مانند لبخند و بازبودن چشم را می‌سنجد؛ هویت افراد را تشخیص نمی‌دهد. فاصله کالیبره‌شده تخمین تک‌دوربینه است و فقط برای همان نوع شیء با عرض واقعی تقریباً ثابت معتبر است؛ جایگزین حسگر عمق نیست.',
              ),
            )),
          ],
        ),
      ),
    );
  }
}
