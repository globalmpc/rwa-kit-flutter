# approval_guard

See what a signing request lets someone do with a Flutter wallet's tokens, before the user signs.

`approval_guard` reads the requests a dApp sends a wallet (EIP-712 typed data, transactions, `wallet_sendCalls` batches and EIP-7702 authorizations) and says, in plain words, who would get power over which tokens, how much, and for how long. For a signature it also gives the exact hash to sign, computed from the request it read, so what the user saw is what they sign. It is pure Dart plus one Material card: no native code, no network calls of its own, no keys and no storage.

```sh
flutter pub add approval_guard
```

## The problem: one signature hands over the tokens

An ERC-20 `permit` is a signature, not a transaction. It costs nothing, it does not appear in the account's history when signed, and whoever holds it can submit it later to give themselves an allowance and empty the account. Permit2, DAI's permit and EIP-3009 transfer authorizations work the same way, and since Pectra an EIP-7702 authorization hands an account's whole balance to another contract's code. A wallet that shows these requests as raw JSON leaves the user to read field names and long numbers.

- Scam Sniffer counted $83.85 million lost to wallet-drainer phishing in 2025, across 106,106 victims ([Decrypt, 9 February 2026](https://decrypt.co/357450/signature-phishing-up-200-as-january-losses-pass-6m)).
- Among incidents over $1 million in 2025, "Permit-based attacks accounted for 38% of losses". The largest single theft of the year, $6.5 million in September, "involved a malicious Permit signature", and two EIP-7702 cases in August cost $2.54 million ([Cointelegraph, 3 January 2026](https://cointelegraph.com/news/crypto-phishing-losses-fell-83-percent-2025-wallet-drainers)).
- In January 2026 one wallet lost $3.02 million "through a permit and increaseAllowance attack involving SLV and XAUt tokens"; XAUt is a gold-backed token ([Decrypt, 9 February 2026](https://decrypt.co/357450/signature-phishing-up-200-as-january-losses-pass-6m)).
- In December 2025 a wallet owner lost more than $440,000 in USDC after signing one malicious permit ([Decrypt, 9 December 2025](https://decrypt.co/351651/what-a-440000-hack-shows-about-the-rising-threat-of-ethereum-permit-scams)).

Real-world asset tokens and stablecoins are ERC-20 tokens, and many support `permit`, so the same signature moves them.

## What this package does

- Reads `eth_signTypedData_v4` requests and recognises EIP-2612 `Permit`, DAI's `Permit`, Permit2's `PermitSingle`, `PermitBatch`, `PermitTransferFrom`, `PermitBatchTransferFrom` and their witness forms, and EIP-3009's `TransferWithAuthorization`, `ReceiveWithAuthorization` and `CancelAuthorization`. A shape is matched on its whole type definition, not its name: a struct called `Permit` with one field more is not read as a permit. In a witness form, such as a UniswapX order, the tokens are read but the witness is not, and it is listed as unread.
- Reads transaction calls: `approve`, `increaseAllowance`, `increaseApproval`, `setApprovalForAll`, ERC-777 `authorizeOperator`, Permit2's `approve`, and the calls that take power away or only move tokens.
- Reads `wallet_sendCalls` batches call by call, keeping what each call does, so a transfer batched with an approval is still shown, and EIP-7702 authorizations, including one valid on every chain.
- Computes the EIP-712 digest and the EIP-7702 authorization hash from what it read. They match viem's for every shape in the tests.
- Refuses requests that two wallets could read in two ways: a JSON key given twice, a number large enough for JavaScript to round, a lone UTF-16 surrogate, typed data without `EIP712Domain` in its types, a `$` in a type name, the bare `uint` and `int` as types or as struct names (EIP-712 has no such aliases, and viem refuses them), call data no compiler writes. Also refuses an EIP-3009 authorization whose window no time falls in, and an EIP-7702 authorization whose chain id is 2^53 or more, which a web app would already have rounded. Also refuses requests too large to read quickly: JSON text over 1,048,576 characters, an object with more than 256 keys or a struct type with more than 256 fields (Dart's string hash takes no random seed, so keys built to share one hash would make each lookup slow), or more hashing work than a fixed limit, which a Seaport bulk listing of 512 orders uses less than half of. A request passed already decoded is refused above 1,048,576 values, 1,048,576 characters of keys and strings, or 256 keys in one map, each list, map and string counted at every place it appears, as JSON text would repeat it, and so is one with a key given twice, which a map built with `Map.identity` can hold.
- Never calls a request safe. A request it cannot read is `Unrecognised`, not cleared.
- Shows the result on `GrantNotice`, with every address in full.

## Read a request

Each wallet method has its function. All of them return a `GrantCheck`.

```dart
import 'package:approval_guard/approval_guard.dart';

// eth_signTypedData_v4: params are [address, typedData], typedData as JSON text.
final typed = findGrantsInTypedData(params[1] as String);

// eth_sendTransaction: the call's to and data. A request may carry the call data as input
// instead of data, and a signer may read either: read whichever is present, and refuse a request
// that carries both with different values.
final data = tx['data'] as String?;
final input = tx['input'] as String?;
if (data != null && input != null && data.toLowerCase() != input.toLowerCase()) {
  throw ArgumentError('data and input differ'); // reject the request
}
final call = findGrantsInCall(to: tx['to'] as String?, input: data ?? input ?? '0x');

// wallet_sendCalls (EIP-5792): every call of the batch.
final batch = findGrantsInCalls([
  for (final item in request['calls'] as List)
    EvmCall(to: item['to'] as String?, input: item['data'] as String? ?? '0x'),
]);

// An EIP-7702 authorization the app is about to sign.
final authorization = findGrantsInAuthorization(chainId: 56, address: delegate, nonce: nonce);
```

Pass typed data as the JSON text the dApp sent when you have it. It is read more strictly than `jsonDecode` reads it, and within limits: `jsonDecode` has none, and text built for it can take it many seconds. A map already decoded is accepted too, but by then a large number may have been rounded, so such numbers give `Malformed`.

The request must list `EIP712Domain` in its types, as viem and ethers do when they send one. Without it, libraries derive the domain type in different ways and sign different digests, so such a request is `Malformed`.

Real requests read in milliseconds; a Seaport bulk listing of 512 orders takes about a third of a second on a laptop. A request built to be slow ends within about a second and a half on a laptop, longer on a phone. To keep your interface responsive whatever a site sends, read requests in a background isolate:

```dart
import 'dart:isolate';

final check = await Isolate.run(() => findGrantsInTypedData(text));
```

```dart
switch (check) {
  case GrantsFound(:final grants):
    for (final grant in grants) {
      grant.kind;        // GrantKind.permit, .approve, .delegation, ...
      grant.grantee;     // who gets the power, lower case
      grant.token;       // whose tokens, or null for the whole account
      grant.amount;      // in the token's smallest unit, null for every token
      grant.unlimited;   // the largest amount, or every token
      grant.term;        // until revoked, until expiry, one block, one transfer
      grant.usableUntil; // until when the signature can be submitted
    }
  case NoGrantInKnownShape(:final shapes):  // a payment, a transfer, a revoke
  case Unrecognised(:final unread):         // a shape this package does not read
  case Malformed(:final problem):           // do not sign
}
```

## Sign what was shown

For typed data and an EIP-7702 authorization, `check.digest` is the 32-byte hash the signature is made over. Sign it as it is, with no further hashing and no message prefix:

```dart
import 'package:web3dart/web3dart.dart' as web3;

final digest = check.digest!;
// web3dart's sign() takes a hash. Credentials.signToEcSignature() hashes its input first, which
// would sign something else.
final signature = web3.sign(web3.hexToBytes(digest), key.privateKey);
```

If your signer computes its own EIP-712 hash, compare it with `check.digest` before signing, and refuse on a difference.

## Show it

`GrantNotice` is a Material card for your signing sheet, above your own Sign and Reject buttons.

```dart
GrantNotice(
  check: check,
  // A name you know for an address: a token, a protocol, a contact. Shown under the address.
  nameOf: (address) => tokenSymbols[address] ?? savedContacts[address],
  // The amount in the token's own units, when you know its decimals.
  formatAmount: (token, amount) => formatUnits(token, amount),
  // What sits at each grantee's address, looked up with granteeCodesFor below.
  granteeCodes: codes,
)
```

For each grant, up to 20 (`maxGrantsShown`), it shows who gets access, the token, the amount (in red when there is no limit, with the exact number under it), how long the access lasts, and, for a signature, until when it can be used and the network it names, or that it names none. Grants with no limit come first, then the largest amounts (in smallest units, as the package does not know each token's decimals), so small grants put before a large one cannot push it off the card, and a line says how many more the request gives and how many of those have no limit. The card is not the whole request: decide on every grant in `GrantsFound.grants`, such as asking again for one with no limit, not on what the card shows. A time shows its seconds when it has any, as an EIP-3009 authorization can be usable for two seconds. For a batch, the card also shows what the other calls do, such as a transfer. A signature that grants nothing, such as a revoke or a cleared delegation, or that this package does not read, shows its network too. A transaction's network is the one your app sends it on. Addresses are shown in full in their EIP-55 form, in groups of four, left to right in every language, never shortened. A screen reader reads them group by group.

`granteeCodesFor` tells an ordinary account from a contract for each grantee the card shows, with the app's own `eth_getCode` on the network the request names. It looks up each address once, all at the same time, and only for the grants the card shows, so a request that names thousands of grants, or one grantee thousands of times, costs at most 20 calls; pass the card's `maxGrantsShown` if you change it. `granteeCode` looks up one address. Protocols that ask for allowances use contracts, so an allowance to an ordinary account deserves a second look. The recipient of a transfer authorization is paid once, so for one that is an ordinary account the card says the payment goes to whoever holds its key, not that it gets access. For a delegation bound to one network, the card says when the delegate has no code yet, so that code placed there later would run, and when it delegates in turn, so that nothing would run. For a delegation valid on every network, or a signature that names no network, it says nothing about the code, which can differ from one network to another, and `granteeCodesFor` does not look it up:

```dart
// getCode: your client's eth_getCode at the latest block, completing with the code as 0x-hex.
// One call per grantee the card shows, so at most 20, however large the request is.
final codes = await granteeCodesFor(check, getCode);
```

## The results

| Result | Means | What to do |
|---|---|---|
| `GrantsFound` | The request gives someone power over the user's tokens. | Show every grant (the card shows 20, those with no limit first, then the largest, and says how many more and how many of those have no limit). In a batch, `shapes` says what the other calls do, such as a transfer, and the card shows it. Consider an extra confirmation for `unlimited` grants, delegations and grants to an ordinary account, decided on all of `grants`, not on the grants the card shows. |
| `NoGrantInKnownShape` | A payment, a token transfer, a revoke, an allowance increased or decreased by zero or a cleared delegation. Nobody gets new power. | Show it. It says nothing about whether the recipient can be trusted. |
| `Unrecognised` | Not a shape this package reads, so it may grant anything. | Warn. A signature can grant power in shapes no list covers. In a batch, `shapes` says what the calls that were read do. |
| `Malformed` | Unreadable, readable in two ways, or too large to read quickly. | Do not sign it. |

## What counts as unlimited

`unlimited` is true when the amount is at least half the largest value its field holds (2^255 for a 256-bit field, 2^159 for Permit2's 160-bit one), which is more than any token's supply, and for grants that cover every token: `setApprovalForAll`, ERC-777 operators, DAI's permit and EIP-7702 delegations. The card still shows the exact number under "No limit": on an ERC-721 contract, `approve`'s number is a token id.

## Text and languages

Every text of the card is in `ApprovalGuardStrings`. Replace any of them to translate or reword; texts that carry a value are functions.

```dart
GrantNotice(
  check: check,
  strings: ApprovalGuardStrings(
    titleGrants: 'Esta solicitud da acceso a tus tokens',
    network: (chainId) => chainId == 0 ? 'Todas las redes' : 'Red $chainId',
  ),
)
```

Dates are formatted with the app's `MaterialLocalizations`, in the device's time zone.

## API

| Name | What it does |
|---|---|
| `findGrantsInTypedData(typedData)` | Reads an `eth_signTypedData_v4` request, as JSON text or decoded. |
| `findGrantsInCall(to:, input:)` | Reads one transaction call. |
| `findGrantsInCalls(calls)` | Reads a batch of `EvmCall`s, such as `wallet_sendCalls`. |
| `findGrantsInAuthorization(chainId:, address:, nonce:)` | Reads an EIP-7702 authorization. |
| `GrantCheck` | `GrantsFound`, `NoGrantInKnownShape`, `Unrecognised` or `Malformed`, with `digest` for signatures. |
| `TokenGrant`, `GrantKind`, `GrantTerm`, `KnownShape` | What a grant gives, to whom, for how long. |
| `GrantNotice` | The Material card. |
| `granteeCode(address, getCode)` | Account, contract or delegated account, from the app's `eth_getCode`. |
| `ApprovalGuardStrings` | Every text, with English defaults. |
| `permit2Address` | The Permit2 contract's address. |

## What it does not do

- It does not simulate. It reads the request, not what the contract will do with it: a call this package does not list, such as a router's `multicall`, is `Unrecognised`, even if it would grant an allowance inside.
- It does not read NFT marketplace orders (Seaport, Blur), `personal_sign` or `eth_sign`. Those are `Unrecognised`, or `Malformed` when too large to read quickly, or out of its scope.
- It does not judge sites or addresses. Pair it with a phishing list or your own allowlist; `nameOf` shows what you know.
- It does not show allowances the user already gave, and does not revoke them.
- It does not decide. The card has no buttons; your sheet keeps Sign and Reject, and the user can still sign.
- It does not know token decimals or standards. Amounts are in smallest units unless `formatAmount` formats them. On an ERC-721 contract, `approve`'s number is a token id, and a Permit2 amount caps the token ids that can be moved, because Permit2 moves any token with `transferFrom`; without `formatAmount`, the card says so beside those numbers, and a token id of 2^255 or more shows under "No limit". So an approval of zero, direct or through Permit2, is shown as a grant, not a revoke: there it covers token id 0. A Permit2 batch with no tokens is `Unrecognised`.
- It reads EVM requests only.

## Development

```sh
cd packages/approval_guard
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
flutter pub publish --dry-run
```

Tests cover the EIP-712 digest against viem for every shape read (the mail example's digest is the one in the EIP-712 specification), including nested and fixed arrays, negative integers and Unicode; the EIP-7702 hash against viem, including the largest nonce EIP-7702 accepts, 2^64 - 2, and chain id zero; each shape and its look-alikes; every refusal of the strict JSON reader, and requests viem and this package would hash differently, which are refused; random JSON against `jsonDecode`; thousands of altered requests and random call data, which must never fail with anything but a result; requests built to take minutes to hash, as JSON text and already decoded, which must end within seconds; megabytes of call data; chains of thousands of types, in a background isolate too; and the card: each result, names and formatted amounts, the seconds of a short window, the other calls of a batch, grants with no limit or a large amount put after 20 small ones, a right-to-left app and screen-reader labels; and the lookups of `granteeCodesFor`, one per grantee shown, for a batch of 5,000 grants too. Every address in the tests is synthetic, except well-known token contracts, Permit2 and the EIP-712 specification's mail example. The example app shows six requests, from an unlimited permit to a malformed one; `cd example && flutter test` drives it.

## License

MIT. See [LICENSE](LICENSE).

---

Maintained by [Global MPC (Mineral Project Coin)](https://globalmpc.tech). Official site: https://globalmpc.tech
