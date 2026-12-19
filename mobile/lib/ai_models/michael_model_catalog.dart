import 'dart:convert';
import 'dart:io';

import 'michael_gguf_metadata.dart';

/// Model formats are detected independently from execution backends.
/// A checkpoint file is not considered runnable merely because it is found.
enum MichaelModelFormat { gguf, onnx, safetensors, pytorch, unknown }

enum MichaelModelTask { causalLanguageModel, textToText, encoderDecoder, embedding, unknown }

enum MichaelModelBackend { llamaCpp, onnxRuntime, transformersRuntime, unsupported }

enum MichaelModelReadiness { runnableCandidate, needsRuntime, needsConversion, unsupported }

class MichaelModelDescriptor {
  const MichaelModelDescriptor({
    required this.id,
    required this.path,
    required this.formats,
    required this.architectures,
    required this.modelType,
    required this.task,
    required this.backend,
    required this.readiness,
    required this.fileCount,
    required this.totalBytes,
  });

  final String id;
  final String path;
  final Set<MichaelModelFormat> formats;
  final List<String> architectures;
  final String? modelType;
  final MichaelModelTask task;
  final MichaelModelBackend backend;
  final MichaelModelReadiness readiness;
  final int fileCount;
  final int totalBytes;

  bool get isEncoderDecoder =>
      task == MichaelModelTask.encoderDecoder || task == MichaelModelTask.textToText;

  Map<String, Object?> toJson() => {
    'id': id,
    'path': path,
    'formats': formats.map((e) => e.name).toList(),
    'architectures': architectures,
    'modelType': modelType,
    'task': task.name,
    'backend': backend.name,
    'readiness': readiness.name,
    'fileCount': fileCount,
    'totalBytes': totalBytes,
  };
}

/// Read-only scanner. It never downloads, converts, deletes, or executes files.
class MichaelModelCatalog {
  MichaelModelCatalog({
    this.maxEntriesPerModel = 5000,
    this.maxConfigBytes = 1024 * 1024,
  });

  final int maxEntriesPerModel;
  final int maxConfigBytes;

  Future<List<MichaelModelDescriptor>> scan(Directory modelsRoot) async {
    if (!await modelsRoot.exists()) return const [];
    final found = <MichaelModelDescriptor>[];
    await for (final entity in modelsRoot.list(followLinks: false)) {
      if (entity is Directory) {
        final model = await _inspectDirectory(entity);
        if (model != null) found.add(model);
      } else if (entity is File && _formatFor(entity.path) != MichaelModelFormat.unknown) {
        final model = await _inspectSingleFile(entity);
        if (model != null) found.add(model);
      }
    }
    found.sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase()));
    return found;
  }

  Future<MichaelModelDescriptor?> _inspectDirectory(Directory directory) async {
    final formats = <MichaelModelFormat>{};
    final architectures = <String>[];
    String? modelType;
    bool? encoderDecoder;
    var fileCount = 0;
    var totalBytes = 0;
    var configRead = false;

    await for (final entity in directory.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      fileCount++;
      if (fileCount > maxEntriesPerModel) {
        throw FileSystemException('Model directory exceeds safe scan limit', directory.path);
      }
      final format = _formatFor(entity.path);
      if (format != MichaelModelFormat.unknown) formats.add(format);
      try {
        totalBytes += await entity.length();
      } on FileSystemException {
        // An inaccessible file is not counted; scanning remains read-only.
      }
      if (!configRead && _basename(entity.path) == 'config.json') {
        configRead = true;
        final length = await entity.length();
        if (length <= maxConfigBytes) {
          try {
            final decoded = jsonDecode(await entity.readAsString());
            if (decoded is Map<String, dynamic>) {
              modelType = decoded['model_type']?.toString();
              encoderDecoder = decoded['is_encoder_decoder'] == true;
              final rawArchitectures = decoded['architectures'];
              if (rawArchitectures is List) {
                architectures.addAll(rawArchitectures.map((e) => e.toString()));
              }
            }
          } on FormatException {
            // Invalid config is treated as unknown metadata, never executable.
          } on FileSystemException {
            // Ignore unreadable config.
          }
        }
      }
      if (format == MichaelModelFormat.gguf && modelType == null && architectures.isEmpty) {
        try {
          final metadata = await MichaelGgufMetadata.read(entity);
          modelType = metadata.architecture;
          if (metadata.architecture != null) architectures.add(metadata.architecture!);
        } on FormatException {
          // A damaged or unsupported GGUF remains listed as an unclassified file.
        } on FileSystemException {
          // Ignore inaccessible model file.
        }
      }
    }
    if (formats.isEmpty) return null;
    return _buildDescriptor(
      id: _basename(directory.path),
      path: directory.path,
      formats: formats,
      architectures: architectures,
      modelType: modelType,
      encoderDecoder: encoderDecoder,
      fileCount: fileCount,
      totalBytes: totalBytes,
    );
  }

  Future<MichaelModelDescriptor?> _inspectSingleFile(File file) async {
    final format = _formatFor(file.path);
    if (format == MichaelModelFormat.unknown) return null;
    final length = await file.length();
    String? modelType;
    List<String> architectures = const [];
    if (format == MichaelModelFormat.gguf) {
      try {
        final metadata = await MichaelGgufMetadata.read(file);
        modelType = metadata.architecture;
        if (metadata.architecture != null) architectures = [metadata.architecture!];
      } on FormatException {
        // Keep malformed GGUF visible but unclassified.
      }
    }
    return _buildDescriptor(
      id: _basename(file.path),
      path: file.path,
      formats: {format},
      architectures: architectures,
      modelType: modelType,
      encoderDecoder: null,
      fileCount: 1,
      totalBytes: length,
    );
  }

  MichaelModelDescriptor _buildDescriptor({
    required String id,
    required String path,
    required Set<MichaelModelFormat> formats,
    required List<String> architectures,
    required String? modelType,
    required bool? encoderDecoder,
    required int fileCount,
    required int totalBytes,
  }) {
    final type = (modelType ?? '').toLowerCase();
    final architectureText = architectures.join(' ').toLowerCase();
    final isSeq2Seq = encoderDecoder == true ||
        type == 'mt5' || type == 't5' || type == 'longt5' ||
        architectureText.contains('conditionalgeneration');
    final isCausal = type == 'llama' || type.startsWith('qwen') ||
        architectureText.contains('forcausallm') ||
        architectureText.contains('lmheadmodel');
    final task = isSeq2Seq
        ? (type == 'mt5' || type == 't5' || architectureText.contains('conditionalgeneration')
            ? MichaelModelTask.textToText
            : MichaelModelTask.encoderDecoder)
        : isCausal
            ? MichaelModelTask.causalLanguageModel
            : MichaelModelTask.unknown;

    final backend = formats.contains(MichaelModelFormat.gguf)
        ? MichaelModelBackend.llamaCpp
        : formats.contains(MichaelModelFormat.onnx)
            ? MichaelModelBackend.onnxRuntime
            : formats.contains(MichaelModelFormat.safetensors) ||
                    formats.contains(MichaelModelFormat.pytorch)
                ? MichaelModelBackend.transformersRuntime
                : MichaelModelBackend.unsupported;

    // This is a routing recommendation, not proof that a runtime is installed.
    final readiness = formats.contains(MichaelModelFormat.gguf) ||
            formats.contains(MichaelModelFormat.onnx)
        ? MichaelModelReadiness.needsRuntime
        : formats.contains(MichaelModelFormat.safetensors) ||
                formats.contains(MichaelModelFormat.pytorch)
            ? MichaelModelReadiness.needsConversion
            : MichaelModelReadiness.unsupported;

    return MichaelModelDescriptor(
      id: id,
      path: path,
      formats: formats,
      architectures: List.unmodifiable(architectures),
      modelType: modelType,
      task: task,
      backend: backend,
      readiness: readiness,
      fileCount: fileCount,
      totalBytes: totalBytes,
    );
  }

  static MichaelModelFormat _formatFor(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.gguf')) return MichaelModelFormat.gguf;
    if (lower.endsWith('.onnx')) return MichaelModelFormat.onnx;
    if (lower.endsWith('.safetensors')) return MichaelModelFormat.safetensors;
    if (lower.endsWith('.bin') || lower.endsWith('.pt') || lower.endsWith('.pth')) {
      return MichaelModelFormat.pytorch;
    }
    return MichaelModelFormat.unknown;
  }

  static String _basename(String path) =>
      path.split(Platform.pathSeparator).where((part) => part.isNotEmpty).last;
}
