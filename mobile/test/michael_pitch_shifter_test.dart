import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_pitch_shifter.dart';

double _estimateFrequency(Float32List samples, int sampleRate) {
  final start = samples.length ~/ 4;
  final end = samples.length * 3 ~/ 4;
  var crossings = 0;
  for (var i = start + 1; i < end; i++) {
    if (samples[i - 1] <= 0 && samples[i] > 0) crossings++;
  }
  return crossings * sampleRate / (end - start);
}

void main() {
  test('raises pitch one octave without changing PCM duration', () {
    const sampleRate = 16000;
    const frequency = 440.0;
    final input = Float32List(sampleRate);
    for (var i = 0; i < input.length; i++) {
      input[i] = 0.5 * math.sin(2 * math.pi * frequency * i / sampleRate);
    }
    final output = MichaelPitchShifter.process(input, 12);
    expect(output.length, input.length);
    expect(_estimateFrequency(output, sampleRate), closeTo(880, 35));
    expect(output.any((sample) => !sample.isFinite), isFalse);
  });

  test('lowers pitch one octave without changing PCM duration', () {
    const sampleRate = 16000;
    const frequency = 440.0;
    final input = Float32List(sampleRate);
    for (var i = 0; i < input.length; i++) {
      input[i] = 0.5 * math.sin(2 * math.pi * frequency * i / sampleRate);
    }
    final output = MichaelPitchShifter.process(input, -12);
    expect(output.length, input.length);
    expect(_estimateFrequency(output, sampleRate), closeTo(220, 35));
    expect(output.any((sample) => !sample.isFinite), isFalse);
  });

  test('zero semitones returns an unchanged signal', () {
    final input = Float32List.fromList([0, 0.2, -0.2, 0.4, -0.4]);
    expect(MichaelPitchShifter.process(input, 0), input);
  });
}
