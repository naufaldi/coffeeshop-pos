import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import '../services/fake_services.dart';

/// Controls a reviewer uses to stage the offline story with the fakes.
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
                  title: 'Simulasi jaringan',
                  child: Column(
                    children: [
                      if (connectivity is FakeConnectivity)
                        PaymentSwitch(
                          key: const Key('toggle-online'),
                          value: register.online,
                          onChanged: (v) => connectivity.value = v,
                          label: 'Koneksi internet',
                          description:
                              'Matikan untuk mencoba kasir offline; nyalakan untuk sinkron.',
                        ),
                      if (store is InMemorySaleStore)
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
                        'Mode tamu · data di perangkat ini saja. Penyimpanan '
                        'masih sementara (dalam memori) di versi UI ini.',
                        style: PaymentType.of(context).caption,
                      ),
                      SizedBox(height: theme.space(PaymentSpace.block)),
                      PaymentButton(
                        label: 'Reset demo',
                        variant: PaymentButtonVariant.destructive,
                        onPressed: () async {
                          final ok = await showPaymentConfirmDialog(
                            context,
                            title: 'Reset demo?',
                            message:
                                'Semua penjualan di perangkat ini, termasuk '
                                '${register.pendingSales.length} yang belum '
                                'tersinkron, akan dihapus. Riwayat contoh '
                                'dikembalikan.',
                            confirmLabel: 'Hapus dan reset',
                            destructive: true,
                          );
                          if (ok) await register.resetDemo();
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

  final InMemorySaleStore store;

  @override
  State<_FailSaveSwitch> createState() => _FailSaveSwitchState();
}

class _FailSaveSwitchState extends State<_FailSaveSwitch> {
  @override
  Widget build(BuildContext context) => PaymentSwitch(
    value: widget.store.failNextSave,
    onChanged: (v) => setState(() => widget.store.failNextSave = v),
    label: 'Gagalkan penyimpanan berikutnya',
    description: 'Untuk melihat keranjang tetap utuh saat penyimpanan gagal.',
  );
}
