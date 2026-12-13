/// Layout helpers and the pieces Rakit UI 0.10.0 does not provide (see
/// docs/rakit-gaps.md): the app-bar sync button, category chips with counts
/// and the order line. They are built on Rakit tokens and primitives.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'sync_sheet.dart';
import 'theme.dart';

String rupiah(int amount) => const MoneyFormat('id').format(Money.idr(amount));

/// Width at which the register shows the sidebar and the menu beside the cart.
const wideBreakpoint = 840.0;

/// A tablet: wide and tall enough for the menu and cart side by side.
bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideBreakpoint && !isShort(context);

/// A phone in landscape, even a 915 dp wide one: too short for a bottom bar,
/// tall tiles or a side cart.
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
  const SyncBadge(this.state, {super.key});

  final SyncState state;

  @override
  Widget build(BuildContext context) => PaymentSyncBadge(switch (state) {
    SyncState.savedOnDevice => PaymentSyncState.savedOnDevice,
    SyncState.syncing => PaymentSyncState.syncing,
    SyncState.synced => PaymentSyncState.synced,
  });
}

/// App-bar indicator of connection and queued sales. Opens the sync sheet.
class SyncStatusButton extends StatelessWidget {
  const SyncStatusButton({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final pending = register.pendingSales.length;
    // On a phone, or at large text, the badge keeps only the essentials so
    // the app bar title still fits; the spoken label stays complete.
    final compact =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        480;
    final (tone, icon, label) = switch ((register.online, register.syncing)) {
      (false, _) => (
        StatusTone.warning,
        Icons.cloud_off_outlined,
        pending == 0 ? 'Offline' : 'Offline · $pending tertunda',
      ),
      (true, true) => (StatusTone.info, Icons.sync, 'Menyinkronkan'),
      (true, false) => (
        pending == 0 ? StatusTone.success : StatusTone.warning,
        pending == 0 ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
        pending == 0 ? 'Online · tersinkron' : 'Online · $pending tertunda',
      ),
    };
    final shown = !compact
        ? label
        : switch ((register.online, register.syncing)) {
            (_, true) => 'Sinkron…',
            (false, _) => pending == 0 ? 'Offline' : 'Offline · $pending',
            (true, false) => pending == 0 ? 'Online' : '$pending tertunda',
          };
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        label: 'Status sinkronisasi: $label',
        excludeSemantics: true,
        onTap: () => showSyncSheet(context),
        child: InkWell(
          key: const Key('sync-status'),
          borderRadius: BorderRadius.circular(24),
          onTap: () => showSyncSheet(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              child: PaymentBadge(tone: tone, icon: icon, label: shown),
            ),
          ),
        ),
      ),
    );
  }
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

/// One category filter: a label and its item count. Rakit has no selectable
/// chip with a count (docs/rakit-gaps.md).
class CategoryChip extends StatelessWidget {
  const CategoryChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    // Switching category happens many times an hour: no animation.
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count item',
      excludeSemantics: true,
      child: PaymentPressScale(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: theme.controlBorderRadius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Center(
                widthFactor: 1,
                child: Container(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    theme.space(PaymentSpace.block),
                    theme.space(PaymentSpace.inline) + 2,
                    theme.space(PaymentSpace.related),
                    theme.space(PaymentSpace.inline) + 2,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? theme.surface : null,
                    borderRadius: theme.controlBorderRadius,
                    border: Border.all(color: theme.outline),
                    boxShadow: selected ? cardShadow : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: type.label.copyWith(
                          color: selected
                              ? theme.textPrimary
                              : theme.textSecondary,
                          fontWeight: selected ? FontWeight.w600 : null,
                        ),
                      ),
                      SizedBox(width: theme.space(PaymentSpace.related)),
                      Container(
                        constraints: const BoxConstraints(minWidth: 24),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: selected ? Palette.chip : theme.surfaceMuted,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '$count',
                          textAlign: TextAlign.center,
                          style: type
                              .tabular(type.caption)
                              .copyWith(
                                color: selected
                                    ? Palette.onChip
                                    : theme.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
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
      padding: EdgeInsets.all(theme.space(PaymentSpace.related)),
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: theme.controlBorderRadius,
        border: Border.all(color: theme.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!large) ...[
            ProductArt(category, size: isTablet(context) ? 64 : 56),
            SizedBox(width: gap),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: theme.space(PaymentSpace.inline)),
                Text(
                  line.name,
                  style: type.label.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${line.quantity} × ${rupiah(line.unitPriceIdr)}',
                  style: type.tabular(type.caption),
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: theme.space(PaymentSpace.related),
                  children: [
                    AmountText(
                      Money.idr(line.totalIdr),
                      variant: AmountTextVariant.total,
                    ),
                    PaymentQuantityStepper(
                      value: line.quantity,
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
          ),
        ],
      ),
    );
  }
}
