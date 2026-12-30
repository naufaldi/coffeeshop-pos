import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import '../services/fake_services.dart';
import '../services/local_store.dart';
import 'theme.dart';

/// Controls a reviewer uses to stage the offline story.
class DemoScreen extends StatefulWidget {
  const DemoScreen({super.key});

  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  Future<void> _confirmReset(RegisterController register) async {
    final recorded = register.sales.where((s) => !s.isExample).length;
    final unsynced = register.pendingSales.length + register.refusedCount;
    final failed = ValueNotifier(false);
    try {
      await showPaymentAsyncConfirmDialog(
        context,
        title: 'Reset demo?',
        description: ValueListenableBuilder(
          valueListenable: failed,
          child: Text(
            '$recorded penjualan yang tercatat di tablet ini dan pesanan '
            'yang sedang berjalan akan dihapus permanen'
            '${register.syncEnabled && unsynced > 0 ? ', termasuk $unsynced yang belum tersinkron dan tidak akan dikirim' : ''}. '
            'Riwayat contoh dikembalikan.',
          ),
          builder: (context, showError, warning) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showError) ...[
                const PaymentBanner(
                  tone: StatusTone.danger,
                  title: 'Reset gagal. Penjualan di tablet ini tidak berubah.',
                  announce: true,
                ),
                SizedBox(
                  height: PaymentTheme.of(context).space(PaymentSpace.block),
                ),
              ],
              warning!,
            ],
          ),
        ),
        confirmLabel: 'Hapus dan reset',
        pendingLabel: 'Mereset demo…',
        destructive: true,
        onConfirm: () async {
          failed.value = false;
          final committed = await register.resetDemo();
          if (!committed && mounted) {
            setState(() {});
            failed.value = true;
          }
          return committed;
        },
      );
    } finally {
      failed.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final connectivity = register.services.connectivity;
    final store = register.services.store;
    return ListView(
      padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: cardDecoration(theme),
                  child: Padding(
                    padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
                    child: PaymentSection(
                      title: register.syncEnabled
                          ? 'Simulasi jaringan'
                          : 'Simulasi gangguan',
                      child: Column(
                        children: [
                          if (register.syncEnabled &&
                              connectivity is FakeConnectivity)
                            PaymentSwitch(
                              key: const Key('toggle-online'),
                              value: register.online,
                              onChanged: (v) => connectivity.value = v,
                              label: 'Koneksi internet',
                              description:
                                  'Matikan untuk mencoba kasir offline; nyalakan untuk sinkron.',
                            ),
                          if (store is DriftSaleStore)
                            PaymentSwitch(
                              key: const Key('fail-next-write'),
                              value: store.failNextWrite,
                              onChanged: (v) =>
                                  setState(() => store.failNextWrite = v),
                              label: 'Gagalkan penyimpanan berikutnya',
                              description:
                                  'Simpan atau reset berikutnya gagal di tengah jalan dan dibatalkan '
                                  'utuh: keranjang dan riwayat tetap seperti semula.',
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(height: theme.space(PaymentSpace.group)),
                DecoratedBox(
                  decoration: cardDecoration(theme),
                  child: Padding(
                    padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
                    child: PaymentSection(
                      title: 'Kunjungan',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Mode tamu · penjualan tersimpan di tablet ini dan '
                            'tetap ada setelah aplikasi ditutup.',
                            style: PaymentType.of(context).caption,
                          ),
                          SizedBox(height: theme.space(PaymentSpace.block)),
                          PaymentButton(
                            label: 'Reset demo',
                            variant: PaymentButtonVariant.destructive,
                            key: const Key('reset-demo'),
                            onPressed: () => _confirmReset(register),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
