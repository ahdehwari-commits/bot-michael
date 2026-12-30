import 'dart:async';
import 'dart:io';

import 'package:llama_flutter_android/llama_flutter_android.dart';

import 'michael_model_execution_bridge.dart';

/// Trusted Android GGUF runtime backed by llama.cpp.
///
/// Model files must be explicitly registered from the app-private model store.
/// A provider is not executable until its exact model ID resolves to a GGUF
/// file on this device.
class MichaelLlamaCppAndroidDriver implements MichaelModelRuntimeDriver {
  MichaelLlamaCppAndroidDriver({required this.modelDirectory});

  final Directory modelDirectory;
  late LlamaController _controller = LlamaController();
  final Map<String, String> _modelPaths = <String, String>{};
  String? _loadedModelId;
  bool _disposed = false;
  Future<void> _generationQueue = Future<void>.value();

  @override
  String get engine => 'llama.cpp.android';

  @override
  Set<String> get formats => const <String>{'gguf'};

  @override
  Set<String> get executionModes => const <String>{'on-device'};

  /// Registers a model already copied into Michael's app-private model store.
  /// The ID comes from a signed provider manifest, not plugin JavaScript.
  void registerModelFile({required String modelId, required File file}) {
    if (_disposed) throw StateError('The local model runtime is disposed.');
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,159}$').hasMatch(modelId)) {
      throw ArgumentError.value(modelId, 'modelId');
    }
    final root = modelDirectory.resolveSymbolicLinksSync();
    final path = file.resolveSymbolicLinksSync();
    if (!path.startsWith('$root${Platform.pathSeparator}') ||
        !path.toLowerCase().endsWith('.gguf')) {
      throw ArgumentError(
        'GGUF model must be inside Michael app-private model storage.',
      );
    }
    if (!file.existsSync() || file.lengthSync() < 4) {
      throw ArgumentError('GGUF model file is missing or too small.');
    }
    final header = file.openSync();
    final magic = header.readSync(4);
    header.closeSync();
    if (magic.length != 4 || magic[0] != 0x47 || magic[1] != 0x47 ||
        magic[2] != 0x55 || magic[3] != 0x46) {
      throw ArgumentError('File does not have a valid GGUF header.');
    }
    _modelPaths[modelId] = path;
  }

  void unregisterModelFile(String modelId) {
    _modelPaths.remove(modelId);
    if (_loadedModelId == modelId) _loadedModelId = null;
  }

  @override
  bool hasModel(String modelId) {
    final path = _modelPaths[modelId];
    if (_disposed || path == null) return false;
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  }

  Future<void> _ensureLoaded(String modelId) async {
    if (_disposed) throw StateError('The local model runtime is disposed.');
    if (!hasModel(modelId)) {
      throw StateError('GGUF model is not registered or no longer exists: $modelId');
    }
    if (_loadedModelId == modelId && await _controller.isModelLoaded()) return;
    if (await _controller.isModelLoaded()) {
      await _controller.dispose();
      _controller = LlamaController();
      _loadedModelId = null;
    }
    final gpu = await _controller.detectGpu();
    await _controller.loadModel(
      modelPath: _modelPaths[modelId]!,
      threads: Platform.numberOfProcessors.clamp(1, 4).toInt(),
      contextSize: 2048,
      gpuLayers: gpu.recommendedGpuLayers,
    );
    _loadedModelId = modelId;
  }

  @override
  Stream<String> generate(MichaelModelRuntimeRequest request) async* {
    // The native controller owns one active context. Serialize requests so
    // concurrent chat/training calls cannot race model load or token decoding.
    final previous = _generationQueue;
    final done = Completer<void>();
    _generationQueue = done.future;
    await previous;
    try {
      await _ensureLoaded(request.modelId);
      final messages = <ChatMessage>[
        for (final item in request.history)
          ChatMessage(role: item['role']!, content: item['content']!),
        ChatMessage(role: 'user', content: request.prompt),
      ];
      yield* _controller.generateChat(
        messages: messages,
        template: 'chatml',
        maxTokens: request.maxTokens,
        temperature: request.temperature,
      );
    } finally {
      done.complete();
    }
  }

  Future<void> stop() => _controller.stop();

  Future<void> dispose() async {
    if (_disposed) return;
    await _generationQueue;
    _disposed = true;
    await _controller.dispose();
    _loadedModelId = null;
    _modelPaths.clear();
  }
}
).hasMatch(modelId)) {
      throw ArgumentError.value(modelId, 'modelId');
    }
    final root = modelDirectory.resolveSymbolicLinksSync();
    final path = file.resolveSymbolicLinksSync();
    if (!path.startsWith('$root${Platform.pathSeparator}') ||
        !path.toLowerCase().endsWith('.gguf')) {
      throw ArgumentError(
        'GGUF model must be inside Michael app-private model storage.',
      );
    }
    if (!file.existsSync() || file.lengthSync() <= 0) {
      throw ArgumentError('GGUF model file is missing or empty.');
    }
    _modelPaths[modelId] = path;
  }

  void unregisterModelFile(String modelId) {
    _modelPaths.remove(modelId);
    if (_loadedModelId == modelId) _loadedModelId = null;
  }

  @override
  bool hasModel(String modelId) {
    final path = _modelPaths[modelId];
    if (_disposed || path == null) return false;
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0;
  }

  Future<void> _ensureLoaded(String modelId) async {
    if (_disposed) throw StateError('The local model runtime is disposed.');
    if (!hasModel(modelId)) {
      throw StateError('GGUF model is not registered or no longer exists: $modelId');
    }
    if (_loadedModelId == modelId && await _controller.isModelLoaded()) return;
    if (await _controller.isModelLoaded()) {
      await _controller.dispose();
      _controller = LlamaController();
      _loadedModelId = null;
    }
    final gpu = await _controller.detectGpu();
    await _controller.loadModel(
      modelPath: _modelPaths[modelId]!,
      threads: Platform.numberOfProcessors.clamp(1, 4).toInt(),
      contextSize: 2048,
      gpuLayers: gpu.recommendedGpuLayers,
    );
    _loadedModelId = modelId;
  }

  @override
  Stream<String> generate(MichaelModelRuntimeRequest request) async* {
    // The native controller owns one active context. Serialize requests so
    // concurrent chat/training calls cannot race model load or token decoding.
    final previous = _generationQueue;
    final done = Completer<void>();
    _generationQueue = done.future;
    await previous;
    try {
      await _ensureLoaded(request.modelId);
      final messages = <ChatMessage>[
        for (final item in request.history)
          ChatMessage(role: item['role']!, content: item['content']!),
        ChatMessage(role: 'user', content: request.prompt),
      ];
      yield* _controller.generateChat(
        messages: messages,
        template: 'chatml',
        maxTokens: request.maxTokens,
        temperature: request.temperature,
      );
    } finally {
      done.complete();
    }
  }

  Future<void> stop() => _controller.stop();

  Future<void> dispose() async {
    if (_disposed) return;
    await _generationQueue;
    _disposed = true;
    await _controller.dispose();
    _loadedModelId = null;
    _modelPaths.clear();
  }
}
