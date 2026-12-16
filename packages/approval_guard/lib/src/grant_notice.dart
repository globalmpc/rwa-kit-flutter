import 'dart:convert';

// Flutter 3.50 deprecates this library in favour of package:material_ui, but the two are separate
// copies: a material_ui card inside an app built on MaterialApp from flutter/material, which is
// nearly every app today, would not see the app's Theme, and material_ui needs Flutter 3.47 or
// later. Keep flutter/material until host apps have moved; the check functions need neither.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'bytes.dart';
import 'grant.dart';
import 'grantee_code.dart';
import 'strings.dart';

/// The Permit2 contract, at the same address on every chain it is deployed to.
const String permit2Address = '0x000000000022d473030f116ddee9f6b43ac78ba3';

/// A card that says what a signing request lets someone do with the user's tokens, from a
/// [GrantCheck].
///
/// For [GrantsFound], each grant in plain words, up to [maxGrantsShown], those with no limit first,
/// then the largest: who gets access, to which token, how much, for how long, until when the
/// signature can be used, and on which network. For a batch, also what its other calls do, such as
/// a transfer. Addresses are shown in full, in groups of four, left to right in every language,
/// never shortened. For the other results, what they mean for the user, and for a signature the
/// network it names. It has no buttons: put it in your signing sheet, above the app's own Sign and
/// Reject.
///
/// [nameOf] puts a name the app knows under an address (a token's symbol, a protocol, a saved
/// contact), never in its place. [formatAmount] shows an amount in the token's own units when
/// the app knows its decimals. [granteeCodes], from [granteeCodesFor], says what sits at a
/// grantee's address.
class GrantNotice extends StatelessWidget {
  const GrantNotice({
    super.key,
    required this.check,
    this.nameOf,
    this.formatAmount,
    this.granteeCodes = const {},
    this.maxGrantsShown = defaultMaxGrantsShown,
    this.strings = const ApprovalGuardStrings(),
  });

  /// The result of `findGrantsInTypedData`, `findGrantsInCall`, `findGrantsInCalls` or
  /// `findGrantsInAuthorization`.
  final GrantCheck check;

  /// A name for a lower-case address, or null.
  final String? Function(String address)? nameOf;

  /// An amount of `token` (null when the request does not name it) in its own units, such as
  /// `1,000 USDC`, or null to show it in smallest units. Also called for an unlimited amount, shown
  /// under "No limit": on an ERC-721 contract the number is a token id.
  final String? Function(String? token, BigInt amount)? formatAmount;

  /// What sits at each grantee's address, by lower-case address, looked up on the network the
  /// request names (the app's own for a transaction). Not shown for a delegation valid on every
  /// network, nor for a signature that names no network, as the code at an address can differ from
  /// one network to another.
  final Map<String, GranteeCode> granteeCodes;

  /// The most grants shown, 20; a line then says how many more the request gives, and how many of
  /// those have no limit. Grants with no limit are shown first, then the others from the largest
  /// amount in smallest units, so small grants put before a large one cannot push it off the card.
  /// A request can hold thousands, and building a card for each would hold up the app for seconds,
  /// minutes with a screen reader on. Real requests hold a few. The card is not the whole request:
  /// decide on every grant in [GrantsFound.grants], such as asking again for one with no limit, not
  /// on the grants shown. Pass the same number to [granteeCodesFor].
  final int maxGrantsShown;

  final ApprovalGuardStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final check = this.check;
    final (icon, color, title, body) = switch (check) {
      GrantsFound() => (
        Icons.warning_amber_rounded,
        scheme.error,
        strings.titleGrants,
        strings.bodyGrants,
      ),
      NoGrantInKnownShape() => (
        Icons.info_outline,
        scheme.primary,
        strings.titleNoGrant,
        strings.bodyNoGrant,
      ),
      Unrecognised() => (
        Icons.help_outline,
        scheme.error,
        strings.titleUnrecognised,
        strings.bodyUnrecognised,
      ),
      Malformed() => (
        Icons.block,
        scheme.error,
        strings.titleMalformed,
        strings.bodyMalformed,
      ),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Row(
                children: [
                  ExcludeSemantics(child: Icon(icon, color: color)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(body, style: theme.textTheme.bodyMedium),
            if (check case NoGrantInKnownShape(
              :final shapes,
              :final chainId,
            )) ...[
              for (final shape in shapes.toSet())
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(strings.shapeLine(shape)),
                ),
              // A signature can be submitted on the network it names, which may not be the
              // app's: a delegation cleared on every network is not one cleared on one.
              if (check.digest != null) _network(context, chainId),
            ],
            // An unknown shape can still be submitted on the network its signature names.
            if (check case Unrecognised(:final chainId, digest: _?))
              _network(context, chainId),
            if (check case Unrecognised(:final shapes))
              ..._alsoInRequest(context, shapes),
            if (check case GrantsFound(
              :final grants,
              :final unread,
              :final shapes,
            )) ...[
              ..._grants(context, grants),
              ..._alsoInRequest(context, shapes),
              if (unread.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    strings.unreadNote,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Up to [maxGrantsShown] of [grants], those with no limit first, then the largest, and a line
  /// for the rest that says how many of them have no limit.
  List<Widget> _grants(BuildContext context, List<TokenGrant> grants) {
    final ordered = largestFirst(grants);
    final shown = ordered.take(maxGrantsShown).toList();
    final hidden = ordered.skip(shown.length).toList();
    final theme = Theme.of(context);
    return [
      for (final grant in shown) _section(context, grant),
      if (hidden.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            strings.moreGrants(
              hidden.length,
              hidden.where((grant) => grant.unlimited).length,
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
    ];
  }

  Widget _section(BuildContext context, TokenGrant grant) {
    final theme = Theme.of(context);
    final amount = grant.amount;
    final grantee = grant.grantee;
    // A lookup on one network says nothing about the others a signature can be used on.
    final code = showsGranteeCode(grant) ? granteeCodes[grantee] : null;
    final limitStyle = grant.unlimited
        ? theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
            fontWeight: FontWeight.bold,
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Text(strings.kindTitle(grant.kind), style: theme.textTheme.titleSmall),
        _row(
          context,
          switch (grant.kind) {
            GrantKind.transferAuthorization => strings.recipientLabel,
            GrantKind.delegation => strings.delegateLabel,
            _ => strings.granteeLabel,
          },
          _address(
            context,
            grantee,
            extra: [
              if (code != null) strings.granteeCodeLine(code, kind: grant.kind),
            ],
          ),
        ),
        if (grant.kind != GrantKind.delegation)
          _row(
            context,
            strings.tokenLabel,
            grant.token == null
                ? Text(strings.notNamed)
                : _address(context, grant.token!),
          ),
        if (grant.via case final via?)
          _row(context, strings.viaLabel, _address(context, via)),
        _row(
          context,
          strings.amountLabel,
          grant.kind == GrantKind.delegation
              ? Text(strings.wholeAccount, style: limitStyle)
              : amount == null
              ? Text(strings.everyToken, style: limitStyle)
              : grant.unlimited
              // The number too: on an ERC-721 contract it is a token id, not an amount.
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strings.noLimit, style: limitStyle),
                    Text(
                      _amount(grant, amount),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                )
              : Text(_amount(grant, amount)),
        ),
        _row(
          context,
          strings.termLabel,
          Text(switch (grant.term) {
            GrantTerm.untilRevoked => strings.untilRevoked,
            GrantTerm.untilExpiry =>
              grant.expires == null
                  ? strings.untilRevoked
                  : strings.untilDate(_date(context, grant.expires!)),
            GrantTerm.oneBlock => strings.oneBlock,
            GrantTerm.singleUse => strings.singleUse,
          }),
        ),
        if (grant.isSignature)
          _row(
            context,
            strings.signatureLabel,
            Text(
              grant.usableFrom == null && grant.usableUntil == null
                  ? strings.anyTime
                  : strings.signatureWindow(
                      grant.usableFrom == null
                          ? null
                          : _date(context, grant.usableFrom!),
                      grant.usableUntil == null
                          ? null
                          : _date(context, grant.usableUntil!),
                    ),
            ),
          ),
        // A transaction's network is the app's own; a signature's is what the request names.
        if (grant.chainId != null || grant.isSignature)
          _network(context, grant.chainId),
      ],
    );
  }

  /// What the other calls of a batch do, such as a transfer next to an approval: a heading and one
  /// line per kind of call. Nothing when there are none.
  List<Widget> _alsoInRequest(BuildContext context, List<KnownShape> shapes) {
    if (shapes.isEmpty) return const [];
    return [
      const Divider(height: 24),
      Text(
        strings.alsoInRequest,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      for (final shape in shapes.toSet())
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(strings.shapeLine(shape)),
        ),
    ];
  }

  /// [amount] as the app formats it, or else in words that fit every token the call can name.
  String _amount(TokenGrant grant, BigInt amount) =>
      formatAmount?.call(grant.token, amount) ??
      switch (grant.kind) {
        GrantKind.approve => strings.amountOrTokenId(amount),
        GrantKind.permit2Allowance ||
        GrantKind.permit2Transfer ||
        GrantKind.permit2Approve => strings.amountOrTokenIds(amount),
        _ => strings.smallestUnits(amount),
      };

  Widget _network(BuildContext context, int? chainId) => _row(
    context,
    strings.networkLabel,
    Text(chainId == null ? strings.notNamed : strings.network(chainId)),
  );

  Widget _row(BuildContext context, String label, Widget value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          value,
        ],
      ),
    );
  }

  Widget _address(
    BuildContext context,
    String address, {
    List<String> extra = const [],
  }) {
    final groups = addressGroups(address);
    final name = address == permit2Address
        ? nameOf?.call(address) ?? strings.permit2Name
        : nameOf?.call(address);
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          label: strings.addressSemantics(groups),
          child: ExcludeSemantics(
            // An address reads left to right in every language: in a right-to-left app, the
            // groups would otherwise be laid out in reverse.
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                '0x ${groups.join(' ')}',
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
        if (name != null) Text(name, style: small),
        for (final line in extra) Text(line, style: small),
      ],
    );
  }
}

/// [address] in its EIP-55 form, as ten groups of four characters after `0x`.
List<String> addressGroups(String address) {
  final checksummed = checksumAddress(address).substring(2);
  return [
    for (var index = 0; index < 40; index += 4)
      checksummed.substring(index, index + 4),
  ];
}

/// [address] (`0x` and 40 hex digits) with EIP-55 capitals.
String checksumAddress(String address) {
  final lower = address.substring(2).toLowerCase();
  final hash = toHex(keccak256(ascii.encode(lower))).substring(2);
  final buffer = StringBuffer('0x');
  for (var index = 0; index < 40; index++) {
    final character = lower[index];
    buffer.write(
      int.parse(hash[index], radix: 16) >= 8
          ? character.toUpperCase()
          : character,
    );
  }
  return buffer.toString();
}

String _date(BuildContext context, DateTime utc) {
  final local = utc.toLocal();
  final localizations = MaterialLocalizations.of(context);
  final time = _time(
    localizations,
    local,
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${localizations.formatFullDate(local)}, $time';
}

/// The time of day of [local] as the app's locale writes it, with seconds when they are not zero:
/// an EIP-3009 authorization can be usable for two seconds, which hours and minutes alone would
/// show as no time at all.
String _time(
  MaterialLocalizations localizations,
  DateTime local, {
  required bool alwaysUse24HourFormat,
}) {
  final time = TimeOfDay.fromDateTime(local);
  if (local.second == 0) {
    return localizations.formatTimeOfDay(
      time,
      alwaysUse24HourFormat: alwaysUse24HourFormat,
    );
  }
  // MaterialLocalizations writes hours and minutes only. This puts the parts together in the order
  // its formatTimeOfDay uses for each format, with the seconds written as it writes minutes.
  final hour = localizations.formatHour(
    time,
    alwaysUse24HourFormat: alwaysUse24HourFormat,
  );
  final minute = localizations.formatMinute(time);
  final second = localizations.formatMinute(
    TimeOfDay(hour: 0, minute: local.second),
  );
  final period = time.period == DayPeriod.am
      ? localizations.anteMeridiemAbbreviation
      : localizations.postMeridiemAbbreviation;
  return switch (localizations.timeOfDayFormat(
    alwaysUse24HourFormat: alwaysUse24HourFormat,
  )) {
    TimeOfDayFormat.h_colon_mm_space_a => '$hour:$minute:$second $period',
    TimeOfDayFormat.H_colon_mm ||
    TimeOfDayFormat.HH_colon_mm => '$hour:$minute:$second',
    TimeOfDayFormat.HH_dot_mm => '$hour.$minute.$second',
    TimeOfDayFormat.a_space_h_colon_mm => '$period $hour:$minute:$second',
    TimeOfDayFormat.frenchCanadian => '$hour h $minute min $second s',
  };
}
