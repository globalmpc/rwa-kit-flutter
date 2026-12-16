import 'package:flutter/foundation.dart';

import 'bytes.dart';
import 'grant.dart';
import 'time.dart';

/// One call of a transaction or of an EIP-5792 `wallet_sendCalls` batch.
@immutable
final class EvmCall {
  const EvmCall({required this.to, this.input = '0x'});

  /// The address called; null for a transaction that creates a contract.
  final String? to;

  /// The call data, `0x` and hex digits: the `data` of `eth_sendTransaction` (which some requests
  /// name `input`) and of each call of `wallet_sendCalls`. `0x` or empty for none.
  final String input;
}

/// Reads one transaction's call and says what it lets someone do with the user's tokens.
///
/// Calls read: `approve`, `increaseAllowance`, `increaseApproval`, `setApprovalForAll`, ERC-777
/// `authorizeOperator` and Permit2's `approve` grant power; `decreaseAllowance`,
/// `revokeOperator` and `setApprovalForAll(operator, false)` take it away; an allowance increased
/// or decreased by zero stays as it is; `transfer` and `transferFrom` move tokens; no call data
/// sends the chain's coin. The call is read by its
/// selector, whatever the contract is, so an `approve` sent to any address is reported. An
/// approval of zero, by `approve` or Permit2's `approve`, is a grant too: it removes an ERC-20
/// allowance, but the same call covers token id 0 of an ERC-721 collection. Any other call is
/// [Unrecognised], as is a contract creation.
///
/// Call data that is not hex, is shorter than its arguments, or holds an argument no compiler
/// writes (an address with bits above its 20 bytes, a boolean other than 0 or 1) gives
/// [Malformed]: older token contracts read such data in ways newer ones refuse. Bytes after the
/// arguments are ignored, as contracts ignore them and attribution suffixes add them.
GrantCheck findGrantsInCall({required String? to, String input = '0x'}) =>
    _read(EvmCall(to: to, input: input));

/// Reads every call of a batch, such as EIP-5792 `wallet_sendCalls`, as [findGrantsInCall] does,
/// and puts the results together: [Malformed] if any call is, [GrantsFound] with every grant if
/// any call grants power, [Unrecognised] if any call could not be read, and [NoGrantInKnownShape]
/// only when every call was read and none grants power. [GrantsFound] and [Unrecognised] keep
/// what the other calls do: the calls not read in `unread`, and the shapes of the calls read in
/// `shapes`, so a transfer batched with an approval is still shown. An empty batch is [Malformed].
GrantCheck findGrantsInCalls(Iterable<EvmCall> calls) {
  final grants = <TokenGrant>[];
  final unread = <String>[];
  final shapes = <KnownShape>[];
  var index = 0;
  for (final call in calls) {
    switch (_read(call)) {
      case Malformed(:final problem):
        return Malformed('call $index: $problem');
      case GrantsFound(grants: final found, unread: final notRead):
        grants.addAll(found);
        unread.addAll(notRead);
      case NoGrantInKnownShape(shapes: final known):
        shapes.addAll(known);
      case Unrecognised(unread: final notRead):
        unread.addAll(notRead);
    }
    index++;
  }
  if (index == 0) return const Malformed('a batch without calls');
  if (grants.isNotEmpty) {
    return GrantsFound(grants, unread: unread, shapes: shapes);
  }
  if (unread.isNotEmpty) return Unrecognised(unread, shapes: shapes);
  return NoGrantInKnownShape(shapes);
}

/// Reads an EIP-7702 authorization, the `(chainId, address, nonce)` an account signs to run
/// [address]'s code as its own.
///
/// An authorization to any address but zero is [GrantsFound] with one [GrantKind.delegation]:
/// the delegate's code can move everything the account holds, on [chainId], or on every chain
/// for a chain id of zero. One to the zero address clears the delegation and is
/// [NoGrantInKnownShape], with its [NoGrantInKnownShape.chainId]. Both carry [GrantCheck.digest],
/// `keccak256(0x05 || rlp([chainId, address, nonce]))`, the hash the authorization is signed over.
/// A [chainId] outside 0 to 2^53 - 1, a [nonce] outside 0 to 2^64 - 2 (EIP-7702 skips an
/// authorization with a nonce of 2^64 - 1, so it would do nothing), or an [address] that is not
/// one gives [Malformed]. A chain id of 2^53 or more is refused as typed data refuses it: a web app
/// holds an int as a JavaScript number, which would already have rounded it to another chain id.
GrantCheck findGrantsInAuthorization({
  required int chainId,
  required String address,
  required BigInt nonce,
}) {
  if (chainId < 0) return const Malformed('a negative chain id');
  if (chainId > _maxSafeInteger) {
    return const Malformed(
      'a chain id of 2^53 or more, which JavaScript wallets cannot read',
    );
  }
  if (nonce.isNegative || nonce >= maxUnsigned(64)) {
    return const Malformed('a nonce outside 0 to 2^64 - 2');
  }
  if (!isAddressText(address)) return const Malformed('not an address');
  final delegate = address.toLowerCase();
  final digest = toHex(
    keccak256([
      0x05,
      ..._rlpList([
        _rlpInteger(BigInt.from(chainId)),
        _rlpString(hexBytes(delegate)!),
        _rlpInteger(nonce),
      ]),
    ]),
  );
  if (unsignedOf(hexBytes(delegate)!) == BigInt.zero) {
    return NoGrantInKnownShape(
      const [KnownShape.clearDelegation],
      digest: digest,
      chainId: chainId,
    );
  }
  return GrantsFound([
    TokenGrant(
      kind: GrantKind.delegation,
      grantee: delegate,
      unlimited: true,
      term: GrantTerm.untilRevoked,
      chainId: chainId,
    ),
  ], digest: digest);
}

GrantCheck _read(EvmCall call) {
  final to = call.to;
  if (to != null && !isAddressText(to)) {
    return const Malformed('to is not an address');
  }
  final data = call.input.isEmpty ? Uint8List(0) : hexBytes(call.input);
  if (data == null) return const Malformed('the call data is not hex');
  if (to == null) return Unrecognised(const ['contract creation']);
  if (data.isEmpty) return NoGrantInKnownShape(const [KnownShape.coinTransfer]);
  if (data.length < 4) return Unrecognised([toHex(data)]);
  final selector = toHex(data.sublist(0, 4));
  final args = _Call(data, selector);
  final contract = to.toLowerCase();
  try {
    switch (selector) {
      case _approve:
        // Zero is not a revoke here: on an ERC-721 contract it approves token id 0.
        return _grant(
          GrantKind.approve,
          contract,
          args.address(0),
          args.uint(1),
        );
      case _increaseAllowance || _increaseApproval:
        final spender = args.address(0);
        final added = args.uint(1);
        // By zero, nothing is added: the allowance stays as it is.
        if (added == BigInt.zero) return _shape(KnownShape.unchanged);
        return _grant(GrantKind.increaseAllowance, contract, spender, added);
      case _setApprovalForAll:
        final operator = args.address(0);
        if (!args.flag(1)) return _shape(KnownShape.revoke);
        return _grant(GrantKind.approvalForAll, contract, operator, null);
      case _authorizeOperator:
        return _grant(GrantKind.operator, contract, args.address(0), null);
      case _permit2Approve:
        // Zero is not a revoke: Permit2 moves any token with transferFrom, so on an ERC-721
        // collection approved to Permit2 it covers token id 0.
        final amount = args.uint(2, bits: 160);
        final expiration = args.uint(3, bits: 48);
        return GrantsFound([
          TokenGrant(
            kind: GrantKind.permit2Approve,
            grantee: args.address(1),
            token: args.address(0),
            amount: amount,
            unlimited: amount >= BigInt.one << 159,
            term: expiration == BigInt.zero
                ? GrantTerm.oneBlock
                : GrantTerm.untilExpiry,
            expires: expiration == BigInt.zero ? null : timeOf(expiration),
            via: contract,
          ),
        ]);
      case _decreaseAllowance:
        args.address(0);
        // By zero, nothing is removed or lowered.
        return _shape(
          args.uint(1) == BigInt.zero
              ? KnownShape.unchanged
              : KnownShape.revoke,
        );
      case _revokeOperator:
        args.address(0);
        return _shape(KnownShape.revoke);
      case _transfer:
        args.address(0);
        args.uint(1);
        return _shape(KnownShape.tokenTransfer);
      case _transferFrom:
        args.address(0);
        args.address(1);
        args.uint(2);
        return _shape(KnownShape.tokenTransfer);
    }
  } on _BadCall catch (problem) {
    return Malformed('$selector: ${problem.message}');
  }
  return Unrecognised([selector]);
}

GrantCheck _shape(KnownShape shape) => NoGrantInKnownShape([shape]);

GrantCheck _grant(
  GrantKind kind,
  String token,
  String grantee,
  BigInt? amount,
) => GrantsFound([
  TokenGrant(
    kind: kind,
    grantee: grantee,
    token: token,
    amount: amount,
    unlimited: amount == null || amount >= BigInt.one << 255,
    term: GrantTerm.untilRevoked,
  ),
]);

/// 2^53 - 1, the largest integer a JavaScript number holds exactly.
const int _maxSafeInteger = 9007199254740991;

const _approve = '0x095ea7b3';
const _increaseAllowance = '0x39509351';
const _increaseApproval = '0xd73dd623';
const _decreaseAllowance = '0xa457c2d7';
const _setApprovalForAll = '0xa22cb465';
const _permit2Approve = '0x87517c45';
const _authorizeOperator = '0x959b8c3f';
const _revokeOperator = '0xfad8b32a';
const _transfer = '0xa9059cbb';
const _transferFrom = '0x23b872dd';

final class _BadCall implements Exception {
  const _BadCall(this.message);
  final String message;
}

/// The static arguments of a call, read word by word.
final class _Call {
  const _Call(this.data, this.selector);

  final Uint8List data;
  final String selector;

  Uint8List _word(int index) {
    final start = 4 + index * 32;
    if (data.length < start + 32) {
      throw _BadCall('shorter than argument ${index + 1}');
    }
    return data.sublist(start, start + 32);
  }

  String address(int index) {
    final value = unsignedOf(_word(index));
    if (value > maxUnsigned(160)) {
      throw _BadCall('argument ${index + 1} has bits above an address');
    }
    return toHex(bigEndian(value, 20));
  }

  BigInt uint(int index, {int bits = 256}) {
    final value = unsignedOf(_word(index));
    if (value > maxUnsigned(bits)) {
      throw _BadCall('argument ${index + 1} does not fit in uint$bits');
    }
    return value;
  }

  bool flag(int index) {
    final value = unsignedOf(_word(index));
    if (value > BigInt.one) {
      throw _BadCall('argument ${index + 1} is not 0 or 1');
    }
    return value == BigInt.one;
  }
}

/// RLP of a byte string.
List<int> _rlpString(List<int> bytes) {
  if (bytes.length == 1 && bytes[0] < 0x80) return bytes;
  return [..._rlpLength(bytes.length, 0x80), ...bytes];
}

/// RLP of an unsigned integer: its big-endian bytes without leading zeros, empty for zero.
List<int> _rlpInteger(BigInt value) {
  final length = (value.bitLength + 7) ~/ 8;
  return _rlpString(bigEndian(value, length));
}

List<int> _rlpList(List<List<int>> items) {
  final body = [for (final item in items) ...item];
  return [..._rlpLength(body.length, 0xc0), ...body];
}

List<int> _rlpLength(int length, int offset) {
  if (length < 56) return [offset + length];
  final bytes = bigEndian(BigInt.from(length), (length.bitLength + 7) ~/ 8);
  return [offset + 55 + bytes.length, ...bytes];
}
