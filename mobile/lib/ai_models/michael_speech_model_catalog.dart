import 'dart:convert';
import 'dart:io';

/// Speech models are managed separately from generative language models.
/// A TTS model is not a chat LLM and must never be routed to text generation.
enum MichaelSpeechModelTask { offlineTts, offlineAsr }

enum MichaelSherpaTtsFamily {
  vits,
  matcha,
  kokoro,
  kitten,
  zipvoice,
  pocket,
  supertonic,
}

enum MichaelSpeechModelReadiness {
  planned,
  missingAssets,
  metadataMismatch,
  readyForRuntimeTest,
}

/// A declarative profile for a separately installed offline speech model.
///
/// This class only validates a model pack. It does not download, execute,
/// synthesize speech, or claim that a language is supported by Sherpa by itself.
class MichaelSpeechModelProfile {
  const MichaelSpeechModelProfile({
    required this.id,
    required this.task,
    required this.languageCode,
    required this.dialectId,
    required this.script,
    required this.runtime,
    required this.ttsFamily,
    required this.phonemeFrontend,
    required this.requiredFiles,
  });

  final String id;
  final MichaelSpeechModelTask task;

  /// ISO 639-3 language code for Balochi. Dialect is recorded separately.
  final String languageCode;
  final String dialectId;
  final String script;
  final String runtime;
  final MichaelSherpaTtsFamily ttsFamily;
  final String phonemeFrontend;
  final List<String> requiredFiles;

  static const makraniBalochiTts = MichaelSpeechModelProfile(
    id: 'org.michael.speech.bal-makrani.tts',
    task: MichaelSpeechModelTask.offlineTts,
    languageCode: 'bal',
    dialectId: 'makrani',
    script: 'arabic-persian',
    runtime: 'sherpa_onnx',
    // VITS is the first candidate because the host already uses Sherpa's
    // VITS/Piper OfflineTts path. Final family selection still needs testing.
    ttsFamily: MichaelSherpaTtsFamily.vits,
    phonemeFrontend: 'makrani_g2p_v1',
    requiredFiles: [
      'model.onnx',
      'tokens.txt',
      'metadata.json',
      'phoneme_map.json',
    ],
  );

  /// Checks only package structure and metadata. It does not validate model
  /// graph compatibility or pronunciation quality; those require runtime tests.
  Future<MichaelSpeechModelReadiness> inspect(Directory modelDirectory) async {
    if (!await modelDirectory.exists()) {
      return MichaelSpeechModelReadiness.missingAssets;
    }

    for (final name in requiredFiles) {
      final file = File('${modelDirectory.path}/$name');
      if (!await file.exists() || await file.length() == 0) {
        return MichaelSpeechModelReadiness.missingAssets;
      }
    }

    try {
      final metadataFile = File('${modelDirectory.path}/metadata.json');
      final decoded = jsonDecode(await metadataFile.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return MichaelSpeechModelReadiness.metadataMismatch;
      }
      final compatible = decoded['task'] == task.name &&
          decoded['languageCode'] == languageCode &&
          decoded['dialectId'] == dialectId &&
          decoded['runtime'] == runtime &&
          decoded['ttsFamily'] == ttsFamily.name &&
          decoded['phonemeFrontend'] == phonemeFrontend;
      return compatible
          ? MichaelSpeechModelReadiness.readyForRuntimeTest
          : MichaelSpeechModelReadiness.metadataMismatch;
    } on FormatException {
      return MichaelSpeechModelReadiness.metadataMismatch;
    } on FileSystemException {
      return MichaelSpeechModelReadiness.missingAssets;
    }
  }
}

/// The first planned local speech profile. No model weights are included.
class MichaelSpeechModelCatalog {
  const MichaelSpeechModelCatalog();

  List<MichaelSpeechModelProfile> get profiles =>
      const [MichaelSpeechModelProfile.makraniBalochiTts];

  MichaelSpeechModelProfile? byId(String id) {
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }
}
