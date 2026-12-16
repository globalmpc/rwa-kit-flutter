import 'address.dart';
import 'assess.dart';
import 'known_recipients.dart';

/// Why a transaction does not pay the recipient the user confirmed, from
/// [ConfirmedRecipient.checkTransaction]. Added in 0.3.0.
enum PaymentMismatch {
  /// The transaction is for a different chain than the one the user confirmed.
  otherChain,

  /// The transaction's `to` is missing, as for a contract creation, or is not `0x` followed by 40
  /// hex characters, so nothing names a recipient.
  noRecipient,

  /// The calldata is neither empty (a native send) nor exactly `transfer(address,uint256)`. An
  /// `approve`, `setApprovalForAll`, `transferFrom` or any other call lets a contract
  /// decide where the money goes, which is not a payment to the confirmed recipient. Drainers
  /// show a send screen and ask the wallet to sign an approval.
  notAPayment,

  /// A token transfer that also sends native coin, which goes to the token contract.
  nativeValueWithTokenTransfer,

  /// A token transfer whose recipient is the token contract itself. Tokens sent there are lost:
  /// the token contract cannot send them on. Happens when the token's address is pasted as the
  /// recipient, or when a payment link is read wrongly.
  paysTokenContract,

  /// The transaction pays a different address than the one the user confirmed.
  otherRecipient,
}

/// What the user confirmed on a [RecipientConfirmCard]: one exact address on one exact chain.
///
/// Check it against the transaction just before signing with [checkTransaction]. If the address or
/// the chain changed after the user looked, for example because a field was edited or the clipboard
/// was replaced, the confirmation no longer applies and the user must confirm again.
class ConfirmedRecipient {
  /// Throws [FormatException] unless [address] is an EVM address.
  ConfirmedRecipient({
    required String address,
    required this.chainId,
    required this.verdict,
  }) : address = toChecksumAddress(address);

  /// The EIP-55 spelling of the address that was shown.
  final String address;
  final int chainId;

  /// The verdict the user saw when confirming.
  final RecipientVerdict verdict;

  /// Whether a payment to [recipient] on [onChainId] is the one the user confirmed. Casing is
  /// ignored, because it is a checksum and not part of the address.
  ///
  /// The app has to work out [recipient] from the transaction itself, and for a token payment
  /// that is the address inside the calldata, not the transaction's `to`. [checkTransaction] reads
  /// the transaction instead, and also stops an approval or a payment to the token contract.
  bool matches(String recipient, int onChainId) =>
      onChainId == chainId &&
      isEvmAddress(recipient) &&
      normalizeAddress(recipient) == normalizeAddress(address);

  /// Whether the transaction about to be signed pays this recipient on this chain, read from the
  /// transaction's own fields: [to], the native [value], the calldata [input] as `0x`-prefixed hex,
  /// and [onChainId]. Returns null when it does, and otherwise the first [PaymentMismatch] found.
  ///
  /// Two shapes pay a recipient:
  ///
  /// - a native send: empty calldata (`0x` or nothing), paying [to];
  /// - a token payment: calldata that is exactly `transfer(address,uint256)` (see
  ///   [decodeErc20Transfer]) called on the token contract [to], with no native value, paying the
  ///   address argument.
  ///
  /// Anything else is [PaymentMismatch.notAPayment], including a native send that carries
  /// calldata: a contract at [to] would run it. That is the safe mistake to make. A token transfer
  /// whose address argument is [to] itself is [PaymentMismatch.paysTokenContract], whatever was
  /// confirmed: the tokens would be lost.
  ///
  /// Only these four fields are read. Which token contract is called and the amount are not
  /// checked, so a zero amount passes, and neither is anything else the transaction carries, such
  /// as an EIP-7702 authorization list. Show the asset and the amount on the signing screen, and
  /// do not sign a payment that carries more than these fields.
  PaymentMismatch? checkTransaction({
    required String? to,
    required BigInt value,
    required String input,
    required int onChainId,
  }) {
    if (onChainId != chainId) return PaymentMismatch.otherChain;
    if (to == null || !isEvmAddress(to)) return PaymentMismatch.noRecipient;
    final contract = normalizeAddress(to);

    final String recipient;
    final calldata = input.toLowerCase();
    if (calldata.isEmpty || calldata == '0x') {
      recipient = contract;
    } else {
      final transfer = decodeErc20Transfer(calldata);
      if (transfer == null) return PaymentMismatch.notAPayment;
      if (value != BigInt.zero) {
        return PaymentMismatch.nativeValueWithTokenTransfer;
      }
      if (transfer.recipient == contract) {
        return PaymentMismatch.paysTokenContract;
      }
      recipient = transfer.recipient;
    }
    return recipient == normalizeAddress(address)
        ? null
        : PaymentMismatch.otherRecipient;
  }

  @override
  String toString() =>
      'ConfirmedRecipient($address, chain $chainId, ${verdict.name})';
}
