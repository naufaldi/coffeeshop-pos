import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'theme.dart';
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
    final tablet = isTablet(context);
    final gutter = theme.space(
      tablet ? PaymentSpace.section : PaymentSpace.group,
    );
    final receipt = PaymentReceipt(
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
        methodLabel: sale.methodLabel,
      ),
      // The sync status beside or above the receipt says where it stands;
      // the kit's "payment succeeded" band would repeat it.
      showStatus: false,
    );
    final (tone, icon, title, message) = _syncCopy(
      sale.syncState,
      issue: sale.syncIssue,
      stopped: register.syncIssue != null && !sale.isExample,
      queued: register.syncEnabled && !sale.isExample,
    );
    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusHeader(tone: tone, icon: icon, title: title),
        SizedBox(height: theme.space(PaymentSpace.related)),
        Text(message, style: PaymentType.of(context).bodyFor(context)),
        if (sale.isExample) ...[
          SizedBox(height: theme.space(PaymentSpace.related)),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: PaymentBadge(tone: StatusTone.neutral, label: 'Contoh'),
          ),
        ],
        SizedBox(height: gutter),
        if (sale.cashTenderedIdr case final cash?)
          PaymentPropertyList(
            items: [
              PaymentPropertyListItem(
                label: 'Uang diterima',
                value: AmountText(Money.idr(cash)),
              ),
              PaymentPropertyListItem(
                label: 'Kembalian',
                emphasis: true,
                value: AmountText(
                  Money.idr(sale.changeIdr!),
                  variant: AmountTextVariant.large,
                ),
              ),
            ],
          )
        else
          PaymentBanner(
            tone: StatusTone.neutral,
            icon: Icons.qr_code,
            title: 'Dicatat oleh kasir',
            message: 'Aplikasi tidak memverifikasi pembayaran QR.',
          ),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: Text('Struk ${sale.receiptNumber}')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.all(gutter),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: tablet ? 1040 : 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (justSaved) ...[
                          const PaymentStepIndicator(
                            steps: ['Pesanan', 'Bayar', 'Struk'],
                            current: 2,
                          ),
                          SizedBox(height: gutter),
                        ],
                        if (tablet)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: receipt),
                              SizedBox(width: gutter),
                              Expanded(
                                flex: 4,
                                child: DecoratedBox(
                                  decoration: cardDecoration(theme),
                                  child: Padding(
                                    padding: EdgeInsets.all(
                                      theme.space(PaymentSpace.section),
                                    ),
                                    child: status,
                                  ),
                                ),
                              ),
                            ],
                          )
                        else ...[
                          status,
                          SizedBox(height: gutter),
                          receipt,
                        ],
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
                size: tablet ? PaymentSize.large : PaymentSize.medium,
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

/// Tone, icon, title and explanation of a sale's sync state.
(StatusTone, IconData, String, String) _syncCopy(
  SyncState state, {
  String? issue,
  required bool stopped,
  required bool queued,
}) => switch (state) {
  SyncState.savedOnDevice when stopped => (
    StatusTone.danger,
    Icons.cloud_off_outlined,
    'Sinkronisasi berhenti',
    'Pengiriman untuk kunjungan ini berhenti. Struk tetap sah di perangkat ini.',
  ),
  SyncState.savedOnDevice => (
    StatusTone.warning,
    Icons.phone_android,
    'Tersimpan di perangkat',
    queued
        ? 'Penjualan ini sah dan masih dalam antrean sinkronisasi. '
              'Pengiriman akan dicoba lagi otomatis.'
        : 'Penjualan ini sah dan tersimpan hanya di perangkat ini.',
  ),
  SyncState.syncing => (
    StatusTone.info,
    Icons.sync,
    'Menyinkronkan',
    'Dikirim dengan ID penjualan yang sama; tidak akan dobel.',
  ),
  SyncState.synced => (
    StatusTone.success,
    Icons.cloud_done_outlined,
    'Tersinkron',
    'Server sudah menerima penjualan ini.',
  ),
  SyncState.needsAttention => (
    StatusTone.danger,
    Icons.error_outline,
    'Perlu dicek',
    'Server menolak salinan penjualan ini (${issue ?? 'ditolak'}) dan '
        'tidak akan dikirim ulang. Struk tetap sah di perangkat ini.',
  ),
};
