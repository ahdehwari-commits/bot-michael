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
            size: 220,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MichaelAuraFace), findsOneWidget);
  });

  testWidgets('tapping anywhere exits full-screen Aura mode', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MichaelAuraFullscreenPage(),
                  ),
                ),
                child: const Text('باز کردن ایورا'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('باز کردن ایورا'));
    await tester.pump();
    expect(find.byType(MichaelAuraFullscreenPage), findsOneWidget);
    expect(find.text('برای بازگشت، هر جای صفحه را لمس کن'), findsOneWidget);

    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(MichaelAuraFullscreenPage), findsNothing);
    expect(find.text('باز کردن ایورا'), findsOneWidget);
  });
}
