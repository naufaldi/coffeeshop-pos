import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'checkout_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone: menu, then the order as a separate step. Tablet: the menu on the
/// canvas and the order as a white card beside it (DESIGN.md, Layout).
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // A phone, also on its side, keeps the order as its own step.
        if (isSplit(context)) {
          final gap = theme.space(PaymentSpace.group);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Expanded(child: _Catalog()),
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(0, gap, gap, gap),
                child: DecoratedBox(
                  decoration: cardDecoration(theme),
                  child: ClipRRect(
                    borderRadius: theme.borderRadius,
                    child: SizedBox(
                      width: constraints.maxWidth < 900 ? 340 : 380,
                      child: const CartPanel(),
                    ),
                  ),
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
  const _Catalog();

  static const _filters = [null, ...MenuCategory.values];

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final tablet = isTablet(context);
    final gap = theme.space(tablet ? PaymentSpace.section : PaymentSpace.group);
    final tileGap = theme.space(
      tablet ? PaymentSpace.group : PaymentSpace.block,
    );
    // How much text grows: the person's scale times Rakit's tablet scale.
    final k = MediaQuery.textScalerOf(context).scale(16) / 16;
    final ts = theme.typeScale;
    final largeText = PaymentType.isLarge(context);
    // A short row when height is short or text is large: a tall tile would
    // show barely one item per screen.
    final row = isShort(context) || largeText;
    final nameLines = 2;
    // Rakit's tile sizes to its content; the grid row fits the tallest tile:
    // padding, media, gap, two lines of 15/20 label, gap, a 15/20 amount,
    // and the tile's 1 dp border on both edges.
    final pad = theme.space(PaymentSpace.block) + 1;
    final nameHeight = nameLines * 20 * ts * k;
    final amountHeight = 20 * ts * k;
    final extent = row
        ? 2 * pad + (nameHeight + amountHeight).clamp(40, 1000) + 4
        : 2 * pad + 48 + pad + nameHeight + 4 + amountHeight + 4;
    int count(MenuCategory? c) => c == null
        ? register.catalog.length
        : register.catalog.where((i) => i.category == c).length;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gap, tablet ? gap : tileGap, gap, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tablet) ...[
                  Text(
                    'Menu',
                    style: PosText.panelTitle(tablet: armsLength(context)),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.related)),
                ],
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final category in _filters) ...[
                        CategoryChip(
                          key: Key('category-${category?.name ?? 'all'}'),
                          label: category?.label ?? 'Semua',
                          count: count(category),
                          selected: register.category == category,
                          onTap: () => register.filter(category),
                        ),
                        SizedBox(width: theme.space(PaymentSpace.related)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gap, tileGap, gap, gap),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: row
                  ? (260 * k).clamp(260, 520)
                  : (tablet ? 220 : 200) * k,
              mainAxisExtent: extent,
              crossAxisSpacing: tileGap,
              mainAxisSpacing: tileGap,
            ),
            delegate: SliverChildListDelegate([
              for (final item in register.visibleCatalog)
                PaymentProductTile(
                  key: Key('add-${item.id}'),
                  name: item.name,
                  price: Money.idr(item.priceIdr),
                  media: ProductArt(item.category),
                  quantity: register.quantityOf(item.id),
                  layout: row
                      ? PaymentProductTileLayout.row
                      : PaymentProductTileLayout.stacked,
                  nameMaxLines: nameLines,
                  onPressed: () => register.add(item.id),
                ),
            ]),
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

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final tablet = isTablet(context);
    final lines = register.cartLines;
    final pad = theme.space(PaymentSpace.group);
    final split = isSplit(context);
    final title = Wrap(
      spacing: theme.space(PaymentSpace.related),
      runSpacing: theme.space(PaymentSpace.inline),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Pesanan', style: PosText.panelTitle(tablet: armsLength(context))),
        if (lines.isNotEmpty)
          PaymentBadge(
            tone: StatusTone.neutral,
            label: '${register.cartCount} item',
          ),
      ],
    );
    final clear = PaymentButton(
      label: 'Kosongkan',
      variant: PaymentButtonVariant.quiet,
      width: PaymentWidth.hug,
      onPressed: register.clearCart,
    );
    // At large text the clear action moves under the title, so "Pesanan"
    // keeps the full width and never breaks mid-word.
    final header = Padding(
      padding: EdgeInsets.fromLTRB(pad, pad, pad - 8, 0),
      child: lines.isEmpty
          ? title
          : PaymentType.isLarge(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, clear],
            )
          : Row(
              children: [
                Expanded(child: title),
                clear,
              ],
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
    final categories = {
      for (final item in register.catalog) item.id: item.category,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(bottom: pad),
            children: [
              if (split) header,
              SizedBox(height: theme.space(PaymentSpace.block)),
              for (final line in lines)
                PaymentEnterOnce(
                  key: ValueKey(line.itemId),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      0,
                      pad,
                      theme.space(PaymentSpace.related),
                    ),
                    child: OrderLine(
                      line: line,
                      category: categories[line.itemId] ?? MenuCategory.coffee,
                    ),
                  ),
                ),
              SizedBox(height: theme.space(PaymentSpace.related)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: PaymentPropertyList(
                  items: [
                    PaymentPropertyListItem(
                      label: 'Jumlah item',
                      valueText: '${register.cartCount}',
                    ),
                    PaymentPropertyListItem(
                      label: 'Subtotal',
                      value: AmountText(Money.idr(register.cartTotalIdr)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        PaymentActionBar(
          total: Money.idr(register.cartTotalIdr),
          action: PaymentButton(
            key: const Key('pay-cash'),
            label: 'Bayar tunai',
            size: tablet ? PaymentSize.large : PaymentSize.medium,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CheckoutScreen()),
            ),
          ),
        ),
      ],
    );
  }
}
