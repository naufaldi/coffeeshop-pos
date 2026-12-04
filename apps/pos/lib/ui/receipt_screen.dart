import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'widgets.dart';

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({
    super.key,
    required this.saleId,
    this.justSaved = false,
  });

  final String saleId;
  final bool justSaved;

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final sale = register.saleById(saleId);
    if (sale == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Struk')),
        body: const Center(
          child: StateMessage(
            icon: Icons.receipt_long_outlined,
            title: 'Struk tidak ditemukan',
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text('Struk ${sale.receiptNumber}')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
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
                        SizedBox(height: theme.space(PaymentSpace.block)),
                        PaymentReceipt(
                          data: PaymentReceiptData(
                            transactionId: sale.receiptNumber,
                            merchantName: 'Coffeeshop (demo)',
                            paidAt: sale.createdAt,
                            lines: [
                              for (final line in sale.lines)
                                QuoteLine(
                                  label: '${line.quantity}× ${line.name}',
                                  amount: Money.idr(line.totalIdr),
                                ),
                            ],
                            total: Money.idr(sale.totalIdr),
                            methodLabel: 'Tunai',
                          ),
                        ),
                        SizedBox(height: theme.space(PaymentSpace.group)),
                        PaymentPropertyList(
                          items: [
                            PaymentPropertyListItem(
                              label: 'Uang diterima',
                              value: AmountText(
                                Money.idr(sale.cashTenderedIdr),
                              ),
                            ),
                            PaymentPropertyListItem(
                              label: 'Kembalian',
                              emphasis: true,
                              value: AmountText(
                                Money.idr(sale.changeIdr),
                                variant: AmountTextVariant.total,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: theme.space(PaymentSpace.group)),
                        _SyncExplanation(
                          sale.syncState,
                          online: register.online,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (justSaved)
            PaymentActionBar(
              action: PaymentButton(
                key: const Key('new-sale'),
                label: 'Transaksi baru',
                onPressed: () {
                  register.showSection(RegisterSection.menu);
                  Navigator.of(context).pop();
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SyncExplanation extends StatelessWidget {
  const _SyncExplanation(this.state, {required this.online});

  final SyncState state;
  final bool online;

  @override
  Widget build(BuildContext context) => switch (state) {
    SyncState.savedOnDevice => PaymentBanner(
      tone: StatusTone.warning,
      icon: Icons.phone_android,
      title: 'Tersimpan di perangkat',
      message: online
          ? 'Penjualan ini sah dan menunggu giliran sinkron.'
          : 'Penjualan ini sah. Akan disinkronkan otomatis saat online.',
    ),
    SyncState.syncing => const PaymentBanner(
      tone: StatusTone.info,
      icon: Icons.sync,
      title: 'Menyinkronkan',
      message: 'Dikirim dengan ID penjualan yang sama; tidak akan dobel.',
    ),
    SyncState.synced => const PaymentBanner(
      tone: StatusTone.success,
      icon: Icons.cloud_done_outlined,
      title: 'Tersinkron',
      message: 'Server sudah menerima penjualan ini.',
    ),
  };
}
