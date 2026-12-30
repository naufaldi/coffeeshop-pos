/// Layout helpers, menu photos and the order line, built on
/// Rakit tokens and widgets.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';

String rupiah(int amount) => const MoneyFormat('id').format(Money.idr(amount));

String saleStorageMessage(RegisterController register) =>
    register.syncIssue != null
    ? 'Sinkronisasi berhenti. Penjualan tetap tersimpan di perangkat ini.'
    : register.syncEnabled
    ? 'Penjualan tersimpan di perangkat ini dan masuk antrean sinkronisasi.'
    : 'Penjualan tersimpan hanya di perangkat ini, meski ada internet.';

const railBreakpoint = 840.0;

/// Too short for tall tiles or a side cart, even on a wide landscape phone.
bool isShort(BuildContext context) => MediaQuery.sizeOf(context).height < 500;

/// A tablet in either orientation: larger text, two-column steps.
bool isTablet(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide >= 600;

/// App-owned text a cashier reads from arm's length gets the tablet sizes.
/// When the person already chose large text, their scale does that job and
/// the extra step would break words such as "Cappuccino" mid-word.
bool armsLength(BuildContext context) =>
    isTablet(context) && !PaymentType.isLarge(context);

/// Wide enough for the menu and the order ticket side by side, including a
/// tablet held upright (800 dp) that has no room for the rail too.
bool isSplit(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= splitBreakpoint && !isShort(context);

const splitBreakpoint = 720.0;

/// Rakit's sync badge for a sale's [SyncState].
class SyncBadge extends StatelessWidget {
  const SyncBadge(this.state, {super.key, required this.stopped});

  final SyncState state;
  final bool stopped;

  @override
  Widget build(BuildContext context) => switch (state) {
    SyncState.savedOnDevice when stopped => const PaymentBadge(
      tone: StatusTone.danger,
      icon: Icons.cloud_off_outlined,
      label: 'Sinkronisasi berhenti',
    ),
    SyncState.savedOnDevice => const PaymentSyncBadge(
      PaymentSyncState.savedOnDevice,
    ),
    SyncState.syncing => const PaymentSyncBadge(PaymentSyncState.syncing),
    SyncState.synced => const PaymentSyncBadge(PaymentSyncState.synced),
    SyncState.needsAttention => const PaymentBadge(
      tone: StatusTone.danger,
      icon: Icons.sync_problem,
      label: 'Ditolak server',
    ),
  };
}

/// The catalog and ticket share the same bundled, square photograph.
/// Rakit supplies the tile clip and the accessible product name.
class ProductArt extends StatelessWidget {
  const ProductArt(this.itemId, {super.key});

  final String itemId;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/menu/$itemId.webp',
    fit: BoxFit.cover,
    excludeFromSemantics: true,
  );
}

/// A line in the order: thumbnail, name, unit price, line total and Rakit's
/// stepper, whose minus turns into delete at one.
class OrderLine extends StatelessWidget {
  const OrderLine({super.key, required this.line});

  final SaleLine line;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final gap = theme.space(PaymentSpace.block);
    final large = PaymentType.isLarge(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!large) ...[
          ClipRRect(
            borderRadius: theme.controlBorderRadius,
            child: SizedBox.square(
              dimension: isTablet(context) ? 64 : 56,
              child: ProductArt(line.itemId),
            ),
          ),
          SizedBox(width: gap),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                line.name,
                style: type.label.copyWith(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: theme.space(PaymentSpace.inline)),
              Text(
                '${line.quantity} × ${rupiah(line.unitPriceIdr)}',
                style: type.tabular(type.caption),
              ),
              SizedBox(height: theme.space(PaymentSpace.inline)),
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: theme.space(PaymentSpace.related),
                overflowSpacing: theme.space(PaymentSpace.inline),
                children: [
                  PaymentQuantityStepper(
                    value: line.quantity,
                    max: maxLineQuantity,
                    itemLabel: line.name,
                    onChanged: (next) => next > line.quantity
                        ? register.add(line.itemId)
                        : register.decrement(line.itemId),
                    onRemove: () => register.decrement(line.itemId),
                  ),
                  AmountText(
                    Money.idr(line.totalIdr),
                    variant: AmountTextVariant.total,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
