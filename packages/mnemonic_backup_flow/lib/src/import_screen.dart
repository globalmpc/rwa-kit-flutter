import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;

import 'import_builder.dart';
import 'material_import.dart';
import 'mnemonic_words.dart';
import 'screen_protection.dart';
import 'strings.dart';

/// Takes a phrase the user types or pastes, validates it, and hands it back as [MnemonicWords].
///
/// The field has autocorrect, suggestions and the keyboard's personalised learning off, the screen
/// protection is active while the words are on screen, the field is hidden while the app is not in
/// the foreground, and a paste empties the clipboard afterwards so the phrase does not stay there.
/// That holds for the Paste button, which fills the field, and for Paste in the field's own menu
/// and a paste shortcut, which go in at the cursor. The field's menu offers nothing that sends the
/// phrase elsewhere: no Cut, Copy, Share, Look Up or Search Web, and a copy or cut shortcut does
/// nothing. These rules cover the menu and the shortcuts Flutter handles. Paths the platform
/// handles itself pass them by, as in earlier versions: on the web, the browser's own menu and
/// shortcuts; on Android, the cut, copy and paste keys of a keyboard's editing panel; on iOS, the
/// three-finger copy and paste gestures, and on iPad the keyboard's shortcut bar. For a look of
/// your own with the same rules, use [MnemonicImportBuilder].
class MnemonicImportScreen extends StatefulWidget {
  /// The import screen, in Material.
  const MnemonicImportScreen({
    super.key,
    required this.onImported,
    required this.screenProtection,
    this.language = Language.english,
    this.allowPaste = true,
    this.strings = const MnemonicBackupStrings(),
    this.protectionTimeout = const Duration(seconds: 15),
  });

  /// Called with the validated phrase.
  final void Function(MnemonicWords words) onImported;

  /// Switched on before the field is shown, and off when the screen goes away.
  final ScreenProtection screenProtection;

  /// The word list the phrase is checked against.
  final Language language;

  /// Whether to offer a paste button. Without it, the field's own menu and a paste shortcut do not
  /// paste either; the paths the platform handles itself, listed on this class, still can.
  final bool allowPaste;

  /// The texts of the screen.
  final MnemonicBackupStrings strings;

  /// How long to wait for the screen protection before giving up. Null waits without limit.
  final Duration? protectionTimeout;

  @override
  State<MnemonicImportScreen> createState() => _MnemonicImportScreenState();
}

// A State only so the widget's public type stays what earlier versions shipped; the rules live in
// MnemonicImportBuilder.
class _MnemonicImportScreenState extends State<MnemonicImportScreen> {
  @override
  Widget build(BuildContext context) => MnemonicImportBuilder(
    onImported: widget.onImported,
    screenProtection: widget.screenProtection,
    language: widget.language,
    allowPaste: widget.allowPaste,
    protectionTimeout: widget.protectionTimeout,
    builder: (context, state) => _view(context, state, widget.strings),
  );
}

Widget _view(
  BuildContext context,
  MnemonicImportState state,
  MnemonicBackupStrings strings,
) {
  final theme = Theme.of(context);
  final controller = state.controller;
  final error = state.error;
  final onSubmit = state.onSubmit;
  final onPaste = state.onPaste;
  final onPasteAtCursor = state.onPasteAtCursor;
  // Every paste goes through the builder, which empties the clipboard afterwards.
  void pasteAtCursor() {
    if (onPasteAtCursor != null) _paste(context, onPasteAtCursor, strings);
  }

  return Scaffold(
    appBar: AppBar(title: Text(strings.importTitle)),
    body: SafeArea(
      // Scrolls when the page does not fit: a phone in landscape, large text, an open keyboard.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.importInstruction, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            if (controller != null)
              Actions(
                // A paste with a keyboard shortcut would leave the phrase on the clipboard, so it
                // goes through the builder too, and does nothing while pasting is not offered. A
                // copy or cut shortcut would put the phrase there, so it does nothing.
                actions: <Type, Action<Intent>>{
                  PasteTextIntent: CallbackAction<PasteTextIntent>(
                    onInvoke: (_) {
                      pasteAtCursor();
                      return null;
                    },
                  ),
                  CopySelectionTextIntent:
                      CallbackAction<CopySelectionTextIntent>(
                        onInvoke: (_) => null,
                      ),
                },
                child: TextField(
                  controller: controller,
                  minLines: 3,
                  maxLines: 6,
                  autocorrect: false,
                  enableSuggestions: false,
                  // Android: ask the keyboard not to learn from what is typed (incognito mode).
                  enableIMEPersonalizedLearning: false,
                  keyboardType: TextInputType.visiblePassword,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => onSubmit?.call(),
                  contextMenuBuilder: (_, editable) => _fieldMenu(
                    editable,
                    onPasteAtCursor == null ? null : pasteAtCursor,
                  ),
                  decoration: InputDecoration(
                    hintText: strings.importHint,
                    border: const OutlineInputBorder(),
                    errorText: error == null
                        ? null
                        : strings.importError(error),
                    errorMaxLines: 3,
                  ),
                ),
              )
            else
              Text(
                strings.placeholder(state.phase) ?? '',
                style: theme.textTheme.bodyLarge,
              ),
            const SizedBox(height: 8),
            if (state.allowPaste)
              TextButton.icon(
                onPressed: onPaste == null
                    ? null
                    : () => _paste(context, onPaste, strings),
                icon: const Icon(Icons.content_paste),
                label: Text(strings.importPaste),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: onSubmit,
              child: Text(strings.importConfirm),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The field's own menu: Paste, through [paste], and Select all, each where the platform's own menu
/// would offer it (Paste only while the clipboard holds text). Cut, Copy, Share, Look Up and Search
/// Web are left out, since each sends the phrase somewhere it stays: the clipboard, a search
/// engine, another app.
Widget _fieldMenu(EditableTextState editable, VoidCallback? paste) {
  final offered = editable.contextMenuButtonItems;
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: editable.contextMenuAnchors,
    buttonItems: [
      if (paste != null &&
          offered.any((item) => item.type == ContextMenuButtonType.paste))
        ContextMenuButtonItem(
          type: ContextMenuButtonType.paste,
          onPressed: () {
            editable.hideToolbar();
            paste();
          },
        ),
      for (final item in offered)
        if (item.type == ContextMenuButtonType.selectAll) item,
    ],
  );
}

Future<void> _paste(
  BuildContext context,
  Future<bool> Function() paste,
  MnemonicBackupStrings strings,
) async {
  if (await paste() || !context.mounted) {
    return;
  }
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(strings.pasteFailed)));
}
