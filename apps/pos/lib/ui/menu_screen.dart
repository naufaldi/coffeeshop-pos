import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'checkout_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone: menu, then the cart as a separate step. Tablet: the menu on the
/// counter-colored canvas and the order as a white ticket beside it.
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // A phone, also on its side, keeps the cart as its own step.
        if (isSplit(context)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Expanded(child: _Catalog()),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: Palette.surface,
                  border: BorderDirectional(
                    start: BorderSide(color: Palette.outline),
                  ),
                ),
                child: SizedBox(
                  width: constraints.maxWidth < 900 ? 340 : 380,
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
                  label: 'Lihat keranjang (${register.cartCount})',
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
    final gap = theme.space(tablet ? PaymentSpace.section : PaymentSpace.block);
    final tileGap = theme.space(
      tablet ? PaymentSpace.group : PaymentSpace.block,
    );
    // How much the tile's 16 sp text grows. Android scales large sizes less
    // than small ones, so scale a real font size, not the tile dimensions.
    final k = MediaQuery.textScalerOf(context).scale(16) / 16;
    // Row tiles when height is short or text is large: a tall tile would
    // show barely one item per screen.
    final largeText = k >= 1.5;
    final compact = isShort(context) || largeText;
    // Large text gets two lines, so "Roti Bakar Cokelat" is never cut.
    final nameLines = largeText ? 2 : 1;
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
                // Switching category is instant: it happens many times an
                // hour and the grid just shows the new items.
                PaymentTabs(
                  size: tablet ? PaymentSize.large : PaymentSize.medium,
                  tabs: [
                    for (final category in _filters)
                      PaymentTab(label: category?.label ?? 'Semua'),
                  ],
                  selectedIndex: _filters.indexOf(register.category),
                  onSelected: (i) => register.filter(_filters[i]),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.all(gap),
          sliver: SliverGrid(
            // Tiles grow with the text: wider (fewer columns) and taller, so
            // two-line names and the price fit at 200%. A phone on its side
            // gets short row tiles instead.
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: compact
                  ? (260 * k).clamp(260, 520)
                  : (tablet ? 240 : 220) * k,
              mainAxisExtent: compact
                  ? 2 * tileGap + ((24 + 20.0 * nameLines) * k).clamp(40, 1000)
                  : (tablet ? 92 + 76 * k : 84 + 64 * k),
              crossAxisSpacing: tileGap,
              mainAxisSpacing: tileGap,
            ),
            delegate: SliverChildListDelegate([
              for (final item in register.visibleCatalog)
                ProductTile(item: item, compact: compact, nameLines: nameLines),
            ]),
          ),
        ),
      ],
    );
  }
}

/// The phone's cart step.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Keranjang')),
    body: const ColoredBox(color: Palette.surface, child: CartPanel()),
  );
}

/// The order ticket: lines with steppers, then the total and Pay.
class CartPanel extends StatelessWidget {
  const CartPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final tablet = isTablet(context);
    final lines = register.cartLines;
    final pad = theme.space(tablet ? PaymentSpace.section : PaymentSpace.block);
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
          if (tablet) header,
          const Expanded(
            child: Center(
              child: StateMessage(
                icon: Icons.shopping_bag_outlined,
                title: 'Keranjang kosong',
                message: 'Ketuk menu untuk menambahkan pesanan.',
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
            padding: EdgeInsets.only(bottom: pad),
            children: [
              header,
              SizedBox(height: theme.space(PaymentSpace.related)),
              for (final line in lines)
                EnterRise(
                  key: ValueKey(line.itemId),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: pad),
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Palette.outline),
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: theme.space(PaymentSpace.block),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    line.name,
                                    style: PosText.productName(
                                      tablet: armsLength(context),
                                    ),
                                  ),
                                  Text(
                                    '${line.quantity} × ${rupiah(line.unitPriceIdr)}',
                                    style: type.tabular(type.caption),
                                  ),
                                  SizedBox(
                                    height: theme.space(PaymentSpace.inline),
                                  ),
                                  AmountText(
                                    Money.idr(line.totalIdr),
                                    variant: AmountTextVariant.total,
                                  ),
                                ],
                              ),
                            ),
                            QuantityStepper(
                              name: line.name,
                              quantity: line.quantity,
                              onAdd: () => register.add(line.itemId),
                              onRemove: () => register.decrement(line.itemId),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              SizedBox(height: theme.space(PaymentSpace.group)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: PaymentPropertyList(
                  items: [
                    PaymentPropertyListItem(
                      label: 'Jumlah item',
                      valueText: '${register.cartCount}',
                    ),
                    PaymentPropertyListItem(
                      label: 'Total',
                      emphasis: true,
                      value: AmountText(
                        Money.idr(register.cartTotalIdr),
                        variant: AmountTextVariant.total,
                      ),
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
