import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'receipt_screen.dart';
import 'widgets.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final l10n = PaymentLocalizations.of(context);
    final gap = theme.space(PaymentSpace.block);
    final todays = [
      for (final s in register.sales)
        if (!s.isExample) s,
    ];
    return ListView(
      padding: EdgeInsets.all(gap),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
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
                SizedBox(height: gap),
                for (final sale in register.sales) ...[
                  PaymentRecordCard(
                    key: Key('sale-${sale.receiptNumber}'),
                    title: Text(sale.receiptNumber),
                    leading: const Icon(Icons.receipt_long_outlined),
                    metadata: Text(
                      '${l10n.formatDateTime(sale.createdAt)} · ${sale.itemCount} item · Tunai',
                    ),
                    trailing: AmountText(
                      Money.idr(sale.totalIdr),
                      variant: AmountTextVariant.total,
                    ),
                    hugTrailing: true,
                    footer: Wrap(
                      spacing: theme.space(PaymentSpace.related),
                      runSpacing: theme.space(PaymentSpace.inline),
                      children: [
                        SyncBadge(sale.syncState),
                        if (sale.isExample)
                          const PaymentBadge(
                            tone: StatusTone.neutral,
                            label: 'Contoh',
                          ),
                      ],
                    ),
                    onOpen: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ReceiptScreen(saleId: sale.id),
                      ),
                    ),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.related)),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
