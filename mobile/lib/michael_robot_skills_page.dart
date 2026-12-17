import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import 'services/michael_color_vision.dart';

/// Generic line-following camera tool. Domain-specific football workflows and
/// dashboards are supplied by plugins, not by this host page.
class MichaelRobotSkillsPage extends StatefulWidget {
  const MichaelRobotSkillsPage({super.key});

  @override
  State<MichaelRobotSkillsPage> createState() => _MichaelRobotSkillsPageState();
}

class _MichaelRobotSkillsPageState extends State<MichaelRobotSkillsPage> {
  static const analyzer = MichaelColorVisionAnalyzer();

  CameraController? camera;
  List<CameraDescription> cameras = const [];
  String? cameraName;
  ColorTarget? target;
  ColorTrackObservation observation = ColorTrackObservation.missing;
  bool initializing = true;
  bool busyFrame = false;
  bool busy = false;
  bool testsPassed = false;
  int colorTolerance = 42;
  double hueTolerance = 20;
  int frames = 0;
  DateTime lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  String status = 'دوربین در حال آماده‌سازی است.';
  String testReport = 'آزمون داخلی اجرا نشده است.';

  @override
  void initState() {
    super.initState();
    initCamera();
  }

  Future<void> initCamera() async {
    try {
      cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('هیچ دوربینی پیدا نشد.');
      final backs = cameras
          .where((camera) => camera.lensDirection == CameraLensDirection.back)
          .toList(growable: false);
      await openCamera(backs.isEmpty ? cameras.first : backs.first);
    } catch (error) {
      if (mounted) {
        setState(() {
          initializing = false;
          status = 'خطای دوربین: $error';
        });
      }
    }
  }

  Future<void> openCamera(CameraDescription description) async {
    if (!mounted) return;
    setState(() {
      initializing = true;
      status = 'در حال بازکردن ${description.name}';
    });
    final previous = camera;
    camera = null;
    if (previous != null) {
      if (previous.value.isStreamingImages) await previous.stopImageStream();
      await previous.dispose();
    }
    final next = CameraController(
      description,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    try {
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      camera = next;
      cameraName = description.name;
      await next.startImageStream(onFrame);
      if (mounted) {
        setState(() {
          initializing = false;
          status = 'تصویر زنده فعال است؛ رنگ خط را از مرکز کادر نمونه‌برداری کن.';
        });
      }
    } catch (error) {
      await next.dispose();
      if (mounted) {
        setState(() {
          initializing = false;
          status = 'شروع جریان دوربین ناموفق: $error';
        });
      }
    }
  }

  void onFrame(CameraImage image) {
    if (busyFrame || !mounted || target == null) return;
    if (DateTime.now().difference(lastFrame).inMilliseconds < 140) return;
    lastFrame = DateTime.now();
    busyFrame = true;
    try {
      final frame = toRgb(image);
      if (frame == null) return;
      final result = analyzer.analyzeLine(frame, target!);
      frames++;
      if (mounted) {
        setState(() {
          observation = result;
          status = !result.found
              ? 'خط گم شد؛ فرمان توقف لازم است.'
              : result.offsetX < -0.12
                  ? 'خط در چپ تصویر است؛ اصلاح جهت به چپ.'
                  : result.offsetX > 0.12
                      ? 'خط در راست تصویر است؛ اصلاح جهت به راست.'
                      : 'خط نزدیک مرکز تصویر است؛ حرکت فقط پس از بررسی مانع.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => status = 'خطای تحلیل تصویر: $error');
    } finally {
      busyFrame = false;
    }
  }

  RgbFrame? toRgb(CameraImage image) {
    const width = 96;
    const height = 72;
    if (image.planes.isEmpty) return null;
    final output = Uint8List(width * height * 3);
    final scaleX = image.width / width;
    final scaleY = image.height / height;
    for (var y = 0; y < height; y++) {
      final sourceY = math.min(image.height - 1, (y * scaleY).floor()).toInt();
      for (var x = 0; x < width; x++) {
        final sourceX = math.min(image.width - 1, (x * scaleX).floor()).toInt();
        int red;
        int green;
        int blue;
        if (image.format.group == ImageFormatGroup.bgra8888) {
          final plane = image.planes.first;
          final index = sourceY * plane.bytesPerRow +
              sourceX * (plane.bytesPerPixel ?? 4);
          if (index + 2 >= plane.bytes.length) return null;
          blue = plane.bytes[index];
          green = plane.bytes[index + 1];
          red = plane.bytes[index + 2];
        } else if (image.format.group == ImageFormatGroup.yuv420 &&
            image.planes.length >= 3) {
          final yPlane = image.planes[0];
          final uPlane = image.planes[1];
          final vPlane = image.planes[2];
          final yIndex = sourceY * yPlane.bytesPerRow +
              sourceX * (yPlane.bytesPerPixel ?? 1);
          final uIndex = (sourceY ~/ 2) * uPlane.bytesPerRow +
              (sourceX ~/ 2) * (uPlane.bytesPerPixel ?? 1);
          final vIndex = (sourceY ~/ 2) * vPlane.bytesPerRow +
              (sourceX ~/ 2) * (vPlane.bytesPerPixel ?? 1);
          if (yIndex >= yPlane.bytes.length ||
              uIndex >= uPlane.bytes.length ||
              vIndex >= vPlane.bytes.length) return null;
          final luminance = yPlane.bytes[yIndex].toDouble();
          final u = uPlane.bytes[uIndex].toDouble() - 128;
          final v = vPlane.bytes[vIndex].toDouble() - 128;
          red = (luminance + 1.402 * v).round().clamp(0, 255).toInt();
          green = (luminance - 0.344136 * u - 0.714136 * v)
              .round().clamp(0, 255).toInt();
          blue = (luminance + 1.772 * u).round().clamp(0, 255).toInt();
        } else {
          return null;
        }
        final index = (y * width + x) * 3;
        output[index] = red;
        output[index + 1] = green;
        output[index + 2] = blue;
      }
    }
    return RgbFrame(width: width, height: height, pixels: output);
  }

  Future<void> sampleColor() async {
    final controller = camera;
    if (controller == null ||
        !controller.value.isStreamingImages ||
        busy) return;
    setState(() => busy = true);
    try {
      await controller.stopImageStream();
      final photo = await controller.takePicture();
      final decoded = await decodeImageFromList(await photo.readAsBytes());
      final data = await decoded.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) throw StateError('خواندن رنگ تصویر ناموفق بود.');
      final rgba = data.buffer.asUint8List();
      final rgb = Uint8List((rgba.length ~/ 4) * 3);
      for (var source = 0, destination = 0;
          source + 3 < rgba.length;
          source += 4, destination += 3) {
        rgb[destination] = rgba[source];
        rgb[destination + 1] = rgba[source + 1];
        rgb[destination + 2] = rgba[source + 2];
      }
      final color = analyzer.sampleCenter(
        RgbFrame(width: decoded.width, height: decoded.height, pixels: rgb),
      );
      decoded.dispose();
      if (mounted) {
        setState(() {
          target = ColorTarget(
            color: color,
            tolerance: colorTolerance,
            hueToleranceDegrees: hueTolerance,
          );
          observation = ColorTrackObservation.missing;
          status = 'رنگ خط ثبت شد؛ ردیابی زنده آغاز می‌شود.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => status = 'نمونه‌برداری رنگ ناموفق: $error');
    } finally {
      if (mounted &&
          controller.value.isInitialized &&
          !controller.value.isStreamingImages) {
        try {
          await controller.startImageStream(onFrame);
        } catch (_) {}
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> runTests() async {
    var passed = 0;
    final report = <String>[];
    void check(String name, bool success) {
      if (success) passed++;
      report.add((success ? '✓ ' : '✗ ') + name);
    }

    const red = RgbColor(230, 25, 25);
    RgbFrame make(void Function(Uint8List) draw) {
      final pixels = Uint8List(64 * 48 * 3);
      for (var index = 0; index < 64 * 48; index++) {
        pixels[index * 3] = 18;
        pixels[index * 3 + 1] = 18;
        pixels[index * 3 + 2] = 18;
      }
      draw(pixels);
      return RgbFrame(width: 64, height: 48, pixels: pixels);
    }

    void rect(Uint8List pixels, int left, int top, int right, int bottom) {
      for (var y = top; y <= bottom; y++) {
        for (var x = left; x <= right; x++) {
          final index = (y * 64 + x) * 3;
          pixels[index] = red.r;
          pixels[index + 1] = red.g;
          pixels[index + 2] = red.b;
        }
      }
    }

    final rightLine = analyzer.analyzeLine(
      make((pixels) => rect(pixels, 43, 20, 46, 47)),
      const ColorTarget(color: red),
    );
    check('تشخیص خط و انحراف به راست', rightLine.found && rightLine.offsetX > 0.2);
    final leftLine = analyzer.analyzeLine(
      make((pixels) => rect(pixels, 17, 20, 20, 47)),
      const ColorTarget(color: red),
    );
    check('تشخیص خط و انحراف به چپ', leftLine.found && leftLine.offsetX < -0.2);
    check(
      'تشخیص قطع خط',
      !analyzer.analyzeLine(make((_) {}), const ColorTarget(color: red)).found,
    );
    final sample = analyzer.sampleCenter(
      make((pixels) => rect(pixels, 31, 23, 33, 25)),
      radius: 0,
    );
    check('نمونه رنگ مرکز تصویر', sample.r == red.r && sample.g == red.g);
    if (mounted) {
      setState(() {
        testsPassed = passed == report.length;
        testReport = '$passed/${report.length} آزمون موفق\n${report.join('\n')}';
      });
    }
  }

  @override
  void dispose() {
    final controller = camera;
    if (controller != null) {
      if (controller.value.isStreamingImages) controller.stopImageStream();
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = camera;
    final currentObservation = observation;
    final currentTarget = target;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('ردیابی عمومی خط')),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ردیابی زنده دوربین واقعی',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                    ),
                    Text('دوربین: ${cameraName ?? 'نامشخص'} · دوربین‌های موجود: ${cameras.length}'),
                    if (cameras.length > 1)
                      DropdownButton<String>(
                        isExpanded: true,
                        value: cameraName,
                        items: cameras.map((description) => DropdownMenuItem(
                          value: description.name,
                          child: Text('${description.name} · ${description.lensDirection.name}'),
                        )).toList(growable: false),
                        onChanged: busy ? null : (name) {
                          for (final description in cameras) {
                            if (description.name == name) {
                              openCamera(description);
                              break;
                            }
                          }
                        },
                      ),
                    AspectRatio(
                      aspectRatio: 4 / 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: initializing ||
                                controller == null ||
                                !controller.value.isInitialized
                            ? Center(child: Text(status))
                            : CameraPreview(controller),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: busy ||
                                controller == null ||
                                !controller.value.isStreamingImages
                            ? null
                            : sampleColor,
                        icon: const Icon(Icons.colorize),
                        label: const Text('نمونه‌برداری رنگ خط از مرکز تصویر'),
                      ),
                    ),
                    if (currentTarget != null) ...[
                      const SizedBox(height: 10),
                      Row(children: [
                        Container(
                          width: 25,
                          height: 25,
                          decoration: BoxDecoration(
                            color: Color.fromARGB(
                              255,
                              currentTarget.color.r,
                              currentTarget.color.g,
                              currentTarget.color.b,
                            ),
                            border: Border.all(color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('RGB(${currentTarget.color.r}, ${currentTarget.color.g}, ${currentTarget.color.b})'),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setState(() {
                            target = null;
                            observation = ColorTrackObservation.missing;
                          }),
                          child: const Text('پاک‌کردن'),
                        ),
                      ]),
                      Text('حساسیت رنگ: $colorTolerance'),
                      Slider(
                        value: colorTolerance.toDouble(),
                        min: 12,
                        max: 100,
                        divisions: 22,
                        onChanged: (value) => setState(() {
                          colorTolerance = value.round();
                          target = ColorTarget(
                            color: currentTarget.color,
                            tolerance: colorTolerance,
                            hueToleranceDegrees: hueTolerance,
                          );
                        }),
                      ),
                      Text('دامنه اختلاف فام: ${hueTolerance.toStringAsFixed(0)} درجه'),
                      Slider(
                        value: hueTolerance,
                        min: 5,
                        max: 60,
                        divisions: 11,
                        onChanged: (value) => setState(() {
                          hueTolerance = value;
                          target = ColorTarget(
                            color: currentTarget.color,
                            tolerance: colorTolerance,
                            hueToleranceDegrees: hueTolerance,
                          );
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('تستر و نتیجه', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('فریم‌های پردازش‌شده: $frames · خط: ${currentObservation.found ? 'پیدا شد' : 'پیدا نشد'}'),
                    if (currentObservation.found)
                      Text('مرکز: ${currentObservation.centerX.toStringAsFixed(1)}, ${currentObservation.centerY.toStringAsFixed(1)} · انحراف: ${(currentObservation.offsetX * 100).toStringAsFixed(1)}٪ · پیکسل: ${currentObservation.pixelCount}'),
                    Text(status, style: const TextStyle(color: Colors.lightBlueAccent)),
                    const Divider(),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: runTests,
                        icon: const Icon(Icons.fact_check),
                        label: const Text('اجرای ۴ آزمون داخلی'),
                      ),
                    ),
                    Text(
                      testReport,
                      style: TextStyle(color: testsPassed ? Colors.greenAccent : Colors.white70),
                    ),
                  ],
                ),
              ),
            ),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'این ابزار عمومی فقط خط رنگی نمونه‌برداری‌شده را از فریم واقعی دوربین دنبال می‌کند. تشخیص توپ، دروازه و جریان مسابقه در افزونه مربی فوتبال توسعه می‌یابد. خروجی این صفحه صرفاً جهت اصلاح و توقف را محاسبه می‌کند؛ حرکت خودکار موتورها تا تطبیق Firmware، برد، سیم‌بندی و ایمنی موانع فعال نیست.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
