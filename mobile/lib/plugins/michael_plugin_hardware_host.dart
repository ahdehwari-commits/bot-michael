import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../services/michael_ble_transport.dart';
import '../services/michael_android_compatibility.dart';
import 'michael_plugin_capability_broker.dart';
import 'michael_plugin_manifest.dart';

/// A host-owned hardware driver. Drivers expose bounded JSON operations only;
/// they never hand platform channels, file handles, or native objects to JS.
abstract class MichaelPluginHardwareAdapter {
  String get platform;
  Set<String> get capabilityIds;

  bool supportsOperation(String capabilityId, String operation) => true;

  Set<String> dependenciesForOperation(String capabilityId, String operation) =>
      const <String>{};

  Future<MichaelCapabilityState> inspectCapability(String capabilityId);
  Future<MichaelCapabilityState> requestCapability(String capabilityId);

  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  });

  Future<void> releasePluginResources(String pluginId);
}

typedef MichaelPluginHardwareConsent = Future<bool> Function({
  required String pluginId,
  required String capabilityId,
  required String useCase,
});

/// Routes signed plugin requests to explicitly registered host drivers.
/// New hardware is added by registering another adapter; the JS runtime and
/// package format do not need to know the hardware vendor or transport.
class MichaelPluginHardwareHost {
  MichaelPluginHardwareHost({
    required Iterable<MichaelPluginHardwareAdapter> adapters,
    required this.requestConsent,
    this.maxRequestsPerCommand = 4,
    this.persistConsent = true,
    String? hostPlatform,
    FlutterSecureStorage? secureStorage,
  })  : _hostPlatformOverride = hostPlatform,
        _secureStorage = secureStorage ?? const FlutterSecureStorage() {
    for (final adapter in adapters) {
      for (final capability in adapter.capabilityIds) {
        if (_adapters.containsKey(capability)) {
          throw ArgumentError('Duplicate hardware adapter for $capability');
        }
        _adapters[capability] = adapter;
      }
    }
  }

  final MichaelPluginHardwareConsent requestConsent;
  final int maxRequestsPerCommand;
  final bool persistConsent;
  final String? _hostPlatformOverride;
  final FlutterSecureStorage _secureStorage;
  final Map<String, MichaelPluginHardwareAdapter> _adapters = {};
  final Map<String, Set<String>> _sessionGrants = {};

  Set<String> get registeredCapabilities => Set.unmodifiable(_adapters.keys);

  Future<List<Map<String, dynamic>>> executeRequests({
    required MichaelPluginManifest manifest,
    required List<dynamic> requests,
  }) async {
    if (requests.length > maxRequestsPerCommand) {
      throw const FormatException('تعداد درخواست‌های سخت‌افزاری افزونه بیش از حد مجاز است.');
    }
    final results = <Map<String, dynamic>>[];
    for (final raw in requests) {
      if (raw is! Map<String, dynamic>) {
        results.add(_failure('invalid_request', 'ساختار درخواست سخت‌افزاری معتبر نیست.'));
        continue;
      }
      final capability = raw['capability'];
      final operation = raw['operation'];
      final arguments = raw['arguments'] ?? const <String, dynamic>{};
      if (capability is! String ||
          operation is! String ||
          arguments is! Map<String, dynamic> ||
          capability.length > 80 ||
          operation.length > 80 ||
          utf8.encode(jsonEncode(arguments)).length > 16 * 1024) {
        results.add(_failure('invalid_request', 'پارامترهای درخواست سخت‌افزاری معتبر نیستند.'));
        continue;
      }
      results.add(await _executeOne(
        manifest: manifest,
        capabilityId: capability,
        operation: operation,
        arguments: arguments,
      ));
    }
    return List.unmodifiable(results);
  }

  Future<Map<String, dynamic>> _executeOne({
    required MichaelPluginManifest manifest,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    final declared = manifest.hardware.requiredCapabilities
            .contains(capabilityId) ||
        manifest.hardware.optionalCapabilities.contains(capabilityId);
    if (!declared) {
      return _failure('not_declared', 'افزونه این قابلیت سخت‌افزاری را در manifest اعلام نکرده است.');
    }
    final adapter = _adapters[capabilityId];
    if (adapter == null || adapter.platform != _hostPlatform) {
      return _failure('unsupported', 'این سخت‌افزار در میزبان فعلی آداپتور ندارد.');
    }
    if (!adapter.supportsOperation(capabilityId, operation)) {
      return _failure('unsupported_operation', 'عملیات درخواستی در آداپتور میزبان مجاز نیست.');
    }

    final dependencies = adapter.dependenciesForOperation(capabilityId, operation);
    for (final dependency in dependencies) {
      final dependencyResult = await _authorize(
        manifest: manifest,
        capabilityId: dependency,
      );
      if (dependencyResult != null) return dependencyResult;
    }

    final authorization = await _authorize(
      manifest: manifest,
      capabilityId: capabilityId,
      adapter: adapter,
    );
    if (authorization != null) return authorization;

    try {
      final result = await adapter.invoke(
        pluginId: manifest.id,
        capabilityId: capabilityId,
        operation: operation,
        arguments: Map.unmodifiable(arguments),
      );
      final encoded = jsonEncode(result);
      if (utf8.encode(encoded).length > 1200 * 1024) {
        return _failure('result_too_large', 'خروجی سخت‌افزار از اندازه مجاز بیشتر است.');
      }
      return <String, dynamic>{'ok': true, 'capability': capabilityId, 'data': result};
    } catch (error) {
      return _failure('hardware_error', 'عملیات سخت‌افزاری انجام نشد: ${error.runtimeType}');
    }
  }

  Future<Map<String, dynamic>?> _authorize({
    required MichaelPluginManifest manifest,
    required String capabilityId,
    MichaelPluginHardwareAdapter? adapter,
  }) async {
    final declared = manifest.hardware.requiredCapabilities
            .contains(capabilityId) ||
        manifest.hardware.optionalCapabilities.contains(capabilityId);
    if (!declared) {
      return _failure('dependency_not_declared', 'قابلیت وابسته در manifest افزونه اعلام نشده است.');
    }
    final requiredPermission = _permissionForCapability(capabilityId);
    if (requiredPermission != null &&
        !manifest.permissions.contains(requiredPermission)) {
      return _failure(
        'permission_not_declared',
        'افزونه مجوز $requiredPermission را در manifest اعلام نکرده است.',
      );
    }
    final useCase = manifest.hardware.useCases[capabilityId];
    if (useCase == null || useCase.trim().isEmpty) {
      return _failure('missing_use_case', 'کاربرد این سخت‌افزار در manifest مشخص نشده است.');
    }
    final driver = adapter ?? _adapters[capabilityId];
    if (driver == null || driver.platform != _hostPlatform) {
      return _failure('unsupported', 'آداپتور سخت‌افزار موردنیاز موجود نیست.');
    }

    final storedGrants = await _readGrants(manifest.id);
    if (!storedGrants.contains(capabilityId)) {
      final approved = await requestConsent(
        pluginId: manifest.id,
        capabilityId: capabilityId,
        useCase: useCase,
      );
      if (!approved) {
        return _failure('user_denied', 'کاربر اجازه استفاده از این سخت‌افزار را نداد.');
      }
      storedGrants.add(capabilityId);
      await _writeGrants(manifest.id, storedGrants);
    }

    var state = await driver.inspectCapability(capabilityId);
    if (state == MichaelCapabilityState.permissionRequired ||
        state == MichaelCapabilityState.denied) {
      state = await driver.requestCapability(capabilityId);
    }
    if (state != MichaelCapabilityState.available) {
      return _failure(state.name, _stateMessage(state));
    }
    return null;
  }

  Future<void> releasePluginResources(String pluginId) async {
    for (final adapter in _adapters.values.toSet()) {
      try {
        await adapter.releasePluginResources(pluginId);
      } catch (_) {
        // Continue releasing other drivers even if one driver fails.
      }
    }
  }

  Future<void> revokePluginGrants(String pluginId) async {
    _sessionGrants.remove(pluginId);
    if (persistConsent) {
      await _secureStorage.delete(key: _grantsStorageKey(pluginId));
    }
  }

  Future<Set<String>> _readGrants(String pluginId) async {
    final session = <String>{...?_sessionGrants[pluginId]};
    if (!persistConsent) return session;
    final encoded = await _secureStorage.read(key: _grantsStorageKey(pluginId));
    if (encoded == null) return session;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is List && decoded.every((item) => item is String)) {
        return <String>{...session, ...decoded.cast<String>()};
      }
    } catch (_) {
      // Corrupt consent data fails closed and asks the user again.
    }
    return <String>{};
  }

  Future<void> _writeGrants(String pluginId, Set<String> grants) async {
    _sessionGrants[pluginId] = <String>{...grants};
    if (!persistConsent) return;
    await _secureStorage.write(
      key: _grantsStorageKey(pluginId),
      value: jsonEncode(grants.toList()..sort()),
    );
  }

  String? _permissionForCapability(String capabilityId) => switch (capabilityId) {
        'camera.capture' => 'camera.frames.read',
        'microphone.capture' => 'microphone.audio.read',
        'speaker.playback' => 'speaker.playback',
        'voice.output.control' => 'speaker.playback',
        'sensors.accelerometer' ||
        'sensors.gyroscope' ||
        'sensors.magnetometer' => 'sensors.motion.read',
        'location.approximate' => 'location.approximate',
        'location.precise' => 'location.precise',
        'bluetooth.scan' => 'bluetooth.scan',
        'bluetooth.connect' => 'bluetooth.connect',
        'robot.motion.request' => 'robot.motion.request',
        'device.flashlight' => 'device.flashlight',
        'device.vibration' => 'device.vibration',
        'device.battery.read' => 'device.battery.read',
        'security.biometric.prompt' => 'security.biometric.prompt',
        _ => null,
      };

  String _grantsStorageKey(String pluginId) =>
      'michael.plugin.hardware.grants.$pluginId';

  Map<String, dynamic> _failure(String code, String message) =>
      <String, dynamic>{'ok': false, 'error': code, 'message': message};

  String _stateMessage(MichaelCapabilityState state) => switch (state) {
        MichaelCapabilityState.available => 'سخت‌افزار آماده است.',
        MichaelCapabilityState.permissionRequired => 'مجوز سیستم‌عامل لازم است.',
        MichaelCapabilityState.denied => 'مجوز سخت‌افزار رد شده است.',
        MichaelCapabilityState.restricted => 'دسترسی سخت‌افزار توسط سیستم محدود شده است.',
        MichaelCapabilityState.unavailable => 'سخت‌افزار در دسترس نیست یا مشغول است.',
        MichaelCapabilityState.unsupported => 'این دستگاه از قابلیت پشتیبانی نمی‌کند.',
      };

  String get _hostPlatform => _hostPlatformOverride ??
      (Platform.isAndroid ? 'android' : Platform.isIOS ? 'ios' : 'unsupported');
}

/// Android camera driver using the same camera plugin as Michael's vision page.
/// Image bytes are returned as bounded base64 JSON for on-device plugin analysis.
class MichaelAndroidCameraPluginAdapter extends MichaelPluginHardwareAdapter {
  MichaelAndroidCameraPluginAdapter({this.resolvePluginAsset});

  final Future<File?> Function(String pluginId, String relativePath)? resolvePluginAsset;
  final Map<String, CameraController> _active = <String, CameraController>{};

  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {'camera.capture'};

  @override
  bool supportsOperation(String capabilityId, String operation) =>
      capabilityId == 'camera.capture' &&
      const {'capture', 'analyzeObjects', 'analyzeFaces', 'trackObjects', 'trackFaces', 'trackPeople', 'trackScene', 'classifyScene'}.contains(operation);

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async {
    if (capabilityId != 'camera.capture' || !Platform.isAndroid) {
      return MichaelCapabilityState.unsupported;
    }
    final permission = await Permission.camera.status;
    if (permission.isPermanentlyDenied || permission.isRestricted) {
      return MichaelCapabilityState.restricted;
    }
    if (!permission.isGranted) return MichaelCapabilityState.permissionRequired;
    try {
      return (await availableCameras()).isEmpty
          ? MichaelCapabilityState.unavailable
          : MichaelCapabilityState.available;
    } catch (_) {
      return MichaelCapabilityState.unavailable;
    }
  }

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) async {
    if (capabilityId != 'camera.capture' || !Platform.isAndroid) {
      return MichaelCapabilityState.unsupported;
    }
    final status = await Permission.camera.request();
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MichaelCapabilityState.restricted;
    }
    if (!status.isGranted) return MichaelCapabilityState.denied;
    return inspectCapability(capabilityId);
  }

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    if (capabilityId != 'camera.capture' ||
        !const {'capture', 'analyzeObjects', 'analyzeFaces', 'trackObjects', 'trackFaces', 'trackPeople', 'trackScene', 'classifyScene'}.contains(operation)) {
      throw UnsupportedError('Unsupported camera operation.');
    }
    final cameras = await availableCameras();
    if (cameras.isEmpty) throw StateError('No camera is available.');
    final lens = arguments['lens'] == 'front'
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    final camera = cameras.firstWhere(
      (item) => item.lensDirection == lens,
      orElse: () => cameras.first,
    );
    final sceneModelPath = switch (operation) {
      'trackScene' => 'models/door-wall-objects.tflite',
      'classifyScene' => 'models/door-wall-scene.tflite',
      _ => null,
    };
    final sceneModel = sceneModelPath == null
        ? null
        : await resolvePluginAsset?.call(pluginId, sceneModelPath);
    if (sceneModelPath != null && sceneModel == null) {
      throw StateError('مدل محلی $sceneModelPath در بسته امضاشده افزونه پیدا نشد.');
    }
    if (_active.containsKey(pluginId)) {
      throw StateError('This plugin already owns an active camera session.');
    }
    final controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    _active[pluginId] = controller;
    try {
      await controller.initialize();
      if (operation == 'trackObjects') {
        return await _trackObjects(
          controller: controller,
          camera: camera,
          arguments: arguments,
        );
      }
      if (operation == 'trackFaces') {
        return await _trackFaces(
          controller: controller,
          camera: camera,
          arguments: arguments,
        );
      }
      if (operation == 'trackPeople') {
        return await _trackPeople(
          controller: controller,
          camera: camera,
          arguments: arguments,
        );
      }
      if (operation == 'trackScene') {
        return await _trackObjects(
          controller: controller,
          camera: camera,
          arguments: arguments,
          customModelPath: sceneModel!.path,
        );
      }
      if (operation == 'classifyScene') {
        return await _classifyScene(
          controller: controller,
          camera: camera,
          arguments: arguments,
          customModelPath: sceneModel!.path,
        );
      }
      final photo = await controller.takePicture();
      try {
        if (operation == 'analyzeObjects') {
          final detector = ObjectDetector(
            options: ObjectDetectorOptions(
              mode: DetectionMode.single,
              classifyObjects: true,
              multipleObjects: true,
            ),
          );
          try {
            final objects = await detector.processImage(
              InputImage.fromFilePath(photo.path),
            );
            return <String, dynamic>{
              'analysis': 'objects',
              'count': objects.length,
              'objects': objects.map((object) => <String, dynamic>{
                'trackingId': object.trackingId,
                'bounds': <String, double>{
                  'left': object.boundingBox.left,
                  'top': object.boundingBox.top,
                  'right': object.boundingBox.right,
                  'bottom': object.boundingBox.bottom,
                },
                'labels': object.labels.map((label) => <String, dynamic>{
                  'text': label.text,
                  'confidence': label.confidence,
                }).toList(growable: false),
              }).toList(growable: false),
            };
          } finally {
            await detector.close();
          }
        }
        if (operation == 'analyzeFaces') {
          final detector = FaceDetector(
            options: FaceDetectorOptions(
              performanceMode: FaceDetectorMode.fast,
              enableTracking: false,
            ),
          );
          try {
            final faces = await detector.processImage(
              InputImage.fromFilePath(photo.path),
            );
            return <String, dynamic>{
              'analysis': 'faces',
              'count': faces.length,
              'faces': faces.map((face) => <String, dynamic>{
                'bounds': <String, double>{
                  'left': face.boundingBox.left,
                  'top': face.boundingBox.top,
                  'right': face.boundingBox.right,
                  'bottom': face.boundingBox.bottom,
                },
              }).toList(growable: false),
            };
          } finally {
            await detector.close();
          }
        }
        final bytes = await photo.readAsBytes();
        if (bytes.isEmpty || bytes.length > 768 * 1024) {
          throw StateError('Captured image exceeds the 768 KiB plugin payload limit.');
        }
        return <String, dynamic>{
          'mimeType': 'image/jpeg',
          'base64': base64Encode(bytes),
          'bytes': bytes.length,
          'lens': camera.lensDirection.name,
        };
      } finally {
        final photoFile = File(photo.path);
        if (await photoFile.exists()) await photoFile.delete();
      }
    } finally {
      if (identical(_active.remove(pluginId), controller)) {
        await controller.dispose();
      }
    }
  }

  Future<Map<String, dynamic>> _trackObjects({
    required CameraController controller,
    required CameraDescription camera,
    required Map<String, dynamic> arguments,
    String? customModelPath,
  }) async {
    final requestedFrames = arguments['maxFrames'];
    final maxFrames = requestedFrames is int
        ? requestedFrames.clamp(1, 24).toInt()
        : 12;
    final requestedDuration = arguments['durationMs'];
    final durationMs = requestedDuration is int
        ? requestedDuration.clamp(500, 4000).toInt()
        : 2200;
    final detector = ObjectDetector(
      options: customModelPath == null
          ? ObjectDetectorOptions(
              mode: DetectionMode.stream,
              classifyObjects: true,
              multipleObjects: true,
            )
          : LocalObjectDetectorOptions(
              mode: DetectionMode.stream,
              modelPath: customModelPath,
              classifyObjects: true,
              multipleObjects: true,
            ),
    );
    final frames = <Map<String, dynamic>>[];
    final completed = Completer<void>();
    var processingFrame = false;
    Object? lastFrameError;
    Timer? timeout;

    try {
      await controller.startImageStream((CameraImage image) async {
        if (processingFrame || completed.isCompleted) return;
        processingFrame = true;
        try {
          final input = _cameraImageToInputImage(image, camera);
          if (input == null) return;
          final objects = await detector.processImage(input);
          frames.add(<String, dynamic>{
            'index': frames.length,
            'objects': objects.map((object) => <String, dynamic>{
              'trackingId': object.trackingId,
              'bounds': <String, double>{
                'left': object.boundingBox.left,
                'top': object.boundingBox.top,
                'right': object.boundingBox.right,
                'bottom': object.boundingBox.bottom,
              },
              'labels': object.labels.map((label) => <String, dynamic>{
                'text': label.text,
                'confidence': label.confidence,
              }).toList(growable: false),
            }).toList(growable: false),
          });
          if (frames.length >= maxFrames && !completed.isCompleted) {
            completed.complete();
          }
        } catch (error) {
          lastFrameError = error;
        } finally {
          processingFrame = false;
        }
      });
      timeout = Timer(Duration(milliseconds: durationMs), () {
        if (!completed.isCompleted) completed.complete();
      });
      await completed.future;
    } finally {
      timeout?.cancel();
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      final drainDeadline = DateTime.now().add(const Duration(milliseconds: 600));
      while (processingFrame && DateTime.now().isBefore(drainDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await detector.close();
    }

    if (frames.isEmpty && lastFrameError != null) {
      throw StateError('ML Kit could not process camera frames: ${lastFrameError.runtimeType}');
    }
    return <String, dynamic>{
      'analysis': customModelPath == null
          ? 'object-tracking-stream'
          : 'custom-scene-object-tracking-stream',
      'model': customModelPath == null ? 'mlkit-base' : 'plugin-local-tflite',
      'mode': 'stream',
      'frameCount': frames.length,
      'durationMs': durationMs,
      'trackingIdsAvailable': true,
      'frames': frames,
    };
  }

  Future<Map<String, dynamic>> _trackFaces({
    required CameraController controller,
    required CameraDescription camera,
    required Map<String, dynamic> arguments,
  }) async {
    final requestedFrames = arguments['maxFrames'];
    final maxFrames = requestedFrames is int
        ? requestedFrames.clamp(1, 24).toInt()
        : 12;
    final requestedDuration = arguments['durationMs'];
    final durationMs = requestedDuration is int
        ? requestedDuration.clamp(500, 4000).toInt()
        : 2200;
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.fast,
        enableTracking: true,
      ),
    );
    final frames = <Map<String, dynamic>>[];
    final completed = Completer<void>();
    var processingFrame = false;
    Object? lastFrameError;
    Timer? timeout;

    try {
      await controller.startImageStream((CameraImage image) async {
        if (processingFrame || completed.isCompleted) return;
        processingFrame = true;
        try {
          final input = _cameraImageToInputImage(image, camera);
          if (input == null) return;
          final faces = await detector.processImage(input);
          frames.add(<String, dynamic>{
            'index': frames.length,
            'faces': faces.map((face) => <String, dynamic>{
              'trackingId': face.trackingId,
              'bounds': <String, double>{
                'left': face.boundingBox.left,
                'top': face.boundingBox.top,
                'right': face.boundingBox.right,
                'bottom': face.boundingBox.bottom,
              },
              'yaw': face.headEulerAngleY,
              'roll': face.headEulerAngleZ,
            }).toList(growable: false),
          });
          if (frames.length >= maxFrames && !completed.isCompleted) {
            completed.complete();
          }
        } catch (error) {
          lastFrameError = error;
        } finally {
          processingFrame = false;
        }
      });
      timeout = Timer(Duration(milliseconds: durationMs), () {
        if (!completed.isCompleted) completed.complete();
      });
      await completed.future;
    } finally {
      timeout?.cancel();
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      final drainDeadline = DateTime.now().add(const Duration(milliseconds: 600));
      while (processingFrame && DateTime.now().isBefore(drainDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await detector.close();
    }

    if (frames.isEmpty && lastFrameError != null) {
      throw StateError('ML Kit could not process face frames: ${lastFrameError.runtimeType}');
    }
    return <String, dynamic>{
      'analysis': 'face-tracking-stream',
      'mode': 'stream',
      'frameCount': frames.length,
      'durationMs': durationMs,
      'trackingIdsAvailable': true,
      'frames': frames,
    };
  }

  Future<Map<String, dynamic>> _classifyScene({
    required CameraController controller,
    required CameraDescription camera,
    required Map<String, dynamic> arguments,
    required String customModelPath,
  }) async {
    final requestedFrames = arguments['maxFrames'];
    final maxFrames = requestedFrames is int
        ? requestedFrames.clamp(1, 16).toInt()
        : 8;
    final requestedDuration = arguments['durationMs'];
    final durationMs = requestedDuration is int
        ? requestedDuration.clamp(500, 3000).toInt()
        : 1800;
    final labeler = ImageLabeler(
      options: LocalLabelerOptions(
        modelPath: customModelPath,
        confidenceThreshold: 0.35,
        maxCount: 6,
      ),
    );
    final frames = <Map<String, dynamic>>[];
    final completed = Completer<void>();
    var processingFrame = false;
    Object? lastFrameError;
    Timer? timeout;

    try {
      await controller.startImageStream((CameraImage image) async {
        if (processingFrame || completed.isCompleted) return;
        processingFrame = true;
        try {
          final input = _cameraImageToInputImage(image, camera);
          if (input == null) return;
          final labels = await labeler.processImage(input);
          frames.add(<String, dynamic>{
            'index': frames.length,
            'labels': labels.map((label) => <String, dynamic>{
              'label': label.label,
              'confidence': label.confidence,
              'index': label.index,
            }).toList(growable: false),
          });
          if (frames.length >= maxFrames && !completed.isCompleted) {
            completed.complete();
          }
        } catch (error) {
          lastFrameError = error;
        } finally {
          processingFrame = false;
        }
      });
      timeout = Timer(Duration(milliseconds: durationMs), () {
        if (!completed.isCompleted) completed.complete();
      });
      await completed.future;
    } finally {
      timeout?.cancel();
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      final drainDeadline = DateTime.now().add(const Duration(milliseconds: 600));
      while (processingFrame && DateTime.now().isBefore(drainDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await labeler.close();
    }

    if (frames.isEmpty && lastFrameError != null) {
      throw StateError('ML Kit could not classify scene frames: ${lastFrameError.runtimeType}');
    }
    return <String, dynamic>{
      'analysis': 'custom-scene-label-stream',
      'mode': 'stream',
      'frameCount': frames.length,
      'durationMs': durationMs,
      'labelsHaveBoundingBoxes': false,
      'frames': frames,
    };
  }

  Future<Map<String, dynamic>> _trackPeople({
    required CameraController controller,
    required CameraDescription camera,
    required Map<String, dynamic> arguments,
  }) async {
    final requestedFrames = arguments['maxFrames'];
    final maxFrames = requestedFrames is int
        ? requestedFrames.clamp(1, 24).toInt()
        : 12;
    final requestedDuration = arguments['durationMs'];
    final durationMs = requestedDuration is int
        ? requestedDuration.clamp(500, 4000).toInt()
        : 2200;
    final detector = PoseDetector(
      options: PoseDetectorOptions(
        mode: PoseDetectionMode.stream,
        model: PoseDetectionModel.base,
      ),
    );
    final frames = <Map<String, dynamic>>[];
    final previousCenters = <int, Offset>{};
    var nextTrackingId = 1;
    final completed = Completer<void>();
    var processingFrame = false;
    Object? lastFrameError;
    Timer? timeout;

    try {
      await controller.startImageStream((CameraImage image) async {
        if (processingFrame || completed.isCompleted) return;
        processingFrame = true;
        try {
          final input = _cameraImageToInputImage(image, camera);
          if (input == null) return;
          final poses = await detector.processImage(input);
          final currentCenters = <int, Offset>{};
          final usedTrackingIds = <int>{};
          final people = <Map<String, dynamic>>[];
          final maxDistance = math.sqrt(
                image.width * image.width + image.height * image.height,
              ) *
              0.24;

          for (final pose in poses) {
            final visible = pose.landmarks.values
                .where((landmark) => landmark.likelihood >= 0.35)
                .toList(growable: false);
            if (visible.isEmpty) continue;
            final xs = visible.map((landmark) => landmark.x);
            final ys = visible.map((landmark) => landmark.y);
            final left = xs.reduce((a, b) => a < b ? a : b);
            final right = xs.reduce((a, b) => a > b ? a : b);
            final top = ys.reduce((a, b) => a < b ? a : b);
            final bottom = ys.reduce((a, b) => a > b ? a : b);
            final center = Offset((left + right) / 2, (top + bottom) / 2);

            int? trackingId;
            var bestDistance = maxDistance;
            for (final entry in previousCenters.entries) {
              if (usedTrackingIds.contains(entry.key)) continue;
              final distance = (entry.value - center).distance;
              if (distance < bestDistance) {
                bestDistance = distance;
                trackingId = entry.key;
              }
            }
            trackingId ??= nextTrackingId++;
            usedTrackingIds.add(trackingId);
            currentCenters[trackingId] = center;

            people.add(<String, dynamic>{
              'trackingId': trackingId,
              'bounds': <String, double>{
                'left': left,
                'top': top,
                'right': right,
                'bottom': bottom,
              },
              'landmarks': visible.map((landmark) => <String, dynamic>{
                'type': landmark.type.name,
                'x': landmark.x,
                'y': landmark.y,
                'z': landmark.z,
                'likelihood': landmark.likelihood,
              }).toList(growable: false),
            });
          }
          previousCenters
            ..clear()
            ..addAll(currentCenters);
          frames.add(<String, dynamic>{
            'index': frames.length,
            'imageWidth': image.width,
            'imageHeight': image.height,
            'people': people,
          });
          if (frames.length >= maxFrames && !completed.isCompleted) {
            completed.complete();
          }
        } catch (error) {
          lastFrameError = error;
        } finally {
          processingFrame = false;
        }
      });
      timeout = Timer(Duration(milliseconds: durationMs), () {
        if (!completed.isCompleted) completed.complete();
      });
      await completed.future;
    } finally {
      timeout?.cancel();
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      final drainDeadline = DateTime.now().add(const Duration(milliseconds: 600));
      while (processingFrame && DateTime.now().isBefore(drainDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await detector.close();
    }

    if (frames.isEmpty && lastFrameError != null) {
      throw StateError('ML Kit could not process person frames: ${lastFrameError.runtimeType}');
    }
    return <String, dynamic>{
      'analysis': 'person-pose-tracking-stream',
      'mode': 'stream',
      'frameCount': frames.length,
      'durationMs': durationMs,
      'personCount': frames.fold<int>(
        0,
        (maximum, frame) => math.max(
          maximum,
          (frame['people'] as List<dynamic>).length,
        ).toInt(),
      ),
      'trackingIdsAreHostEstimates': true,
      'frames': frames,
    };
  }

  InputImage? _cameraImageToInputImage(
    CameraImage image,
    CameraDescription camera,
  ) {
    if (image.planes.length != 3 || image.width <= 0 || image.height <= 0 ||
        image.width.isOdd || image.height.isOdd) {
      return null;
    }
    final width = image.width;
    final height = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final nv21 = Uint8List(width * height + (width * height ~/ 2));

    var outputIndex = 0;
    for (var row = 0; row < height; row++) {
      final rowStart = row * yPlane.bytesPerRow;
      for (var col = 0; col < width; col++) {
        nv21[outputIndex++] =
            yPlane.bytes[rowStart + col * (yPlane.bytesPerPixel ?? 1)];
      }
    }
    for (var row = 0; row < height ~/ 2; row++) {
      final uRowStart = row * uPlane.bytesPerRow;
      final vRowStart = row * vPlane.bytesPerRow;
      for (var col = 0; col < width ~/ 2; col++) {
        final uIndex = uRowStart + col * (uPlane.bytesPerPixel ?? 1);
        final vIndex = vRowStart + col * (vPlane.bytesPerPixel ?? 1);
        nv21[outputIndex++] = vPlane.bytes[vIndex];
        nv21[outputIndex++] = uPlane.bytes[uIndex];
      }
    }

    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;
    return InputImage.fromBytes(
      bytes: nv21,
      metadata: InputImageMetadata(
        size: Size(width.toDouble(), height.toDouble()),
        rotation: rotation,
        format: InputImageFormat.nv21,
        bytesPerRow: width,
      ),
    );
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    final controller = _active.remove(pluginId);
    if (controller != null) {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      await controller.dispose();
    }
  }
}

/// BLE driver reuses Michael's existing authenticated robot transport.
/// It exposes bounded drive/arm intents plus status/telemetry and connection
/// lifecycle; plugins cannot write GATT characteristics or bypass firmware guards.
class MichaelAndroidBlePluginAdapter extends MichaelPluginHardwareAdapter {
  MichaelAndroidBlePluginAdapter(this.transport);

  final MichaelBleTransport transport;
  final Set<String> _owners = <String>{};
  DateTime? _lastRobotCommandAt;

  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {
        'bluetooth.scan',
        'bluetooth.connect',
        'robot.motion.request',
      };

  @override
  bool supportsOperation(String capabilityId, String operation) => switch (capabilityId) {
        'bluetooth.connect' => const {'connect', 'disconnect', 'status', 'telemetry'}.contains(operation),
        'bluetooth.scan' => operation == 'status',
        'robot.motion.request' => const {'drive', 'arm', 'stop'}.contains(operation),
        _ => false,
      };

  @override
  Set<String> dependenciesForOperation(String capabilityId, String operation) =>
      (capabilityId == 'bluetooth.connect' && operation == 'connect') ||
              capabilityId == 'robot.motion.request'
          ? const {'bluetooth.connect', 'bluetooth.scan'}
          : const <String>{};

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async {
    if (!Platform.isAndroid || !capabilityIds.contains(capabilityId)) {
      return MichaelCapabilityState.unsupported;
    }
    final supported = await FlutterBluePlus.isSupported;
    if (!supported) return MichaelCapabilityState.unsupported;
    final sdkInt = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    final permissions = MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
      sdkInt: sdkInt,
      capabilityId: capabilityId,
    );
    final statuses = await Future.wait(permissions.map((permission) => permission.status));
    if (statuses.any((status) => status.isPermanentlyDenied || status.isRestricted)) {
      return MichaelCapabilityState.restricted;
    }
    if (statuses.any((status) => !status.isGranted)) {
      return MichaelCapabilityState.permissionRequired;
    }
    return MichaelCapabilityState.available;
  }

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) async {
    if (!Platform.isAndroid || !capabilityIds.contains(capabilityId)) {
      return MichaelCapabilityState.unsupported;
    }
    final sdkInt = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    final permissions = MichaelAndroidCompatibilityPolicy.bluetoothPermissions(
      sdkInt: sdkInt,
      capabilityId: capabilityId,
    );
    final statuses = await permissions.request();
    if (statuses.values.any((status) => status.isPermanentlyDenied || status.isRestricted)) {
      return MichaelCapabilityState.restricted;
    }
    if (statuses.values.any((status) => !status.isGranted)) {
      return MichaelCapabilityState.denied;
    }
    return inspectCapability(capabilityId);
  }

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    if (capabilityId == 'robot.motion.request' &&
        (operation == 'drive' || operation == 'arm')) {
      final now = DateTime.now();
      final previous = _lastRobotCommandAt;
      if (previous != null &&
          now.difference(previous) < const Duration(milliseconds: 250)) {
        throw StateError('Robot motion requests are rate limited by the host.');
      }
      _lastRobotCommandAt = now;
    }
    if (capabilityId == 'robot.motion.request' && operation == 'stop') {
      await transport.sendStop();
      return <String, dynamic>{'accepted': true, 'mode': 'stop'};
    }
    if (capabilityId == 'robot.motion.request' && operation == 'drive') {
      final left = arguments['left'];
      final right = arguments['right'];
      if (left is! int || right is! int ||
          left < -30 || left > 30 || right < -30 || right > 30) {
        throw ArgumentError('Drive values must be integers between -30 and 30.');
      }
      await transport.sendDrive(left: left, right: right);
      return <String, dynamic>{'accepted': true, 'mode': 'drive'};
    }
    if (capabilityId == 'robot.motion.request' && operation == 'arm') {
      final speed = arguments['speed'];
      if (speed is! int || speed < -25 || speed > 25) {
        throw ArgumentError('Arm speed must be an integer between -25 and 25.');
      }
      await transport.sendArm(speed: speed);
      return <String, dynamic>{'accepted': true, 'mode': 'arm'};
    }
    if (capabilityId == 'bluetooth.connect' && operation == 'connect') {
      final alreadyConnected = transport.isConnected;
      await transport.scanAndConnect();
      if (!alreadyConnected) _owners.add(pluginId);
      return <String, dynamic>{'connected': transport.isConnected, 'device': michaelBleDeviceName};
    }
    if (capabilityId == 'bluetooth.connect' && operation == 'disconnect') {
      if (_owners.contains(pluginId)) {
        await transport.disconnect();
        _owners.remove(pluginId);
      }
      return <String, dynamic>{'connected': transport.isConnected};
    }
    if ((capabilityId == 'bluetooth.scan' || capabilityId == 'bluetooth.connect') &&
        operation == 'status') {
      return <String, dynamic>{
        'connected': transport.isConnected,
        'status': transport.status.name,
      };
    }
    if (capabilityId == 'bluetooth.connect' && operation == 'telemetry') {
      final telemetry = transport.latestTelemetry;
      if (telemetry == null) return <String, dynamic>{'available': false};
      return <String, dynamic>{
        'available': true,
        'linkConnected': telemetry.linkConnected,
        'heartbeatFresh': telemetry.heartbeatFresh,
        'hardwareMappingVerified': telemetry.hardwareMappingVerified,
        'emergencyStopLatched': telemetry.emergencyStopLatched,
        'motorOutputsEnabled': telemetry.motorOutputsEnabled,
        'batteryMillivolts': telemetry.batteryMillivolts,
        'sequence': telemetry.sequence,
      };
    }
    throw UnsupportedError('Unsupported BLE plugin operation.');
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    if (_owners.remove(pluginId)) await transport.disconnect();
  }
}


/// Android microphone driver. Captures only a short, user-approved clip and
/// returns bounded WAV bytes to the requesting plugin.
class MichaelAndroidMicrophonePluginAdapter extends MichaelPluginHardwareAdapter {
  final Map<String, AudioRecorder> _active = <String, AudioRecorder>{};

  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {'microphone.capture'};

  @override
  bool supportsOperation(String capabilityId, String operation) =>
      capabilityId == 'microphone.capture' && operation == 'capture';

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async {
    if (capabilityId != 'microphone.capture' || !Platform.isAndroid) {
      return MichaelCapabilityState.unsupported;
    }
    final status = await Permission.microphone.status;
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MichaelCapabilityState.restricted;
    }
    return status.isGranted
        ? MichaelCapabilityState.available
        : MichaelCapabilityState.permissionRequired;
  }

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) async {
    if (capabilityId != 'microphone.capture' || !Platform.isAndroid) {
      return MichaelCapabilityState.unsupported;
    }
    final status = await Permission.microphone.request();
    if (status.isPermanentlyDenied || status.isRestricted) {
      return MichaelCapabilityState.restricted;
    }
    if (!status.isGranted) return MichaelCapabilityState.denied;
    return MichaelCapabilityState.available;
  }

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    if (capabilityId != 'microphone.capture' || operation != 'capture') {
      throw UnsupportedError('Unsupported microphone operation.');
    }
    final durationValue = arguments['durationMs'];
    final durationMs = durationValue is int ? durationValue.clamp(250, 1500).toInt() : 800;
    final directory = await getTemporaryDirectory();
    final path = '${directory.path}/michael-plugin-audio-${DateTime.now().microsecondsSinceEpoch}.wav';
    if (_active.containsKey(pluginId)) {
      throw StateError('This plugin already owns an active microphone session.');
    }
    final recorder = AudioRecorder();
    _active[pluginId] = recorder;
    try {
      if (!await recorder.hasPermission()) {
        throw StateError('Microphone permission is not granted.');
      }
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      await Future<void>.delayed(Duration(milliseconds: durationMs));
      await recorder.stop();
      final file = File(path);
      if (!await file.exists()) throw StateError('Audio capture produced no file.');
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 512 * 1024) {
        throw StateError('Audio clip exceeds the 512 KiB plugin payload limit.');
      }
      return <String, dynamic>{
        'mimeType': 'audio/wav',
        'sampleRate': 16000,
        'durationMs': durationMs,
        'base64': base64Encode(bytes),
        'bytes': bytes.length,
      };
    } finally {
      if (identical(_active.remove(pluginId), recorder)) {
        await recorder.dispose();
      }
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    final recorder = _active.remove(pluginId);
    if (recorder != null) {
      try {
        await recorder.stop();
      } finally {
        await recorder.dispose();
      }
    }
  }
}

class _MichaelSensorCaptureSession {
  final Completer<List<dynamic>> completer = Completer<List<dynamic>>();
  final List<dynamic> events = <dynamic>[];
  StreamSubscription<dynamic>? subscription;
}

/// Android motion-sensor adapter. Samples are bounded and timestamped by the
/// host; a plugin never receives a sensor stream or subscription handle.
class MichaelAndroidMotionSensorPluginAdapter extends MichaelPluginHardwareAdapter {
  final Map<String, _MichaelSensorCaptureSession> _active =
      <String, _MichaelSensorCaptureSession>{};
  @override
  String get platform => 'android';

  @override
  Set<String> get capabilityIds => const {
        'sensors.accelerometer',
        'sensors.gyroscope',
        'sensors.magnetometer',
      };

  @override
  bool supportsOperation(String capabilityId, String operation) =>
      capabilityIds.contains(capabilityId) && operation == 'sample';

  @override
  Future<MichaelCapabilityState> inspectCapability(String capabilityId) async =>
      Platform.isAndroid && capabilityIds.contains(capabilityId)
          ? MichaelCapabilityState.available
          : MichaelCapabilityState.unsupported;

  @override
  Future<MichaelCapabilityState> requestCapability(String capabilityId) =>
      inspectCapability(capabilityId);

  @override
  Future<Map<String, dynamic>> invoke({
    required String pluginId,
    required String capabilityId,
    required String operation,
    required Map<String, dynamic> arguments,
  }) async {
    if (operation != 'sample' || !capabilityIds.contains(capabilityId)) {
      throw UnsupportedError('Unsupported motion sensor operation.');
    }
    final countValue = arguments['count'];
    final count = countValue is int ? countValue.clamp(2, 20).toInt() : 10;
    if (_active.containsKey(pluginId)) {
      throw StateError('This plugin already owns an active sensor capture.');
    }
    final Stream<dynamic> stream = switch (capabilityId) {
      'sensors.accelerometer' => accelerometerEventStream(),
      'sensors.gyroscope' => gyroscopeEventStream(),
      'sensors.magnetometer' => magnetometerEventStream(),
      _ => const Stream<dynamic>.empty(),
    };
    final session = _MichaelSensorCaptureSession();
    _active[pluginId] = session;
    session.subscription = stream.listen(
      (event) {
        session.events.add(event);
        if (session.events.length >= count && !session.completer.isCompleted) {
          session.completer.complete(session.events);
          unawaited(session.subscription?.cancel());
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!session.completer.isCompleted) {
          session.completer.completeError(error, stack);
        }
      },
      onDone: () {
        if (!session.completer.isCompleted) {
          session.completer.completeError(
            StateError('Sensor is unavailable or did not provide enough samples.'),
          );
        }
      },
    );
    try {
      final events = await session.completer.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => throw StateError('Sensor is unavailable or did not provide samples.'),
      );
      if (events.length < 2) throw StateError('Not enough sensor samples.');
      final samples = events.map((event) => <String, dynamic>{
        'x': (event.x as num).toDouble(),
        'y': (event.y as num).toDouble(),
        'z': (event.z as num).toDouble(),
        'timestampMs': DateTime.now().millisecondsSinceEpoch,
      }).toList(growable: false);
      return <String, dynamic>{
        'sensor': capabilityId,
        'sampleCount': samples.length,
        'samples': samples,
      };
    } finally {
      if (identical(_active.remove(pluginId), session)) {
        await session.subscription?.cancel();
      }
    }
  }

  @override
  Future<void> releasePluginResources(String pluginId) async {
    final session = _active.remove(pluginId);
    if (session == null) return;
    await session.subscription?.cancel();
    if (!session.completer.isCompleted) {
      session.completer.completeError(
        StateError('Plugin sensor capture was cancelled because the plugin was disabled.'),
      );
    }
  }
}
