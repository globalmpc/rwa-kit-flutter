import 'bytes.dart';
import 'eip712.dart';
import 'grant.dart';
import 'time.dart';

/// Reads an `eth_signTypedData_v4` request and says what it lets someone do with the user's tokens.
///
/// [typedData] is the request's JSON text, as the dApp sent it, or the same already decoded into
/// maps and lists. JSON text is read more strictly than `jsonDecode` does, so that the request
/// this package reads is the one every wallet signs: a key given twice, a lone UTF-16 surrogate,
/// a number large enough for JavaScript to round, a value that does not fit its type, a field
/// that is missing, types without `EIP712Domain` (wallets fill it in different ways), a domain
/// `chainId` that is not an unsigned integer from 1 to 2^53 - 1, a domain `verifyingContract`
/// that is not an address, an EIP-3009 `validAfter` after the year 9999 (the card could not show
/// when it starts), an EIP-3009 window no time falls in, a bare `uint` or `int` (EIP-712 has no
/// such aliases), or a request too large to hash quickly gives [Malformed].
///
/// The shapes read are EIP-2612 `Permit`, DAI's `Permit`, Permit2's `PermitSingle`,
/// `PermitBatch`, `PermitTransferFrom`, `PermitBatchTransferFrom` and their witness forms, and
/// EIP-3009's `TransferWithAuthorization`, `ReceiveWithAuthorization` and
/// `CancelAuthorization`. A shape is matched on its whole type definition, not its name, so a
/// struct called `Permit` with other fields is [Unrecognised]. Any other primary type is
/// [Unrecognised] too: a signature can grant power in shapes no list covers. So is a Permit2
/// batch with no tokens, which changes nothing a wallet would ask for. In a Permit2 witness
/// transfer the witness is not read: its type is in [GrantsFound.unread].
///
/// Every result but [Malformed] carries [GrantCheck.digest], the EIP-712 hash of what was read.
GrantCheck findGrantsInTypedData(Object typedData) {
  final TypedData data;
  final _Domain domain;
  try {
    data = TypedData.read(typedData);
    domain = _Domain.of(data);
  } on TypedDataException catch (error) {
    return Malformed(error.problem);
  }
  final digest = toHex(data.digest);
  final message = data.message;
  final primary = data.definitionOf(data.primaryType);
  final type = data.encodeType(data.primaryType);

  if (type == _permit) {
    final value = _uint(message, 'value');
    if (value == BigInt.zero) {
      return NoGrantInKnownShape(
        const [KnownShape.revoke],
        digest: digest,
        chainId: domain.chainId,
      );
    }
    return GrantsFound([
      TokenGrant(
        kind: GrantKind.permit,
        grantee: _address(message, 'spender'),
        owner: _address(message, 'owner'),
        token: domain.contract,
        amount: value,
        unlimited: _unlimited(value, 256),
        term: GrantTerm.untilRevoked,
        usableUntil: timeOf(_uint(message, 'deadline')),
        chainId: domain.chainId,
      ),
    ], digest: digest);
  }
  if (type == _daiPermit) {
    if (message['allowed'] != true) {
      return NoGrantInKnownShape(
        const [KnownShape.revoke],
        digest: digest,
        chainId: domain.chainId,
      );
    }
    final expiry = _uint(message, 'expiry');
    return GrantsFound([
      TokenGrant(
        kind: GrantKind.daiPermit,
        grantee: _address(message, 'spender'),
        owner: _address(message, 'holder'),
        token: domain.contract,
        amount: maxUnsigned(256),
        unlimited: true,
        term: GrantTerm.untilRevoked,
        // DAI reads an expiry of zero as no expiry.
        usableUntil: expiry == BigInt.zero ? null : timeOf(expiry),
        chainId: domain.chainId,
      ),
    ], digest: digest);
  }
  if (type == _permitSingle || type == _permitBatch) {
    final details = type == _permitSingle
        ? [message['details']! as Map<String, Object?>]
        : [
            for (final item in message['details']! as List<Object?>)
              item! as Map<String, Object?>,
          ];
    if (details.isEmpty) {
      return Unrecognised(
        [data.primaryType],
        digest: digest,
        chainId: domain.chainId,
      );
    }
    // An amount of zero is a grant too: Permit2 moves any token with transferFrom, so on an
    // ERC-721 collection approved to Permit2 it covers token id 0.
    final grants = <TokenGrant>[];
    for (final detail in details) {
      final amount = _uint(detail, 'amount');
      final expiration = _uint(detail, 'expiration');
      grants.add(
        TokenGrant(
          kind: GrantKind.permit2Allowance,
          grantee: _address(message, 'spender'),
          token: _address(detail, 'token'),
          amount: amount,
          unlimited: _unlimited(amount, 160),
          // Permit2 reads an expiration of zero as the block the permit is used in.
          term: expiration == BigInt.zero
              ? GrantTerm.oneBlock
              : GrantTerm.untilExpiry,
          expires: expiration == BigInt.zero ? null : timeOf(expiration),
          usableUntil: timeOf(_uint(message, 'sigDeadline')),
          chainId: domain.chainId,
          via: domain.contract,
        ),
      );
    }
    return GrantsFound(grants, digest: digest);
  }
  final witness = _isWitnessTransfer(data, primary);
  if (type == _permitTransfer || type == _permitBatchTransfer || witness) {
    final permitted = message['permitted'];
    final items = permitted is List<Object?>
        ? [for (final item in permitted) item! as Map<String, Object?>]
        : [permitted! as Map<String, Object?>];
    // The witness is an instruction to the spender this package does not read.
    final unread = [if (witness) data.types[data.primaryType]!.last.type];
    if (items.isEmpty) {
      return Unrecognised(
        [data.primaryType, ...unread],
        digest: digest,
        chainId: domain.chainId,
      );
    }
    return GrantsFound(
      [
        for (final item in items)
          TokenGrant(
            kind: GrantKind.permit2Transfer,
            grantee: _address(message, 'spender'),
            token: _address(item, 'token'),
            amount: _uint(item, 'amount'),
            unlimited: _unlimited(_uint(item, 'amount'), 256),
            term: GrantTerm.singleUse,
            usableUntil: timeOf(_uint(message, 'deadline')),
            chainId: domain.chainId,
            via: domain.contract,
          ),
      ],
      unread: unread,
      digest: digest,
    );
  }
  if (type == _transferWithAuthorization || type == _receiveWithAuthorization) {
    final after = _uint(message, 'validAfter');
    final start = after == BigInt.zero ? null : timeOf(after);
    if (after != BigInt.zero && start == null) {
      // A missing start reads as no restriction, the opposite of a start after the year 9999.
      return const Malformed(
        'validAfter is after the year 9999, so the card could not show when it starts',
      );
    }
    final before = _uint(message, 'validBefore');
    // EIP-3009 takes the authorization only when validAfter < now < validBefore, in whole seconds.
    if (before - after < BigInt.two) {
      return const Malformed(
        'no time is both after validAfter and before validBefore, so the authorization can never be used',
      );
    }
    final value = _uint(message, 'value');
    return GrantsFound([
      TokenGrant(
        kind: GrantKind.transferAuthorization,
        grantee: _address(message, 'to'),
        owner: _address(message, 'from'),
        token: domain.contract,
        amount: value,
        unlimited: _unlimited(value, 256),
        term: GrantTerm.singleUse,
        usableFrom: start,
        usableUntil: timeOf(before),
        chainId: domain.chainId,
      ),
    ], digest: digest);
  }
  if (type == _cancelAuthorization) {
    return NoGrantInKnownShape(
      const [KnownShape.cancelAuthorization],
      digest: digest,
      chainId: domain.chainId,
    );
  }
  return Unrecognised(
    [data.primaryType],
    digest: digest,
    chainId: domain.chainId,
  );
}

const _permit =
    'Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)';
const _daiPermit =
    'Permit(address holder,address spender,uint256 nonce,uint256 expiry,bool allowed)';
const _permitDetails =
    'PermitDetails(address token,uint160 amount,uint48 expiration,uint48 nonce)';
const _permitSingle =
    'PermitSingle(PermitDetails details,address spender,uint256 sigDeadline)$_permitDetails';
const _permitBatch =
    'PermitBatch(PermitDetails[] details,address spender,uint256 sigDeadline)$_permitDetails';
const _tokenPermissions = 'TokenPermissions(address token,uint256 amount)';
const _permitTransfer =
    'PermitTransferFrom(TokenPermissions permitted,address spender,uint256 nonce,'
    'uint256 deadline)$_tokenPermissions';
const _permitBatchTransfer =
    'PermitBatchTransferFrom(TokenPermissions[] permitted,address spender,uint256 nonce,'
    'uint256 deadline)$_tokenPermissions';
const _authorizationFields =
    '(address from,address to,uint256 value,uint256 validAfter,uint256 validBefore,'
    'bytes32 nonce)';
const _transferWithAuthorization =
    'TransferWithAuthorization$_authorizationFields';
const _receiveWithAuthorization =
    'ReceiveWithAuthorization$_authorizationFields';
const _cancelAuthorization =
    'CancelAuthorization(address authorizer,bytes32 nonce)';

/// Permit2's witness forms: the stub Permit2 hashes, one witness field, and TokenPermissions as
/// Permit2 defines it. The witness may be of any type, a struct or not: Permit2 takes it as a
/// 32-byte value and its type as text from the spender, and checks neither, so the tokens can be
/// moved whatever the witness is. Its type is listed as unread.
bool _isWitnessTransfer(TypedData data, String primary) {
  for (final stub in const [
    'PermitWitnessTransferFrom(TokenPermissions permitted,address spender,uint256 nonce,'
        'uint256 deadline,',
    'PermitBatchWitnessTransferFrom(TokenPermissions[] permitted,address spender,'
        'uint256 nonce,uint256 deadline,',
  ]) {
    if (primary.startsWith(stub) &&
        data.types[data.primaryType]!.length == 5 &&
        data.types.containsKey('TokenPermissions') &&
        data.definitionOf('TokenPermissions') == _tokenPermissions) {
      return true;
    }
  }
  return false;
}

final class _Domain {
  const _Domain(this.contract, this.chainId);

  /// Throws [TypedDataException] for a `chainId` the card could not show truthfully.
  factory _Domain.of(TypedData data) {
    final fields = {
      for (final field in data.types['EIP712Domain']!) field.name: field.type,
    };
    final contractType = fields['verifyingContract'];
    if (contractType != null && contractType != 'address') {
      throw TypedDataException('domain.verifyingContract is a $contractType');
    }
    final contract = contractType == null
        ? null
        : _address(data.domain, 'verifyingContract');
    final chainType = fields['chainId'];
    if (chainType == null) return _Domain(contract, null);
    if (!isUnsignedIntegerType(chainType)) {
      throw TypedDataException('domain.chainId is a $chainType');
    }
    final chain = integerOf(data.domain['chainId'], 'domain.chainId');
    if (chain == BigInt.zero) {
      // Zero means every network only in EIP-7702; a domain with it matches no network.
      throw const TypedDataException(
        'domain.chainId is 0, which no network uses',
      );
    }
    if (chain >= BigInt.two.pow(53)) {
      throw const TypedDataException(
        'domain.chainId is 2^53 or more, which JavaScript wallets cannot read',
      );
    }
    return _Domain(contract, chain.toInt());
  }

  final String? contract;
  final int? chainId;
}

/// A field the digest has already accepted as an address.
String _address(Map<String, Object?> map, String key) =>
    (map[key]! as String).toLowerCase();

/// A field the digest has already accepted as an unsigned integer.
BigInt _uint(Map<String, Object?> map, String key) => integerOf(map[key], key);

bool _unlimited(BigInt amount, int bits) => amount >= BigInt.one << (bits - 1);
