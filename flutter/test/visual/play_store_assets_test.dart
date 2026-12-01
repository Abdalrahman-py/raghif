import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:raghif/core/i18n/strings.dart';
import 'package:raghif/core/theme/app_colors.dart';
import 'package:raghif/core/theme/app_theme.dart';
import 'package:raghif/domain/models/app_notification.dart';
import 'package:raghif/domain/models/purchase_model.dart';
import 'package:raghif/domain/models/store_list_entry.dart';
import 'package:raghif/features/auth/bloc/auth_bloc.dart';
import 'package:raghif/features/auth/current_user.dart';
import 'package:raghif/features/notifications/notifications_screen.dart';
import 'package:raghif/features/queue/buyer_home_screen.dart';
import 'package:raghif/features/queue/buyer_stores_home.dart';
import 'package:raghif/features/queue/confirmation_screen.dart';
import 'package:raghif/features/queue/owner_customers_screen.dart';
import 'package:raghif/features/queue/owner_queue_screen.dart';
import 'package:raghif/features/queue/postpone_booking_screen.dart';
import 'package:raghif/features/queue/queue_logic.dart';
import 'package:raghif/features/queue/receipt_card.dart';
import 'package:raghif/features/queue/store_details_screen.dart';

import '../goldens/test_fonts.dart';
import '../support/fake_auth_repository.dart';
import '../support/fake_notification_repository.dart';
import '../support/queue_test_harness.dart';

/// Renders the store listing art Google Play asks for, from the real widgets
/// rather than a design tool, so what the listing shows is what the app does.
///
/// Phone screenshots: Play wants 1080x1920 (9:16). The view is 360x640 logical
/// at devicePixelRatio 3, captured at pixelRatio 3 — the layout of a 360dp
/// phone, rendered at Play's pixel size.
///
/// Nothing is written unless `PLAY_ASSET_DIR` is set:
///   PLAY_ASSET_DIR=/tmp/play-assets flutter test test/visual/play_store_assets_test.dart
Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name,
  double pixelRatio,
) async {
  final output = Platform.environment['PLAY_ASSET_DIR'];
  if (output == null || output.isEmpty) return;
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG encoding failed for $name');
      final directory = await Directory(output).create(recursive: true);
      await File(
        '${directory.path}${Platform.pathSeparator}$name.png',
      ).writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

const _buyer = CurrentUser(
  id: seededBuyerId,
  phone: '0599111111',
  role: UserRole.buyer,
  name: 'أحمد ناصر',
);

void main() {
  testWidgets('Play listing: eight phone screenshots at 1080x1920', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 1920);
    addTearDown(tester.view.reset);

    await loadAppFonts(tester);

    final auth = AuthBloc(authRepository: FakeAuthRepository());
    addTearDown(auth.close);
    final harness = buildQueueHarness();
    final boundaryKey = GlobalKey();

    Future<void> show(Widget screen) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: BlocProvider<AuthBloc>.value(
            value: auth,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light,
              builder: (context, child) => Directionality(
                textDirection: TextDirection.rtl,
                child: child!,
              ),
              home: screen,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Screens with a bread photograph render an empty box unless the asset
      // is decoded first; a real phone has it from the bundle.
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/images/stitch_bread.webp'),
          boundaryKey.currentContext!,
        );
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$screen');
    }

    Future<void> shot(String name) async {
      expect(tester.takeException(), isNull, reason: name);
      await _capture(tester, boundaryKey, name, 3);
    }

    try {
      // 1. The bakery list, with open/closed status and bags left.
      await show(
        BuyerStoresHome(controller: harness.controller, currentUser: _buyer),
      );
      expect(find.text('مخبز الرمال'), findsWidgets);
      await shot('01_store_list');

      // 2. One bakery: bags left, price, and the reserve button.
      final store = harness.controller.storeById(seededStoreId)!;
      await show(
        StoreDetailsScreen(
          controller: harness.controller,
          currentUser: _buyer,
          entry: StoreListEntry(store: store),
        ),
      );
      await shot('02_store_details');

      // 3. Booked: the bag is in today's queue.
      final purchase = await harness.controller.buy(
        storeId: seededStoreId,
        date: todayDateString(),
      );
      await show(
        BuyerHomeScreen(controller: harness.controller, currentUser: _buyer),
      );
      await tester.scrollUntilVisible(
        find.text(Strings.showReceiptButton),
        150,
      );
      await tester.pumpAndSettle();
      await shot('03_my_booking');

      // 4. The notification that replaces queueing outside the bakery, using
      // the copy the database trigger actually sends.
      final notifications = FakeNotificationRepository()
        ..items = [
          AppNotification(
            id: 'play-notification-0',
            purchaseId: purchase.id,
            kind: 'pickup_ready',
            title: 'حان دورك، تفضّل بالاستلام',
            body:
                'رغيفك جاهز في مخبز الرمال. افتح الحجز وأظهر رمز الاستلام للمخبز.',
            createdAt: DateTime(2026, 12, 1, 9, 10),
          ),
          AppNotification(
            id: 'play-notification-1',
            purchaseId: purchase.id,
            kind: 'booking_confirmed',
            title: 'تم تأكيد حجزك',
            body:
                'حجزت رغيفك من مخبز الرمال ليوم 01/12/2026. سنخبرك فور أن يحين دورك.',
            createdAt: DateTime(2026, 12, 1, 7, 30),
            readAt: DateTime(2026, 12, 1, 7, 35),
          ),
        ];
      await show(
        NotificationsScreen(repository: notifications, onOpenPurchase: (_) {}),
      );
      expect(find.text('حان دورك، تفضّل بالاستلام'), findsWidgets);
      await shot('04_your_turn');

      // 5. The pickup receipt and its QR code.
      await show(
        ConfirmationScreen(
          controller: harness.controller,
          purchaseId: purchase.id,
          currentUser: _buyer,
        ),
      );
      expect(find.byType(QrImageView), findsOneWidget);
      final receipt = tester.widget<ReceiptCard>(find.byType(ReceiptCard));
      expect(
        (jsonDecode(receipt.qrData) as Map<String, dynamic>)['purchase_id'],
        purchase.id,
      );
      await shot('05_receipt_qr');

      // 6. Postponing today's booking to tomorrow, once.
      await show(
        PostponeBookingScreen(
          controller: harness.controller,
          purchase: purchase,
        ),
      );
      expect(
        find.text(Strings.postponeCurrentDate(purchase.purchaseDate)),
        findsOneWidget,
      );
      await shot('06_postpone');

      // 7 and 8 need a populated queue at the bakery.
      final names = ['أحمد ناصر', 'محمود سعيد', 'ليلى منصور', 'سارة خليل'];
      for (var i = 0; i < names.length; i++) {
        final userId = i == 0 ? seededBuyerId : 'play-buyer-$i';
        harness.repo.addUser(userId, name: names[i], phone: '059911111$i');
        if (i > 0) {
          harness.repo.givenPurchase(
            userId: userId,
            storeId: seededStoreId,
            date: todayDateString(),
            batchNumber: i < 2 ? 1 : 2,
            status: i == 1
                ? PurchaseStatus.collected
                : i == 3
                ? PurchaseStatus.notified
                : PurchaseStatus.waiting,
          );
        }
      }
      harness.repo.currentUserId = seededOwnerId;

      // 7. The owner's queue: today's batches and who is in them.
      await show(
        OwnerQueueScreen(
          controller: harness.controller,
          storeId: seededStoreId,
        ),
      );
      await tester.pumpAndSettle();
      await shot('07_owner_queue');

      // 8. The owner's customers, with each booking's state.
      await show(
        OwnerCustomersScreen(
          controller: harness.controller,
          storeId: seededStoreId,
        ),
      );
      await tester.pumpAndSettle();
      await shot('08_owner_customers');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      harness.controller.dispose();
      harness.repo.dispose();
      await tester.pump();
    }
  });

  testWidgets('Play listing: 1024x500 feature graphic', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 500);
    addTearDown(tester.view.reset);
    await loadAppFonts(tester);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            home: const _FeatureGraphic(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/images/app_icon.png'),
        boundaryKey.currentContext!,
      );
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _capture(tester, boundaryKey, 'feature_graphic_1024x500', 1);
  });
}

class _FeatureGraphic extends StatelessWidget {
  const _FeatureGraphic();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 64, vertical: 40),
          // Centred as a group: Play crops this image differently across
          // placements, so nothing important may hug an edge.
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(40),
                  child: Image.asset(
                    'assets/images/app_icon.png',
                    width: 240,
                    height: 240,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 56),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Text(
                        'احجز خبزك من البيت',
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          color: Colors.white,
                          fontSize: 68,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      SizedBox(height: 20),
                      Text(
                        'رغيف — دور الخبز في المخابز المشاركة',
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          color: AppColors.gold,
                          fontSize: 32,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
