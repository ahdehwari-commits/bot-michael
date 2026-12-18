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
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const MichaelAuraFullscreenPage(),
                    ),
                  );
                },
                child: const Text('Open Aura'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Aura'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(MichaelAuraFullscreenPage), findsOneWidget);

    final touchSurface = find.descendant(
      of: find.byType(MichaelAuraFullscreenPage),
      matching: find.byType(GestureDetector),
    );
    expect(touchSurface, findsOneWidget);
    expect(tester.getSize(touchSurface), const Size(800, 600));
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(MichaelAuraFullscreenPage), findsNothing);
    expect(find.text('Open Aura'), findsOneWidget);
    expect(navigatorKey.currentState!.canPop(), isFalse);
  });
}
