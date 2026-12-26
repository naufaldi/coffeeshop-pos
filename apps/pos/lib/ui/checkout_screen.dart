import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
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

/// A sale is saved only after cash entry or an explicit cashier check.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  bool qr = false;
  bool checked = false;
  late final shopCode = _loadCode();

  Future<(QrCode, bool)?> _loadCode() async {
    try {
      final payload = (await rootBundle.loadString(
        'assets/qr/shop.txt',
        cache: false,
      )).trim();
      if (payload.isEmpty) return null;
      final code = QrValidator.validate(data: payload).qrCode;
      return code == null ? null : (code, payload == 'COFFEESHOP-DEMO');
    } catch (_) {
      return null;
    }
  }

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
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ),
        );
      });

  void pick(int amount) => setState(() {
    tendered = AmountParseResult.value(Money.idr(amount));
    fieldGeneration++;
  });

  Future<void> save(RegisterController register) async {
    if (ModalRoute.isCurrentOf(context) != true) return;
    if (qr && !checked) return;
    final sale = await (qr
        ? register.confirmQr()
        : register.checkoutCash(cash!));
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
          PaymentTabs(
            fitted: true,
            tabs: const [
              PaymentTab(label: 'Tunai'),
              PaymentTab(label: 'QR'),
            ],
            selectedIndex: qr ? 1 : 0,
            onSelected: (index) {
              if (register.saving || qr == (index == 1)) return;
              FocusScope.of(context).unfocus();
              setState(() {
                qr = index == 1;
                checked = false;
                tendered = const AmountParseResult.issue(AmountIssue.empty);
                fieldGeneration = 0;
              });
            },
          ),
          SizedBox(height: theme.space(PaymentSpace.group)),
          if (qr)
            FutureBuilder(
              future: shopCode,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: PaymentSpinner());
                }
                final code = snapshot.data;
                if (code == null) {
                  return PaymentBanner(
                    tone: StatusTone.warning,
                    icon: Icons.qr_code,
                    title: 'QR toko belum tersedia',
                    message: 'Pilih Tunai untuk melanjutkan.',
                  );
                }
                return Column(
                  children: [
                    Text(
                      code.$2 ? 'Contoh • Bukan untuk pembayaran' : 'QR toko',
                      style: type.bodyFor(context),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: theme.space(PaymentSpace.related)),
                    QrImageView.withQr(
                      qr: code.$1,
                      size: 204,
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.all(26),
                      semanticsLabel: code.$2 ? 'QR contoh' : 'QR toko',
                    ),
                    SizedBox(height: theme.space(PaymentSpace.group)),
                    PaymentCheckbox(
                      key: const Key('qr-checked'),
                      value: checked,
                      onChanged: register.saving
                          ? null
                          : (value) => setState(() => checked = value),
                      label:
                          'Saya sudah mengecek ${rupiah(total)} masuk ke rekening toko',
                      description:
                          'Periksa mutasi rekening. Aplikasi ini tidak memverifikasi pembayaran.',
                    ),
                  ],
                );
              },
            )
          else ...[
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
          ],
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
          if (!qr) Text(saleStorageMessage(register), style: type.caption),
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
        title: Text(
          register.saving
              ? 'Menyimpan…'
              : qr
              ? 'Bayar QR'
              : 'Bayar tunai',
        ),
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
                    (qr ? !checked : cash == null || short) ||
                        total == 0 ||
                        register.saving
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
