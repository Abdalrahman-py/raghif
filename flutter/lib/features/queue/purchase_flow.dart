import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../domain/models/purchase_model.dart';
import '../../domain/repositories/queue_repository.dart';
import '../auth/current_user.dart';
import 'confirmation_screen.dart';
import 'queue_controller.dart';
import 'queue_logic.dart';

/// True while a reservation request runs: a second tap must not send a
/// second one. Released once the request answers; from then on the pushed
/// receipt covers the buy button.
bool _reserving = false;

/// "اشتري ربطة": reserve the bag, then show its receipt.
///
/// Order of events: a buyer who already holds today's booking is taken to it
/// (one bag a day, the server enforces it too). Otherwise the bag is reserved
/// (`reserve_bag`, idempotent), so sold out, closed or offline is reported
/// before the receipt. Payment is cash at pickup: Jawwal Pay waits on the
/// provider's merchant integration, and no screen may claim a charge that
/// did not happen. The caller's [BuildContext] must stay mounted.
Future<void> startPurchase(
  BuildContext context, {
  required QueueController controller,
  required CurrentUser currentUser,
  required String storeId,
}) async {
  if (_reserving) return;
  final PurchaseModel? purchase;
  _reserving = true;
  try {
    purchase = await _reserve(
      context,
      controller: controller,
      currentUser: currentUser,
      storeId: storeId,
    );
  } finally {
    _reserving = false;
  }
  if (purchase == null || !context.mounted) return;
  _openReceipt(Navigator.of(context), controller, currentUser, purchase.id);
}

// Not awaited: the purchase is over once the receipt is on screen.
void _openReceipt(
  NavigatorState navigator,
  QueueController controller,
  CurrentUser currentUser,
  String purchaseId, {
  String? notice,
}) => navigator.push(
  MaterialPageRoute(
    builder: (_) => ConfirmationScreen(
      controller: controller,
      purchaseId: purchaseId,
      currentUser: currentUser,
      notice: notice,
    ),
  ),
);

/// Reserves the bag, or reports why not and returns null (an existing booking
/// today opens its receipt instead).
Future<PurchaseModel?> _reserve(
  BuildContext context, {
  required QueueController controller,
  required CurrentUser currentUser,
  required String storeId,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final date = todayDateString();

  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  try {
    final existing = await controller.blockingPurchaseFor(currentUser.id, date);
    if (existing != null) {
      final sameStore = existing.storeId == storeId;
      // Said on the receipt itself, not in a SnackBar over its actions.
      _openReceipt(
        navigator,
        controller,
        currentUser,
        existing.id,
        notice: sameStore
            ? Strings.dailyLimitReached
            : Strings.dailyLimitReachedOtherStore(
                existing.storeName ??
                    controller.storeById(existing.storeId)?.name ??
                    '',
              ),
      );
      return null;
    }
  } on BackendUnavailableException {
    // Unknown, not "none": reserve_bag enforces one bag a day regardless.
  }

  try {
    return await controller.buy(storeId: storeId, date: date);
  } on StoreSoldOutException {
    say(Strings.soldOut);
  } on BackendUnavailableException {
    // Postgres holds the bag count, so an unreachable server means no
    // reservation was made. Saying "done" here is how two buyers end up
    // holding the same last bag.
    say(Strings.offlineWriteFailed);
  }
  return null;
}
