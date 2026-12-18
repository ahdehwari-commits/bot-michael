import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/michael_aura_face.dart';

void main() {
  testWidgets('Aura face renders animated eyes and mouth', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MichaelAuraFace(
            size: 320,
            isActive: true,
            isListening: true,
            isSpeaking: true,
          ),
        ),
      ),
    );

    expect(find.byType(MichaelAuraFace), findsOneWidget);
    final painter = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(MichaelAuraFace),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(painter.size, const Size.square(320));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  });

  testWidgets('touching full-screen Aura exits the animation view', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Center(child: Text('Michael home'))),
      ),
    );

    navigatorKey.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const MichaelAuraFullscreenPage(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(MichaelAuraFullscreenPage), findsOneWidget);

    // Touch an empty corner, not the face or the helper label.
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(MichaelAuraFullscreenPage), findsNothing);
    expect(find.text('Michael home'), findsOneWidget);
  });
}
