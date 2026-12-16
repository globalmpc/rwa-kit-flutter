import 'grant.dart';
import 'grantee_code.dart';

/// Every user-facing text of [GrantNotice], with English defaults. Replace any of them to
/// translate or reword. Texts that carry a value are functions.
///
/// The defaults never call a request safe: the notice says what a request does, not whether the
/// site that sent it can be trusted.
class ApprovalGuardStrings {
  const ApprovalGuardStrings({
    this.titleGrants = 'This request gives access to your tokens',
    this.bodyGrants =
        'Whoever gets this access can move the tokens below without asking you again. Sign only if '
        'you know who they are and meant to give it.',
    this.unreadNote =
        'Parts of this request could not be read, and they may give more access.',
    this.titleNoGrant = 'No new access to your tokens',
    this.bodyNoGrant =
        'This request gives no one new access to your tokens. It does not tell you whether the '
        'site or the recipient can be trusted.',
    this.titleUnrecognised = 'This request could not be read',
    this.bodyUnrecognised =
        'It is not one of the requests this app can read, so it may give access to your tokens. '
        'Sign it only if you expected it from a site you trust.',
    this.titleMalformed = 'Do not sign this request',
    this.bodyMalformed =
        'It is malformed, or wallets could read it in different ways, so what you see might not '
        'be what you sign.',
    this.kindPermit = 'Permit signature: an allowance',
    this.kindDaiPermit = 'Permit signature: an allowance with no limit',
    this.kindPermit2Allowance = 'Permit2 signature: an allowance',
    this.kindPermit2Transfer = 'Permit2 signature: one transfer',
    this.kindTransferAuthorization = 'Transfer authorization: a payment',
    this.kindApprove = 'Approval',
    this.kindIncreaseAllowance = 'Allowance increase',
    this.kindPermit2Approve = 'Permit2 approval',
    this.kindApprovalForAll = 'Approval for a whole collection',
    this.kindOperator = 'Operator for a whole token',
    this.kindDelegation = 'Account delegation (EIP-7702)',
    this.shapeCoinTransfer = 'It sends coins.',
    this.shapeTokenTransfer = 'It moves tokens now.',
    this.shapeRevoke = 'It removes or lowers an allowance.',
    this.shapeUnchanged = 'It leaves an allowance as it is.',
    this.shapeClearDelegation = "It removes this account's delegation.",
    this.shapeCancelAuthorization =
        'It cancels an unused transfer authorization.',
    this.granteeLabel = 'Who gets access',
    this.recipientLabel = 'Paid to',
    this.delegateLabel = 'Code that will run as this account',
    this.tokenLabel = 'Token contract',
    this.viaLabel = 'Held by',
    this.amountLabel = 'Amount',
    this.termLabel = 'Lasts',
    this.signatureLabel = 'The signature can be used',
    this.networkLabel = 'Network',
    this.noLimit = 'No limit',
    this.everyToken = 'Every token of this contract, now and later',
    this.wholeAccount = 'Everything this account holds',
    this.notNamed = 'Not named in the request',
    this.untilRevoked = 'Until you revoke it',
    this.oneBlock = 'Only in the block it is used in',
    this.singleUse = 'One transfer',
    this.anyTime = 'At any time, with no end date',
    this.permit2Name = 'Permit2',
    this.alsoInRequest = 'Also in this request',
    this.granteeAccount =
        'An ordinary account, not a contract: whoever holds its key can use this access.',
    this.recipientAccount =
        'An ordinary account, not a contract: the payment goes to whoever holds its key.',
    this.granteeContract = 'A contract.',
    this.granteeDelegated = 'An account that runs delegated code.',
    this.delegateWithoutCode =
        'No code there yet. Code placed at this address later would run as this account.',
    this.delegateToDelegated =
        'This address delegates too. Delegations do not chain, so no code would run as this '
        'account, and calls to it would fail.',
    this.smallestUnits = _defaultSmallestUnits,
    this.amountOrTokenId = _defaultAmountOrTokenId,
    this.amountOrTokenIds = _defaultAmountOrTokenIds,
    this.untilDate = _defaultUntilDate,
    this.signatureWindow = _defaultSignatureWindow,
    this.network = _defaultNetwork,
    this.addressSemantics = _defaultAddressSemantics,
    this.moreGrants = _defaultMoreGrants,
  });

  final String titleGrants;
  final String bodyGrants;

  /// Shown under the grants when parts of the request could not be read: calls of a batch, or the
  /// witness of a Permit2 transfer.
  final String unreadNote;
  final String titleNoGrant;
  final String bodyNoGrant;
  final String titleUnrecognised;
  final String bodyUnrecognised;
  final String titleMalformed;
  final String bodyMalformed;
  final String kindPermit;
  final String kindDaiPermit;
  final String kindPermit2Allowance;
  final String kindPermit2Transfer;
  final String kindTransferAuthorization;
  final String kindApprove;
  final String kindIncreaseAllowance;
  final String kindPermit2Approve;
  final String kindApprovalForAll;
  final String kindOperator;
  final String kindDelegation;
  final String shapeCoinTransfer;
  final String shapeTokenTransfer;
  final String shapeRevoke;
  final String shapeUnchanged;
  final String shapeClearDelegation;
  final String shapeCancelAuthorization;
  final String granteeLabel;

  /// The grantee's label for [GrantKind.transferAuthorization].
  final String recipientLabel;

  /// The grantee's label for [GrantKind.delegation].
  final String delegateLabel;
  final String tokenLabel;

  /// The label for [TokenGrant.via].
  final String viaLabel;
  final String amountLabel;
  final String termLabel;
  final String signatureLabel;
  final String networkLabel;

  /// The amount of an unlimited grant, shown above its exact number.
  final String noLimit;

  /// The amount of [GrantKind.approvalForAll] and [GrantKind.operator].
  final String everyToken;

  /// The amount of [GrantKind.delegation].
  final String wholeAccount;

  /// For a token or a network the request does not name.
  final String notNamed;
  final String untilRevoked;
  final String oneBlock;
  final String singleUse;

  /// When a signature can be used, for one with no time limit.
  final String anyTime;

  /// The name shown for the Permit2 contract at its usual address.
  final String permit2Name;

  /// The heading over what the other calls of a batch do, under its grants or under a call that
  /// could not be read.
  final String alsoInRequest;
  final String granteeAccount;

  /// For the recipient of a [GrantKind.transferAuthorization] that is an ordinary account: it is
  /// paid once, and gets no access to use.
  final String recipientAccount;
  final String granteeContract;
  final String granteeDelegated;

  /// For a [GrantKind.delegation] to an address with no code: nothing runs now, but code placed
  /// there later would.
  final String delegateWithoutCode;

  /// For a [GrantKind.delegation] to an address that delegates in turn: EIP-7702 does not follow
  /// the chain, so the account would run the delegation marker itself, which fails.
  final String delegateToDelegated;

  /// An amount in the token's smallest unit, when the app gives no way to format it.
  final String Function(BigInt amount) smallestUnits;

  /// The number of an `approve`, when the app gives no way to format it: the same call takes an
  /// amount on a token and a token ID on an NFT contract.
  final String Function(BigInt number) amountOrTokenId;

  /// The amount of a Permit2 grant, when the app gives no way to format it: Permit2 moves any
  /// token with `transferFrom`, so on an NFT contract approved to it the amount caps the token IDs
  /// that can be moved.
  final String Function(BigInt number) amountOrTokenIds;

  /// [GrantTerm.untilExpiry], given the formatted date.
  final String Function(String date) untilDate;

  /// When a signature can be used, given its formatted start and end (at least one is given).
  final String Function(String? from, String? until) signatureWindow;

  /// The network line, given the chain id: zero means every chain.
  final String Function(int chainId) network;

  /// What a screen reader announces for an address, given its 4-character groups after `0x`.
  final String Function(List<String> groups) addressSemantics;

  /// Shown under the grants when the card leaves some out (see [GrantNotice.maxGrantsShown]),
  /// given how many, and how many of those have no limit. The card shows grants with no limit
  /// first, so it leaves one out only when it already shows that many.
  final String Function(int count, int unlimited) moreGrants;

  /// The heading of a grant of [kind].
  String kindTitle(GrantKind kind) => switch (kind) {
    GrantKind.permit => kindPermit,
    GrantKind.daiPermit => kindDaiPermit,
    GrantKind.permit2Allowance => kindPermit2Allowance,
    GrantKind.permit2Transfer => kindPermit2Transfer,
    GrantKind.transferAuthorization => kindTransferAuthorization,
    GrantKind.approve => kindApprove,
    GrantKind.increaseAllowance => kindIncreaseAllowance,
    GrantKind.permit2Approve => kindPermit2Approve,
    GrantKind.approvalForAll => kindApprovalForAll,
    GrantKind.operator => kindOperator,
    GrantKind.delegation => kindDelegation,
  };

  /// The line for one known shape.
  String shapeLine(KnownShape shape) => switch (shape) {
    KnownShape.coinTransfer => shapeCoinTransfer,
    KnownShape.tokenTransfer => shapeTokenTransfer,
    KnownShape.revoke => shapeRevoke,
    KnownShape.unchanged => shapeUnchanged,
    KnownShape.clearDelegation => shapeClearDelegation,
    KnownShape.cancelAuthorization => shapeCancelAuthorization,
  };

  /// The line for what sits at the grantee's address, for a grant of [kind].
  String granteeCodeLine(GranteeCode code, {GrantKind? kind}) => switch (code) {
    GranteeCode.account when kind == GrantKind.delegation =>
      delegateWithoutCode,
    GranteeCode.delegatedAccount when kind == GrantKind.delegation =>
      delegateToDelegated,
    GranteeCode.account when kind == GrantKind.transferAuthorization =>
      recipientAccount,
    GranteeCode.account => granteeAccount,
    GranteeCode.contract => granteeContract,
    GranteeCode.delegatedAccount => granteeDelegated,
  };
}

String _defaultSmallestUnits(BigInt amount) => '$amount (smallest units)';

String _defaultAmountOrTokenId(BigInt number) =>
    '$number (smallest units of a token, or a token ID of an NFT)';

String _defaultAmountOrTokenIds(BigInt number) =>
    '$number (smallest units of a token, or for an NFT, token IDs up to it)';

String _defaultUntilDate(String date) => 'Until $date';

String _defaultSignatureWindow(String? from, String? until) => from == null
    ? 'Until $until'
    : until == null
    ? 'From $from'
    : 'From $from until $until';

String _defaultNetwork(int chainId) =>
    chainId == 0 ? 'Every network' : 'Chain ID $chainId';

String _defaultAddressSemantics(List<String> groups) =>
    'Address 0x, ${groups.join(', ')}';

String _defaultMoreGrants(int count, int unlimited) {
  final more = count == 1 ? '1 more grant' : '$count more grants';
  if (unlimited == 0) return 'This request gives $more, not shown here.';
  if (unlimited == count) {
    return 'This request gives $more with no limit, not shown here.';
  }
  final noLimit = unlimited == 1
      ? '1 of them has no limit'
      : '$unlimited of them have no limit';
  return 'This request gives $more, not shown here: $noLimit.';
}
