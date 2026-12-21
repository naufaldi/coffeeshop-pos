import 'package:flutter/material.dart';
import 'package:rakit_ui/rakit_ui.dart';

import '../domain/models.dart';
import '../register/register_controller.dart';
import 'receipt_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class CheckoutRoute extends MaterialPageRoute<void> {
  CheckoutRoute(this.register) : super(builder: (_) => const CheckoutScreen());

  final RegisterController register;

  @override
  RoutePopDisposition get popDisposition =>
      register.saving ? RoutePopDisposition.doNotPop : super.popDisposition;
}

/// Cash tender: amount received, change, then a local save.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  AmountParseResult tendered = const AmountParseResult.issue(AmountIssue.empty);
  int? get cash => tendered.money?.minorUnits;

  /// Bumped when a quick amount is chosen, so the field shows it.
  int fieldGeneration = 0;

  /// Just below the cash field. Kept on screen above the keyboard so the
  /// shortfall message under the field is never hidden (200% text).
  final _belowField = GlobalKey();

  /// The failed-save banner, which appears at the end of a long screen.
  final _saveError = GlobalKey();

  /// Scrolls [key]'s widget just above the save bar after this frame.
  void _reveal(GlobalKey key) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = key.currentContext;
        if (target == null || !target.mounted) return;
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      });

  void pick(int amount) => setState(() {
    tendered = AmountParseResult.value(Money.idr(amount));
    fieldGeneration++;
  });

  Future<void> save(RegisterController register) async {
    if (ModalRoute.isCurrentOf(context) != true) return;
    final sale = await register.checkoutCash(cash!);
    if (!mounted) return;
    if (sale == null) {
      if (register.saveError != null) _reveal(_saveError);
      return;
    }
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
    final overLimit = tendered.issue == AmountIssue.aboveMaximum;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    if ((short || overLimit) && keyboardUp) {
      _reveal(_belowField);
    }
    final options = [
      PaymentAmountOption(Money.idr(total), label: 'Uang pas'),
      for (final note in const [20000, 50000, 100000])
        if (note > total) PaymentAmountOption(Money.idr(note)),
    ].take(4).toList();
    final picked = cash == null || fieldGeneration == 0
        ? null
        : options.where((o) => o.amount.minorUnits == cash).firstOrNull;
    final tablet = isTablet(context);
    final summary = PaymentSummary(
      title: 'Pesanan',
      // The action bar already shows the total.
      showHeadline: false,
      quote: PaymentQuote(
        revision: register.cartCount,
        lines: [
          for (final line in register.cartLines)
            QuoteLine(
              label: '${line.quantity}× ${line.name}',
              amount: Money.idr(line.totalIdr),
            ),
        ],
        total: Money.idr(total),
      ),
    );
    final tender = PaymentSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaymentFormFieldGroup(
            legend: 'Uang diterima',
            disabled: register.saving,
            children: [
              PaymentAmountChoice(
                key: const Key('cash-amounts'),
                options: options,
                selected: picked,
                cellKey: (option) => Key(
                  'cash-${option.label == null ? option.amount.minorUnits : 'exact'}',
                ),
                onSelected: register.saving
                    ? null
                    : (option) => pick(option.amount.minorUnits),
              ),
              PaymentCurrencyField(
                key: ValueKey('cash-field-$fieldGeneration'),
                label: 'Nominal lain',
                currency: 'IDR',
                maximum: const Money.idr(maxAmountIdr),
                initialText: fieldGeneration == 0 || cash == null
                    ? null
                    : const MoneyFormat(
                        'id',
                      ).format(Money.idr(cash!), withSymbol: false),
                errorText: short
                    ? 'Uang kurang ${rupiah(total - cash!)}'
                    : null,
                showErrors: short || overLimit,
                onChanged: (result) => setState(() => tendered = result),
              ),
            ],
          ),
          SizedBox(key: _belowField, height: theme.space(PaymentSpace.group)),
          // The change appears once the cash covers the bill.
          PaymentMotion.of(context).fullWidthSwap(
            cash != null && !short
                ? PaymentPropertyList(
                    key: const ValueKey('change-rows'),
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
                          variant: AmountTextVariant.large,
                        ),
                      ),
                    ],
                  )
                : const SizedBox(key: ValueKey('no-change'), width: 0),
          ),
          if (register.saveError != null) ...[
            SizedBox(height: theme.space(PaymentSpace.block)),
            PaymentBanner(
              key: _saveError,
              tone: StatusTone.danger,
              icon: Icons.error_outline,
              title: 'Gagal menyimpan',
              message: register.saveError,
              announce: true,
            ),
          ],
          SizedBox(height: theme.space(PaymentSpace.group)),
          Text(
            'Penjualan disimpan di perangkat ini dulu. Sinkronisasi ke cloud '
            'berjalan terpisah dan tidak menahan kasir.',
            style: type.caption,
          ),
        ],
      ),
    );
    final gutter = theme.space(
      tablet ? PaymentSpace.section : PaymentSpace.group,
    );
    return Scaffold(
      appBar: AppBar(
        leading: register.saving
            ? ExcludeSemantics(child: BackButton(color: theme.disabled))
            : null,
        title: Text(register.saving ? 'Menyimpan…' : 'Bayar tunai'),
      ),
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
                        const PaymentStepIndicator(
                          steps: ['Pesanan', 'Bayar', 'Struk'],
                          current: 1,
                        ),
                        SizedBox(height: gutter),
                        if (tablet)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 4, child: _Card(child: summary)),
                              SizedBox(width: gutter),
                              Expanded(flex: 5, child: _Card(child: tender)),
                            ],
                          )
                        // A phone puts the cash first, so the amounts are on
                        // screen without scrolling past a long order.
                        else ...[
                          tender,
                          SizedBox(height: gutter),
                          summary,
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // On a tablet Save stays above the keyboard, so the cashier never
          // has to close it first; while it is up the bar drops the total,
          // which the order card already shows. A phone has no room for the
          // bar over its keyboard: Done closes it and brings Save back.
          if (tablet || !keyboardUp)
            PaymentActionBar(
              total: keyboardUp ? null : Money.idr(total),
              action: PaymentButton(
                key: const Key('save-sale'),
                label: 'Simpan penjualan',
                busy: register.saving,
                busyLabel: 'Menyimpan penjualan',
                size: tablet ? PaymentSize.large : PaymentSize.medium,
                onPressed:
                    cash == null || short || total == 0 || register.saving
                    ? null
                    : () => save(register),
              ),
            ),
        ],
      ),
    );
  }
}

/// A white panel on the canvas for one half of a two-column tablet screen.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = PaymentTheme.of(context);
    return DecoratedBox(
      decoration: cardDecoration(theme),
      child: Padding(
        padding: EdgeInsets.all(theme.space(PaymentSpace.section)),
        child: child,
      ),
    );
  }
}
