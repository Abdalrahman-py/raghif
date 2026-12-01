import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raghif/core/i18n/strings.dart';
import 'package:raghif/features/auth/current_user.dart';
import 'package:raghif/features/queue/confirmation_screen.dart';
import 'package:raghif/features/queue/purchase_flow.dart';
import 'package:raghif/features/queue/queue_logic.dart';

import '../../support/queue_test_harness.dart';

void main() {
  group('Buying a bag: reserve, then the receipt with cash due', () {
    const testUser = CurrentUser(
      id: seededBuyerId,
      phone: '0599111111',
      role: UserRole.buyer,
      name: 'أحمد ناصر',
    );

    Widget launcher(controller, String storeId) => MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => startPurchase(
                  context,
                  controller: controller,
                  currentUser: testUser,
                  storeId: storeId,
                ),
                child: const Text('buy'),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> tearDownTree(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }

    testWidgets('the bag is reserved and its receipt says cash at pickup', (
      tester,
    ) async {
      final harness = buildQueueHarness();
      final controller = harness.controller;

      await tester.pumpWidget(launcher(controller, seededStoreId));
      await tester.tap(find.text('buy'));
      await tester.pumpAndSettle();

      expect(harness.repo.reserveCalls, 1);
      expect(find.byType(ConfirmationScreen), findsOneWidget);
      final booked = await controller.blockingPurchaseFor(
        testUser.id,
        todayDateString(),
      );
      // No payment is recorded: nothing in the app may claim a charge.
      expect(booked!.paymentMethod, isNull);
      expect(find.text(Strings.paymentMethodCash), findsOneWidget);
      expect(find.text(Strings.paidAlready), findsNothing);

      await tearDownTree(tester);
    });

    testWidgets('a double tap reserves once', (tester) async {
      final harness = buildQueueHarness();

      await tester.pumpWidget(launcher(harness.controller, seededStoreId));
      await tester.tap(find.text('buy'));
      await tester.tap(find.text('buy'));
      await tester.pumpAndSettle();

      expect(harness.repo.reserveCalls, 1);
      expect(find.byType(ConfirmationScreen), findsOneWidget);

      await tearDownTree(tester);
    });

    testWidgets('a closed bakery is reported and no receipt opens', (
      tester,
    ) async {
      final harness = buildQueueHarness();

      await tester.pumpWidget(
        launcher(harness.controller, seededClosedStoreId),
      );
      await tester.tap(find.text('buy'));
      await tester.pumpAndSettle();

      expect(find.text(Strings.soldOut), findsOneWidget);
      expect(find.byType(ConfirmationScreen), findsNothing);

      await tearDownTree(tester);
    });

    testWidgets('a buyer who already booked today is sent to that receipt', (
      tester,
    ) async {
      final harness = buildQueueHarness();
      final controller = harness.controller;
      await controller.buy(storeId: seededStoreId, date: todayDateString());

      await tester.pumpWidget(launcher(controller, 'store-shati'));
      await tester.tap(find.text('buy'));
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmationScreen), findsOneWidget);
      // Told on the receipt, not in a SnackBar covering its bottom actions.
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('receipt-notice')), findsOneWidget);

      await tearDownTree(tester);
    });
  });
}
