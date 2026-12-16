import 'dart:async';

import 'package:approval_guard/approval_guard.dart';
import 'package:approval_guard_example/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const strings = ApprovalGuardStrings();

  test('every sample reads as the result it is there to show', () {
    expect(samples['Permit, no limit']!(), isA<GrantsFound>());
    expect(samples['Approve 25 tokens']!(), isA<GrantsFound>());
    expect(samples['EIP-7702, every chain']!(), isA<GrantsFound>());
    expect(samples['Plain payment']!(), isA<NoGrantInKnownShape>());
    expect(samples['Unknown signature']!(), isA<Unrecognised>());
    expect(samples['Malformed']!(), isA<Malformed>());
  });

  testWidgets('shows the unlimited permit first, with its digest', (
    tester,
  ) async {
    await tester.pumpWidget(const ExampleApp());
    await tester.pumpAndSettle();
    expect(find.text(strings.titleGrants), findsOneWidget);
    expect(find.text(strings.noLimit), findsOneWidget);
    expect(find.text(strings.granteeAccount), findsOneWidget);
    final digest = find.textContaining('Digest to sign: 0x');
    await tester.scrollUntilVisible(digest, 200);
    expect(digest, findsOneWidget);
  });

  testWidgets('names the router and formats the amount', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    await tester.tap(find.text('Approve 25 tokens'));
    await tester.pumpAndSettle();
    expect(find.text('Example Router'), findsOneWidget);
    expect(find.text('25 EXG'), findsOneWidget);
    expect(find.text(strings.granteeContract), findsOneWidget);
    expect(find.textContaining('Digest to sign'), findsNothing);
  });

  testWidgets('a lookup that ends late does not describe the next request', (
    tester,
  ) async {
    final getCode = _HeldGetCode();
    await tester.pumpWidget(ExampleApp(getCode: getCode.call));
    await tester.pumpAndSettle();
    getCode.hold = true;
    await tester.tap(find.widgetWithText(ChoiceChip, 'Approve 25 tokens'));
    await tester.pump();
    getCode.hold = false;
    await tester.tap(find.widgetWithText(ChoiceChip, 'Permit, no limit'));
    await tester.pumpAndSettle();
    expect(find.text(strings.granteeAccount), findsOneWidget);

    // The router's code arrives after the permit was chosen.
    getCode.held.single.complete('0x6080604052');
    await tester.pumpAndSettle();
    expect(find.text(strings.granteeAccount), findsOneWidget);
    expect(find.text(strings.granteeContract), findsNothing);
  });

  testWidgets('a delegation on every network says nothing about the code', (
    tester,
  ) async {
    // The code was looked up on one network, and can differ on the others.
    await tester.pumpWidget(const ExampleApp());
    await tester.tap(find.widgetWithText(ChoiceChip, 'EIP-7702, every chain'));
    await tester.pumpAndSettle();
    expect(find.text(strings.network(0)), findsOneWidget);
    expect(find.text(strings.delegateWithoutCode), findsNothing);
  });

  testWidgets('of two lookups for the same request, the later one is shown', (
    tester,
  ) async {
    final getCode = _HeldGetCode();
    await tester.pumpWidget(ExampleApp(getCode: getCode.call));
    await tester.pumpAndSettle();
    getCode.hold = true;
    await tester.tap(find.widgetWithText(ChoiceChip, 'Approve 25 tokens'));
    await tester.pump();
    getCode.hold = false;
    await tester.tap(find.widgetWithText(ChoiceChip, 'EIP-7702, every chain'));
    await tester.pumpAndSettle();
    getCode.hold = true;
    await tester.tap(find.widgetWithText(ChoiceChip, 'Approve 25 tokens'));
    await tester.pump();
    expect(getCode.held, hasLength(2));

    getCode.held.last.complete('0x6080604052');
    await tester.pumpAndSettle();
    expect(find.text(strings.granteeContract), findsOneWidget);
    // The first lookup ends last, with an older answer.
    getCode.held.first.complete('0x');
    await tester.pumpAndSettle();
    expect(find.text(strings.granteeContract), findsOneWidget);
    expect(find.text(strings.granteeAccount), findsNothing);
  });

  testWidgets('looks up only the grantees the card shows a code for', (
    tester,
  ) async {
    final calls = <String>[];
    Future<String> getCode(String address) {
      calls.add(address);
      return fakeGetCode(address);
    }

    await tester.pumpWidget(ExampleApp(getCode: getCode));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1), reason: 'the permit has one grantee');
    for (final name in samples.keys.skip(1)) {
      calls.clear();
      await tester.tap(find.widgetWithText(ChoiceChip, name));
      await tester.pumpAndSettle();
      expect(
        calls,
        hasLength(name == 'Approve 25 tokens' ? 1 : 0),
        reason: name,
      );
    }
  });

  testWidgets('every sample builds', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    for (final name in samples.keys) {
      await tester.tap(find.widgetWithText(ChoiceChip, name));
      await tester.pumpAndSettle();
      expect(find.byType(GrantNotice), findsOneWidget, reason: name);
    }
  });
}

/// An eth_getCode whose replies can be held back, so that lookups end in any order.
class _HeldGetCode {
  bool hold = false;
  final List<Completer<String>> held = [];

  Future<String> call(String address) {
    if (!hold) return fakeGetCode(address);
    final reply = Completer<String>();
    held.add(reply);
    return reply.future;
  }
}
