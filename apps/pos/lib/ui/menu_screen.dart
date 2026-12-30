import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'checkout_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone: menu, then the order as a separate step. Tablet: the menu on the
/// canvas and the order as a white ticket beside it (DESIGN.md, Layout).
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  static const _ticketWidth = 340.0;
  static const _compactCatalogWidth = 410.0;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // A phone, also on its side, keeps the order as its own step.
        if (isSplit(context)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Catalog(
                  compact:
                      constraints.maxWidth - _ticketWidth <
                      _compactCatalogWidth,
                ),
              ),
              VerticalDivider(width: 1, color: theme.outline),
              SizedBox(
                width: _ticketWidth,
                child: ColoredBox(
                  color: theme.surface,
                  child: const CartPanel(),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            const Expanded(child: _Catalog()),
            if (register.cartCount > 0)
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

class _Catalog extends StatelessWidget {
  const _Catalog({this.compact = false});

  final bool compact;

  static const _filters = [null, ...MenuCategory.values];

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final tablet = isTablet(context);
    final gap = theme.space(
      compact
          ? PaymentSpace.related
          : tablet
          ? PaymentSpace.section
          : PaymentSpace.group,
    );
    final tileGap = theme.space(
      tablet ? PaymentSpace.group : PaymentSpace.block,
    );
    // A short row when height is short or text is large: a tall tile would
    // show barely one item per screen.
    final preferRows = isShort(context) || PaymentType.isLarge(context);
    final scaler = MediaQuery.textScalerOf(context);
    final k = scaler.scale(16) / 16;
    final labelSize = scaler.scale(PaymentType.of(context).label.fontSize!);
    final fiveDigitPriceWidth = 5 * labelSize;
    final padding = theme.space(PaymentSpace.block);
    final related = theme.space(PaymentSpace.related);
    final minTileWidth =
        2 +
        2 * padding +
        fiveDigitPriceWidth +
        related +
        kMinInteractiveDimension;
    final quantityWidth = 2 * labelSize;
    final minRowWidth = minTileWidth + related + quantityWidth;
    int count(MenuCategory? c) => c == null
        ? register.catalog.length
        : register.catalog.where((i) => i.category == c).length;
    final filters = ColoredBox(
      color: theme.canvas,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          gap,
          tablet && !preferRows ? gap : tileGap,
          gap,
          0,
        ),
        // Resolve the catalog scrollable above the horizontal chip scroller.
        child: Builder(
          builder: (context) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Theme(
              data: pillControls(context),
              child: PaymentCategoryChips(
                key: const Key('categories'),
                categories: [
                  for (final category in _filters)
                    PaymentCategory(
                      category?.label ?? 'Semua',
                      count: count(category),
                    ),
                ],
                chipKey: (i, _) =>
                    Key('category-${_filters[i]?.name ?? 'all'}'),
                selectedIndex: _filters.indexOf(register.category),
                onSelected: (i) {
                  final category = _filters[i];
                  if (category == register.category) return;
                  Scrollable.of(context).position.jumpTo(0);
                  register.filter(category);
                },
              ),
            ),
          ),
        ),
      ),
    );
    return CustomScrollView(
      slivers: [
        if (isShort(context))
          SliverToBoxAdapter(child: filters)
        else
          PinnedHeaderSliver(child: filters),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gap, tileGap, gap, gap),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.crossAxisExtent;
              int fit(double minimum) =>
                  ((width + tileGap) / (minimum + tileGap)).floor();
              final capacity = fit(minTileWidth).clamp(1, 12);
              final row = preferRows || (capacity < 2 && width >= minRowWidth);
              final layout = row
                  ? PaymentProductTileLayout.row
                  : PaymentProductTileLayout.stacked;
              final mediaAspectRatio = row ? null : 1.0;
              final target = (tablet ? 220 : 180) * k;
              final preferred = ((width + tileGap) / (target + tileGap)).ceil();
              final columns = row
                  ? fit(240 * k).clamp(1, 12)
                  : preferred.clamp(1, capacity);
              final cell = (width - tileGap * (columns - 1)) / columns;
              final showArt = !row || cell >= minRowWidth + 40 + padding;
              final nameLines = showArt ? 2 : 3;
              return SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: PaymentProductTile.gridExtent(
                    context,
                    width: cell,
                    layout: layout,
                    mediaAspectRatio: mediaAspectRatio,
                    media: showArt,
                    nameMaxLines: nameLines,
                    add: true,
                  ),
                  crossAxisSpacing: tileGap,
                  // Give tablet rows more separation from the pinned
                  // filters when the final row reaches the end of the grid.
                  mainAxisSpacing: tablet ? 2 * tileGap : tileGap,
                ),
                delegate: SliverChildListDelegate([
                  for (final item in register.visibleCatalog)
                    PaymentProductTile(
                      key: Key('add-${item.id}'),
                      name: item.name,
                      nameMaxLines: nameLines,
                      price: Money.idr(item.priceIdr),
                      media: showArt ? ProductArt(item.id) : null,
                      quantity: register.quantityOf(item.id),
                      layout: layout,
                      mediaAspectRatio: mediaAspectRatio,
                      onPressed: register.quantityOf(item.id) >= maxLineQuantity
                          ? null
                          : () => register.add(item.id),
                      onAdd: () => register.add(item.id),
                    ),
                ]),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The phone's order step.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pesanan')),
    body: const CartPanel(),
  );
}

/// The order: lines with thumbnails and steppers, then the total and Pay.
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
    final lines = register.cartLines;
    final type = PaymentType.of(context);
    final pad = theme.space(PaymentSpace.group);
    final split = isSplit(context);
    final large = PaymentType.isLarge(context);
    final title = Wrap(
      spacing: theme.space(PaymentSpace.related),
      runSpacing: theme.space(PaymentSpace.inline),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (split)
          Text(
            'Pesanan',
            style: PosText.panelTitle(tablet: armsLength(context)),
          ),
        if (lines.isNotEmpty)
          Text('${register.cartCount} item', style: type.tabular(type.caption)),
      ],
    );
    final clear = PaymentButton(
      label: 'Kosongkan',
      variant: PaymentButtonVariant.quiet,
      width: split && large ? PaymentWidth.fill : PaymentWidth.hug,
      onPressed: register.saving
          ? null
          : () => unawaited(_confirmClear(context, register)),
    );
    final header = Padding(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
      child: lines.isEmpty
          ? title
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: theme.space(PaymentSpace.related),
              runSpacing: theme.space(PaymentSpace.related),
              children: [title, clear],
            ),
    );
    if (lines.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (split) header,
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(pad),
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
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: Column(
                      children: [
                        if (line != lines.first) const Divider(height: 1),
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: pad),
                          child: OrderLine(line: line),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Theme(
          data: pillControls(context),
          child: PaymentActionBar(
            total: Money.idr(register.cartTotalIdr),
            action: PaymentButton(
              key: const Key('pay-cash'),
              label: 'Bayar',
              size: PaymentSize.large,
              icon: large || MediaQuery.textScalerOf(context).scale(16) <= 16
                  ? Icons.payments_outlined
                  : null,
              onPressed: () =>
                  Navigator.of(context).push(CheckoutRoute(register)),
            ),
          ),
        ),
      ],
    );
  }
}
