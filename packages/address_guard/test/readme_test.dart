import 'dart:io';
import 'dart:typed_data';

import 'package:address_guard/address_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wallet/wallet.dart';
import 'package:web3dart/web3dart.dart';

import 'support.dart';

// The snippets in the README's "Before signing" section, compiled and run. The request helpers
// below and the body of each function hold one snippet each, exactly as the README prints it,
// between dart format markers so the formatter keeps the README's layout. The first test fails
// when a snippet and its copy here differ.

PaymentMismatch? checkWeb3dartTransaction(
  ConfirmedRecipient? confirmed,
  Transaction tx,
  int chainId,
) {
  // dart format off
  final mismatch = confirmed?.checkTransaction(
    to: tx.to?.with0x, // not tx.to.toString(), which leaves out the 0x
    value: tx.value?.getInWei ?? BigInt.zero,
    input: tx.data == null ? '0x' : bytesToHex(tx.data!, include0x: true),
    onChainId: chainId,
  );
  // dart format on
  return mismatch;
}

// dart format off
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
// dart format on

PaymentMismatch? checkSendTransactionRequest(
  ConfirmedRecipient? confirmed,
  Map<String, Object?> params,
  String chain,
) {
  // dart format off
  final to = params['to'];
  final mismatch = confirmed?.checkTransaction(
    to: to is String ? to : null, // anything else is refused as noRecipient
    value: quantity(params['value']),
    input: calldata(params),
    onChainId: int.parse(chain.split(':').last),
  );
  // dart format on
  return mismatch;
}

String? recipientOfDappRequest(
  Map<String, Object?> params,
  Iterable<KnownRecipient> known,
  Iterable<PoisoningSuspect> suspects,
) {
  // dart format off
  final to = params['to'];
  final data = calldata(params); // throws unless the request carries one calldata string
  final recipient = data == '' || data == '0x'
      ? (to is String ? to : null) // a native send
      : decodeErc20Transfer(data)?.recipient; // null for anything but a plain transfer
  if (recipient == null) {
    // Not a payment: an approve, a setApprovalForAll or any other contract call. This package
    // does not judge those, so never present the request as a payment to a checked recipient.
  } else {
    // ignore: unused_local_variable
    final check = assessRecipient(recipient, known: known, suspects: suspects);
    // Show the card for check. Its onConfirm hands over a ConfirmedRecipient: sign only if
    // confirmed.checkTransaction on this request, as above, returns null.
  }
  // dart format on
  return recipient;
}

/// Calldata for `approve(spender, max)`.
String approveCalldata(String spender) =>
    '0x095ea7b3${'0' * 24}${spender.substring(2).toLowerCase()}${'f' * 64}';

/// The lines of each dart code block in [lines], trimmed.
List<List<String>> dartBlocks(List<String> lines) {
  final blocks = <List<String>>[];
  List<String>? block;
  for (final line in lines) {
    if (block == null) {
      if (line == '```dart') block = [];
    } else if (line == '```') {
      blocks.add(block);
      block = null;
    } else {
      block.add(line.trim());
    }
  }
  return blocks;
}

/// Whether [run] appears in [lines] as consecutive lines.
bool containsRun(List<String> lines, List<String> run) {
  for (var start = 0; start + run.length <= lines.length; start++) {
    var matched = 0;
    while (matched < run.length && lines[start + matched] == run[matched]) {
      matched++;
    }
    if (matched == run.length) return true;
  }
  return false;
}

void main() {
  final confirmed = ConfirmedRecipient(
    address: paid,
    chainId: 56,
    verdict: RecipientVerdict.known,
  );

  test('the README prints the snippets run here', () {
    final readme = File('README.md').readAsLinesSync();
    final start = readme.indexOf('## Before signing');
    expect(start, isNot(-1));
    final end = readme.indexWhere((line) => line.startsWith('## '), start + 1);
    final snippets = dartBlocks(readme.sublist(start, end));
    expect(snippets, hasLength(4));

    // Indentation and analyzer ignore comments are the only differences allowed.
    final source = File('test/readme_test.dart')
        .readAsLinesSync()
        .map((line) => line.trim())
        .where((line) => !line.startsWith('// ignore:'))
        .toList();
    for (final snippet in snippets) {
      expect(containsRun(source, snippet), isTrue, reason: snippet.first);
    }
  });

  group('web3dart 3', () {
    PaymentMismatch? check(Transaction tx, {int chainId = 56}) =>
        checkWeb3dartTransaction(confirmed, tx, chainId);

    final transfer = hexToBytes(transferCalldata(paid, BigInt.one));

    test('a native send to the confirmed address passes', () {
      final tx = Transaction(
        to: EthereumAddress.fromHex(paid),
        value: EtherAmount.fromInt(EtherUnit.wei, 5),
      );
      expect(check(tx), isNull);
    });

    test('toString leaves out the 0x, so the snippet reads with0x', () {
      final to = EthereumAddress.fromHex(paid);
      expect(to.with0x, paid);
      expect(to.toString(), isNot(startsWith('0x')));
      expect(
        confirmed.checkTransaction(
          to: to.toString(),
          value: BigInt.zero,
          input: '0x',
          onChainId: 56,
        ),
        PaymentMismatch.noRecipient,
      );
    });

    test('a token transfer is read from the calldata bytes', () {
      final tx = Transaction(
        to: EthereumAddress.fromHex(token),
        data: transfer,
      );
      expect(check(tx), isNull);
    });

    test('an approve is not a payment', () {
      final tx = Transaction(
        to: EthereumAddress.fromHex(token),
        data: hexToBytes(approveCalldata(paid)),
      );
      expect(check(tx), PaymentMismatch.notAPayment);
    });

    test('native coin sent along with a token transfer is caught', () {
      final tx = Transaction(
        to: EthereumAddress.fromHex(token),
        value: EtherAmount.fromInt(EtherUnit.wei, 1),
        data: transfer,
      );
      expect(check(tx), PaymentMismatch.nativeValueWithTokenTransfer);
    });

    test('a contract creation names no recipient', () {
      expect(
        check(Transaction(data: Uint8List(1))),
        PaymentMismatch.noRecipient,
      );
    });

    test('a transaction for another chain is caught', () {
      final tx = Transaction(to: EthereumAddress.fromHex(paid));
      expect(check(tx, chainId: 1), PaymentMismatch.otherChain);
    });
  });

  group('eth_sendTransaction', () {
    PaymentMismatch? check(
      Map<String, Object?> params, {
      String chain = 'eip155:56',
    }) => checkSendTransactionRequest(confirmed, params, chain);

    test('a native send with a hex value passes', () {
      expect(check({'to': paid, 'value': '0x5'}), isNull);
    });

    test('a token transfer passes, its calldata in data or input', () {
      final transfer = transferCalldata(paid, BigInt.one);
      expect(check({'to': token, 'value': '0x', 'data': transfer}), isNull);
      expect(check({'to': token, 'input': transfer}), isNull);
    });

    test('data and input that agree pass, whatever their casing', () {
      final transfer = transferCalldata(paid, BigInt.one);
      final params = {
        'to': token,
        'data': transfer,
        'input': transfer.toUpperCase(),
      };
      expect(check(params), isNull);
    });

    test(
      'calldata that is not a string throws instead of reading as a send',
      () {
        expect(() => check({'to': paid, 'data': 12345}), throwsFormatException);
        expect(
          () => check({'to': paid, 'input': <String, Object?>{}}),
          throwsFormatException,
        );
        expect(
          () => check({'to': paid, 'data': 12345, 'input': '0x'}),
          throwsFormatException,
        );
      },
    );

    test(
      'data and input that differ throw, whichever one the wallet signs',
      () {
        final params = {
          'to': token,
          'data': transferCalldata(paid, BigInt.one),
          'input': transferCalldata(poison, BigInt.one),
        };
        expect(() => check(params), throwsFormatException);
        expect(
          () => check({
            'to': paid,
            'data': '0x',
            'input': approveCalldata(poison),
          }),
          throwsFormatException,
        );
      },
    );

    test('an approve is not a payment', () {
      expect(
        check({'to': token, 'input': approveCalldata(paid)}),
        PaymentMismatch.notAPayment,
      );
    });

    test('a value that is not hex throws instead of reading as zero', () {
      expect(() => check({'to': paid, 'value': 5}), throwsFormatException);
    });

    test('a to that is not a string names no recipient', () {
      expect(check({'to': 42}), PaymentMismatch.noRecipient);
    });

    test('the chain is read from its eip155 name', () {
      expect(
        check({'to': paid}, chain: 'eip155:1'),
        PaymentMismatch.otherChain,
      );
    });
  });

  group('a dApp-started payment', () {
    final known = [KnownRecipient(paid, RecipientProvenance.sentByOwner)];
    String? recipient(Map<String, Object?> params) =>
        recipientOfDappRequest(params, known, const []);

    test('a native send names its to', () {
      expect(recipient({'to': paid}), paid);
      expect(recipient({'to': paid, 'data': ''}), paid);
      expect(recipient({'to': paid, 'input': '0x'}), paid);
    });

    test('a token transfer names the address in its calldata', () {
      final params = {'to': token, 'data': transferCalldata(paid, BigInt.one)};
      expect(recipient(params)?.toLowerCase(), paid);
    });

    test('an approve or a to that is not a string names no recipient', () {
      expect(recipient({'to': token, 'data': approveCalldata(paid)}), isNull);
      expect(recipient({'to': 42}), isNull);
    });

    test('calldata that cannot be read throws instead of naming the to', () {
      expect(
        () => recipient({'to': paid, 'data': 12345}),
        throwsFormatException,
      );
      expect(
        () => recipient({
          'to': paid,
          'data': '0x',
          'input': approveCalldata(poison),
        }),
        throwsFormatException,
      );
    });
  });
}
