import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/michael_aura_face.dart';

void main() {
  testWidgets('Aura face renders eyes and mouth in idle and active states',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MichaelAuraFace(),
        ),
      ),
    );
    expect(find.byType(MichaelAuraFace), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MichaelAuraFace(
            isActive: true,
            isListening: true,
            isSpeaking: true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MichaelAuraFace), findsOneWidget);
  });
}
