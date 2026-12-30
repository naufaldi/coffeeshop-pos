import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'checkout_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone: menu, then the order as a separate step. Tablet: the menu on the
/// cool canvas beside a floating white rounded ticket (DESIGN.md, Layout).
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (isSplit(context)) {
          final wide = constraints.maxWidth >= 1000;
          final ticketWidth = wide ? 340.0 : 316.0;
          final margin = wide ? 20.0 : 16.0;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Catalog(
                  compact: constraints.maxWidth - ticketWidth - margin < 420,
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  0,
                  margin,
                  margin,
                  margin,
                ),
                child: SizedBox(
                  width: ticketWidth,
                  child: DecoratedBox(
                    decoration: cardDecoration(theme),
                    child: ClipRRect(
                      borderRadius: theme.borderRadius,
                      child: const CartPanel(),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
        return Column(
          children: [
            const Expanded(child: _Catalog()),
            if (register.cartCount > 0 && !keyboardOpen)
              PaymentActionBar(
                total: Money.idr(register.cartTotalIdr),
                action: PaymentButton(
                  key: const Key('open-cart'),
                  label: 'Lihat pesanan (${register.cartCount})',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CartScreen()),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Catalog extends StatefulWidget {
  const _Catalog({this.compact = false});

  final bool compact;

  @override
  State<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<_Catalog> {
  static const _filters = [null, ...MenuCategory.values];

  final _scrollKey = GlobalKey();
  final _scrollController = ScrollController();
  int _lastFilterRevision = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _syncScrollWithFilters(RegisterController register) {
    if (register.catalogFilterRevision == _lastFilterRevision) return;
    _lastFilterRevision = register.catalogFilterRevision;
    if (_scrollController.hasClients && _scrollController.position.pixels > 0) {
      _scrollController.jumpTo(0);
    }
  }

  double _stackedExtent(
    BuildContext context, {
    required List<CatalogItem> items,
    required double cellWidth,
    required double photoHeight,
    required double pad,
  }) {
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double measure(TextStyle style, int lines, {double? maxWidth}) {
      final painter = TextPainter(
        text: TextSpan(
          text: List.filled(lines, 'Ag').join('\n'),
          style: base.merge(style),
        ),
        textScaler: scaler,
        textDirection: direction,
        maxLines: lines,
      )..layout(maxWidth: maxWidth ?? double.infinity);
      final h = painter.height;
      painter.dispose();
      return h;
    }

    final innerWidth = math.max(80.0, cellWidth - pad * 2 - 2);
    final buttonTextWidth = math.max(40.0, innerWidth - 52);
    final buttonPainter = TextPainter(
      text: TextSpan(text: 'Tambah', style: base.merge(type.heading)),
      textScaler: scaler,
      textDirection: direction,
    )..layout(maxWidth: buttonTextWidth);
    final buttonTextH = buttonPainter.height;
    buttonPainter.dispose();

    final nameStyle = base.merge(
      type.label.copyWith(fontWeight: FontWeight.w600),
    );
    var nameH = measure(nameStyle, 1);
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.name, style: nameStyle),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 2,
      )..layout(maxWidth: innerWidth);
      if (painter.height > nameH) nameH = painter.height;
      painter.dispose();
    }
    final priceH = measure(type.tabular(type.label), 1);
    final buttonH = math.max(
      48.0,
      buttonTextH + theme.space(PaymentSpace.group) + 8,
    );
    return pad * 2 +
        photoHeight +
        theme.space(PaymentSpace.related) +
        nameH +
        theme.space(PaymentSpace.inline) +
        priceH +
        theme.space(PaymentSpace.block) +
        buttonH +
        2;
  }

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    _syncScrollWithFilters(register);
    final theme = PaymentTheme.of(context);
    final tablet = isTablet(context);
    final short = isShort(context);
    final large = PaymentType.isLarge(context);
    final preferRows = short || large;
    final gap = theme.space(
      widget.compact
          ? PaymentSpace.related
          : tablet
          ? PaymentSpace.section
          : PaymentSpace.group,
    );
    final tileGap = theme.space(PaymentSpace.block);
    final items = register.visibleCatalog;

    final filters = ColoredBox(
      color: theme.canvas,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          gap,
          tileGap,
          gap,
          theme.space(PaymentSpace.inline),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Theme(
            data: categoryChipTheme(context),
            child: PaymentCategoryChips(
              key: const Key('categories'),
              categories: [
                for (final category in _filters)
                  PaymentCategory(category?.label ?? 'Semua menu'),
              ],
              chipKey: (i, _) => Key('category-${_filters[i]?.name ?? 'all'}'),
              selectedIndex: _filters.indexOf(register.category),
              onSelected: (i) {
                final category = _filters[i];
                // Retapping the active category preserves scroll position.
                if (category == register.category) return;
                register.filter(category);
              },
            ),
          ),
        ),
      ),
    );

    final scrollView = CustomScrollView(
      key: _scrollKey,
      controller: _scrollController,
      slivers: [
        if (short) SliverToBoxAdapter(child: filters),
        if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.all(gap),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const StateMessage(
                      icon: Icons.search_off_outlined,
                      title: 'Menu tidak ditemukan',
                      message:
                          'Coba kata kunci lain atau tampilkan semua menu.',
                      layout: StateMessageLayout.stacked,
                    ),
                    SizedBox(height: theme.space(PaymentSpace.group)),
                    PaymentButton(
                      key: const Key('reset-filters'),
                      label: 'Tampilkan semua menu',
                      variant: PaymentButtonVariant.secondary,
                      onPressed: register.clearFilters,
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              gap,
              theme.space(PaymentSpace.related),
              gap,
              gap,
            ),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.crossAxisExtent;
                if (preferRows) {
                  return SliverList.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => SizedBox(height: tileGap),
                    itemBuilder: (context, index) => _MenuRowCard(
                      key: Key('card-${items[index].id}'),
                      item: items[index],
                    ),
                  );
                }
                // 3 columns at 1280 tablet (~820+ dp catalog), 2 on narrower
                // tablet and phone, 1 only on ultra-narrow widths.
                final columns = width >= 720
                    ? 3
                    : width >= 300
                    ? 2
                    : 1;
                final cell = (width - tileGap * (columns - 1)) / columns;
                final photoHeight = (cell * 0.50).clamp(108.0, 132.0);
                final cardPad = theme.space(PaymentSpace.block);
                return SliverGrid.builder(
                  itemCount: items.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: _stackedExtent(
                      context,
                      items: items,
                      cellWidth: cell,
                      photoHeight: photoHeight,
                      pad: cardPad,
                    ),
                    crossAxisSpacing: tileGap,
                    mainAxisSpacing: tileGap,
                  ),
                  itemBuilder: (context, index) => _MenuGridCard(
                    key: Key('card-${items[index].id}'),
                    item: items[index],
                    photoHeight: photoHeight,
                    padding: cardPad,
                  ),
                );
              },
            ),
          ),
      ],
    );

    if (short) return scrollView;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        filters,
        Expanded(child: scrollView),
      ],
    );
  }
}

/// White rounded menu card with isolated photo, name, muted price, and a
/// full-width outlined indigo `+ Tambah` button swapping to a solid indigo
/// inline `- / qty / +` stepper.
///
/// Composed from public Rakit controls (`PaymentButton`, `PaymentIconButton`,
/// `AmountText`, `PaymentMotion`) because `PaymentProductTile` does not expose
/// a full-width footer/inline-stepper slot (see `docs/rakit-gaps.md`).
class _MenuGridCard extends StatelessWidget {
  const _MenuGridCard({
    super.key,
    required this.item,
    required this.photoHeight,
    required this.padding,
  });

  final CatalogItem item;
  final double photoHeight;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final qty = register.quantityOf(item.id);
    return DecoratedBox(
      decoration: cardDecoration(theme),
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: photoHeight,
              child: Center(child: ProductArt(item.id)),
            ),
            SizedBox(height: theme.space(PaymentSpace.related)),
            Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.label.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.textPrimary,
              ),
            ),
            SizedBox(height: theme.space(PaymentSpace.inline)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AmountText(
                Money.idr(item.priceIdr),
                style: TextStyle(
                  color: theme.textSecondary,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            const Spacer(),
            _CardAction(item: item, quantity: qty),
          ],
        ),
      ),
    );
  }
}

/// Compact row fallback for short landscape screens and 200% large text.
class _MenuRowCard extends StatelessWidget {
  const _MenuRowCard({super.key, required this.item});

  final CatalogItem item;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final qty = register.quantityOf(item.id);
    final large = PaymentType.isLarge(context);
    final pad = theme.space(PaymentSpace.block);

    return DecoratedBox(
      decoration: cardDecoration(theme),
      child: Padding(
        padding: EdgeInsets.all(pad),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackAction = large || constraints.maxWidth < 360;
            final showArt = !large && constraints.maxWidth >= 300;
            final details = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: type.label.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.textPrimary,
                  ),
                ),
                SizedBox(height: theme.space(PaymentSpace.inline)),
                AmountText(
                  Money.idr(item.priceIdr),
                  style: TextStyle(
                    color: theme.textSecondary,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            );
            if (stackAction) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (showArt) ...[
                        SizedBox.square(
                          dimension: 52,
                          child: ProductArt(item.id),
                        ),
                        SizedBox(width: pad),
                      ],
                      Expanded(child: details),
                    ],
                  ),
                  SizedBox(height: pad),
                  _CardAction(item: item, quantity: qty),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (showArt) ...[
                  SizedBox.square(dimension: 56, child: ProductArt(item.id)),
                  SizedBox(width: pad),
                ],
                Expanded(child: details),
                SizedBox(width: pad),
                SizedBox(
                  width: 156,
                  child: _CardAction(item: item, quantity: qty),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Outlined indigo `+ Tambah` swapping to a solid indigo `- / qty / +` stepper.
class _CardAction extends StatefulWidget {
  const _CardAction({required this.item, required this.quantity});

  final CatalogItem item;
  final int quantity;

  @override
  State<_CardAction> createState() => _CardActionState();
}

class _CardActionState extends State<_CardAction> {
  final _addFocusNode = FocusNode();
  final _decFocusNode = FocusNode();

  @override
  void didUpdateWidget(covariant _CardAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasZero = oldWidget.quantity == 0;
    final isZero = widget.quantity == 0;
    if (wasZero != isZero &&
        (_addFocusNode.hasFocus || _decFocusNode.hasFocus)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _addFocusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _addFocusNode.dispose();
    _decFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final l10n = PaymentLocalizations.of(context);
    final material = Theme.of(context);
    final disabled = register.saving;
    final item = widget.item;
    final quantity = widget.quantity;

    if (quantity == 0) {
      final onAdd = disabled ? null : () => register.add(item.id);
      return Semantics(
        container: true,
        button: true,
        enabled: !disabled,
        label: '${l10n.increaseQuantity(item.name)}, ${rupiah(item.priceIdr)}',
        onTap: onAdd,
        excludeSemantics: true,
        child: PaymentButton(
          key: Key('add-${item.id}'),
          focusNode: _addFocusNode,
          label: 'Tambah',
          icon: Icons.add,
          variant: PaymentButtonVariant.secondary,
          width: PaymentWidth.fill,
          style: PaymentButtonStyle(
            backgroundColor: theme.surface,
            foregroundColor: theme.accent,
            borderColor: theme.accent,
            borderRadius: theme.controlBorderRadius,
          ),
          onPressed: onAdd,
        ),
      );
    }

    final onActionTheme = material.copyWith(
      extensions: [
        ...material.extensions.values,
        theme.copyWith(
          textSecondary: theme.onAccent,
          accent: theme.onAccent,
          disabled: theme.onAccent.withValues(alpha: 0.45),
        ),
      ],
    );

    return DecoratedBox(
      key: Key('stepper-${item.id}'),
      decoration: BoxDecoration(
        color: theme.accent,
        borderRadius: theme.controlBorderRadius,
      ),
      child: Theme(
        data: onActionTheme,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              PaymentIconButton(
                key: Key('dec-${item.id}'),
                focusNode: _decFocusNode,
                icon: Icons.remove,
                tooltip: l10n.decreaseQuantity(item.name),
                onPressed: disabled ? null : () => register.decrement(item.id),
              ),
              Expanded(
                child: Semantics(
                  container: true,
                  label: l10n.quantityValue(item.name, quantity),
                  liveRegion: !isSplit(context),
                  excludeSemantics: true,
                  child: Text(
                    '$quantity',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type
                        .tabular(type.heading)
                        .copyWith(color: theme.onAccent),
                  ),
                ),
              ),
              PaymentIconButton(
                key: Key('add-${item.id}'),
                focusNode: _addFocusNode,
                icon: Icons.add,
                tooltip: l10n.increaseQuantity(item.name),
                onPressed: disabled || quantity >= maxLineQuantity
                    ? null
                    : () => register.add(item.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The phone's order step.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: PaymentTheme.of(context).surface,
    appBar: AppBar(
      backgroundColor: PaymentTheme.of(context).surface,
      title: const Text('Detail pesanan'),
    ),
    body: const CartPanel(),
  );
}

/// The order ticket: header with clear icon, lines with isolated thumbnails,
/// pill steppers and per-line remove, then Jumlah item, Total and indigo Bayar.
class CartPanel extends StatelessWidget {
  const CartPanel({super.key});

  Future<void> _confirmClear(
    BuildContext context,
    RegisterController register,
  ) async {
    if (ModalRoute.isCurrentOf(context) != true) return;
    final confirmed = await showPaymentConfirmDialog(
      context,
      title: 'Kosongkan pesanan?',
      message:
          '${register.cartCount} item senilai ${rupiah(register.cartTotalIdr)} '
          'akan dihapus.',
      confirmLabel: 'Hapus',
      cancelLabel: 'Batal',
      destructive: true,
    );
    if (confirmed && context.mounted && !register.saving) {
      register.clearCart();
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final lines = register.cartLines;
    final pad = theme.space(PaymentSpace.group);
    final split = isSplit(context);

    final clearButton = PaymentIconButton(
      key: const Key('clear-cart'),
      icon: Icons.close,
      tooltip: 'Kosongkan pesanan',
      onPressed: register.saving
          ? null
          : () => unawaited(_confirmClear(context, register)),
    );

    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        pad,
        pad,
        pad - 12,
        theme.space(PaymentSpace.related),
      ),
      child: Row(
        children: [
          if (split)
            Expanded(
              child: Text(
                'Detail pesanan',
                style: PosText.panelTitle(tablet: armsLength(context)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            const Spacer(),
          if (lines.isNotEmpty) clearButton,
        ],
      ),
    );

    if (lines.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (split) header,
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: EdgeInsets.all(pad),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0, constraints.maxHeight - pad * 2),
                  ),
                  child: const Center(
                    child: StateMessage(
                      icon: Icons.shopping_bag_outlined,
                      title: 'Belum ada pesanan',
                      message: 'Ketuk menu untuk menambahkan.',
                      layout: StateMessageLayout.stacked,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            children: [
              header,
              for (final line in lines)
                PaymentEnterOnce(
                  key: ValueKey(line.itemId),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: pad,
                      vertical: theme.space(PaymentSpace.block),
                    ),
                    child: OrderLine(line: line),
                  ),
                ),
            ],
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: theme.surface,
            border: Border(top: BorderSide(color: theme.outline)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.all(pad),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Jumlah item',
                          style: type.label.copyWith(
                            color: theme.textSecondary,
                          ),
                        ),
                      ),
                      SizedBox(width: theme.space(PaymentSpace.related)),
                      Text(
                        '${register.cartCount}',
                        key: const Key('cart-count'),
                        style: type.tabular(type.heading),
                      ),
                    ],
                  ),
                  SizedBox(height: theme.space(PaymentSpace.related)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(child: Text('Total', style: type.heading)),
                      SizedBox(width: theme.space(PaymentSpace.related)),
                      AmountText(
                        Money.idr(register.cartTotalIdr),
                        variant: AmountTextVariant.large,
                      ),
                    ],
                  ),
                  SizedBox(height: theme.space(PaymentSpace.group)),
                  PaymentButton(
                    key: const Key('pay-cash'),
                    label: 'Bayar',
                    icon: Icons.arrow_forward,
                    size: PaymentSize.large,
                    width: PaymentWidth.fill,
                    onPressed: register.saving
                        ? null
                        : () => Navigator.of(
                            context,
                          ).push(CheckoutRoute(register)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
