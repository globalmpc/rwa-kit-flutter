import 'bytes.dart';
import 'grant.dart';

/// What sits at a grantee's address, from its code on chain.
enum GranteeCode {
  /// No code: an ordinary account, so whoever holds its key can use the grant directly. Protocols
  /// that ask for allowances use contracts, so an allowance to an ordinary account deserves a
  /// second look. A payment ([GrantKind.transferAuthorization]) to one is normal.
  account,

  /// A contract.
  contract,

  /// An account that runs another address's code through EIP-7702 (code `0xef0100` and an address).
  delegatedAccount,
}

/// Looks up what sits at [address] with [getCode], the app's `eth_getCode` at the latest block,
/// which completes with the code as `0x` and hex digits (`0x` for none).
///
/// The package makes no network call itself: [getCode] is the app's. Errors from it are passed
/// on; code that is not hex throws [FormatException].
Future<GranteeCode> granteeCode(
  String address,
  Future<String> Function(String address) getCode,
) async {
  final code = hexBytes(await getCode(address));
  if (code == null) throw const FormatException('the code is not hex');
  if (code.isEmpty) return GranteeCode.account;
  if (code.length == 23 &&
      code[0] == 0xef &&
      code[1] == 0x01 &&
      code[2] == 0x00) {
    return GranteeCode.delegatedAccount;
  }
  return GranteeCode.contract;
}

/// Looks up, with [granteeCode], what sits at the grantees `GrantNotice` shows for [check], for its
/// `granteeCodes`: each address once, all at the same time. Only the grants the card shows are
/// looked up, at most [maxGrantsShown] (pass the card's own), so a request that names thousands of
/// grants, or one grantee thousands of times, costs at most that many calls to [getCode]. Grants
/// whose code the card does not show, a delegation valid on every network or a signature that names
/// no network, are not looked up. Nothing is looked up for any other result than [GrantsFound].
/// Errors from [getCode] are passed on.
Future<Map<String, GranteeCode>> granteeCodesFor(
  GrantCheck check,
  Future<String> Function(String address) getCode, {
  int maxGrantsShown = defaultMaxGrantsShown,
}) async {
  if (check is! GrantsFound) return const {};
  final grantees = <String>{
    for (final grant in largestFirst(check.grants).take(maxGrantsShown))
      if (showsGranteeCode(grant)) grant.grantee,
  };
  final codes = await Future.wait([
    for (final grantee in grantees) granteeCode(grantee, getCode),
  ]);
  return Map.unmodifiable(Map.fromIterables(grantees, codes));
}
