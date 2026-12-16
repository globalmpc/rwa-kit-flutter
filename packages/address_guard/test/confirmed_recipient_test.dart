import 'package:address_guard/address_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  final confirmed = ConfirmedRecipient(
    address: paid,
    chainId: 56,
    verdict: RecipientVerdict.known,
  );

  test('stores the checksummed spelling', () {
    expect(confirmed.address, toChecksumAddress(paid));
  });

  test('matches the same address on the same chain, whatever the casing', () {
    expect(confirmed.matches(paid, 56), isTrue);
    expect(confirmed.matches(toChecksumAddress(paid), 56), isTrue);
  });

  test('does not match another address, another chain, or a non-address', () {
    expect(confirmed.matches(poison, 56), isFalse);
    expect(confirmed.matches(paid, 1), isFalse);
    expect(confirmed.matches('not an address', 56), isFalse);
  });

  group('checkTransaction', () {
    PaymentMismatch? check({
      String? to = token,
      BigInt? value,
      String? input,
      int chainId = 56,
    }) => confirmed.checkTransaction(
      to: to,
      value: value ?? BigInt.zero,
      input: input ?? transferCalldata(paid, BigInt.one),
      onChainId: chainId,
    );

    test(
      'passes a native send to the confirmed address, whatever the casing',
      () {
        for (final to in [
          paid,
          toChecksumAddress(paid),
          paid.toUpperCase().replaceFirst('0X', '0x'),
        ]) {
          for (final input in ['', '0x', '0X']) {
            expect(
              check(to: to, value: BigInt.one, input: input),
              isNull,
              reason: '$to $input',
            );
          }
        }
      },
    );

    test(
      'passes a token transfer to the confirmed address on the token contract',
      () {
        expect(check(), isNull);
        expect(
          check(
            input: transferCalldata(
              paid,
              BigInt.one,
            ).toUpperCase().replaceFirst('0X', '0x'),
          ),
          isNull,
        );
        expect(check(to: toChecksumAddress(token)), isNull);
      },
    );

    test('reports a different chain first', () {
      expect(check(chainId: 1), PaymentMismatch.otherChain);
      expect(check(to: null, chainId: 1), PaymentMismatch.otherChain);
    });

    test('reports a missing or malformed recipient', () {
      expect(check(to: null), PaymentMismatch.noRecipient);
      expect(check(to: '0x12'), PaymentMismatch.noRecipient);
      expect(check(to: ''), PaymentMismatch.noRecipient);
    });

    test('reports an approval, or any other call, as not a payment', () {
      final word = paid.substring(2).padLeft(64, '0');
      final maxAllowance = 'f' * 64;
      for (final input in [
        '0x095ea7b3$word$maxAllowance', // approve(paid, max)
        '0x39509351$word$maxAllowance', // increaseAllowance(paid, max)
        '0xa22cb465$word${'0' * 63}1', // setApprovalForAll(paid, true)
        '0x23b872dd${owner.substring(2).padLeft(64, '0')}$word${'0' * 63}1', // transferFrom
        '${transferCalldata(paid, BigInt.one)}00', // a transfer with bytes after it
        '0xa9059cbb${'0' * 23}1${paid.substring(2)}${'0' * 63}1', // dirty address word
        '0xdeadbeef',
        'not calldata',
      ]) {
        expect(check(input: input), PaymentMismatch.notAPayment, reason: input);
      }
    });

    test('reports a native send that carries calldata as not a payment', () {
      expect(
        check(to: paid, value: BigInt.one, input: '0x1234'),
        PaymentMismatch.notAPayment,
      );
    });

    test('reports native value sent with a token transfer', () {
      expect(
        check(value: BigInt.one),
        PaymentMismatch.nativeValueWithTokenTransfer,
      );
    });

    test(
      'reports tokens sent to the token contract itself, whatever was confirmed',
      () {
        expect(
          check(input: transferCalldata(token, BigInt.one)),
          PaymentMismatch.paysTokenContract,
        );
        final confirmedToken = ConfirmedRecipient(
          address: token,
          chainId: 56,
          verdict: RecipientVerdict.firstTime,
        );
        expect(
          confirmedToken.checkTransaction(
            to: toChecksumAddress(token),
            value: BigInt.zero,
            input: transferCalldata(token, BigInt.one),
            onChainId: 56,
          ),
          PaymentMismatch.paysTokenContract,
        );
      },
    );

    test('reports a different recipient, native or token', () {
      expect(
        check(to: poison, value: BigInt.one, input: '0x'),
        PaymentMismatch.otherRecipient,
      );
      expect(
        check(input: transferCalldata(poison, BigInt.one)),
        PaymentMismatch.otherRecipient,
      );
      // A native send to the token contract does not pay the confirmed recipient either.
      expect(
        check(value: BigInt.one, input: '0x'),
        PaymentMismatch.otherRecipient,
      );
    });
  });

  test('refuses a non-address', () {
    expect(
      () => ConfirmedRecipient(
        address: '0x12',
        chainId: 56,
        verdict: RecipientVerdict.known,
      ),
      throwsFormatException,
    );
  });
}
