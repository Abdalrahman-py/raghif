import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../core/widgets/status_chip.dart';

/// "Paid" when prepaid through the real wallet ([PurchaseModel.isPrepaid]).
/// Anything else shows nothing: there is no cash at pickup.
class PaymentChip extends StatelessWidget {
  const PaymentChip({super.key, required this.prepaid, required this.price});

  final bool prepaid;
  final double price;

  @override
  Widget build(BuildContext context) => prepaid
      ? const StatusChip(
          text: Strings.paidBadge,
          tone: StatusTone.success,
          icon: Icons.check_circle_rounded,
        )
      : const SizedBox.shrink();
}
