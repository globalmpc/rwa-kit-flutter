# Changelog

All notable changes to `address_guard` are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the package follows
[Semantic Versioning](https://semver.org/).

## Unreleased

## 0.3.0 - 2026-12-12

The check before signing reads the transaction itself. A look-alike saved in the address book is
stopped even after the planted transfer it was copied from has left the screened history.

### Changed

- `assessRecipient`: an address that is only saved (`RecipientProvenance.confirmedByUser`) and
  imitates another known recipient is a `lookalike`, no longer `known`, also when no suspect from
  `screenHistory` names it. Copying a look-alike from the history into the address book is how the
  attack succeeds, and the planted transfer that showed it may be older than the rows the app
  screens, which until now let the saved copy through with one tap. A recipient the user has paid
  still outranks resemblance and still reports `othersShareEnds`. Two saved addresses that share
  their ends stop each other until the user removes the wrong one. The same input can get a
  stricter verdict than in 0.2, hence the minor version.
- README: step 5 of "Check a recipient" uses `checkTransaction`, and a "Before signing" section
  explains each mismatch and maps the fields of a web3dart 3 `Transaction` and of an
  `eth_sendTransaction` request, and shows how to judge a payment a dApp asks the wallet to sign.
  It now says that Etherscan serves BNB Smart Chain on paid plans only, why the minimums are best
  left unset (a recipient paid below them gets no look-alike alarm either), that a scanned `0X`
  prefix must be turned back to `0x`, and that addresses drawn with `addressCharacters` must run
  left to right.
- Example: the "Ready to sign" line checks the transaction with `checkTransaction`.

### Added

- `ConfirmedRecipient.checkTransaction` and `PaymentMismatch`: whether the transaction about to be
  signed pays the confirmed recipient on the confirmed chain, read from its `to`, native value and
  calldata instead of a recipient the app extracted by hand. Returns null when it does. Otherwise
  it names the first mismatch: another chain, no recipient, a call that is not a payment (an
  `approve` or any calldata other than an exact `transfer(address,uint256)`), native
  value sent with a token transfer, tokens sent to the token's own contract, or another recipient.
  A native send carrying calldata counts as not a payment. The token contract and the amount are
  not checked. `matches` is unchanged.

### Fixed

- `screenHistory` compares each counterparty only with the known recipients that share its
  opening characters, instead of with every one of them. With 2,000 known recipients and 10,000
  history rows from different senders it took about 22 seconds in the test VM, long enough to
  freeze the app on the accounts attackers target most; it now takes about 60 milliseconds. The
  results are the same.
- `AddressText`, and so the confirm card, lays the address out left to right in a right-to-left
  app. Before, `0x` stood on the right and the groups of four ran in reverse order.

## 0.2.2 - 2026-12-01

### Changed

- README: shorter maintainer line.

## 0.2.1 - 2026-11-20

Less wiring between a wallet and the checks, and the confirm step in any design system.

### Added

- `sentTransactionFromExplorer` and `historyTransferFromExplorer`, with `ExplorerList`: the rows of
  an Etherscan-compatible account API (Etherscan API V2, Blockscout) as `SentTransaction` and
  `HistoryTransfer`. Only a `txlist` row can become a `SentTransaction`: a `tokentx` row, whose
  sender comes from a `Transfer` log that anyone can forge, throws `ArgumentError`, so the mistake
  the README warns about cannot be made by accident. `historyTransferFromExplorer` keeps zero-value
  and counterfeit-token rows, reads every `txlist` row as a native transfer (the account's own
  contract calls cannot raise an alarm, a look-alike's transaction to it is screened, a failed one
  moved nothing), keeps NFT rows (with a count as the amount) so their senders are screened too, and
  throws for a row read as the wrong list, internal-transaction rows included. A transaction counts
  as succeeded only with `isError` `"0"` and `txreceipt_status` `"1"`; an empty status is not
  success. A `txlist` row with a missing or malformed field, a missing `nonce` included, returns
  null; a history row is dropped only when it has no readable sender, recipient or amount.
- `RecipientConfirmBuilder`, `RecipientConfirmState` and `RecipientAcknowledgement`: the confirm
  card's rules without its look, for wallets with their own design system. It needs no Material
  ancestor or theme. The callbacks it hands out belong to the state they came with:
  once the check, the chain or `allowOverride` changes, a copy kept from before does nothing, so
  a sheet left open on an earlier recipient cannot confirm the current one. An app can build a
  `RecipientConfirmState` directly to test its own step.
- `addressCharacters` and `AddressCharacter`: an address's 40 characters, marked the way the card
  shows them.
- `strings.acknowledgement(...)`, the tick text for a `RecipientAcknowledgement`. It is an
  extension (`AddressGuardStringsAcknowledgement`), so a class that implements
  `AddressGuardStrings` keeps compiling.

### Changed

- `RecipientConfirmCard` is drawn on `RecipientConfirmBuilder`, so the two cannot follow different
  rules. Its constructor is unchanged, and so is what it shows for any check `assessRecipient`
  returns. A change in the known recipient's label, printed next to the address, now also clears
  the tick. A hand-built `RecipientCheck` with a look-alike that is not an address now fails when
  the card is built, not only when that look-alike is among the three shown.

## 0.2.0 - 2026-11-12

Matches look-alikes the way attackers make them, and marks the planted transfers in the
account's history. Based on the USENIX Security 2025 measurement of 270 million poisoning
transfers ([Tsuchiya et al.](https://www.usenix.org/system/files/usenixsecurity25-tsuchiya.pdf))
and the 2025 study of 53 wallets under address poisoning
([Guan and Li](https://arxiv.org/abs/2508.12107)).

### Added

- `screenHistory`: the entries of the account's activity list that look like poisoning, so the
  wallet can hide or mark them before the user copies an address from there. An entry is a suspect
  when its counterparty imitates a known recipient and the owner has not paid it. Each suspect names the
  addresses it imitates and its `PoisoningSign`s: `zeroValue`, `dust` (through the app's
  `isDust`), `unlistedToken` (a token missing from the app's `listedTokens`, as counterfeit tokens
  are) and `namesOwnerAsSender` (a token record that shows the owner paying the look-alike;
  never for the native coin, whose sender cannot be forged). A native send from the owner is
  never a suspect, for the same reason. It reads the untrusted data that `deriveKnownRecipients`
  refuses, and can only raise an alarm with it, never make an address known. A counterparty only
  in the address book is still flagged, since saving the copied look-alike is how the attack
  succeeds; two saved addresses that resemble each other flag each other. Entries with a malformed sender, recipient or amount are skipped; a malformed token field
  still raises the alarm, as an unlisted token. A `listedTokens` entry that is not an address
  throws, since a mistyped list would call every real token fake.
- `HistoryTransfer`, `PoisoningSuspect` and `PoisoningSign`.
- `assessRecipient(suspects: ...)`: what `screenHistory` flagged. A candidate that planted an entry
  is a `lookalike` with the new reason `RecipientReason.plantedInHistory`, and the addresses it
  imitates are on the card, even when its ends do not match the window here and even when it is
  in the address book. Only a recipient the owner has really paid still wins.
- `LookalikeMatch.sharedLength`: how many characters a look-alike shares at the ends.
- `AddressGuardStrings`: `reasonPlantedInHistory`, `historyWarning`, a sentence
  for each sign, and `sign(PoisoningSign)`.
- The example app has an activity list with the two planted entries flagged.

### Changed

- **Breaking:** the default `prefixLength` is three characters instead of four
  (`defaultPrefixLength`). Measured look-alikes start at three shared characters at the start and
  four at the end and go up to 20 in all; 0.1.0 required four at the start, so a three-and-four
  look-alike passed as a first-time recipient. The lengths were already minimums and still are.
  Pass `prefixLength: 4` to keep the 0.1.0 behaviour.
- **Breaking:** `LookalikeMatch.prefix` and `suffix` hold every shared character, not only the
  window, and the middles are what lies between them. Matches come closest copy first.
- **Breaking:** `RecipientReason` has a new value, `plantedInHistory`. A `switch` over it needs a
  case for it. A lookalike verdict still always comes with `lookalikes` to show.
- `RecipientConfirmCard` and `AddressText` set in bold everything after the first three
  characters by default (was four), the new window, for known and first-time recipients too.
- `RecipientConfirmCard` also clears a tick when the check's reasons change, such as learning that
  the address was planted, and sets in bold the characters between the ends a look-alike really
  shares, not only the minimum window.
- README: a without-and-with figure and an eight-step walkthrough, in the style of the other
  globalmpc packages, lead the page. The still hero image stays in the repository, because the
  0.1.0 page on pub.dev links to it.

## 0.1.0 - 2026-10-30

First release.

### Added

- `deriveKnownRecipients`: the recipients an account has really chosen to pay, from the transactions
  it signed. A recipient counts only from a successful transaction whose own `from` is the account
  and whose signed data names it: a native send, or a direct `transfer(address,uint256)` call, with
  a non-zero amount. Transfers into the account, token `Transfer` logs, `transferFrom`, `approve`
  and other contract calls never count, so a look-alike planted in the history cannot become a known
  recipient.
- `KnownRecipient` with `RecipientProvenance.sentByOwner` and `confirmedByUser`, for the app's
  address book.
- `assessRecipient`: one verdict of `known`, `firstTime`, `lookalike`, `invalid` or `badChecksum`,
  with the reasons in order and the look-alike evidence. An exact known match outranks resemblance;
  a look-alike outranks a checksum complaint; a known address with altered casing is `badChecksum`.
  A saved address the user has not paid is reported as `savedRecipient`, so the card never says it
  was paid. An address that is both paid and saved is reported with its address-book label. Other
  rows of a payout list can be passed as `batch`; a batch match flags a look-alike but never makes
  an address known, and a batch row that is not an address is skipped.
- `findLookalikes`: same first and last characters (four and four by default), different middle,
  compared without regard to case. A window that leaves no middle is refused.
- `RecipientConfirmCard`: the full address in groups of four with the middle in bold, every
  character that differs from the imitated address highlighted, the reasons and the network, and a
  confirm button that depends on the verdict. A look-alike or an altered address cannot be confirmed
  unless `allowOverride` is set; a first-time recipient needs the user to tick that they checked the
  full address. A change in the recipient, its verdict, what it imitates, the chain or
  `allowOverride` clears the tick, and a double tap confirms once. Screen readers hear the address
  spelled out in groups.
- `ConfirmedRecipient.matches`, to check a transaction against what the user confirmed just before
  signing.
- `AddressText`, `AddressGuardStrings` for translated text, and the EIP-55 helpers
  `toChecksumAddress`, `checksumState`, `isValidChecksum`, `isEvmAddress` and `normalizeAddress`.
  All lower case and all capitals carry no checksum (EIP-55) and are `unchecksummed`, not an error.
