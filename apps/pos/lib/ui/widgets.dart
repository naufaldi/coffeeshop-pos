/// Small pieces Rakit UI 0.9.0 does not provide (see docs/rakit-gaps.md):
/// a sync-state badge, a quantity stepper and a menu product tile. They are
/// built on Rakit tokens and primitives so they match the kit.
library;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'sync_sheet.dart';

String rupiah(int amount) => const MoneyFormat('id').format(Money.idr(amount));

/// Width at which the register shows the sidebar and the menu beside the cart.
const wideBreakpoint = 840.0;

/// A tablet: wide and tall enough for the menu and cart side by side.
bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= wideBreakpoint && !isShort(context);

/// A phone in landscape, even a 915 dp wide one: too short for a bottom bar,
/// tall tiles or a side cart.
bool isShort(BuildContext context) => MediaQuery.sizeOf(context).height < 500;

class SyncBadge extends StatelessWidget {
  const SyncBadge(this.state, {super.key});

  final SyncState state;

  @override
  Widget build(BuildContext context) => switch (state) {
    SyncState.savedOnDevice => const PaymentBadge(
      tone: StatusTone.warning,
      icon: Icons.phone_android,
      label: 'Tersimpan di perangkat',
    ),
    SyncState.syncing => const PaymentBadge(
      tone: StatusTone.info,
      icon: Icons.sync,
      label: 'Menyinkronkan',
    ),
    SyncState.synced => const PaymentBadge(
      tone: StatusTone.success,
      icon: Icons.cloud_done_outlined,
      label: 'Tersinkron',
    ),
  };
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

class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.name,
    required this.quantity,
    required this.onAdd,
    required this.onRemove,
  });

  final String name;
  final int quantity;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final type = PaymentType.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PaymentIconButton(
          icon: quantity == 1 ? Icons.delete_outline : Icons.remove,
          tooltip: 'Kurangi $name',
          onPressed: onRemove,
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 24),
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            style: type.tabular(type.heading),
          ),
        ),
        PaymentIconButton(
          icon: Icons.add,
          tooltip: 'Tambah $name',
          variant: PaymentIconButtonVariant.accent,
          onPressed: onAdd,
        ),
      ],
    );
  }
}

class ProductTile extends StatelessWidget {
  const ProductTile({
    super.key,
    required this.item,
    this.compact = false,
    this.nameLines = 1,
  });

  /// Lines a compact row gives the name; the grid sizes the row to match.
  final int nameLines;

  final CatalogItem item;

  /// A short row (icon, name and price side by side) for phones in landscape.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final quantity = register.quantityOf(item.id);
    final selected = quantity > 0;
    final icon = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: theme.surfaceMuted,
        borderRadius: BorderRadius.circular(theme.radius / 1.5),
      ),
      child: Icon(switch (item.category) {
        MenuCategory.coffee => Icons.coffee,
        MenuCategory.nonCoffee => Icons.local_drink_outlined,
        MenuCategory.food => Icons.bakery_dining_outlined,
      }, color: theme.textSecondary),
    );
    final count = Container(
      constraints: const BoxConstraints(minWidth: 32),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.accent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        '$quantity',
        textAlign: TextAlign.center,
        semanticsLabel: '$quantity di keranjang',
        style: type
            .tabular(type.label)
            .copyWith(color: theme.onAccent, fontWeight: FontWeight.w600),
      ),
    );
    final name = Text(
      item.name,
      style: type.heading,
      maxLines: compact ? nameLines : 2,
      overflow: TextOverflow.ellipsis,
    );
    final price = AmountText(Money.idr(item.priceIdr));
    final gap = theme.space(PaymentSpace.block);
    return Material(
      color: theme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(theme.radius),
        side: BorderSide(
          color: selected ? theme.accent : theme.outline,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          key: Key('add-${item.id}'),
          onTap: () => register.add(item.id),
          child: Padding(
            padding: EdgeInsets.all(gap),
            child: compact
                ? Row(
                    children: [
                      icon,
                      SizedBox(width: gap),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [name, price],
                        ),
                      ),
                      if (selected) count,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [icon, const Spacer(), if (selected) count],
                      ),
                      const Spacer(),
                      name,
                      SizedBox(height: theme.space(PaymentSpace.inline)),
                      price,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
