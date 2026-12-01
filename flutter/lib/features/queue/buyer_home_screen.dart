import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/offline_notice.dart';
import '../../domain/models/purchase_model.dart';
import '../auth/current_user.dart';
import 'confirmation_screen.dart';
import 'queue_controller.dart';
import 'queue_logic.dart';
import 'confirm_action.dart';

/// Buyer home — "my current order" (walkthrough P0 #2).
///
/// Until now the receipt QR only existed on the confirmation screen: leave it
/// without saving and the pickup ticket was gone, and there was nowhere to
/// watch the order move from waiting → ready → collected. This screen is that
/// place, and it reopens the receipt at any time.
///
/// Deliberately no ETA: a "time until next batch" would need a real owner-set
/// batch schedule (decision C removed the invented estimate), so the screen
/// shows the batch number and plain status instead.
class BuyerHomeScreen extends StatefulWidget {
  const BuyerHomeScreen({
    super.key,
    required this.controller,
    required this.currentUser,
    this.embedded = false,
  });

  final QueueController controller;
  final CurrentUser currentUser;
  final bool embedded;

  @override
  State<BuyerHomeScreen> createState() => _BuyerHomeScreenState();
}

class _BuyerHomeScreenState extends State<BuyerHomeScreen> {
  late Future<List<PurchaseModel>> _orders = _load();

  Future<List<PurchaseModel>> _load() => widget.controller.upcomingPurchases(
    widget.currentUser.id,
    todayDateString(),
  );

  void _reload() {
    final next = _load();
    setState(() {
      _orders = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: Text(Strings.buyerHomeTitle),
              actions: [
                IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: Strings.logout,
                  onPressed: () => confirmLogout(context),
                ),
              ],
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: FutureBuilder<List<PurchaseModel>>(
              future: _orders,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return OfflineNotice(onRetry: _reload);
                }
                final orders = snapshot.data ?? const <PurchaseModel>[];
                if (orders.isEmpty) {
                  return const _NoOrderView();
                }
                // The tab is the pickup ticket: the QR opens straight away.
                // Bookings come oldest first, so today's comes before a
                // postponed tomorrow one.
                return ConfirmationScreen(
                  key: ValueKey(orders.first.id),
                  controller: widget.controller,
                  purchaseId: orders.first.id,
                  currentUser: widget.currentUser,
                  embedded: true,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _NoOrderView extends StatelessWidget {
  const _NoOrderView();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            Icons.lunch_dining_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            Strings.buyerHomeNoOrder,
            textAlign: TextAlign.center,
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            Strings.buyerHomeNoOrderHint,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }
}
