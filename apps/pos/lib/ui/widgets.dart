/// Layout helpers, isolated menu photos and the order line, built on
/// Rakit tokens and public controls.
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

String unitLabelFor(RegisterController register, String itemId) {
  final item = register.catalog.where((i) => i.id == itemId).firstOrNull;
  return item?.category == MenuCategory.food ? 'porsi' : 'gelas';
}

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

/// Isolated product photograph shared by menu cards and order lines.
/// Decorative only so the surrounding control speaks the product once.
class ProductArt extends StatelessWidget {
  const ProductArt(this.itemId, {super.key});

  final String itemId;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/menu/$itemId.webp',
    fit: BoxFit.contain,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

/// A line in the order ticket: isolated thumbnail, name, right-aligned line
/// amount, unit price per gelas/porsi, pill stepper and per-line remove.
class OrderLine extends StatelessWidget {
  const OrderLine({super.key, required this.line});

  final SaleLine line;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final l10n = PaymentLocalizations.of(context);
    final gap = theme.space(PaymentSpace.block);
    final large = PaymentType.isLarge(context);
    final unit = unitLabelFor(register, line.itemId);
    final disabled = register.saving;

    final pillStepper = DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surfaceMuted,
        borderRadius: theme.tagBorderRadius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PaymentIconButton(
            key: Key('ticket-dec-${line.itemId}'),
            icon: Icons.remove,
            tooltip: l10n.decreaseQuantity(line.name),
            onPressed: disabled ? null : () => register.decrement(line.itemId),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Semantics(
              container: true,
              label: l10n.quantityValue(line.name, line.quantity),
              liveRegion: true,
              excludeSemantics: true,
              child: Text(
                '${line.quantity}',
                textAlign: TextAlign.center,
                style: type.tabular(type.heading),
              ),
            ),
          ),
          PaymentIconButton(
            key: Key('ticket-inc-${line.itemId}'),
            icon: Icons.add,
            tooltip: l10n.increaseQuantity(line.name),
            onPressed: disabled || line.quantity >= maxLineQuantity
                ? null
                : () => register.add(line.itemId),
          ),
        ],
      ),
    );

    final removeButton = PaymentIconButton(
      key: Key('remove-${line.itemId}'),
      icon: Icons.delete_outline,
      tooltip: l10n.removeItem(line.name),
      onPressed: disabled ? null : () => register.removeLine(line.itemId),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final thumbSize = isSplit(context) && constraints.maxWidth >= 290
            ? 68.0
            : 56.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!large) ...[
              Container(
                key: Key('ticket-thumb-${line.itemId}'),
                width: thumbSize,
                height: thumbSize,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: theme.surface,
                  borderRadius: theme.controlBorderRadius,
                  border: Border.all(color: theme.outline),
                ),
                clipBehavior: Clip.antiAlias,
                child: ProductArt(line.itemId),
              ),
              SizedBox(width: gap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          line.name,
                          style: type.label.copyWith(
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.25,
                          ),
                        ),
                      ),
                      SizedBox(width: theme.space(PaymentSpace.related)),
                      AmountText(
                        Money.idr(line.totalIdr),
                        variant: AmountTextVariant.total,
                      ),
                    ],
                  ),
                  SizedBox(height: theme.space(PaymentSpace.inline)),
                  Text(
                    '${rupiah(line.unitPriceIdr)} / $unit',
                    style: type.tabular(type.caption),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.related)),
                  OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: theme.space(PaymentSpace.related),
                    overflowSpacing: theme.space(PaymentSpace.inline),
                    children: [pillStepper, removeButton],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
