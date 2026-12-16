# address_guard

Catch address-poisoning look-alikes before a Flutter wallet sends.

`address_guard` marks the fake transfers an attacker plants in a wallet's history, compares the address a user is about to pay with the addresses that user has really paid before, checks its EIP-55 checksum, and shows it on a confirm card that makes the difference visible. It is pure Dart plus a few Flutter widgets (a Material confirm card, and a builder for any other design): no native code, no network calls, no keys and no storage.

![Animation, landscape, split in two. On the left, without the package: a wallet history shows a payment to 0xa1b2…5678 and a planted zero-value transfer to a look-alike that reads the same when shortened; the user copies the look-alike and the payment is sent to the attacker, which cannot be reversed. On the right, with address_guard: the same history marks the planted entry as suspected poisoning, and when the look-alike is pasted anyway the confirm card shows all 40 characters with the differing middle highlighted and offers no confirm button. Every address is synthetic.](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/address_guard/doc/without-and-with.gif)

```sh
flutter pub add address_guard
```

## The problem: address poisoning

An EVM address is 40 hexadecimal characters. Nobody reads 40 characters, so wallets shorten them to the first and last few, `0xa1b2...5678`, and people check only those. Address poisoning is built on exactly that habit:

1. **You pay someone.** Your wallet history now shows the recipient, `0xa1b2c3d4...12345678`, usually shortened.
2. **An attacker generates a look-alike.** They search for an address with the same first four and last four characters and a different middle: `0xa1b2ffff...ffff5678`. Matching eight hex characters takes about 4.3 billion candidates on average (16 to the power 8), a search ordinary hardware can run.
3. **They put it in your history.** They send you a tiny amount, a worthless token, or a zero-value transfer from the look-alike. A zero-value one does not even need their own funds: on most tokens, calling `transferFrom(you, lookalike, 0)` succeeds without your approval and emits a `Transfer` event that names *you* as the sender, because ERC-20 requires the event even for a zero amount and an allowance of zero covers a transfer of zero. Explorers and wallets then show it as if you had sent money to the look-alike.
4. **You copy the wrong one.** Next time you pay, you copy the recipient from your history. Shortened, the real address and the look-alike are identical. The payment goes to the attacker, and a blockchain transfer cannot be reversed.

This is not a rare edge case. A study published at USENIX Security 2025 measured address poisoning on Ethereum and BNB Smart Chain between 1 July 2022 and 30 June 2024: more than 270 million attack attempts, aimed at 17 million victims, and 6,633 successful transfers to attackers worth at least USD 83.8 million ([Tsuchiya et al., "Blockchain Address Poisoning"](https://www.usenix.org/system/files/usenixsecurity25-tsuchiya.pdf)). Of the planted transfers, 55% were zero-value, 44% used a counterfeit token, and 1.5% were tiny real amounts. The look-alikes it found share at least three characters at the start and four at the end, and the best-funded attackers matched up to 20.

A 2025 study of 53 Ethereum wallets found that only 11 showed any warning or confirmation step before a send, mostly for any unfamiliar address rather than for a look-alike, and that only one labelled planted transfers as scams ([Guan and Li](https://arxiv.org/abs/2508.12107)). Both papers recommend the same two things: mark the planted transfers in the history, and stop the send to a look-alike. This package does both.

Two things make it hard to catch by hand: the look-alike really is in the user's history, and the part that differs is the part every interface hides.

![Animation: a paid address and a planted look-alike with the same first and last four characters. Shortened, both read 0xa1b2…5678; in full, 30 of the 32 middle characters differ.](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/address_guard/doc/attack.webp)

## What this package does

- **Marks the planted transfers.** `screenHistory` finds the entries of the activity list whose counterparty imitates someone the user has paid or saved: the zero-value, counterfeit-token and dust transfers of step 3. The wallet can hide them or label them before the user copies from there.
- **Knows who the user has really paid.** It reads the transactions the user's own account signed and keeps only the recipients those signatures named. The planted transfer of step 3 never counts, because the user did not sign it.
- **Flags a look-alike.** A recipient with the same first and last characters as a known recipient (at least three and four), but a different middle, is a `lookalike`: the pattern of the attack, and a reason to stop. So is any address `screenHistory` caught planting a transfer.
- **Checks the checksum.** A mixed-case address carries an EIP-55 checksum; casing that contradicts it means a character was changed. All lower case or all capitals carries none, and is fine.
- **Shows the whole address.** `RecipientConfirmCard` prints all 40 characters in groups of four, sets the middle in bold, highlights every character that differs from the imitated address, and will not confirm a look-alike.
- **Binds the confirmation.** What the user confirmed is one exact address on one exact chain, checked again just before signing against the transaction's own `to` and calldata, so an approval or a payment to the token's own contract is stopped there. Which token contract is called stays the app's to check.

![Animated walkthrough: eight steps showing a look-alike planted in the history, marking the planted entries, who counts as known, the minimum of three and four shared characters, the verdicts in order, the confirm card showing what the shortening hid, binding the confirmation, and what the verdict does not say.](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/address_guard/doc/how-it-works.gif)

![Animation: assessRecipient compares the address about to be paid with a known recipient, character by character. In this example the first four and last four match, more than the minimum of three and four, the middle differs, and the verdict is lookalike.](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/address_guard/doc/check.webp)

## Check a recipient

```dart
import 'package:address_guard/address_guard.dart';

// 1. Who has this user really paid? From the transactions the wallet already has for the
//    account: its own sends, with the receipt status. Add the user's address book too.
final known = [
  ...deriveKnownRecipients(account, sentTransactions),
  for (final entry in addressBook)
    KnownRecipient(entry.address, RecipientProvenance.confirmedByUser, label: entry.name),
];

// 2. Mark the planted entries in the activity list.
final suspects = screenHistory(account, activity, known: known, listedTokens: myTokens);

// 3. Judge the address the user entered or pasted.
final check = assessRecipient(input.trim(), known: known, suspects: suspects);
check.verdict; // known, firstTime, lookalike, invalid or badChecksum

// 4. Show it, and let the user confirm.
RecipientConfirmCard(
  check: check,
  chainId: 56,
  networkName: 'BNB Smart Chain',
  onConfirm: (confirmed) => setState(() => _confirmed = confirmed),
  onCancel: () => Navigator.pop(context),
);

// 5. Just before signing, check the transaction itself: its `to`, native `value`, calldata as
//    `0x`-prefixed hex (`'0x'` when there is none), and chain. It must pay the confirmed address
//    on the confirmed chain.
final confirmed = _confirmed;
final mismatch = confirmed?.checkTransaction(
  to: tx.to,
  value: tx.value,
  input: tx.data,
  onChainId: chainId,
);
if (confirmed == null || mismatch != null) {
  // Do not sign. See "Before signing" for what each mismatch means.
}
```

## Before signing

`checkTransaction` returns null when the transaction pays exactly the confirmed recipient: a native send to it, or a `transfer(address,uint256)` naming it, called on the token contract. Otherwise it says why not:

| `PaymentMismatch` | What it means |
|---|---|
| `otherChain` | The transaction is for another chain than the one the user confirmed. |
| `noRecipient` | `to` is missing, as for a contract creation, or is not `0x` followed by 40 hex characters. |
| `notAPayment` | Calldata other than a plain `transfer`: an `approve`, `setApprovalForAll`, `transferFrom` or any other call. A drainer shows a send screen and asks for an approval; this is where it stops. An off-chain signature, such as a Permit2 request, is not a transaction and never reaches this check. |
| `nativeValueWithTokenTransfer` | A token transfer that also sends native coin to the token contract. |
| `paysTokenContract` | Tokens sent to the token's own contract, where they are lost. It happens when the token's address is pasted as the recipient, or a payment link is read wrongly. |
| `otherRecipient` | The transaction pays someone else: the field was edited or the clipboard replaced after the user looked. |

Only `to`, `value`, the calldata and the chain are read. Which token contract is called and the amount are not checked, so a zero amount passes, and neither is anything else the transaction carries, such as an EIP-7702 authorization list. Show the asset and the amount on the signing screen, and do not sign a payment that carries more than these fields.

The fields come from whatever the wallet signs with. With web3dart 3, whose `Transaction` holds typed values:

```dart
final mismatch = confirmed?.checkTransaction(
  to: tx.to?.with0x, // not tx.to.toString(), which leaves out the 0x
  value: tx.value?.getInWei ?? BigInt.zero,
  input: tx.data == null ? '0x' : bytesToHex(tx.data!, include0x: true),
  onChainId: chainId,
);
```

With an `eth_sendTransaction` request, as WalletConnect delivers it, the fields are hex strings and the chain is named like `eip155:56`. Two helpers read them. Each throws a `FormatException` for anything it cannot read, rather than read it as zero or as a plain send; reject the request when one does:

```dart
// A JSON-RPC quantity is a 0x hex string. Refuse anything else rather than read it as zero.
BigInt quantity(Object? value) => switch (value) {
  null || '0x' => BigInt.zero,
  String hex when hex.startsWith('0x') => BigInt.parse(hex.substring(2), radix: 16),
  _ => throw FormatException('not a JSON-RPC quantity', value),
};

// The calldata, sent as data or under its other name, input. Refuse anything but one string, so
// the check reads the calldata the wallet signs and not something else.
String calldata(Map<String, Object?> params) => switch ((params['data'], params['input'])) {
  (null, null) => '0x',
  (String data, null) || (null, String data) => data,
  (String data, String input) when data.toLowerCase() == input.toLowerCase() => data,
  _ => throw FormatException('data and input are not one calldata string', params),
};
```

Then check the request:

```dart
final to = params['to'];
final mismatch = confirmed?.checkTransaction(
  to: to is String ? to : null, // anything else is refused as noRecipient
  value: quantity(params['value']),
  input: calldata(params),
  onChainId: int.parse(chain.split(':').last),
);
```

A payment that a dApp asks the wallet to sign has no confirm step of the wallet's own. Read the recipient from the request the same way the trust rule does, with `calldata` from above, judge it and show the card, then run `checkTransaction` on that same request with what the user confirmed, which also stops tokens sent to the token's own contract and native coin sent along with a transfer:

```dart
final to = params['to'];
final data = calldata(params); // throws unless the request carries one calldata string
final recipient = data == '' || data == '0x'
    ? (to is String ? to : null) // a native send
    : decodeErc20Transfer(data)?.recipient; // null for anything but a plain transfer
if (recipient == null) {
  // Not a payment: an approve, a setApprovalForAll or any other contract call. This package
  // does not judge those, so never present the request as a payment to a checked recipient.
} else {
  final check = assessRecipient(recipient, known: known, suspects: suspects);
  // Show the card for check. Its onConfirm hands over a ConfirmedRecipient: sign only if
  // confirmed.checkTransaction on this request, as above, returns null.
}
```

A `SentTransaction` is the wallet's own record of something it broadcast: `from`, `to`, the native `value`, the calldata `input`, and whether the receipt succeeded. The package makes no RPC call; it judges the data the app gives it.

> **Build `SentTransaction` from the transactions themselves, never from a token-transfer list.** Use the wallet's own record of what it signed, or `eth_getTransactionByHash` with the receipt status. An indexer's "token transfers" endpoint and `Transfer` logs name a sender that anyone can forge; a record built from them would let a planted look-alike pass as a payment the user made, which is the one thing this package exists to stop. For an ERC-20 payment, `to` is the token contract and `input` is the `transfer` calldata.

## Who counts as a known recipient

![Animation: six transactions meet the trust rule. The two sends the owner signed become known recipients; the planted transferFrom, a Transfer log, an approve and a reverted send are turned away.](https://raw.githubusercontent.com/globalmpc/rwa-kit-flutter/main/packages/address_guard/doc/trust-rule.webp)

Getting this right is the whole point, because an attacker's goal is to become one. `deriveKnownRecipients(owner, transactions)` keeps a recipient only when all of these hold:

| Condition | Why |
|---|---|
| The transaction's own `from` is the owner | Only the owner's signature shows the owner's intent. A transfer *into* the account, or a log that merely names the owner, is something anyone can create. |
| The transaction succeeded | A reverted transaction moved nothing. |
| The owner's signed data names the recipient | Either a native send (empty calldata, `to` is the recipient) or a direct `transfer(address,uint256)` call on the token, decoded strictly. |
| A non-zero amount, at least `minNativeValue` or `minTokenAmount` when given | A zero transfer is not a payment, whatever the minimum is set to. |

Leave the minimums unset unless you have a reason to set them. A recipient paid less than the minimum is not known, so the look-alikes of that address are not flagged either, and a small test transfer is often the only earlier payment to it. In December 2025 a trader sent [50 USDT as a test, then 49,999,950 USDT 26 minutes later](https://www.theblock.co/post/383423) to a look-alike that shared the first five and last four characters. `minTokenAmount` is in base units and applies to every token, so it means different amounts for tokens with different decimals: USDT has 6 on Ethereum and 18 on BNB Smart Chain.

What is left out on purpose:

- **Token `Transfer` logs.** A log's `from` is an indexed topic that any contract call can make name any account; that is the poisoning step itself.
- **`transferFrom`, `approve`, multisend, Safe and every other contract call.** The user signed a call to a contract, and the contract decided where the money went. Signing is not choosing a recipient.

Pass the transactions of the chain the payment is on. An address is the same string on every EVM chain, but a contract or Safe at that address can belong to someone else on another chain, so a recipient paid on one chain is not known on another.

The cost is that recipients paid through those routes stay first-time recipients. Add them to the address book as `RecipientProvenance.confirmedByUser` once the user has checked them. A first-time verdict is the safe answer to get wrong; a known one is not.

`recipientNamedBy(transaction, owner: ...)` applies the same rule to one record, for an app that wants to explain a single entry, and `decodeErc20Transfer(calldata)` is the strict decoder it uses.

## Screen the activity list

The poisoning only works if the user copies the look-alike from the history, so the history is the first place to warn. `screenHistory(owner, activity, known: known)` takes the transfers the wallet shows, as `HistoryTransfer` (`from`, `to`, `amount`, and `token`, or null for the native coin), and returns a `PoisoningSuspect` for each entry whose counterparty imitates a known recipient:

```dart
final suspects = screenHistory(
  account,
  activity,
  known: known,
  listedTokens: myTokens,                       // the real token contracts the wallet shows
  isDust: (transfer) => usdValue(transfer) < 1, // optional: what is too small to be a payment
);
for (final suspect in suspects) {
  suspect.index;        // which entry of `activity`
  suspect.counterparty; // the look-alike
  suspect.imitates;     // the known recipients it copies, closest first
  suspect.signs;        // zeroValue, dust, unlistedToken, namesOwnerAsSender
}
```

| Sign | Meaning |
|---|---|
| `zeroValue` | An amount of zero. A zero-value `transferFrom` needs no approval, so anyone can make a log that shows the owner paying the look-alike. |
| `dust` | An amount the app's `isDust` judged too small to be a real payment. |
| `unlistedToken` | A token contract missing from `listedTokens`. A counterfeit can copy USDT's name and symbol, never its contract address. |
| `namesOwnerAsSender` | A token record shows the owner paying the look-alike. A forged log reads exactly like this. Never set for the native coin, whose sender cannot be forged. |

A look-alike is a suspect on its own; the signs explain it. `AddressGuardStrings.historyWarning` and `strings.sign(sign)` give the text for the entry.

This is the data the trust rule refuses: token logs and incoming transfers that anyone can forge. It is safe here because it can only raise an alarm. Nothing `screenHistory` reads makes an address known, and an entry whose counterparty the owner has really paid is never flagged. A counterparty that is only in the address book is still flagged, because copying the look-alike from the history into the address book is how the attack succeeds. Two saved addresses that resemble each other therefore flag each other: nothing says which one is real, and a false alarm is the safe mistake. Pass the transfers and the known recipients of one account on one chain. Pass the result to `assessRecipient` as `suspects`, and an address copied from such an entry is a `lookalike` with the reason `plantedInHistory`, shown on the card next to the address it imitates. That holds even if it was saved since, and even if the user's known recipients have changed since the history was screened. Once the planted entry is older than the rows the app screens, `assessRecipient` still stops the saved copy: an address that is only saved and imitates another known recipient is a `lookalike` too.

## Read an explorer API

Most wallets already fetch an account's history from an Etherscan-compatible API: Etherscan API V2 (BNB Smart Chain, `chainid=56`, is on its [paid plans only](https://docs.etherscan.io/supported-chains)), or a Blockscout explorer's `/api`. Two functions turn its rows into the records above, so the trust rule holds without mapping fields by hand:

```dart
// The rows of a response. An error (a bad key, a rate limit) comes back with a message in
// `result` instead of a list: fail loudly rather than screen an empty history.
List<Map<String, Object?>> rows(String body) {
  final result = (jsonDecode(body) as Map<String, Object?>)['result'];
  if (result is! List<Object?>) throw StateError('explorer error: $result');
  return result.cast<Map<String, Object?>>();
}

// These APIs return at most 10,000 rows per query (page times offset), oldest first by default.
// Known recipients need every send the account ever made: walk txlist by block range with
// startblock and endblock (or keep the wallet's own record of what it sent). Screening needs the
// recent rows, where planted transfers are: ask for those with sort=desc.
final allTxlistRows = rows(allTxlistBody); // module=account&action=txlist, every block range
final txlistRows = rows(txlistBody); // module=account&action=txlist&sort=desc
final tokentxRows = rows(tokentxBody); // module=account&action=tokentx&sort=desc

// The account's transactions, sent and received: only its own successful sends count.
final known = [
  ...deriveKnownRecipients(account, allTxlistRows.map(sentTransactionFromExplorer).nonNulls),
  // ...plus the address book, as before.
];

// What to screen, each transfer next to the row it came from.
final activity = [
  for (final row in txlistRows)
    if (historyTransferFromExplorer(row, ExplorerList.txlist) case final transfer?)
      (row: row, transfer: transfer),
  for (final row in tokentxRows)
    if (historyTransferFromExplorer(row, ExplorerList.tokentx) case final transfer?)
      (row: row, transfer: transfer),
];

final suspects = screenHistory(
  account,
  [for (final entry in activity) entry.transfer],
  known: known,
  listedTokens: myTokens,
);
// activity[suspect.index].row['hash'] is the transaction to hide or mark in the wallet's list.
```

- `sentTransactionFromExplorer` reads `txlist` rows only, whose `from` is the signer. A `tokentx` row throws `ArgumentError`: its `from` comes from a `Transfer` log, the poisoning step itself, so the mistake the box above warns about cannot be made by accident. A transaction succeeded only when `isError` is `"0"` and `txreceipt_status` is `"1"`; an empty status is not success, since "known" is the mistake to avoid.
- `historyTransferFromExplorer` reads every `txlist` row as a native-coin transfer of its `value`, calldata or not, so a look-alike that sends the account a transaction is screened; a failed one moved nothing, so its amount is zero. The account's own contract calls cannot raise an alarm, because `screenHistory` never flags a native send from the account. Every `tokentx` row is a transfer of the token at its `contractAddress`, zero-value and counterfeit ones included, which are what `screenHistory` looks for; NFT rows are kept too, so their senders are screened, with the `tokenValue` count (or one) as the amount. A row read as the wrong list throws `ArgumentError` rather than being misread: a `txlist` row is one with `isError`, which no token row has, and no `errCode` or `traceId`, which internal-transaction rows (`txlistinternal`) have; this package does not read those.
- A `txlist` row with a missing or malformed field (a sender that is not an address, no `nonce`, an unreadable status) returns null from `sentTransactionFromExplorer`, so one bad row never hides the rest; only a row from another list throws. History rows are read for alarms only, so they are dropped only without a readable sender, recipient or amount. `PoisoningSuspect.index` is a position in the list given to `screenHistory`, so keep each transfer next to its row, as above, and find the entry to hide or mark in the wallet's own activity view by the row's `hash`. The list screened is not a list to show: the account's own token payments are in it twice, as the call to the token contract and as the transfer.

The package still makes no network call: the app fetches the rows, and these functions only read them. History APIs with other shapes, such as NodeReal's `nr_getAssetTransfers`, are not read yet; map them to `HistoryTransfer` by hand, keeping the zero-value transfers (an option that leaves them out hides most planted entries), and build `SentTransaction` only from the transactions themselves.

## The verdicts

`assessRecipient` runs the checks in order of how much each should stop a payment, and the first that decides wins:

| Verdict | When | Card |
|---|---|---|
| `invalid` | Not `0x` followed by 40 hex characters. Surrounding whitespace counts as invalid: trim first, so nothing the user cannot see is accepted. A scanner that upper-cases the prefix to `0X` must turn it back to `0x` first. | Shown as typed, no confirm button |
| `known` | An exact known recipient, in any valid casing. Titled "paid before" for a recipient from the user's own sends, "in your address book" for one only saved. A saved address that `screenHistory` flagged, or that imitates another known recipient, is a `lookalike` instead. | Confirm at once |
| `lookalike` | At least three first and four last characters in common with a known recipient (or another entry of the batch), different middle; or flagged in `suspects` | Not confirmable; the imitated addresses are shown with the differences highlighted |
| `badChecksum` | Mixed case that contradicts the EIP-55 checksum, including a known address whose casing was edited. All lower case and all capitals carry no checksum: they get a "no checksum to verify" note, never this verdict. | Not confirmable |
| `firstTime` | Anything else | Confirm after the user ticks that they checked the full address |

Two orderings are deliberate. An exact match with a recipient the user has paid outranks resemblance, because flagging a recipient the user really pays teaches people to ignore the warning. An address that is only saved does not get this: copying a look-alike from the history into the address book is how the attack succeeds, so a saved address that imitates another known recipient is a `lookalike`, and two saved addresses that resemble each other stop each other until the user removes the wrong one. A look-alike outranks a checksum complaint, because both mean "do not send" and the casing would hide the dangerous half. A known address whose casing was altered is reported as `badChecksum`, not `known`: correct bytes in a spelling no tool produces still mean someone edited it.

An address that is both paid and in the address book is reported with the address-book entry, so its label shows on the card, also when its casing was edited. There is no `safe` verdict. `check.reasons` lists every finding in order, as `RecipientReason` values with English sentences in `AddressGuardStrings`, and `check.lookalikes` names each imitated address with the shared and differing parts.

The comparison window is a minimum: at least three characters at the start and four at the end by default, where the measured attacks begin. A look-alike that copies more, six and six for example, is found too, and `LookalikeMatch.prefix` and `suffix` hold everything it shares, closest copy first. If your wallet shortens addresses to fewer characters, for example two at the start, pass that as `prefixLength`, since that is what an attacker needs to match for your users. A window that leaves no middle is refused with an `ArgumentError`.

## The confirm card

`RecipientConfirmCard` is the moment the user decides, so it shows what a shortened address hides:

- all 40 characters, in groups of four, never truncated, wrapping on narrow screens and at large text sizes;
- the characters between the compared ends in bold, and, for a look-alike, the imitated addresses underneath (up to three, the rest counted), each with the characters that differ from the candidate highlighted, and the candidate highlighted against the first;
- the reasons in plain language, and the network the payment is on;
- for a screen reader, the address spelled out character by character in groups, as its own node.

`allowOverride: true` lets a user confirm a look-alike or an altered address after ticking an explicit override. It is off by default, because both verdicts mean "do not send".

`onConfirm` is called at most once while the card shows the same check on the same chain. If what the user's decision rested on changes while the card is open (the address or its casing, the verdict, its reasons, the known recipient's label, the addresses it imitates, the chain, or `allowOverride`), any tick is cleared and the user must confirm again. A parent that rebuilds with an equal check keeps the tick. To ask again for the same address, give the card a new `Key`. `AddressText` is the address display on its own, for wallets that build their own layout.

### Your own design system

The card is Material. For any other look, draw the step with `RecipientConfirmBuilder`. It keeps the card's rules (which tick to ask for, when confirming is allowed, clearing the tick when the recipient changes, confirming once) and hands your builder a `RecipientConfirmState`. It draws nothing itself and needs no Material ancestor or theme.

```dart
RecipientConfirmBuilder(
  check: check,
  chainId: 56,
  onConfirm: (confirmed) => setState(() => _confirmed = confirmed),
  builder: (context, state) => MyConfirmSheet(
    title: strings.titleFor(state.check),
    // Null for invalid input: show state.check.candidate as typed.
    address: state.candidateCharacters,
    imitated: state.imitatedCharacters,
    imitatedLabels: [
      for (final match in state.imitated)
        match.source == MatchSource.knownRecipient
            ? strings.imitatedLabel // an address the user paid or saved
            : strings.imitatedBatchLabel, // another row of the same list
    ],
    reasons: [for (final reason in state.check.reasons) strings.reason(reason)],
    tick: switch (state.acknowledgement) {
      final acknowledgement? => strings.acknowledgement(acknowledgement),
      null => null,
    },
    ticked: state.acknowledged,
    onTick: state.onAcknowledgedChanged,
    showConfirm: state.showsConfirm,
    dangerous: state.overridesStop,
    onConfirm: state.onConfirm, // null while confirming is not allowed
  ),
);
```

To test your sheet on its own, build a `RecipientConfirmState` directly; in the app, take the one the builder hands over. Take the callbacks from the latest state. One kept from before the check, the chain or `allowOverride` changed does nothing, so a sheet left open on an earlier recipient can never confirm the current one.

Each `AddressCharacter` says whether it is in the middle (set it in bold) and whether it differs from the address it is compared with (highlight it). `addressCharacters(address, compareWith:)` marks any address the same way. Show the characters in groups of four, left to right also in a right-to-left app (wrap them in `Directionality(textDirection: TextDirection.ltr)`, as `AddressText` does), and give screen readers `strings.addressSemantics(groups)`.

## Payout lists

To check a list of recipients, pass the other rows as `batch`:

```dart
final checks = [
  for (final (index, row) in rows.indexed)
    assessRecipient(
      row,
      known: known,
      batch: [for (final (other, entry) in rows.indexed) if (other != index) entry],
    ),
];
```

A row that resembles another row is flagged as a `lookalike` with `MatchSource.sameBatch`, but a batch match never makes an address known: only the user's own history does. Rows that are not addresses are skipped as batch entries, so one typo does not stop the other rows from being checked; that row's own check reports it as `invalid`. Each check compares the row with every other row, which is quick for the lists a person reviews by hand. With the default window of three and four, two unrelated addresses match by chance about once in 270 million pairs; a 1,000-row list has about 500,000 pairs, so roughly one list in 500 stops on a chance match. For long machine-made lists, pass `prefixLength: 4` to make that sixteen times rarer.

## Text and languages

Every string on the card has an English default and can be replaced through `AddressGuardStrings`. Texts that carry a value are functions:

```dart
final strings = AddressGuardStrings(
  titleLookalike: 'Diese Adresse imitiert einen bekannten Empfänger',
  confirm: 'Empfänger bestätigen',
  network: (name, chainId) => 'Netzwerk: ${name ?? 'Chain'} (Chain-ID $chainId)',
);
```

`strings.reason(reason)`, `strings.title(verdict)` and `strings.acknowledgement(acknowledgement)` give the text for any result, for a wallet that shows verdicts outside the card.

## API

| Name | Purpose |
|---|---|
| `screenHistory(owner, activity, known:, listedTokens?, isDust?, prefixLength?, suffixLength?)` | The activity entries that look like poisoning, as `PoisoningSuspect` with their `PoisoningSign`s. |
| `HistoryTransfer` | One activity entry: `from`, `to`, `amount`, `token` (null for the native coin). |
| `deriveKnownRecipients(owner, transactions, minNativeValue?, minTokenAmount?)` | The recipients the owner's own signatures named, deduplicated, first seen first. |
| `SentTransaction` | One transaction the account sent: `from`, `to`, `value`, `input`, `succeeded`. |
| `sentTransactionFromExplorer(row)`, `historyTransferFromExplorer(row, list)`, `ExplorerList` | Rows of an Etherscan-compatible `txlist` or `tokentx` response, as `SentTransaction` and `HistoryTransfer`. |
| `KnownRecipient(address, provenance, label?)` | A recipient with `RecipientProvenance.sentByOwner` or `confirmedByUser`. |
| `assessRecipient(candidate, known:, batch?, suspects?, prefixLength?, suffixLength?)` | The verdict, reasons and look-alike evidence for one address. Returns `RecipientCheck`. |
| `RecipientConfirmCard` | The confirm card. Returns a `ConfirmedRecipient` through `onConfirm`. |
| `RecipientConfirmBuilder`, `RecipientConfirmState`, `RecipientAcknowledgement` | The card's rules without its look, for your own design system. |
| `ConfirmedRecipient.checkTransaction(to:, value:, input:, onChainId:)`, `PaymentMismatch` | Whether the transaction about to be signed pays the confirmed recipient on the confirmed chain: null when it does, otherwise why not. |
| `ConfirmedRecipient.matches(address, chainId)` | The same comparison for a recipient the app extracted itself. |
| `AddressText` | The full address in groups, with optional difference highlighting. |
| `addressCharacters(address, prefixLength?, suffixLength?, compareWith?)`, `AddressCharacter` | An address's 40 characters, marked the way the card shows them. |
| `findLookalikes(candidate, others, prefixLength?, suffixLength?, source?)` | The look-alike matcher on its own, closest copy first. |
| `recipientNamedBy`, `decodeErc20Transfer` | The trust rule for one record, and its strict `transfer(address,uint256)` decoder. |
| `toChecksumAddress`, `checksumState`, `isValidChecksum`, `isEvmAddress`, `normalizeAddress` | EIP-55 and address helpers. `checksumState` separates `checksummed`, `unchecksummed` (one case throughout, nothing to verify) and `mismatch`. |
| `AddressGuardStrings` | All user-facing text, for the card and for flagged history entries. |

## What it does not do

- **Prove an address is safe.** A known recipient is one the user chose before, not a guarantee about who controls it now. A first-time recipient is not suspicious, only unverified.
- **Catch every substitution.** It catches an address that copies the ends of one the user has paid, and one caught planting a transfer. An attacker who replaces the whole address, for example clipboard malware, produces a first-time recipient: the card then asks the user to check the full address, but it cannot know it is wrong. Malware that picks the closest-looking address instead of copying the ends, as the [compromised npm packages of September 2025](https://blog.checkpoint.com/crypto/the-great-npm-heist-september-2025/) did, is caught only if it swaps the address after the user confirmed it: `checkTransaction` then reports `otherRecipient`.
- **Read the chain, or know token prices.** It judges the records the app supplies. Whether a token is real (`listedTokens`) and what amount is dust (`isDust`) are the app's to say. A wallet that keeps no history of its own sends can still use the address book and the checksum check.
- **Undo a past mistake.** Once the user has really paid a look-alike, it is a known recipient like any other, and its history entries are no longer flagged. The address it copies shows `othersShareEnds` when it is checked if the user has paid that one too, and is stopped as a look-alike of it if it is only saved. An app that learns of the mistake should leave the look-alike out of `known`.
- **Stop a determined user.** With `allowOverride`, the user can confirm after an explicit tick; without it, the app decides what happens next.
- **Store anything, call the network, or hold keys.**

## Development

```sh
cd packages/address_guard
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
flutter pub publish --dry-run
```

Tests cover the EIP-55 specification vectors, the look-alike matcher with property tests (changing any middle character always flags, changing one of the first three or last four never does), the history screen against each kind of planted transfer and the entries it must never flag, the trust rule against forged, reverted, zero-value and contract-call records, the verdict order, and the card: each verdict, a double tap, a recipient swapped while the card is open, screen-reader labels and double text size on a narrow screen. Every address in the tests is synthetic. The example app shows the whole flow with a planted look-alike; `cd example && flutter test` drives it end to end.

## License

MIT. See [LICENSE](LICENSE).

---

Maintained by [Global MPC (Mineral Project Coin)](https://globalmpc.tech). Official site: https://globalmpc.tech
