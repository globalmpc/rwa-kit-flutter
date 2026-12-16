import 'dart:typed_data';

import 'package:pointycastle/digests/keccak.dart';

/// Keccak-256, as Ethereum uses it (not the final SHA-3).
Uint8List keccak256(List<int> input) =>
    KeccakDigest(256).process(Uint8List.fromList(input));

final RegExp _address = RegExp(r'^0x[0-9a-fA-F]{40}$');

/// The bytes of [text], `0x` followed by an even number of hex digits, or null for anything else.
///
/// A loop, not a regular expression: a repeated group overflows the stack on megabytes of input.
Uint8List? hexBytes(String text) {
  if (!text.startsWith('0x') || text.length.isOdd) return null;
  final bytes = Uint8List((text.length - 2) ~/ 2);
  for (var index = 0; index < bytes.length; index++) {
    final high = hexDigitValue(text.codeUnitAt(2 + index * 2));
    final low = hexDigitValue(text.codeUnitAt(3 + index * 2));
    if (high < 0 || low < 0) return null;
    bytes[index] = high << 4 | low;
  }
  return bytes;
}

/// The value of one hex digit's code unit, or -1.
int hexDigitValue(int unit) {
  if (unit >= 0x30 && unit <= 0x39) return unit - 0x30; // 0-9
  if (unit >= 0x61 && unit <= 0x66) return unit - 0x57; // a-f
  if (unit >= 0x41 && unit <= 0x46) return unit - 0x37; // A-F
  return -1;
}

/// [bytes] as `0x` and lower-case hex.
String toHex(List<int> bytes) {
  final buffer = StringBuffer('0x');
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Whether [text] is `0x` and 40 hex digits, in any case.
bool isAddressText(String text) => _address.hasMatch(text);

/// [bytes] read as an unsigned big-endian number.
BigInt unsignedOf(List<int> bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}

/// [value] as [length] big-endian bytes. [value] must fit.
Uint8List bigEndian(BigInt value, int length) {
  final bytes = Uint8List(length);
  var rest = value;
  for (var index = length - 1; index >= 0; index--) {
    bytes[index] = (rest & _byteMask).toInt();
    rest = rest >> 8;
  }
  return bytes;
}

final BigInt _byteMask = BigInt.from(0xff);

/// One 32-byte ABI word for [value]: big-endian, and two's complement for a negative value, which
/// must fit in 256 bits.
Uint8List word(BigInt value) =>
    bigEndian(value.isNegative ? (BigInt.one << 256) + value : value, 32);

/// The largest value of an unsigned integer of [bits] bits.
BigInt maxUnsigned(int bits) => (BigInt.one << bits) - BigInt.one;
