import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'checkout_screen.dart';
import 'widgets.dart';

/// Phone: menu, then the cart as a separate step. Wide: both side by side.
class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Same breakpoint as the sidebar, so a phone in landscape keeps the
        // cart as its own step.
        if (isWide(context)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Expanded(child: _Catalog()),
              VerticalDivider(
                width: 1,
                color: PaymentTheme.of(context).outline,
              ),
              SizedBox(
                width: constraints.maxWidth < 900 ? 320 : 380,
                child: const CartPanel(),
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

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final gap = theme.space(PaymentSpace.block);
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
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(gap, gap, gap, 0),
            child: Row(
              children: [
                for (final category in [null, ...MenuCategory.values])
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: theme.space(PaymentSpace.related),
                    ),
                    child: ChoiceChip(
                      label: Text(category?.label ?? 'Semua'),
                      selected: register.category == category,
                      onSelected: (_) => register.filter(category),
                    ),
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
                  : (220 * k).clamp(220, 420),
              mainAxisExtent: compact
                  ? 2 * gap + ((24 + 20.0 * nameLines) * k).clamp(36, 1000)
                  : 76 + 64 * k,
              crossAxisSpacing: gap,
              mainAxisSpacing: gap,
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
    body: const CartPanel(),
  );
}

class CartPanel extends StatelessWidget {
  const CartPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final lines = register.cartLines;
    if (lines.isEmpty) {
      return const Center(
        child: StateMessage(
          icon: Icons.shopping_bag_outlined,
          title: 'Keranjang kosong',
          message: 'Ketuk menu untuk menambahkan pesanan.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(theme.space(PaymentSpace.block)),
            children: [
              Row(
                children: [
                  Expanded(child: Text('Pesanan', style: type.title)),
                  PaymentButton(
                    label: 'Kosongkan',
                    variant: PaymentButtonVariant.quiet,
                    width: PaymentWidth.hug,
                    onPressed: register.clearCart,
                  ),
                ],
              ),
              for (final line in lines) ...[
                Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: theme.space(PaymentSpace.inline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.name, style: type.heading),
                            Text(
                              '${line.quantity} × ${rupiah(line.unitPriceIdr)}',
                              style: type.tabular(type.caption),
                            ),
                            AmountText(Money.idr(line.totalIdr)),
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
                PaymentDivider(height: theme.space(PaymentSpace.related)),
              ],
              PaymentPropertyList(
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
            ],
          ),
        ),
        PaymentActionBar(
          total: Money.idr(register.cartTotalIdr),
          action: PaymentButton(
            key: const Key('pay-cash'),
            label: 'Bayar tunai',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CheckoutScreen()),
            ),
          ),
        ),
      ],
    );
  }
}
