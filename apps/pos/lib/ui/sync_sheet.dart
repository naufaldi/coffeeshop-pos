import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import '../services/fake_services.dart';
import 'widgets.dart';

/// A side panel on the tablet, so the register stays in view; a bottom
/// sheet on the phone.
Future<void> showSyncSheet(BuildContext context) => isTablet(context)
    ? showPaymentSideSheet<void>(
        context: context,
        builder: (_) => const SyncSheet(),
      )
    : showPaymentSheet<void>(
        context: context,
        builder: (_) => const SyncSheet(),
      );

class SyncSheet extends StatelessWidget {
  const SyncSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final connectivity = register.services.connectivity;
    final pending = register.pendingSales.length;
    final recorded = [
      for (final s in register.sales)
        if (!s.isExample) s,
    ].length;
    if (!register.syncEnabled) {
      return PaymentSheet(
        header: PaymentSheetHeader(
          title: 'Penyimpanan',
          subtitle: 'Kasir tetap jalan tanpa internet.',
          onClose: () => Navigator.of(context).pop(),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaymentBanner(
              tone: StatusTone.info,
              icon: Icons.phone_android,
              title: 'Mode lokal',
              message: saleStorageMessage(register),
            ),
            SizedBox(height: theme.space(PaymentSpace.block)),
            PaymentPropertyList(
              items: [
                PaymentPropertyListItem(
                  label: 'Tersimpan di perangkat',
                  valueText: '$recorded',
                ),
              ],
            ),
          ],
        ),
      );
    }
    final refused = register.refusedCount;
    final synced = recorded - pending - refused;
    final issue = register.syncIssue;
    final canRenew = register.canRenewAttach;
    return PaymentSheet(
      header: PaymentSheetHeader(
        title: 'Status sinkronisasi',
        subtitle: 'Kasir tetap jalan tanpa internet.',
        onClose: () => Navigator.of(context).pop(),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (issue != null)
            PaymentBanner(
              tone: StatusTone.danger,
              icon: Icons.cloud_off_outlined,
              title: 'Sinkronisasi berhenti',
              message: register.attachExpired
                  ? 'Permintaan sambungan kunjungan ini kedaluwarsa. Tekan '
                        'Sinkronkan sekarang untuk membuat permintaan baru. '
                        'Penjualan tetap di perangkat ini.'
                  : 'Server menolak kunjungan ini ($issue). Kasir tetap jalan; '
                        'penjualan tetap di perangkat ini sampai reset demo.',
            )
          else if (!register.online && (pending > 0 || refused == 0))
            const PaymentBanner(
              tone: StatusTone.warning,
              icon: Icons.cloud_off_outlined,
              title: 'Offline · sinkronisasi tertunda',
              message: 'Penjualan baru tetap tersimpan di perangkat.',
            )
          else if (register.syncing)
            const PaymentBanner(
              tone: StatusTone.info,
              icon: Icons.sync,
              title: 'Menyinkronkan…',
            )
          else
            PaymentBanner(
              tone: pending == 0 && refused == 0
                  ? StatusTone.success
                  : StatusTone.warning,
              icon: refused > 0
                  ? Icons.sync_problem
                  : Icons.cloud_done_outlined,
              title: pending > 0
                  ? '$pending menunggu sinkron'
                  : refused > 0
                  ? '$refused penjualan ditolak server'
                  : 'Semua penjualan tersinkron',
              message: refused > 0
                  ? 'Penjualan yang ditolak tidak dikirim ulang. Lihat alasannya '
                        'di Riwayat. Struk tetap sah di perangkat ini.'
                  : null,
            ),
          SizedBox(height: theme.space(PaymentSpace.block)),
          PaymentPropertyList(
            items: [
              PaymentPropertyListItem(
                label: 'Koneksi',
                valueText: register.online ? 'Online' : 'Offline',
              ),
              PaymentPropertyListItem(
                label: issue == null
                    ? 'Menunggu sinkronisasi'
                    : 'Sinkronisasi berhenti',
                valueText: '$pending',
              ),
              PaymentPropertyListItem(
                label: 'Tersinkron',
                valueText: '$synced',
              ),
              if (refused > 0)
                PaymentPropertyListItem(
                  label: 'Ditolak server',
                  valueText: '$refused',
                ),
            ],
          ),
          if (connectivity is FakeConnectivity) ...[
            SizedBox(height: theme.space(PaymentSpace.block)),
            PaymentSwitch(
              value: register.online,
              onChanged: (v) => connectivity.value = v,
              label: 'Koneksi internet (simulasi)',
            ),
          ],
        ],
      ),
      footer: PaymentButton(
        label: 'Sinkronkan sekarang',
        onPressed: issue == null
            ? register.online && pending > 0 && !register.syncing
                  ? register.syncNow
                  : null
            : canRenew
            ? register.renewAttach
            : null,
      ),
    );
  }
}
