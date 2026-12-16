import 'dart:convert';

import 'package:approval_guard/approval_guard.dart';
import 'package:flutter/material.dart';

void main() => runApp(const ExampleApp());

// Synthetic addresses, not anyone's account.
const _user = '0x1111111111111111111111111111111111111111';
const _stranger = '0x2222222222222222222222222222222222222222';
const _router = '0x4444444444444444444444444444444444444444';
const _token = '0x3333333333333333333333333333333333333333';

/// The requests a dApp might send, as a wallet receives them.
final Map<String, GrantCheck Function()> samples = {
  'Permit, no limit': () => findGrantsInTypedData(
    jsonEncode({
      'types': {
        'EIP712Domain': [
          {'name': 'name', 'type': 'string'},
          {'name': 'version', 'type': 'string'},
          {'name': 'chainId', 'type': 'uint256'},
          {'name': 'verifyingContract', 'type': 'address'},
        ],
        'Permit': [
          {'name': 'owner', 'type': 'address'},
          {'name': 'spender', 'type': 'address'},
          {'name': 'value', 'type': 'uint256'},
          {'name': 'nonce', 'type': 'uint256'},
          {'name': 'deadline', 'type': 'uint256'},
        ],
      },
      'primaryType': 'Permit',
      'domain': {
        'name': 'Example Gold',
        'version': '1',
        'chainId': 56,
        'verifyingContract': _token,
      },
      'message': {
        'owner': _user,
        'spender': _stranger,
        'value': '${(BigInt.one << 256) - BigInt.one}',
        'nonce': 0,
        'deadline': '${(BigInt.one << 256) - BigInt.one}',
      },
    }),
  ),
  'Approve 25 tokens': () => findGrantsInCall(
    to: _token,
    input:
        '0x095ea7b3${_router.substring(2).padLeft(64, '0')}'
        '${(BigInt.from(25) * BigInt.from(10).pow(18)).toRadixString(16).padLeft(64, '0')}',
  ),
  'EIP-7702, every chain': () => findGrantsInAuthorization(
    chainId: 0,
    address: _stranger,
    nonce: BigInt.zero,
  ),
  'Plain payment': () => findGrantsInCall(to: _stranger),
  'Unknown signature': () => findGrantsInTypedData(
    jsonEncode({
      'types': {
        'EIP712Domain': [
          {'name': 'name', 'type': 'string'},
        ],
        'Claim': [
          {'name': 'reward', 'type': 'string'},
        ],
      },
      'primaryType': 'Claim',
      'domain': {'name': 'Airdrop'},
      'message': {'reward': 'Free tokens'},
    }),
  ),
  'Malformed': () => findGrantsInTypedData(
    '{"types":{},"primaryType":"Permit","primaryType":"Mail"}',
  ),
};

/// What sits at each address, as the app's eth_getCode would say. Fixed here, to stay offline.
Future<String> fakeGetCode(String address) async =>
    address == _router ? '0x6080604052' : '0x';

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key, this.getCode = fakeGetCode});

  /// The app's eth_getCode. A wallet passes its RPC client's call here.
  final Future<String> Function(String address) getCode;

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  String _chosen = samples.keys.first;
  Map<String, GranteeCode> _codes = const {};
  int _lookUps = 0;

  @override
  void initState() {
    super.initState();
    _lookUp();
  }

  Future<void> _lookUp() async {
    final lookUp = ++_lookUps;
    // Only the grantees the card shows, each once, at the same time: a request can name thousands
    // of grants, or one grantee thousands of times.
    final codes = await granteeCodesFor(samples[_chosen]!(), widget.getCode);
    // Only the latest lookup is shown: one that ends after a newer one started is out of date,
    // even when the same request was chosen again.
    if (mounted && lookUp == _lookUps) setState(() => _codes = codes);
  }

  @override
  Widget build(BuildContext context) {
    final check = samples[_chosen]!();
    return MaterialApp(
      title: 'approval_guard example',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: Scaffold(
        appBar: AppBar(title: const Text('Before you sign')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in samples.keys)
                  ChoiceChip(
                    label: Text(name),
                    selected: name == _chosen,
                    onSelected: (_) {
                      setState(() {
                        _chosen = name;
                        _codes = const {};
                      });
                      _lookUp();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            GrantNotice(
              check: check,
              granteeCodes: _codes,
              nameOf: (address) => switch (address) {
                _token => 'EXG (example token)',
                _router => 'Example Router',
                _ => null,
              },
              formatAmount: (token, amount) =>
                  token == _token ? '${_units(amount, 18)} EXG' : null,
            ),
            if (check.digest case final digest?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: SelectableText('Digest to sign: $digest'),
              ),
          ],
        ),
      ),
    );
  }
}

/// [amount] in whole units of a token with [decimals], without rounding: 0.5, not 0.
String _units(BigInt amount, int decimals) {
  final scale = BigInt.from(10).pow(decimals);
  final fraction = (amount % scale)
      .toString()
      .padLeft(decimals, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty
      ? '${amount ~/ scale}'
      : '${amount ~/ scale}.$fraction';
}
