import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnemonic_backup_flow/mnemonic_backup_flow.dart';

import 'support.dart';

/// Phones in portrait and landscape, at the default text size and at twice that: every screen
/// must lay out without overflowing and keep its last button reachable by scrolling.
void main() {
  const sizes = {'portrait': Size(360, 640), 'landscape': Size(640, 360)};
  const scales = [1.0, 2.0];

  Future<void> pumpAt(
    WidgetTester tester,
    Size size,
    double scale,
    Widget screen,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: screen,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> reachAndTap(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
  }

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    for (final scale in scales) {
      final at = '$name, text x$scale';

      testWidgets('reveal, 24 words with copying, $at', (tester) async {
        var confirmed = false;
        await pumpAt(
          tester,
          size,
          scale,
          MnemonicRevealScreen(
            words: MnemonicWords.generate(wordCount: 24),
            screenProtection: const ScreenProtection.none(),
            allowCopy: true,
            onConfirmed: () => confirmed = true,
          ),
        );
        expect(tester.takeException(), isNull);
        await reachAndTap(tester, find.text('Show the words'));
        expect(tester.takeException(), isNull);
        expect(find.textContaining('24. '), findsOneWidget);
        await reachAndTap(
          tester,
          find.widgetWithText(FilledButton, 'Continue'),
        );
        expect(confirmed, isTrue);
      });

      testWidgets('verify, $at', (tester) async {
        final words = MnemonicWords.parse(specVector12);
        var verified = false;
        await pumpAt(
          tester,
          size,
          scale,
          MnemonicVerifyScreen(
            words: words,
            screenProtection: const ScreenProtection.none(),
            challenges: const [
              VerificationChallenge(
                position: 12,
                answer: 'about',
                choices: ['zoo', 'able', 'actor', 'about'],
              ),
            ],
            onVerified: () => verified = true,
          ),
        );
        expect(tester.takeException(), isNull);
        await reachAndTap(tester, find.widgetWithText(OutlinedButton, 'about'));
        expect(verified, isTrue);
      });

      testWidgets('import, $at', (tester) async {
        MnemonicWords? imported;
        await pumpAt(
          tester,
          size,
          scale,
          MnemonicImportScreen(
            screenProtection: const ScreenProtection.none(),
            onImported: (words) => imported = words,
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.enterText(find.byType(TextField), specVector12);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await reachAndTap(tester, find.widgetWithText(FilledButton, 'Import'));
        expect(imported?.length, 12);
      });
    }
  }
}
