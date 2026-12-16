import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mnemonic_backup_flow/mnemonic_backup_flow.dart';

import 'support.dart';

void main() {
  Future<Captured<MnemonicWords>> pumpImport(
    WidgetTester tester, {
    ScreenProtection? protection,
    bool allowPaste = true,
  }) async {
    final ScreenProtection chosen = protection ?? RecordingScreenProtection();
    final captured = Captured<MnemonicWords>();
    await tester.pumpWidget(
      wrap(
        MnemonicImportScreen(
          screenProtection: chosen,
          allowPaste: allowPaste,
          onImported: (words) => captured.value = words,
        ),
      ),
    );
    return captured;
  }

  /// The field's own menu, as its contextMenuBuilder draws it now.
  AdaptiveTextSelectionToolbar fieldMenu(WidgetTester tester) {
    final field = tester.widget<TextField>(find.byType(TextField));
    final editable = find.byType(EditableText);
    final menu = field.contextMenuBuilder!(
      tester.element(editable),
      tester.state<EditableTextState>(editable),
    );
    return menu as AdaptiveTextSelectionToolbar;
  }

  testWidgets('imports a typed phrase', (tester) async {
    final imported = await pumpImport(tester);
    await tester.pump();

    await tester.enterText(find.byType(TextField), '  $specVector12 \n');
    await tester.tap(find.text('Import'));
    await tester.pump();

    expect(imported.value?.length, 12);
  });

  testWidgets(
    'explains a wrong word count, an unknown word, and a checksum mismatch',
    (tester) async {
      final imported = await pumpImport(tester);
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'abandon abandon abandon');
      await tester.tap(find.text('Import'));
      await tester.pump();
      expect(
        find.text(
          'A recovery phrase has 12, 15, 18, 21 or 24 words. You entered 3.',
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.byType(TextField),
        specVector12.replaceFirst('abandon', 'abandom'),
      );
      await tester.tap(find.text('Import'));
      await tester.pump();
      expect(find.text('"abandom" is not in the word list.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), specVector12BadChecksum);
      await tester.tap(find.text('Import'));
      await tester.pump();
      expect(
        find.text(
          'These words are not a valid recovery phrase. Check the order and the spelling.',
        ),
        findsOneWidget,
      );

      expect(imported.value, isNull);
    },
  );

  testWidgets('pastes from the clipboard and empties it afterwards', (
    tester,
  ) async {
    final clipboard = FakeClipboard()..install(tester);
    clipboard.text = specVector12;
    final imported = await pumpImport(tester);
    await tester.pump();

    await tester.tap(find.text('Paste'));
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      specVector12,
    );
    expect(clipboard.text, '');

    await tester.tap(find.text('Import'));
    await tester.pump();
    expect(imported.value?.length, 12);
  });

  testWidgets(
    'keeps the field hidden until the screen protection is active, and releases it on leave',
    (tester) async {
      final protection = RecordingScreenProtection(holdProtect: true);
      await pumpImport(tester, protection: protection);
      await tester.pump();

      expect(find.byType(TextField), findsNothing);
      expect(find.text('Preparing a protected screen.'), findsOneWidget);

      protection.completeProtect();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.pumpWidget(wrap(const SizedBox()));
      expect(protection.events, ['protect', 'release']);
    },
  );

  testWidgets(
    'releases only after a protect that was still running has settled',
    (tester) async {
      final protection = RecordingScreenProtection(holdProtect: true);
      await pumpImport(tester, protection: protection);
      await tester.pump();

      await tester.pumpWidget(wrap(const SizedBox()));
      expect(protection.events, ['protect']);

      protection.completeProtect();
      await tester.pumpAndSettle();
      expect(protection.events, ['protect', 'release']);
    },
  );

  testWidgets(
    'a protect that throws shows the failure text and offers no field',
    (tester) async {
      final protection = RecordingScreenProtection(failProtect: true);
      await pumpImport(tester, protection: protection);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isA<StateError>());
      expect(
        find.text(
          'Screen protection could not be enabled. Go back and try again.',
        ),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets('a paste that fails tells the user and is reported', (
    tester,
  ) async {
    final clipboard = FakeClipboard()..install(tester);
    await pumpImport(tester);
    await tester.pumpAndSettle();

    clipboard.failNextGetData = true;
    await tester.tap(find.text('Paste'));
    await tester.pump();

    expect(find.text('Could not read the clipboard.'), findsOneWidget);
    expect(tester.takeException(), isA<PlatformException>());
  });

  testWidgets(
    'a paste whose clearing fails still fills the field and is reported',
    (tester) async {
      final clipboard = FakeClipboard()..install(tester);
      await pumpImport(tester);
      await tester.pumpAndSettle();

      clipboard.text = specVector12;
      clipboard.failNextSetData = true;
      await tester.tap(find.text('Paste'));
      await tester.pump();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        specVector12,
      );
      expect(clipboard.text, specVector12);
      expect(tester.takeException(), isA<PlatformException>());
    },
  );

  testWidgets(
    'a paste read after the screen has gone still empties the clipboard',
    (tester) async {
      final clipboard = FakeClipboard()..install(tester);
      clipboard.text = specVector12;
      await pumpImport(tester);
      await tester.pumpAndSettle();

      final gate = clipboard.gateNextGetData = Completer<void>();
      await tester.tap(find.text('Paste'));
      await tester.pumpWidget(wrap(const SizedBox()));
      gate.complete();
      await tester.pump();

      expect(clipboard.text, '');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a second tap on Paste while a read is pending starts no second read',
    (tester) async {
      final clipboard = FakeClipboard()..install(tester);
      clipboard.text = specVector12;
      await pumpImport(tester);
      await tester.pumpAndSettle();

      final gate = clipboard.gateNextGetData = Completer<void>();
      await tester.tap(find.text('Paste'));
      await tester.pump();
      await tester.tap(find.text('Paste'), warnIfMissed: false);
      await tester.pump();
      expect(clipboard.reads, 1);

      gate.complete();
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        specVector12,
      );
      expect(clipboard.text, '');
    },
  );

  testWidgets(
    'hides the field while the app is not in the foreground, keeping what was typed',
    (tester) async {
      await pumpImport(tester);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'abandon');

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(
        find.text('Hidden while the app is not in the foreground.'),
        findsOneWidget,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'abandon',
      );
    },
  );

  testWidgets('offers no paste button when pasting is not allowed', (
    tester,
  ) async {
    await pumpImport(tester, allowPaste: false);
    await tester.pump();

    expect(find.text('Paste'), findsNothing);
  });

  testWidgets('asks the keyboard not to learn the phrase', (tester) async {
    await pumpImport(tester);
    await tester.pump();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
  });

  testWidgets(
    'the field menu offers only Paste and Select all, and its Paste empties the clipboard',
    (tester) async {
      // On the clipboard before the field is built, which is when the field looks at it.
      final clipboard = FakeClipboard()
        ..install(tester)
        ..text = 'zoo';
      await pumpImport(tester);
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'abandon ability');
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      // A selection, so the platform would offer Cut, Copy and more.
      editable.userUpdateTextEditingValue(
        editable.textEditingValue.copyWith(
          selection: const TextSelection(baseOffset: 0, extentOffset: 7),
        ),
        SelectionChangedCause.longPress,
      );
      await tester.pump();
      final offered = editable.contextMenuButtonItems.map((item) => item.type);
      expect(offered, contains(ContextMenuButtonType.copy));
      expect(offered, contains(ContextMenuButtonType.paste));

      final field = tester.widget<TextField>(find.byType(TextField));
      final menu = fieldMenu(tester);
      final expected = [
        ContextMenuButtonType.paste,
        if (offered.contains(ContextMenuButtonType.selectAll))
          ContextMenuButtonType.selectAll,
      ];
      final shown = menu.buttonItems!.map((item) => item.type).toList();
      expect(shown, expected, reason: 'the platform offered $offered');

      // Over the selected word, as a paste goes everywhere else.
      menu.buttonItems!.first.onPressed!();
      await tester.pump();
      expect(field.controller!.text, 'zoo ability');
      expect(
        field.controller!.selection,
        const TextSelection.collapsed(offset: 3),
      );
      expect(clipboard.text, '');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('a keyboard-shortcut paste empties the clipboard too', (
    tester,
  ) async {
    final clipboard = FakeClipboard()..install(tester);
    clipboard.text = specVector12;
    await pumpImport(tester);
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      specVector12,
    );
    expect(clipboard.text, '');
  });

  testWidgets('without paste allowed, neither the menu nor a shortcut pastes', (
    tester,
  ) async {
    final clipboard = FakeClipboard()..install(tester);
    clipboard.text = specVector12;
    await pumpImport(tester, allowPaste: false);
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
    expect(clipboard.text, specVector12);

    final menu = fieldMenu(tester);
    expect(
      menu.buttonItems!.map((item) => item.type),
      isNot(contains(ContextMenuButtonType.paste)),
    );
  });

  testWidgets('with nothing on the clipboard, the field menu offers no Paste', (
    tester,
  ) async {
    FakeClipboard().install(tester);
    await pumpImport(tester);
    await tester.pump();
    expect(
      fieldMenu(tester).buttonItems!.map((item) => item.type),
      isNot(contains(ContextMenuButtonType.paste)),
    );
  });

  testWidgets('a shortcut paste goes in at the cursor, after typed words', (
    tester,
  ) async {
    final words = specVector12.split(' ');
    final clipboard = FakeClipboard()
      ..install(tester)
      ..text = words.last;
    await pumpImport(tester);
    await tester.pump();
    await tester.enterText(
      find.byType(TextField),
      '${words.take(11).join(' ')} ',
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      specVector12,
    );
    expect(clipboard.text, '');
  });

  testWidgets('the Paste button fills the field, in place of typed words', (
    tester,
  ) async {
    final clipboard = FakeClipboard()
      ..install(tester)
      ..text = specVector12;
    await pumpImport(tester);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'abandon');
    await tester.pump();

    await tester.tap(find.text('Paste'));
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      specVector12,
    );
    expect(clipboard.text, '');
  });

  testWidgets('copy and cut shortcuts leave the phrase off the clipboard', (
    tester,
  ) async {
    final clipboard = FakeClipboard()
      ..install(tester)
      ..text = 'zoo';
    await pumpImport(tester);
    await tester.pump();
    await tester.enterText(find.byType(TextField), specVector12);
    await tester.pump();
    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: specVector12.length,
    );
    await tester.pump();

    for (final key in [LogicalKeyboardKey.keyC, LogicalKeyboardKey.keyX]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(clipboard.text, 'zoo', reason: '$key');
      expect(controller.text, specVector12, reason: '$key');
    }
  });
}
