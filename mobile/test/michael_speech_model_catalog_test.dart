import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/ai_models/michael_speech_model_catalog.dart';

void main() {
  group('Makrani Balochi Sherpa TTS profile', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('michael-balochi-tts-');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('is planned and not executable without a model pack', () async {
      final profile = MichaelSpeechModelCatalog().profiles.single;
      expect(profile.languageCode, 'bal');
      expect(profile.dialectId, 'makrani');
      expect(profile.runtime, 'sherpa_onnx');
      expect(
        await profile.inspect(temp),
        MichaelSpeechModelReadiness.missingAssets,
      );
    });

    test('accepts only a complete pack with matching language metadata', () async {
      final profile = MichaelSpeechModelCatalog().profiles.single;
      for (final name in profile.requiredFiles) {
        await File('${temp.path}/$name').writeAsString(
          name == 'metadata.json'
              ? jsonEncode({
                  'task': 'offlineTts',
                  'languageCode': 'bal',
                  'dialectId': 'makrani',
                  'runtime': 'sherpa_onnx',
                  'ttsFamily': 'vits',
                  'phonemeFrontend': 'makrani_g2p_v1',
                })
              : 'placeholder',
        );
      }
      expect(
        await profile.inspect(temp),
        MichaelSpeechModelReadiness.readyForRuntimeTest,
      );

      await File('${temp.path}/metadata.json').writeAsString(
        jsonEncode({'languageCode': 'fa', 'runtime': 'sherpa_onnx'}),
      );
      expect(
        await profile.inspect(temp),
        MichaelSpeechModelReadiness.metadataMismatch,
      );
    });
  });
}
