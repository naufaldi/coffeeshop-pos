/// Small pieces Rakit UI 0.9.0 does not provide (see docs/rakit-gaps.md):
/// a sync-state badge, a quantity stepper and a menu product tile. They are
/// built on Rakit tokens and primitives so they match the kit.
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
    MediaQuery.sizeOf(context).width >= 720 && !isShort(context);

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

  /// A short row (icon, name and price side by side) for phones in landscape
  /// and large text.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final tablet = isTablet(context);
    final quantity = register.quantityOf(item.id);
    final selected = quantity > 0;
    final (tint, ink) = categoryColors(item.category);
    final iconSize = compact ? 40.0 : (tablet ? 52.0 : 44.0);
    final icon = Container(
      width: iconSize,
      height: iconSize,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: theme.controlBorderRadius,
      ),
      child: Icon(categoryIcon(item.category), color: ink, size: iconSize / 2),
    );
    final name = Text(
      item.name,
      style: PosText.productName(tablet: armsLength(context)),
      maxLines: compact ? nameLines : 2,
      overflow: TextOverflow.ellipsis,
    );
    final price = AmountText(
      Money.idr(item.priceIdr),
      variant: tablet && !compact
          ? AmountTextVariant.large
          : AmountTextVariant.row,
      style: TextStyle(color: tablet ? ink : null),
    );
    final count = _CountBadge(quantity: quantity);
    final gap = theme.space(tablet ? PaymentSpace.group : PaymentSpace.block);
    return _Pressable(
      child: AnimatedContainer(
        duration: PaymentMotion.of(context).quick,
        curve: PaymentMotion.easeOut,
        decoration: BoxDecoration(
          color: theme.surface,
          borderRadius: theme.borderRadius,
          border: Border.all(
            color: selected ? theme.accent : theme.outline,
            width: 2,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: theme.borderRadius,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            child: InkWell(
              key: Key('add-${item.id}'),
              onTap: () => register.add(item.id),
              child: Padding(
                padding: EdgeInsets.all(gap - 2),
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
                          count,
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [icon, const Spacer(), count],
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
        ),
      ),
    );
  }
}

/// How many of an item are in the order. It fades and scales in from 0.95
/// when the first one is added, and the number swaps in place.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.quantity});

  final int quantity;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final motion = PaymentMotion.of(context);
    return AnimatedSwitcher(
      duration: motion.enter,
      reverseDuration: motion.exit,
      transitionBuilder: PaymentMotion.fadeScale,
      child: quantity == 0
          ? const SizedBox.shrink(key: ValueKey(0))
          : Container(
              key: const ValueKey(1),
              constraints: const BoxConstraints(minWidth: 32),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: theme.accent,
                borderRadius: theme.tagBorderRadius,
              ),
              child: Text(
                '$quantity',
                textAlign: TextAlign.center,
                semanticsLabel: '$quantity di keranjang',
                style: type
                    .tabular(type.heading)
                    .copyWith(color: theme.onAccent),
              ),
            ),
    );
  }
}

/// Press feedback for a tile: it scales to 0.97 while held and springs back
/// on release, over Rakit's press duration. No change under reduced motion.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.child});

  final Widget child;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final motion = PaymentMotion.of(context);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !motion.reduced ? 0.97 : 1,
        duration: motion.press,
        curve: PaymentMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// A new line in the order rises 8 dp and fades in, once, when it first
/// appears. Rakit's fade-rise, at its enter duration.
class EnterRise extends StatefulWidget {
  const EnterRise({super.key, required this.child});

  final Widget child;

  @override
  State<EnterRise> createState() => _EnterRiseState();
}

class _EnterRiseState extends State<EnterRise>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  // Kept alive in a lazy list, so a line scrolled away and back does not
  // play its entrance again.
  @override
  bool get wantKeepAlive => true;

  late final AnimationController _controller = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final duration = PaymentMotion.of(context).enter;
    if (_controller.duration == null) {
      _controller.duration = duration;
      if (duration == Duration.zero) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return PaymentMotion.fadeRise(widget.child, _controller);
  }
}
