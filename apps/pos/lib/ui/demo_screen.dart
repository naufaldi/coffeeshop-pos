import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import '../services/fake_services.dart';
import '../services/local_store.dart';

/// Controls a reviewer uses to stage the offline story.
class DemoScreen extends StatelessWidget {
  const DemoScreen({super.key});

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
                PaymentSection(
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
                        _FailSaveSwitch(store: store),
                    ],
                  ),
                ),
                SizedBox(height: theme.space(PaymentSpace.group)),
                PaymentSection(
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
                        onPressed: () async {
                          final recorded = register.sales
                              .where((s) => !s.isExample)
                              .length;
                          final unsynced =
                              register.pendingSales.length +
                              register.refusedCount;
                          final ok = await showPaymentConfirmDialog(
                            context,
                            title: 'Reset demo?',
                            message:
                                '$recorded penjualan yang tercatat di tablet '
                                'ini dan pesanan yang sedang berjalan akan '
                                'dihapus permanen'
                                '${register.syncEnabled && unsynced > 0 ? ', termasuk $unsynced yang belum tersinkron dan tidak akan dikirim' : ''}. '
                                'Riwayat contoh dikembalikan.',
                            confirmLabel: 'Hapus dan reset',
                            destructive: true,
                          );
                          if (!ok || !context.mounted) return;
                          if (!await register.resetDemo() && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Reset gagal. Penjualan di tablet ini '
                                  'tidak berubah.',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                    ],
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

class _FailSaveSwitch extends StatefulWidget {
  const _FailSaveSwitch({required this.store});

  final DriftSaleStore store;

  @override
  State<_FailSaveSwitch> createState() => _FailSaveSwitchState();
}

class _FailSaveSwitchState extends State<_FailSaveSwitch> {
  @override
  Widget build(BuildContext context) => PaymentSwitch(
    key: const Key('fail-next-write'),
    value: widget.store.failNextWrite,
    onChanged: (v) => setState(() => widget.store.failNextWrite = v),
    label: 'Gagalkan penyimpanan berikutnya',
    description:
        'Simpan atau reset berikutnya gagal di tengah jalan dan dibatalkan '
        'utuh: keranjang dan riwayat tetap seperti semula.',
  );
}
