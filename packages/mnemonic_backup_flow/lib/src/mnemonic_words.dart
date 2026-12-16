import 'package:bip39_mnemonic/bip39_mnemonic.dart';
import 'package:flutter/foundation.dart';

/// Why a typed or pasted phrase was rejected.
enum MnemonicFormatProblem {
  /// Not 12, 15, 18, 21 or 24 words.
  wordCount,

  /// A word is not in the language's word list.
  unknownWord,

  /// Every word exists, but the checksum in the last word does not match.
  checksum,
}

/// Thrown by [MnemonicWords.parse] and [MnemonicWords.fromList].
///
/// `toString` never includes the phrase or any of its words, so the exception can be logged.
/// The offending word of an [MnemonicFormatProblem.unknownWord] is on [word], for the UI.
@immutable
class MnemonicFormatException implements Exception {
  /// The phrase has [count] words, not 12, 15, 18, 21 or 24.
  const MnemonicFormatException.wordCount(int count)
    : problem = MnemonicFormatProblem.wordCount,
      wordCount = count,
      word = null;

  /// The word [unknown] is not in the word list.
  const MnemonicFormatException.unknownWord(String unknown)
    : problem = MnemonicFormatProblem.unknownWord,
      wordCount = null,
      word = unknown;

  /// Every word is in the list, but the checksum does not match: a word is wrong or out of order.
  const MnemonicFormatException.checksum()
    : problem = MnemonicFormatProblem.checksum,
      wordCount = null,
      word = null;

  /// What is wrong with the phrase.
  final MnemonicFormatProblem problem;

  /// The number of words entered, for [MnemonicFormatProblem.wordCount].
  final int? wordCount;

  /// The first word not in the word list, for [MnemonicFormatProblem.unknownWord].
  final String? word;

  @override
  String toString() =>
      'MnemonicFormatException(${problem.name}${wordCount == null ? '' : ', $wordCount words'})';
}

/// A recovery phrase held in memory.
///
/// The words are only reachable through [words] and [sentence]. `toString` reports the word
/// count and nothing else, so the phrase cannot reach a log through string interpolation, an
/// assertion message or a debugging aid.
@immutable
class MnemonicWords {
  MnemonicWords._(List<String> words, this._language)
    : words = List.unmodifiable(words);

  /// A new phrase from [Random.secure] entropy. [wordCount] is 12, 15, 18, 21 or 24.
  factory MnemonicWords.generate({
    int wordCount = 12,
    Language language = Language.english,
  }) {
    final MnemonicLength length;
    try {
      length = MnemonicLength.fromWords(wordCount);
    } on MnemonicException {
      throw ArgumentError.value(
        wordCount,
        'wordCount',
        'must be 12, 15, 18, 21 or 24',
      );
    }
    return MnemonicWords._(
      Mnemonic.generate(language, length: length).words,
      language,
    );
  }

  /// Validates words the user typed or pasted.
  ///
  /// Whitespace of any kind and commas separate the words, surrounding whitespace is ignored, and
  /// a period, semicolon or colon at the end of a word is dropped: no BIP-39 word list holds any
  /// of these characters, and notes apps add them. A phrase written as a numbered list, such as
  /// `1. abandon 2. ability` or `1) abandon`, is read in the order of its numbers when every word
  /// has one and they run from 1 to the word count, once each, so a list copied row by row from
  /// two columns comes back in order. Numbers that do not fit that shape are kept as words, so the
  /// phrase is refused rather than read in an order nobody wrote: for its word count, or for the
  /// first number as a word that is not in the list. The words are then validated by [fromList],
  /// which lower-cases them. Throws [MnemonicFormatException] for a wrong word count, a word that
  /// is not in the word list, or a checksum mismatch.
  factory MnemonicWords.parse(
    String text, {
    Language language = Language.english,
  }) {
    final tokens = [
      for (final token in text.split(_separators))
        for (final part in _splitNumber(token))
          if (part.replaceFirst(_trailingPunctuation, '') case final word
              when word.isNotEmpty)
            word,
    ];
    return MnemonicWords.fromList(
      _inNumberedOrder(tokens) ?? tokens,
      language: language,
    );
  }

  /// Validates a list of words, without splitting.
  ///
  /// Blank entries are ignored and each word is trimmed and lower-cased before lookup, as
  /// [parse] does with text, so a phrase scanned or received with capitals is accepted; the held
  /// [words] are the normalised ones. Throws [MnemonicFormatException] for a wrong word count, a
  /// word that is not in the word list (reported as given, without surrounding whitespace), or a
  /// checksum mismatch. The held [words] are spelled as in the word list, so an accented word
  /// typed in another Unicode form is held in the list's form; it looks the same.
  factory MnemonicWords.fromList(
    List<String> words, {
    Language language = Language.english,
  }) {
    final given = [
      for (final word in words)
        if (word.trim().isNotEmpty) word.trim(),
    ];
    if (!MnemonicLength.availableWords.contains(given.length)) {
      throw MnemonicFormatException.wordCount(given.length);
    }
    final normalised = [for (final word in given) word.toLowerCase()];
    for (var index = 0; index < given.length; index++) {
      if (!language.isValid(normalised[index])) {
        throw MnemonicFormatException.unknownWord(given[index]);
      }
    }
    final Mnemonic mnemonic;
    try {
      mnemonic = Mnemonic.fromWords(words: normalised, language: language);
    } on MnemonicException {
      throw const MnemonicFormatException.checksum();
    }
    // The word list's own spelling, as a generated phrase has it. An accented word typed in
    // another Unicode form looks the same but compares differently, and the verify step's decoys,
    // drawn from that list, must not repeat a word of the phrase in another form.
    return MnemonicWords._(mnemonic.words, language);
  }

  /// The words in order. Unmodifiable.
  final List<String> words;

  /// Read through [MnemonicWordsLanguage.language]. Private, so a class that implements
  /// [MnemonicWords] keeps compiling; a field, not kept beside the phrase, so a phrase made in
  /// another isolate and sent back keeps it.
  final Language _language;

  /// How many words the phrase has: 12, 15, 18, 21 or 24.
  int get length => words.length;

  /// The phrase as one line, words separated by a single space.
  String get sentence => words.join(' ');

  @override
  bool operator ==(Object other) =>
      other is MnemonicWords && listEquals(other.words, words);

  @override
  int get hashCode => Object.hashAll(words);

  @override
  String toString() => 'MnemonicWords(${words.length} words)';
}

/// The language a phrase was made in. An extension rather than a member of [MnemonicWords], so a
/// class that implements it keeps compiling.
extension MnemonicWordsLanguage on MnemonicWords {
  /// The word list the phrase was generated in or checked against. The verify step draws its
  /// decoys from it, so the right word is not the only one from the phrase's own list. English for
  /// a class that implements [MnemonicWords], which has no language of its own: pass `language`
  /// where a step asks for it.
  Language get language => ownLanguage(this) ?? Language.english;
}

/// The word list a phrase made by this package was made in, or null for a class that implements
/// [MnemonicWords] and so has no list of its own. Not exported.
Language? ownLanguage(MnemonicWords words) =>
    // Only this package makes MnemonicWords (its constructor is private), so a runtime type of
    // exactly MnemonicWords is one of ours; anything else implements it and has no _language.
    words.runtimeType == MnemonicWords ? words._language : null;

/// What separates the words of typed or pasted text.
final RegExp _separators = RegExp(r'[\s,]+');

/// Punctuation a notes app or a person puts after a word or a number.
final RegExp _trailingPunctuation = RegExp(r'[.;:]+$');

/// A list number as its own token, once trailing punctuation is gone: `1`, or `1)`.
final RegExp _number = RegExp(r'^(\d{1,2})\)?$');

/// A list number written against its word, as in `1.abandon` or `1)abandon`.
final RegExp _numberedWord = RegExp(r'^(\d{1,2}[.):])(.+)$');

/// [token] with a number written against its word split off, or [token] alone.
List<String> _splitNumber(String token) {
  final match = _numberedWord.firstMatch(token);
  return match == null ? [token] : [match.group(1)!, match.group(2)!];
}

/// [tokens] as pairs of a number and a word, put in the order of the numbers, or null unless they
/// are exactly that: every word preceded by its number, the numbers 1 to the word count, once
/// each.
List<String>? _inNumberedOrder(List<String> tokens) {
  if (tokens.isEmpty || tokens.length.isOdd) return null;
  final ordered = List<String?>.filled(tokens.length ~/ 2, null);
  for (var index = 0; index < tokens.length; index += 2) {
    final number = _number.firstMatch(tokens[index]);
    final word = tokens[index + 1];
    if (number == null || _number.hasMatch(word)) return null;
    final position = int.parse(number.group(1)!);
    if (position < 1 ||
        position > ordered.length ||
        ordered[position - 1] != null) {
      return null;
    }
    ordered[position - 1] = word;
  }
  return [for (final word in ordered) word!];
}

/// Whether [a] and [b] are different phrases: other words, or the same words from another list.
/// A new phrase starts a step over; nothing else does. The words are compared themselves, not
/// through `==`, so a phrase class of the app's own made afresh on every build is not new. Not
/// exported.
bool isNewPhrase(MnemonicWords a, MnemonicWords b) =>
    !listEquals(a.words, b.words) || a.language != b.language;
