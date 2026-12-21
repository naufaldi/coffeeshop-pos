/// Layout helpers, the product art stand-in and the order line, built on
/// Rakit tokens and widgets.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'theme.dart';

String rupiah(int amount) => const MoneyFormat('id').format(Money.idr(amount));

String saleStorageMessage(RegisterController register) =>
    register.syncIssue != null
    ? 'Sinkronisasi berhenti. Penjualan tetap tersimpan di perangkat ini.'
    : register.syncEnabled
    ? 'Penjualan tersimpan di perangkat ini dan masuk antrean sinkronisasi.'
    : 'Penjualan tersimpan hanya di perangkat ini, meski ada internet.';

/// Minimum width for the register sidebar.
const wideBreakpoint = 840.0;

/// Matches Rakit's sidebar cutoff so the app bar doesn't repeat its brand.
bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideBreakpoint &&
    MediaQuery.sizeOf(context).height >= 480;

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
/// tablet held upright (800 dp) that has no room for the sidebar too.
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

/// A product's picture: its category glyph on the neutral grey tile, the
/// stand-in for a product photo. Clipped by the slot it sits in.
class ProductArt extends StatelessWidget {
  const ProductArt(this.category, {super.key, this.size});

  final MenuCategory category;

  /// Square size; null fills the parent.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: theme.surfaceMuted,
        borderRadius: theme.controlBorderRadius,
      ),
      child: LayoutBuilder(
        builder: (context, box) => Icon(
          categoryIcon(category),
          color: theme.textSecondary,
          size: box.biggest.shortestSide.isFinite
              ? box.biggest.shortestSide * 0.45
              : 24,
        ),
      ),
    );
  }
}

/// A line in the order: thumbnail, name, unit price, line total and Rakit's
/// stepper, whose minus turns into delete at one.
class OrderLine extends StatelessWidget {
  const OrderLine({super.key, required this.line, required this.category});

  final SaleLine line;
  final MenuCategory category;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final gap = theme.space(PaymentSpace.block);
    final large = PaymentType.isLarge(context);
    return Container(
      padding: EdgeInsets.all(gap),
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: theme.controlBorderRadius,
        border: Border.all(color: theme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (!large) ...[
                ProductArt(category, size: isTablet(context) ? 64 : 56),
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
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: theme.space(PaymentSpace.related)),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: gap,
            overflowSpacing: theme.space(PaymentSpace.related),
            children: [
              AmountText(
                Money.idr(line.totalIdr),
                variant: AmountTextVariant.total,
              ),
              PaymentQuantityStepper(
                value: line.quantity,
                max: maxLineQuantity,
                itemLabel: line.name,
                onChanged: (next) => next > line.quantity
                    ? register.add(line.itemId)
                    : register.decrement(line.itemId),
                onRemove: () => register.decrement(line.itemId),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
