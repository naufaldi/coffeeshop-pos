import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'theme.dart';
import 'widgets.dart';

/// Guest-first entry: the register opens without the API or Clerk.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final start = PaymentButton(
      key: const Key('start-guest'),
      label: 'Coba Coffeeshop',
      size: PaymentSize.large,
      onPressed: register.enterAsGuest,
    );
    // On a phone the one action that matters is pinned, so it is on the
    // first screen even at 200% text.
    final pinned = !isSplit(context);
    final page = Scaffold(
      bottomNavigationBar: pinned
          ? SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  theme.space(PaymentSpace.group),
                  theme.space(PaymentSpace.related),
                  theme.space(PaymentSpace.group),
                  theme.space(PaymentSpace.block),
                ),
                child: start,
              ),
            )
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(theme.space(PaymentSpace.group)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pinned) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: Palette.rail,
                          borderRadius: BorderRadius.circular(theme.radius),
                        ),
                        child: const Icon(
                          Icons.coffee_outlined,
                          color: Palette.railLogo,
                          size: 32,
                        ),
                      ),
                    ),
                    SizedBox(height: theme.space(PaymentSpace.group)),
                  ],
                  // The brand never breaks mid-word; at large text it
                  // shrinks to the line instead.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      pinned ? 'Coffeeshop' : 'Buka kasir',
                      style: type.display,
                    ),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.inline)),
                  Text(
                    'Kasir offline untuk kedai kopi fiktif. Semua menu, '
                    'harga dan transaksi adalah data contoh.',
                    style: type.bodyFor(context),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.group)),
                  PaymentBanner(
                    tone: StatusTone.info,
                    icon: Icons.wifi_off,
                    title: 'Bisa dipakai tanpa internet',
                    message: saleStorageMessage(register),
                  ),
                  SizedBox(height: theme.space(PaymentSpace.section)),
                  if (!pinned) ...[
                    start,
                    SizedBox(height: theme.space(PaymentSpace.related)),
                  ],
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
    if (pinned) return page;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Expanded(flex: 5, child: _BrandPanel()),
        Expanded(flex: 6, child: page),
      ],
    );
  }
}

/// The tablet's left half: the shop's name large on the dark rail surface
/// with the indigo coffee mark, so the first screen reads as a register.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final pad = theme.space(PaymentSpace.major) * 1.5;
    final topInset = MediaQuery.paddingOf(context).top;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (topInset > 0)
          ColoredBox(
            color: theme.canvas,
            child: SizedBox(height: topInset),
          ),
        Expanded(
          child: Material(
            color: Palette.rail,
            child: SafeArea(
              top: false,
              right: false,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: EdgeInsets.all(pad),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: Palette.railRaised,
                                borderRadius: theme.borderRadius,
                              ),
                              child: const Icon(
                                Icons.coffee_outlined,
                                color: Palette.railLogo,
                                size: 32,
                              ),
                            ),
                            const Spacer(),
                            // The brand never breaks mid-word; at large text it
                            // shrinks to the panel instead.
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                'Coffeeshop',
                                style: type.display.copyWith(
                                  color: Palette.railIconActive,
                                  fontSize: 56,
                                  height: 1.05,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.7,
                                ),
                              ),
                            ),
                            SizedBox(height: theme.space(PaymentSpace.group)),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Text(
                                RegisterScope.of(context).syncIssue != null
                                    ? 'Kasir tetap bisa dipakai. Buka Riwayat untuk melihat struk.'
                                    : RegisterScope.of(context).syncEnabled
                                    ? 'Catat penjualan tunai tanpa internet. Cek antrean '
                                          'sinkronisasi lewat lencana di layar kasir.'
                                    : 'Catat penjualan tunai tanpa internet. Struk tersedia '
                                          'hanya di perangkat ini.',
                                style: type
                                    .bodyFor(context)
                                    .copyWith(
                                      color: Palette.railIcon,
                                      fontSize: 17,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
