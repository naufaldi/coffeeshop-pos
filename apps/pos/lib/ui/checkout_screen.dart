import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../register/register_controller.dart';
import 'receipt_screen.dart';
import 'widgets.dart';

/// Cash tender: amount received, change, then a local save.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  int? cash;

  /// Bumped when a quick amount is chosen, so the field shows it.
  int fieldGeneration = 0;

  /// Just below the cash field. Kept on screen above the keyboard so the
  /// shortfall message under the field is never hidden (200% text).
  final _belowField = GlobalKey();

  void _revealShortfall() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = _belowField.currentContext;
    if (target == null || !target.mounted) return;
    Scrollable.ensureVisible(
      target,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  });

  void pick(int amount) => setState(() {
    cash = amount;
    fieldGeneration++;
  });

  Future<void> save(RegisterController register) async {
    final sale = await register.checkoutCash(cash!);
    if (sale == null || !mounted) return;
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => ReceiptScreen(saleId: sale.id, justSaved: true),
      ),
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    final register = RegisterScope.of(context);
    final theme = PaymentTheme.of(context);
    final type = PaymentType.of(context);
    final total = register.cartTotalIdr;
    final short = cash != null && cash! < total;
    if (short && MediaQuery.viewInsetsOf(context).bottom > 0) {
      _revealShortfall();
    }
    final quick = <int>{
      total,
      for (final note in const [20000, 50000, 100000])
        if (note > total) note,
    }.take(4);
    return Scaffold(
      appBar: AppBar(title: const Text('Bayar tunai')),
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
                        Text(
                          'Total tagihan',
                          style: type.label.copyWith(
                            color: theme.textSecondary,
                          ),
                        ),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: AmountText(
                            Money.idr(total),
                            variant: AmountTextVariant.display,
                          ),
                        ),
                        SizedBox(height: theme.space(PaymentSpace.group)),
                        Text('Uang diterima', style: type.heading),
                        SizedBox(height: theme.space(PaymentSpace.related)),
                        Wrap(
                          spacing: theme.space(PaymentSpace.related),
                          runSpacing: theme.space(PaymentSpace.related),
                          children: [
                            for (final amount in quick)
                              PaymentButton(
                                key: Key('cash-$amount'),
                                label: amount == total
                                    ? 'Uang pas'
                                    : rupiah(amount),
                                variant: cash == amount
                                    ? PaymentButtonVariant.primary
                                    : PaymentButtonVariant.secondary,
                                width: PaymentWidth.hug,
                                onPressed: () => pick(amount),
                              ),
                          ],
                        ),
                        SizedBox(height: theme.space(PaymentSpace.block)),
                        PaymentCurrencyField(
                          key: ValueKey('cash-field-$fieldGeneration'),
                          label: 'Nominal lain',
                          currency: 'IDR',
                          initialText: fieldGeneration == 0 || cash == null
                              ? null
                              : const MoneyFormat(
                                  'id',
                                ).format(Money.idr(cash!), withSymbol: false),
                          errorText: short
                              ? 'Uang kurang ${rupiah(total - cash!)}'
                              : null,
                          showErrors: short,
                          onChanged: (result) =>
                              setState(() => cash = result.money?.minorUnits),
                        ),
                        SizedBox(
                          key: _belowField,
                          height: theme.space(PaymentSpace.group),
                        ),
                        if (cash != null && !short)
                          PaymentPropertyList(
                            items: [
                              PaymentPropertyListItem(
                                label: 'Uang diterima',
                                value: AmountText(Money.idr(cash!)),
                              ),
                              PaymentPropertyListItem(
                                label: 'Kembalian',
                                emphasis: true,
                                value: AmountText(
                                  Money.idr(cash! - total),
                                  key: const Key('change'),
                                  variant: AmountTextVariant.total,
                                ),
                              ),
                            ],
                          ),
                        if (register.saveError != null) ...[
                          SizedBox(height: theme.space(PaymentSpace.block)),
                          PaymentBanner(
                            tone: StatusTone.danger,
                            icon: Icons.error_outline,
                            title: 'Gagal menyimpan',
                            message: register.saveError,
                            announce: true,
                          ),
                        ],
                        SizedBox(height: theme.space(PaymentSpace.group)),
                        Text(
                          'Penjualan disimpan di perangkat ini dulu. Sinkronisasi '
                          'ke cloud berjalan terpisah dan tidak menahan kasir.',
                          style: type.caption,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // While the keyboard is up the amount, its error and the change
          // need the room; Done closes it and brings the save action back.
          if (MediaQuery.viewInsetsOf(context).bottom == 0)
            PaymentActionBar(
              total: Money.idr(total),
              action: PaymentButton(
                key: const Key('save-sale'),
                label: 'Simpan penjualan',
                onPressed: cash == null || short || total == 0
                    ? null
                    : () => save(register),
              ),
            ),
        ],
      ),
    );
  }
}
