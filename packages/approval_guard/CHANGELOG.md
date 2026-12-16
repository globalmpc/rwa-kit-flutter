# Changelog

All notable changes to `approval_guard` are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the package follows
[Semantic Versioning](https://semver.org/).

## Unreleased

## 0.1.0 - 2026-12-12

First release.

### Added

- `findGrantsInTypedData`: reads an `eth_signTypedData_v4` request and recognises EIP-2612 `Permit`,
  DAI's `Permit`, Permit2's `PermitSingle`, `PermitBatch`, `PermitTransferFrom`,
  `PermitBatchTransferFrom` and their witness forms, and EIP-3009's `TransferWithAuthorization`,
  `ReceiveWithAuthorization` and `CancelAuthorization`, each matched on its whole type definition.
  The witness of a Permit2 witness transfer is listed as unread. A Permit2 batch with no tokens and
  any other primary type are `Unrecognised`.
- `findGrantsInCall` and `findGrantsInCalls`: read a transaction call or a `wallet_sendCalls` batch.
  `approve`, `increaseAllowance`, `increaseApproval`, `setApprovalForAll`, ERC-777
  `authorizeOperator` and Permit2's `approve` grant power; `decreaseAllowance`, `revokeOperator` and
  `setApprovalForAll(operator, false)` take it away, and an allowance increased or decreased by zero
  is left as it is (`KnownShape.unchanged`); `transfer`, `transferFrom` and calls without data move
  value. An approval of zero, by `approve` or through Permit2, is a grant, because on an ERC-721
  collection it covers token id 0. A batch is cleared only when every call is read, and
  `GrantsFound.shapes` and `Unrecognised.shapes` keep what its other calls do, such as a transfer
  next to an approval.
- `findGrantsInAuthorization`: reads an EIP-7702 authorization, including one valid on every chain,
  and one to the zero address that clears a delegation. A nonce of 2^64 - 1, which EIP-7702 skips,
  and a chain id of 2^53 or more, which a web app would already have rounded, give `Malformed`.
- `GrantCheck.digest`: the EIP-712 digest or the EIP-7702 authorization hash of what was read, for
  the app to sign, so the request shown is the request signed. `NoGrantInKnownShape.chainId` and
  `Unrecognised.chainId` name the network of a signature that grants nothing or is not read.
- A strict reader: a JSON key given twice (in text, or in a decoded map that compares keys by
  identity), a number JavaScript would round, a lone UTF-16 surrogate, a value outside its type, a
  missing field, types without `EIP712Domain`, a type name that could be read two ways (including
  one with `$`), the bare `uint` and `int`, which EIP-712 does not define, as types or as struct
  names, a domain `chainId` that is not an unsigned integer from 1 to 2^53 - 1, a domain
  `verifyingContract` that is not an address, an EIP-3009 `validAfter` after the year 9999 or a
  window no time falls in, a request too large to hash quickly (JSON text over 1,048,576 characters,
  an object with more than 256 keys, a struct type with more than 256 fields, type text over 262,144
  characters, a decoded request over 1,048,576 values or 1,048,576 characters of keys and strings,
  or more hashing work than a fixed limit), and call data no compiler writes give `Malformed`. The
  key cap holds because Dart's string hash takes no random seed: keys built to share one hash would
  make each lookup compare every earlier key. Type references are followed and hex is read without
  recursion or regular expressions, so long chains of types and megabytes of call data never
  overflow the stack, not even in a background isolate.
- `GrantNotice`: a Material card that shows each grant (who, which token, how much, with the exact
  number under "No limit", how long, and for a signature, until when it can be used and which
  network it names) with every address in full, left to right, and read group by group by screen
  readers. A time shows its seconds when it has any, as an EIP-3009 authorization can be usable for
  two seconds. For a batch, it also shows what the other calls do, such as a transfer. It shows up
  to 20 grants (`maxGrantsShown`), as thousands would hold up the app, those with no limit first,
  then the largest, so small grants put before a large one cannot push it off the card, and says how
  many more there are and how many of those have no limit. Without `formatAmount`, the number of an
  `approve` or a Permit2 grant says it can be a token ID on an NFT contract. A signature that grants
  nothing or is not read shows its network too. `ApprovalGuardStrings` holds every text.
- `granteeCode` and `granteeCodesFor`: an ordinary account, a contract or a delegated account, from
  the app's own `eth_getCode`. `granteeCodesFor` looks up the grantees the card shows, each address
  once, all at the same time, so a request of thousands of grants costs at most 20 calls. The
  recipient of a transfer authorization that is an ordinary account is described as paid, not as
  given access. For a delegation bound to one network, the card says when the delegate has no code
  yet, so that code placed there later would run as the account, and when it delegates in turn, so
  that nothing would run. For one valid on every network, and for a signature that names no network,
  it says nothing about the code, which can differ from one network to another.
