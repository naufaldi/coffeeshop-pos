import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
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
    final stopped = register.syncIssue != null;
    final refused = register.refusedCount;
    final gap = theme.space(wide ? PaymentSpace.section : PaymentSpace.block);
    final sales = register.sales;
    final columns = wide && !PaymentType.isLarge(context) ? 2 : 1;
    final summary = PaymentPropertyList(
      orientation: Axis.horizontal,
      items: [
        PaymentPropertyListItem(
          label: 'Penjualan kunjungan ini',
          valueText: '${sales.where((sale) => !sale.isExample).length}',
        ),
        if (register.syncEnabled)
          PaymentPropertyListItem(
            label: stopped ? 'Sinkronisasi berhenti' : 'Menunggu sinkronisasi',
            valueText: '${register.pendingSales.length}',
          ),
        if (register.syncEnabled && refused > 0)
          PaymentPropertyListItem(
            label: 'Ditolak server',
            valueText: '$refused',
          ),
      ],
    );

    Widget card(Sale sale) => PaymentRecordCard(
      key: Key('sale-${sale.receiptNumber}'),
      title: Text(sale.receiptNumber),
      leading: const Icon(Icons.receipt_long_outlined),
      metadata: Text(
        '${l10n.formatDateTime(sale.createdAt)} · ${sale.itemCount} item · ${sale.methodLabel}',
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
          SyncBadge(sale.syncState, stopped: stopped && !sale.isExample),
          if (sale.isExample)
            const PaymentBadge(tone: StatusTone.neutral, label: 'Contoh'),
        ],
      ),
      // The amount and badges are read-only.
      openWholeCard: true,
      onOpen: () => _open(context, sale.id),
    );

    return PaymentCollection(
      padding: EdgeInsets.all(gap),
      maxContentWidth: wide ? 1040 : 720,
      rowGap: wide ? PaymentSpace.group : PaymentSpace.related,
      placeholder: summary,
      rowCount: (sales.length + columns - 1) ~/ columns,
      findItemIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        final index = sales.indexWhere((sale) => sale.id == key.value);
        return index < 0 || index % columns != 0 ? null : index ~/ columns;
      },
      rowBuilder: (context, row) {
        final first = row * columns;
        return Column(
          key: ValueKey(sales[first].id),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (row == 0) summary,
            if (columns == 1)
              card(sales[first])
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: card(sales[first])),
                  SizedBox(width: theme.space(PaymentSpace.group)),
                  if (first + 1 < sales.length)
                    Expanded(child: card(sales[first + 1]))
                  else
                    const Spacer(),
                ],
              ),
          ],
        );
      },
    );
  }
}
