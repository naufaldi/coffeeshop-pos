import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'receipt_screen.dart';
import 'widgets.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  void _open(BuildContext context, String saleId) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ReceiptScreen(saleId: saleId)),
  );

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final l10n = PaymentLocalizations.of(context);
    final wide = isTablet(context);
    final gap = theme.space(wide ? PaymentSpace.section : PaymentSpace.block);
    final todays = [
      for (final s in register.sales)
        if (!s.isExample) s,
    ];
    return ListView(
      padding: EdgeInsets.all(gap),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1040 : 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PaymentPropertyList(
                  orientation: Axis.horizontal,
                  items: [
                    PaymentPropertyListItem(
                      label: 'Penjualan kunjungan ini',
                      valueText: '${todays.length}',
                    ),
                    PaymentPropertyListItem(
                      label: 'Belum tersinkron',
                      valueText: '${register.pendingSales.length}',
                    ),
                  ],
                ),
                // Two columns of receipts on the tablet; one at large text,
                // where a card needs the full width.
                LayoutBuilder(
                  builder: (context, box) {
                    final columns = wide && !PaymentType.isLarge(context)
                        ? 2
                        : 1;
                    final spacing = theme.space(PaymentSpace.group);
                    final width =
                        (box.maxWidth - spacing * (columns - 1)) / columns;
                    return Wrap(
                      spacing: spacing,
                      runSpacing: theme.space(
                        wide ? PaymentSpace.group : PaymentSpace.related,
                      ),
                      children: [
                        for (final sale in register.sales)
                          SizedBox(
                            width: width,
                            child:
                                // TODO(rakit#433): Rakit's card opens only from its title
                                // block; the amount and footer open the receipt too.
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  excludeFromSemantics: true,
                                  onTap: () => _open(context, sale.id),
                                  child: PaymentRecordCard(
                                    key: Key('sale-${sale.receiptNumber}'),
                                    title: Text(sale.receiptNumber),
                                    leading: const Icon(
                                      Icons.receipt_long_outlined,
                                    ),
                                    metadata: Text(
                                      '${l10n.formatDateTime(sale.createdAt)} · ${sale.itemCount} item · Tunai',
                                    ),
                                    trailing: AmountText(
                                      Money.idr(sale.totalIdr),
                                      variant: AmountTextVariant.total,
                                    ),
                                    hugTrailing: true,
                                    footer: Wrap(
                                      spacing: theme.space(
                                        PaymentSpace.related,
                                      ),
                                      runSpacing: theme.space(
                                        PaymentSpace.inline,
                                      ),
                                      children: [
                                        SyncBadge(sale.syncState),
                                        if (sale.isExample)
                                          const PaymentBadge(
                                            tone: StatusTone.neutral,
                                            label: 'Contoh',
                                          ),
                                      ],
                                    ),
                                    onOpen: () => _open(context, sale.id),
                                  ),
                                ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
