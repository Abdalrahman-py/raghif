import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raghif/core/i18n/strings.dart';
import 'package:raghif/features/auth/current_user.dart';
import 'package:raghif/features/queue/confirmation_screen.dart';
import 'package:raghif/features/queue/purchase_flow.dart';
import 'package:raghif/features/queue/queue_logic.dart';

import '../../support/queue_test_harness.dart';

void main() {
  testWidgets('booking is closed: nothing is reserved, no receipt opens', (
    tester,
  ) async {
    final harness = buildQueueHarness();
    const testUser = CurrentUser(
      id: seededBuyerId,
      phone: '0599111111',
      role: UserRole.buyer,
      name: 'أحمد ناصر',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => startPurchase(
                context,
                controller: harness.controller,
                currentUser: testUser,
                storeId: seededStoreId,
              ),
              child: const Text('buy'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('buy'));
    await tester.pump();

    expect(find.text(Strings.bookingOpensSoon), findsOneWidget);
    expect(harness.repo.reserveCalls, 0);
    expect(find.byType(ConfirmationScreen), findsNothing);
    expect(
      await harness.controller.blockingPurchaseFor(
        testUser.id,
        todayDateString(),
      ),
      isNull,
    );
  });
}
