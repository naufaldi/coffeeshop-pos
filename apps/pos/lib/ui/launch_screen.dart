import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';

/// Guest-first entry: the register opens without the API or Clerk.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: theme.accent,
                        borderRadius: BorderRadius.circular(theme.radius),
                      ),
                      child: Icon(
                        Icons.coffee,
                        color: theme.onAccent,
                        size: 32,
                      ),
                    ),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.group)),
                  Text('Coffeeshop', style: type.display),
                  SizedBox(height: theme.space(PaymentSpace.inline)),
                  Text(
                    'Kasir offline untuk kedai kopi fiktif. Semua menu, '
                    'harga dan transaksi adalah data contoh.',
                    style: type.bodyFor(context),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.group)),
                  const PaymentBanner(
                    tone: StatusTone.info,
                    icon: Icons.wifi_off,
                    title: 'Bisa dipakai tanpa internet',
                    message:
                        'Penjualan tunai disimpan di perangkat ini dulu, lalu '
                        'disinkronkan saat koneksi kembali.',
                  ),
                  SizedBox(height: theme.space(PaymentSpace.section)),
                  PaymentButton(
                    key: const Key('start-guest'),
                    label: 'Coba Coffeeshop',
                    size: PaymentSize.large,
                    onPressed: register.enterAsGuest,
                  ),
                  SizedBox(height: theme.space(PaymentSpace.related)),
                  const PaymentButton(
                    label: 'Masuk dengan Clerk',
                    variant: PaymentButtonVariant.secondary,
                    onPressed: null,
                  ),
                  SizedBox(height: theme.space(PaymentSpace.inline)),
                  Text(
                    'Masuk akun menyusul. Mode tamu tidak perlu akun.',
                    style: type.caption,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
