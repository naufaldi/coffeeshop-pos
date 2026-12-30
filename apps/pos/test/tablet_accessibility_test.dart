import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:coffeeshop_pos/ui/menu_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

/// Issue #23: on a tablet the same cash sale completes in landscape and
/// portrait, at 100% and 200% text, with the keyboard up while typing cash,
/// and every control the cashier taps is at least 48 dp.
void main() {
  // A tap that lands on nothing means the control was hidden: fail.
  WidgetController.hitTestWarningShouldBeFatal = true;

  const landscape = Size(1280, 800);
  const portrait = Size(800, 1280);

  /// A tablet keyboard covers about 40% of the screen.
  double keyboardFor(Size size) => (size.height * 0.4).roundToDouble();

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<RegisterServices> launch(
    WidgetTester tester,
    Size size,
    double scale,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final services = fakeServices(syncLatency: Duration.zero);
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('start-guest')));
    return services;
  }

  /// The pinned bar holding Save, whose top edge ends the visible content.
  Rect saveBar(WidgetTester tester) => tester.getRect(
    find.ancestor(
      of: find.byKey(const Key('save-sale')),
      matching: find.byType(PaymentActionBar),
    ),
  );

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  Future<void> ringUp(WidgetTester tester) async {
    for (final id in ['es-kopi-susu', 'es-kopi-susu', 'roti-bakar-cokelat']) {
      final tile = find.byKey(Key('add-$id'));
      await tester.scrollUntilVisible(
        tile,
        100,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(tester, tile);
    }
  }

  /// The order beside the menu: both lines, their quantities and Pay.
  Future<void> expectOrderBesideMenu(WidgetTester tester) async {
    expect(find.byKey(const Key('open-cart')), findsNothing);
    final cart = find.byType(CartPanel);
    expect(cart, findsOneWidget);
    final cartScroll = find
        .descendant(of: cart, matching: find.byType(Scrollable))
        .first;
    final coffeeLine = find.descendant(
      of: cart,
      matching: find.byKey(const ValueKey('es-kopi-susu')),
    );
    await tester.scrollUntilVisible(coffeeLine, -120, scrollable: cartScroll);
    expect(
      find.descendant(of: coffeeLine, matching: find.text('Rp18.000 / gelas')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: coffeeLine, matching: find.text('2')),
      findsOneWidget,
    );
    final toastLine = find.descendant(
      of: cart,
      matching: find.byKey(const ValueKey('roti-bakar-cokelat')),
    );
    await tester.scrollUntilVisible(toastLine, 120, scrollable: cartScroll);
    expect(
      find.descendant(of: toastLine, matching: find.text('Rp12.000 / porsi')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: toastLine, matching: find.text('1')),
      findsOneWidget,
    );
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '3');
    expect(find.byKey(const Key('pay-cash')), findsOneWidget);
  }

  Future<void> expectTargets(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  for (final scale in [1.0, 2.0]) {
    final text = '${(scale * 100).round()}%';

    testWidgets('rotating mid-order keeps the order at $text', (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester, landscape, scale);
      await ringUp(tester);
      await expectOrderBesideMenu(tester);
      await expectTargets(tester);

      await resize(tester, portrait);
      await expectOrderBesideMenu(tester);
      await expectTargets(tester);

      // Into checkout upright, pick cash, then turn back to landscape.
      await tap(tester, find.byKey(const Key('pay-cash')));
      await tap(tester, find.byKey(const Key('cash-50000')));
      await expectTargets(tester);
      await resize(tester, landscape);
      expect(
        tester.widget<AmountText>(find.byKey(const Key('change'))).money,
        const Money.idr(2000),
      );
      expect(find.text('2× Es Kopi Susu'), findsOneWidget);
      await expectTargets(tester);

      await tester.tap(find.byKey(const Key('save-sale')));
      await tester.pumpAndSettle();
      expect(find.text('Struk CS-0001'), findsOneWidget);
      await expectTargets(tester);
      await resize(tester, portrait);
      expect(find.text('Struk CS-0001'), findsOneWidget);
      await expectTargets(tester);
      await tester.tap(find.byKey(const Key('new-sale')));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada pesanan'), findsOneWidget);
      semantics.dispose();
    });
  }

  for (final (name, size) in [
    ('landscape', landscape),
    ('portrait', portrait),
  ]) {
    testWidgets('200% text with the keyboard up: the shortfall and Save stay '
        'on screen, and Save works without closing it ($name)', (tester) async {
      await launch(tester, size, 2.0);
      await ringUp(tester);
      await tap(tester, find.byKey(const Key('pay-cash')));

      final field = find.descendant(
        of: find.byType(PaymentCurrencyField),
        matching: find.byType(TextField),
      );
      // Worst case: the field sits at the bottom edge when the keyboard
      // rises, so only the caret would be scrolled into view.
      await Scrollable.ensureVisible(tester.element(field), alignment: 1);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      final keyboard = keyboardFor(size);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      await tester.enterText(field, '40000');
      await tester.pumpAndSettle();

      // Save stays above the keyboard; the field and its shortfall sit
      // above Save, uncut.
      final save = find.byKey(const Key('save-sale'));
      expect(save, findsOneWidget);
      expect(
        tester.getRect(save).bottom,
        lessThanOrEqualTo(size.height - keyboard),
      );
      final error = find.text('Uang kurang Rp8.000');
      expect(error, findsOneWidget);
      expect(
        tester.getRect(error).bottom,
        lessThanOrEqualTo(saveBar(tester).top),
      );
      expect(tester.getRect(field).top, greaterThanOrEqualTo(0));

      // Enough cash clears it; Save works with the keyboard still up.
      await tester.enterText(field, '50000');
      await tester.pumpAndSettle();
      expect(error, findsNothing);
      expect(tester.getSize(save).height, greaterThanOrEqualTo(48));
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Struk CS-0001'), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final next = find.byKey(const Key('new-sale'));
      expect(tester.getRect(next).bottom, lessThanOrEqualTo(size.height));
      await tester.tap(next);
      await tester.pumpAndSettle();
    });

    testWidgets('200% text: a failed save shows its error above the save '
        'bar, and the retry saves once ($name)', (tester) async {
      final services = await launch(tester, size, 2.0);
      await ringUp(tester);
      await tap(tester, find.byKey(const Key('pay-cash')));
      await tap(tester, find.byKey(const Key('cash-50000')));

      (services.store as DriftSaleStore).failNextWrite = true;
      await tester.tap(find.byKey(const Key('save-sale')));
      await tester.pumpAndSettle();
      final banner = find.ancestor(
        of: find.text('Gagal menyimpan'),
        matching: find.byType(PaymentBanner),
      );
      expect(banner, findsOneWidget);
      final rect = tester.getRect(banner);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(saveBar(tester).top));

      await tester.tap(find.byKey(const Key('save-sale')));
      await tester.pumpAndSettle();
      expect(find.text('Struk CS-0001'), findsOneWidget);
    });
  }
}
