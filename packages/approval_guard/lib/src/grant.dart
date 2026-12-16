import 'package:flutter/foundation.dart';

/// The shape of a request that lets someone move the user's tokens.
enum GrantKind {
  /// An EIP-2612 `permit` signature. Submitted by anyone, it sets an allowance for the grantee on
  /// the token, without a transaction from the user.
  permit,

  /// DAI's `permit` signature (`holder`, `spender`, `nonce`, `expiry`, `allowed`). It sets an
  /// unlimited allowance.
  daiPermit,

  /// A Permit2 allowance signature (`PermitSingle` or `PermitBatch`). It sets an allowance on the
  /// Permit2 contract, which lasts until its expiration.
  permit2Allowance,

  /// A Permit2 signature transfer (`PermitTransferFrom`, batch or with a witness). The grantee
  /// can move up to the amount once, to any address, until the signature's deadline.
  permit2Transfer,

  /// An EIP-3009 authorization (`TransferWithAuthorization` or `ReceiveWithAuthorization`), as
  /// USDC and payment protocols use. It moves the amount to the grantee once submitted.
  transferAuthorization,

  /// An `approve(spender, amount)` call. On an ERC-721 contract the number is a token id, so an
  /// amount of zero is reported as a grant: it may approve token id 0.
  approve,

  /// An `increaseAllowance` or `increaseApproval` call: the amount is added to the allowance. An
  /// increase by zero is [KnownShape.unchanged], not a grant.
  increaseAllowance,

  /// A call to Permit2's `approve(token, spender, amount, expiration)`.
  permit2Approve,

  /// A `setApprovalForAll(operator, true)` call: every token of the collection, including ones
  /// the user receives later.
  approvalForAll,

  /// An ERC-777 `authorizeOperator(operator)` call: every token of the contract.
  operator,

  /// An EIP-7702 authorization. The grantee is code that will run as the account, with power over
  /// everything it holds.
  delegation,
}

/// How long a grant's power lasts once it is used or submitted.
enum GrantTerm {
  /// Until the user revokes it, or replaces it with another.
  untilRevoked,

  /// Until [TokenGrant.expires].
  untilExpiry,

  /// Only within the block the signature is submitted in: Permit2's expiration of zero.
  oneBlock,

  /// For one transfer.
  singleUse,
}

/// A grant of power over the user's tokens, read from a request.
///
/// Addresses are lower case. Times are UTC.
@immutable
final class TokenGrant {
  /// Grants are made by the `findGrantsIn` functions. Public so that an app can test its own
  /// screens with any grant it wants to show.
  const TokenGrant({
    required this.kind,
    required this.grantee,
    required this.term,
    this.token,
    this.owner,
    this.amount,
    this.unlimited = false,
    this.expires,
    this.usableFrom,
    this.usableUntil,
    this.chainId,
    this.via,
  });

  final GrantKind kind;

  /// Who gets the power: the spender, operator or delegate. For
  /// [GrantKind.transferAuthorization], the address the tokens go to.
  final String grantee;

  /// The contract whose tokens can be moved. Null for [GrantKind.delegation], which covers the
  /// whole account, and for a signature whose domain does not name its contract.
  final String? token;

  /// Whose tokens, when the request names an owner. A transaction does not: there it is the
  /// account that sends it.
  final String? owner;

  /// In the token's smallest unit. Null when the grant covers every token the account holds of
  /// [token] ([GrantKind.approvalForAll], [GrantKind.operator]) or the whole account
  /// ([GrantKind.delegation]).
  final BigInt? amount;

  /// Whether the grant has no practical limit: [amount] is null, or at least half the largest
  /// value its field holds (2^255 for a 256-bit field, 2^159 for Permit2's 160-bit one), more than
  /// any token's supply.
  final bool unlimited;

  final GrantTerm term;

  /// When the power ends, for [GrantTerm.untilExpiry]. Null for any other term.
  final DateTime? expires;

  /// From when the signature can be submitted, when the request says (EIP-3009's `validAfter`).
  final DateTime? usableFrom;

  /// Until when the signature can be submitted: `deadline`, `sigDeadline`, `expiry` or
  /// `validBefore`. Null for a transaction, and for a signature with no time limit, including a
  /// deadline after the year 9999.
  final DateTime? usableUntil;

  /// The chain the signature is bound to, from its domain or its authorization. Null for a
  /// transaction, whose chain the app knows, and for a domain that names none. Zero for an
  /// EIP-7702 delegation valid on every chain.
  final int? chainId;

  /// The contract that holds the allowance when it is not [token]: the Permit2 contract.
  final String? via;

  /// Whether the request is a signature, which anyone holding it can submit, rather than a
  /// transaction the user sends.
  bool get isSignature => switch (kind) {
    GrantKind.permit ||
    GrantKind.daiPermit ||
    GrantKind.permit2Allowance ||
    GrantKind.permit2Transfer ||
    GrantKind.transferAuthorization ||
    GrantKind.delegation => true,
    GrantKind.approve ||
    GrantKind.increaseAllowance ||
    GrantKind.permit2Approve ||
    GrantKind.approvalForAll ||
    GrantKind.operator => false,
  };

  @override
  bool operator ==(Object other) =>
      other is TokenGrant &&
      other.kind == kind &&
      other.grantee == grantee &&
      other.token == token &&
      other.owner == owner &&
      other.amount == amount &&
      other.unlimited == unlimited &&
      other.term == term &&
      other.expires == expires &&
      other.usableFrom == usableFrom &&
      other.usableUntil == usableUntil &&
      other.chainId == chainId &&
      other.via == via;

  @override
  int get hashCode => Object.hash(
    kind,
    grantee,
    token,
    owner,
    amount,
    unlimited,
    term,
    expires,
    usableFrom,
    usableUntil,
    chainId,
    via,
  );

  @override
  String toString() =>
      'TokenGrant(${kind.name}, grantee: $grantee, token: $token, '
      'amount: ${unlimited ? 'unlimited' : amount}, term: ${term.name})';
}

/// A shape this package knows that gives no one new power over the user's tokens.
enum KnownShape {
  /// A transaction without call data: it sends the chain's own coin.
  coinTransfer,

  /// `transfer` or `transferFrom`: it moves tokens now and leaves no allowance.
  tokenTransfer,

  /// It removes or lowers an allowance or an operator: `decreaseAllowance` by more than zero,
  /// `setApprovalForAll(operator, false)`, `revokeOperator`, an EIP-2612 permit of zero, DAI's
  /// permit with `allowed` false. Approvals of zero by `approve` or through Permit2 are not here,
  /// because the same call or signature covers token id 0 of an ERC-721 collection.
  revoke,

  /// `decreaseAllowance`, `increaseAllowance` or `increaseApproval` by zero, which leaves the
  /// allowance as it is.
  unchanged,

  /// An EIP-7702 authorization to the zero address, which clears the account's delegation.
  clearDelegation,

  /// EIP-3009's `CancelAuthorization`.
  cancelAuthorization,
}

/// What a signing request lets someone do with the user's tokens. Never a judgement that it is
/// harmless: a request this package cannot read is [Unrecognised], not cleared.
@immutable
sealed class GrantCheck {
  const GrantCheck({this.digest});

  /// For typed data and an EIP-7702 authorization, the 32-byte hash a signature is made over, as
  /// `0x` and lower-case hex. Sign this digest, so the request the user saw is the one signed.
  /// Null for calls, which are signed as transactions, and for [Malformed].
  final String? digest;
}

/// The request grants power over the user's tokens: [grants], in the order the request lists them.
final class GrantsFound extends GrantCheck {
  GrantsFound(
    List<TokenGrant> grants, {
    List<String> unread = const [],
    List<KnownShape> shapes = const [],
    super.digest,
  }) : grants = List.unmodifiable(grants),
       unread = List.unmodifiable(unread),
       shapes = List.unmodifiable(shapes);

  /// At least one.
  final List<TokenGrant> grants;

  /// Parts of the request this package could not read, as in [Unrecognised.unread]: calls of a
  /// batch, or the witness of a Permit2 witness transfer. They may grant more.
  final List<String> unread;

  /// What the other calls of a batch do, one per call read that grants nothing, as in
  /// [NoGrantInKnownShape.shapes]: a transfer in the same batch moves tokens as soon as it runs.
  final List<KnownShape> shapes;
}

/// The request is in shapes this package knows, and none of them gives anyone new power over the
/// user's tokens. It says nothing about whether the recipient or the site can be trusted.
final class NoGrantInKnownShape extends GrantCheck {
  NoGrantInKnownShape(List<KnownShape> shapes, {super.digest, this.chainId})
    : shapes = List.unmodifiable(shapes);

  /// One per call of a batch, otherwise one.
  final List<KnownShape> shapes;

  /// For a signature, the chain it is bound to, as in [TokenGrant.chainId]: zero for an EIP-7702
  /// authorization valid on every chain, null when the domain names none. Null for transactions.
  final int? chainId;
}

/// The request is not in a shape this package reads, so it may grant anything.
final class Unrecognised extends GrantCheck {
  Unrecognised(
    List<String> unread, {
    super.digest,
    this.chainId,
    List<KnownShape> shapes = const [],
  }) : unread = List.unmodifiable(unread),
       shapes = List.unmodifiable(shapes);

  /// What could not be read: an EIP-712 struct type, a call's 4-byte selector such as
  /// `0x12345678`, or `contract creation`.
  final List<String> unread;

  /// What the calls of a batch that could be read do, one per call, as in
  /// [NoGrantInKnownShape.shapes]. Empty for anything but a batch.
  final List<KnownShape> shapes;

  /// For a signature, the chain its domain names, as in [TokenGrant.chainId]: null when it names
  /// none. Null for transactions.
  final int? chainId;
}

/// The request cannot be read, or two wallets could read it in two ways, so what the user is
/// shown might not be what they sign. Do not sign it.
final class Malformed extends GrantCheck {
  const Malformed(this.problem);

  /// In English, for logs.
  final String problem;
}

/// The most grants `GrantNotice` shows, and `granteeCodesFor` looks up, unless told otherwise.
const int defaultMaxGrantsShown = 20;

/// [grants] in the order `GrantNotice` shows them: those with no limit first, then the others from
/// the largest amount to the smallest, in request order where they are equal, so that small grants
/// put before a large one cannot push it off the card. Amounts are compared in smallest units: the
/// package does not know each token's decimals.
List<TokenGrant> largestFirst(List<TokenGrant> grants) {
  // No limit (or no amount, for a grant an app built itself) first.
  BigInt? limit(TokenGrant grant) => grant.unlimited ? null : grant.amount;
  final order = [for (var index = 0; index < grants.length; index++) index];
  order.sort((a, b) {
    final byAmount = switch ((limit(grants[a]), limit(grants[b]))) {
      (null, null) => 0,
      (null, _) => -1,
      (_, null) => 1,
      (final first?, final second?) => second.compareTo(first),
    };
    return byAmount != 0 ? byAmount : a.compareTo(b);
  });
  return [for (final index in order) grants[index]];
}

/// Whether `GrantNotice` shows what sits at the grantee of [grant]. Not for a delegation valid on
/// every network (chain id zero), nor for a signature that names no network: a lookup is made on
/// one network, and the code at an address can differ from one network to another.
bool showsGranteeCode(TokenGrant grant) =>
    !grant.isSignature || (grant.chainId ?? 0) != 0;
