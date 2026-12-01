import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../auth/current_user.dart';
import 'queue_controller.dart';

/// "احجز ربطة": booking is closed until Jawwal Pay is connected.
///
/// Owner's decision (2026-12-01): a receipt exists only for a booking prepaid
/// through the Jawwal Pay API. Until that API is connected nothing reserves a
/// bag (`reserve_bag` is also closed on the server, 20261201160000), so the
/// buyer is told booking opens with Jawwal Pay. The parameters stay so the
/// callers need no change when the paid flow lands here.
Future<void> startPurchase(
  BuildContext context, {
  required QueueController controller,
  required CurrentUser currentUser,
  required String storeId,
}) async {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text(Strings.bookingOpensSoon)));
}
