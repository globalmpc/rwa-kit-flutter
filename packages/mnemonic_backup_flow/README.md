# mnemonic_backup_flow

Built by [MPC (Mineral Project Coin)](https://www.globalmpc.tech) — mining real-world asset (RWA) infrastructure.

Recovery-phrase reveal, verification and import screens for Flutter wallets.

Every wallet team builds these screens, and the same faults come back: the phrase shown before the PIN is asked, the phrase on screen the moment the route appears, no screenshot protection, a checkbox that "confirms" a backup nobody wrote down, the phrase left on the clipboard, and the phrase sitting in the app switcher snapshot. This package is the flow with those faults designed out. What it can check is what happens on screen: a `verified` result means the user picked the right word at every position asked, in the app, with the positions and decoys the package generates (or the challenges your app supplies). It does not prove the phrase was written down or kept safe, and since a wrong answer can be retried without limit, it can also be reached by trying every choice; an app that wants to limit attempts pushes `MnemonicVerifyScreen` itself and acts on `onWrongAnswer`, since the one-call flow does not limit them. It has no native code and depends only on [`bip39_mnemonic`](https://pub.dev/packages/bip39_mnemonic) for word lists and checksums.

![Animation, landscape, split in two. On the left, a backup shows twelve example words at once, a checked box ends it, and the copy stays on the clipboard. On the right, mnemonic_backup_flow asks for a PIN, waits for the protected screen, keeps the words covered until Show the words, then asks for one word. The words are an example, not a recovery phrase.](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/mnemonic_backup_flow/doc/without-and-with.gif)

```sh
flutter pub add mnemonic_backup_flow
```

## The whole backup in one call

```dart
import 'package:mnemonic_backup_flow/mnemonic_backup_flow.dart';

final words = MnemonicWords.generate(wordCount: 12);

final result = await showMnemonicBackupFlow(
  context,
  words: words,
  authenticate: (context) => myPinOrBiometricCheck(context), // Future<bool>
  screenProtection: myScreenProtection, // see below
);

switch (result) {
  case MnemonicBackupResult.verified:      // saw the words, then picked the right word at every position asked (retries allowed)
  case MnemonicBackupResult.abandoned:     // left before confirming
  case MnemonicBackupResult.notAuthenticated: // authenticate returned false; nothing was shown
}
```

![Diagram: authenticate, reveal, verify, plus the import screen](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/mnemonic_backup_flow/doc/how-it-works.svg)

What the flow guarantees:

1. **Nothing is rendered until `authenticate` returns true.** No route is pushed either.
2. **The words appear only after `screenProtection.protect()` completes**, on the reveal step and on the verify step, whose choices contain a real word. Until then the screen shows a placeholder, so there is no unprotected first frame. On the reveal step the words stay covered after that, until the user taps Show the words, and the button that leaves the step stays disabled until the words have been on screen. While the screen is showing, if `protect()` throws or does not answer within `protectionTimeout` (15 seconds by default; the flow waits once for its route, a screen you push yourself waits on its own), the error is reported through `FlutterError.reportError` and the screen says so; a protect that threw leaves that screen in the failed state. A protect that only timed out and answers later still makes the screen active: however late your `protect()` answers, a screen given your `ScreenProtection` never shows the words before it has completed. A screen given `ScreenProtection.none()` is active on its first frame and relies on the protection your app already holds. The reveal screen still waits for Show the words. `obscureUntilShown: false` shows the words as soon as the screen is active, which is what 0.2.0 did.
3. **The words are hidden whenever the app is not in the foreground**, on every screen, including the import field, so the app switcher snapshot and a notification pull-down do not carry them. On the reveal step, coming back covers the words again until the user asks to see them.
4. **Verification asks for words at distinct random positions**, multiple choice with decoys from the word list, positions chosen with `Random.secure()`.
5. **`release()` is called when the flow's route goes away**, including when the user backs out at either step, after its `protect()` has settled or `protectionTimeout` later, whichever comes first. A protect that settles within that time is released once; one that completes or throws after the timeout-driven release is released a second time. So a route left early cannot leave the protection switched on, even when the protect's reply is lost, provided `protectionTimeout` is not null: with `null`, the release waits for `protect()` without limit. The reveal and verify steps live in that one route with one hold on your protection, so the plugin is switched on once and is never released between the two steps. A protect that answers after the route has already been released is released once more; see the next section.

## Screen protection

The package cannot block screenshots by itself; that needs platform code, and your app most likely already has a plugin for it. Wrap it:

```dart
// with no_screenshot: screenshotOff() answers false when it did not take effect, for example in
// an iOS build running on a Mac. Throw then, so the screen reports it and the words stay hidden.
final screenProtection = ScreenProtection.callbacks(
  protect: () async {
    if (!await NoScreenshot.instance.screenshotOff()) {
      throw StateError('screenshot protection did not switch on');
    }
  },
  release: () => NoScreenshot.instance.screenshotOn(),
);

// with screen_protector: preventScreenshotOn works on Android and iOS. Its protectDataLeakageOn
// is Android only and does nothing on iOS, so the words would show unprotected there.
final screenProtection = ScreenProtection.callbacks(
  protect: () => ScreenProtector.preventScreenshotOn(),
  release: () => ScreenProtector.preventScreenshotOff(),
);
```

Check the plugin's documentation for each platform you ship. A `protect()` that completes without protecting anything shows the words unprotected, and the package cannot tell.

**Each screen protects on entry and releases on exit, on its own.** If your app pushes a second protected screen while the first is still animating out, the first screen's `release()` runs when it is disposed, after the second screen's `protect()`, and a plugin that treats the two as one switch ends up off. Two ways to avoid that: do not overlap two protected screens, or hold the plugin around your own route stack and pass `ScreenProtection.none()` to the screens; wait for your own `protect()` to complete before pushing them, since a screen given `none()` shows the words on its first frame. `showMnemonicBackupFlow` does the latter: its reveal and verify steps share one protected route.

**When a screen goes away before its `protect()` has answered.** Its `release()` waits for `protect()` to settle, but for at most `protectionTimeout` after the screen is gone (with `protectionTimeout: null` it waits without limit). If `protect()` answers after that release, it is released a second time, so the protection cannot stay switched on. Both releases happen after the screen has gone, so with a plugin that is a single on/off switch either one can switch protection off for a protected screen that is showing by then. The same holds for the flow: `showMnemonicBackupFlow` keeps its own reveal and verify steps from overlapping, but its route still releases when it goes away, after its exit animation and after `showMnemonicBackupFlow` has already returned. If your app shows another protected screen right after the flow, or pushes screens itself with a plugin that can answer slowly, hold the plugin around your own route stack and pass `ScreenProtection.none()` to the screens; wait for your own `protect()` to complete before pushing them, since a screen given `none()` shows the words on its first frame.

`ScreenProtection.none()` exists so that a demo can run without a plugin, and for screens inside a route that already holds the plugin, as the flow's steps are. It is a typed, deliberate opt-out that renders on the first frame; a release build should never pass it to a screen that is not otherwise protected.

**What the platforms can do.** Android can refuse screenshots and recordings outright (`FLAG_SECURE`). iOS cannot: plugins there detect a screenshot or a recording and cover the content, and the first frame of a recording may still be captured. Write your app's copy accordingly rather than promising more than iOS allows.

## Using the screens on their own

Each screen is a plain widget you can push yourself. If you do, gate the reveal the way the flow does, and do not let two of them overlap (see above).

```dart
MnemonicRevealScreen(
  words: words,
  screenProtection: screenProtection,
  onConfirmed: () => Navigator.of(context).pop(true),
  allowCopy: false,                              // default; the clipboard is readable by other apps
  clipboardClearAfter: const Duration(seconds: 30), // if copying is allowed
)

MnemonicVerifyScreen(
  words: words,
  screenProtection: screenProtection,
  challengeCount: 3,
  choiceCount: 4,
  onVerified: () => Navigator.of(context).pop(true),
  onWrongAnswer: (position) => analytics.backupRetry(position), // optional
)

MnemonicImportScreen(
  screenProtection: screenProtection,
  onImported: (words) => Navigator.of(context).pop(words),
)
```

The reveal screen keeps the words covered until the user taps Show the words. `obscureUntilShown: false` shows them as soon as the protection is active. The import screen:

- turns autocorrect and suggestions off, and asks the keyboard not to learn from the field (Android's incognito mode);
- hides the field while the app is not in the foreground;
- empties the clipboard after a paste, whether it came from the Paste button, which fills the field, or from Paste in the field's own menu or a keyboard shortcut, which go in at the cursor. Text that the keyboard app inserts by itself, such as a clipboard suggestion above the keys, arrives as typing, and the package cannot tell it apart. With `allowPaste: false`, neither the menu nor a shortcut Flutter handles pastes;
- leaves Cut, Copy, Share, Look Up and Search Web out of the field's menu, and does nothing on a copy or cut shortcut, since each sends the phrase somewhere it stays. These clipboard rules cover the menu and the shortcuts Flutter handles. Paths the platform handles itself pass them by, as in earlier versions: on the web, the browser's own menu and shortcuts; on Android, the cut, copy and paste keys of a keyboard's editing panel; on iOS, the three-finger copy and paste gestures, and on iPad the keyboard's shortcut bar. There a copy can reach the clipboard and a paste can leave the phrase on it, even with `allowPaste: false`. On iOS, Paste in the field's menu reads the clipboard as the Paste button does, so iOS asks the user to allow it unless they allowed this app in Settings;
- accepts the phrase as notes apps write it: any whitespace or commas between words, any letter case, a period after a word, and numbered lists such as `1. abandon` or `1) abandon`. A numbered list is read in the order of its numbers when they run from 1 to the word count once each, so two columns copied row by row come back in order; otherwise it is refused rather than guessed;
- reports three problems separately: a wrong word count (with the count), a word that is not in the list (with the word), and a checksum mismatch.

The screens scroll when they do not fit, as on a phone in landscape or with large text.

## Your own design system

The screens are Material. For any other look, draw the steps yourself with the builders. They keep every rule above and hand your builder a state to draw; they need no Material ancestor or theme.

```dart
// In place of showMnemonicBackupFlow, after the same authentication, on a route of your own.
MnemonicBackupFlowBuilder(
  words: words,
  screenProtection: screenProtection, // held once for both steps, as the flow does
  onVerified: () => Navigator.of(context).pop(true),
  waitingBuilder: (context, phase) => MyMessage(strings.placeholder(phase)!),
  revealBuilder: (context, state) => MyRevealPage(
    words: state.words,           // null until they may be painted
    onShow: state.onShow,         // non-null while covered: show strings.revealCovered and a button
    onContinue: state.onConfirmed, // null until the words are on screen
    placeholder: strings.placeholder(state.phase), // null when visible
  ),
  verifyBuilder: (context, state) => MyVerifyPage(
    progress: strings.verifyProgress(state.step, state.stepCount),
    challenge: state.challenge,   // null unless visible: its choices hold a real word
    onAnswer: state.onAnswer,
    wrong: state.wrong,
  ),
)
```

`MnemonicRevealBuilder`, `MnemonicVerifyBuilder` and `MnemonicImportBuilder` do the same for one step each, with the parameters of the matching screen and a `builder`.

- **The secret is only handed over when it may be painted.** `words`, `challenge` and the import `controller` are null unless the phase is `MnemonicSecretPhase.visible` (and, for the words, the user has asked to see them). The other phases are `preparing`, `protectionFailed` and `hidden`; `strings.placeholder(phase)` gives the text for each.
- **Callbacks check again when they are called.** One kept by a sheet built once does nothing after the words are covered again, the app has left the foreground, or the verify step has moved to the next challenge.
- **Copy and paste report back.** `onCopy`, `onPaste` and `onPasteAtCursor` complete with whether they worked, so you can show `strings.copiedFor` or `strings.copyFailed`, and `strings.pasteFailed`. The import error is a `MnemonicFormatException`; `strings.importError(error)` gives its text, and an edit clears it.
- **Your import field is yours to harden.** Set `autocorrect: false`, `enableSuggestions: false` and `enableIMEPersonalizedLearning: false`. Send every paste through the state, which empties the clipboard: a Paste button calls `onPaste`, which fills the field; the field's own `contextMenuBuilder` Paste and `Actions` that map `PasteTextIntent` call `onPasteAtCursor`, which goes in at the cursor. Map `CopySelectionTextIntent` to an action that does nothing, so a copy or cut shortcut does not put the phrase on the clipboard, as `MnemonicImportScreen` does.
- **Test your own pages** with a `MnemonicRevealState`, `MnemonicVerifyState` or `MnemonicImportState` built directly; in the app, take the one the builder hands over.

## Text and languages

Every string has an English default and can be replaced through `MnemonicBackupStrings`. Texts that carry a number or a word are functions:

```dart
final strings = MnemonicBackupStrings(
  revealTitle: 'Deine Wiederherstellungsphrase',
  verifyPrompt: (position) => 'Wähle Wort Nr. $position',
);
```

Word lists follow `bip39_mnemonic`: pass `language: Language.spanish` (or any other it supports) to `MnemonicWords.generate` and `MnemonicWords.parse`. The phrase remembers it as `words.language`, and every verify step draws its decoys from that list, so the right word is never the only one from the phrase's own list. The `language` of the verify steps and the flow applies only to a phrase class your app implements, which has no list of its own.

For a Japanese phrase, `words.sentence` joins the words with a plain space, which `MnemonicWords.parse` reads back. Hand the words to `bip39_mnemonic` as a list, `Mnemonic.fromWords(words: words.words, language: Language.japanese)`: its `Mnemonic.fromSentence` splits a Japanese sentence on the ideographic space (U+3000) only.

## Handling the phrase in code

`MnemonicWords` is the only type that carries a phrase. Its `toString()` is `MnemonicWords(12 words)`, so interpolating it into a log line, an assertion message or an error does not leak the words; the words are reachable only through `.words` and `.sentence`. `MnemonicFormatException` and `VerificationChallenge` behave the same way.

```dart
final words = MnemonicWords.parse(userInput);         // throws MnemonicFormatException
final same = MnemonicWords.fromList(['abandon', ...]); // same validation, no splitting
words.length;    // 12
words.sentence;  // the phrase, one space between words
```

`MnemonicWords.generate` draws entropy from `Random.secure()` through `bip39_mnemonic` and supports 12, 15, 18, 21 and 24 words.

## API

| Name | Purpose |
|---|---|
| `showMnemonicBackupFlow(context, words:, authenticate:, screenProtection:, strings?, challengeCount?, language?, allowCopy?, obscureUntilShown?, protectionTimeout?)` | Authenticate, then reveal and verify in one protected route. Returns `MnemonicBackupResult`. |
| `MnemonicRevealScreen` | Numbered words behind the screen protection, covered until the user asks to see them, hidden while not in the foreground, optional copy with timed clearing. |
| `MnemonicVerifyScreen` | Distinct-position multiple-choice check behind the screen protection; retry after a wrong answer. |
| `MnemonicImportScreen` | Typed or pasted phrase, validated, clipboard emptied after paste. |
| `MnemonicBackupFlowBuilder` | The reveal and verify steps behind one hold on the protection, drawn by your own builders. |
| `MnemonicRevealBuilder`, `MnemonicVerifyBuilder`, `MnemonicImportBuilder` | One step each with the screen's rules, drawn by your own builder from a `MnemonicRevealState`, `MnemonicVerifyState` or `MnemonicImportState`. |
| `MnemonicSecretPhase` | `preparing`, `protectionFailed`, `hidden` or `visible`: whether the secret may be painted, and if not, why. |
| `MnemonicWords` | Generate, parse, hold a phrase; redacted `toString`. |
| `MnemonicFormatException` | `problem` is `wordCount`, `unknownWord` or `checksum`; `wordCount` and `word` carry the detail. |
| `generateChallenges(words, wordList:, count?, choiceCount?, random?)` | The verification questions, for a custom verify UI. |
| `ScreenProtection` | `none()`, `callbacks(protect:, release:)`, or your own subclass. |
| `SensitiveClipboard` | Copy with timed clearing, the timer starting when the write has landed, that never removes text the user copied later and remembers a copied text until a look proves it gone. A clipboard without text means the copy is gone, except on Android with the app out of the foreground, where the clipboard is hidden: then it looks three times, five seconds apart, then wipes without looking, and only text it knows it placed. `clear()` and dispose remove the text at once, wiping without looking when the clipboard is hidden or unreadable, and a failed wipe is retried. Text the platform holds but will not show (iOS 16 and later ask the user before another app's text is read) is not ours and is left alone. Every platform call is bounded; a write that lands after its bound is removed at once, and `copy()` after `dispose()` throws. |
| `MnemonicBackupStrings` | All user-facing text. `strings.placeholder(phase)` and `strings.importError(error)` give the texts the builders need. |

## What it does not do

- Store or check a PIN, or call biometrics. `authenticate` is yours: the package only refuses to show anything until it says yes.
- Block screenshots on its own. It calls your `ScreenProtection` at the right moments; the platform work is the plugin's. The cover keeps the words out of the frame before the user asks, and out of the frame after the app returns. Once the user has asked to see them, a platform that cannot refuse a capture can still record that frame.
- Derive keys, encrypt, or store the phrase. It hands `MnemonicWords` back and keeps nothing.
- Lock the user out after wrong answers. `onWrongAnswer` lets the app apply its own policy.
- Read the words aloud differently for accessibility. Screen readers announce the words like any text, which is what a user who relies on one needs.

## Development

```sh
cd packages/mnemonic_backup_flow
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
flutter pub publish --dry-run
```

Tests cover the parser, the challenge generator, the clipboard, every screen and the whole flow, using a fake clipboard and a recording screen protection. The only fixed phrase in the repository is the BIP39 specification's all-zero test vector.

## License

MIT. See [LICENSE](LICENSE).

---

Maintained by [Global MPC (Mineral Project Coin)](https://globalmpc.tech). Official site: https://globalmpc.tech
