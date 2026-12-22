import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/michael_aura_eyes.dart';

void main() {
  testWidgets('Aura eyes render in idle and speaking modes', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 180,
          height: 100,
          child: MichaelAuraEyes(
            enabled: true,
            mood: MichaelAuraEyeMood.idle,
          ),
        ),
      ),
    ));
    expect(find.byType(MichaelAuraEyes), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 180,
          height: 100,
          child: MichaelAuraEyes(
            enabled: false,
            mood: MichaelAuraEyeMood.speaking,
          ),
        ),
      ),
    ));
    expect(find.byType(MichaelAuraEyes), findsOneWidget);
  });
}
