import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/domain/models.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

void main() {
  for (final (size, scale, paired) in [
    (const Size(390, 844), 1.0, false),
    (const Size(1280, 800), 1.0, true),
    (const Size(1280, 800), 2.0, false),
  ]) {
    testWidgets('browse 100 receipts at $size, text $scale', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final services = fakeServices(syncLatency: Duration.zero);
      addTearDown((services.store as DriftSaleStore).db.close);
      for (var i = 1; i <= 100; i++) {
        await services.store.save(
          id: 'sale-$i',
          createdAt: DateTime(2026, 12, 4, 9, i),
          lines: const [
            SaleLine(
              itemId: 'espresso',
              name: 'Espresso',
              unitPriceIdr: 18000,
              quantity: 1,
            ),
          ],
          cashTenderedIdr: 20000,
        );
      }
      await tester.pumpWidget(CoffeeshopApp(services: services));
      await tester.pumpAndSettle();
      final start = find.byKey(const Key('start-guest'));
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-history')));
      await tester.pumpAndSettle();

      final cards = find.byType(PaymentRecordCard, skipOffstage: false);
      expect(cards.evaluate().length, lessThan(20));
      expect(find.text('CONTOH-01'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'Penjualan kunjungan ini\s+100')),
        findsOneWidget,
      );
      final first = tester.getTopLeft(find.text('CS-0100'));
      final second = tester.getTopLeft(find.text('CS-0099'));
      if (paired) {
        expect(second.dy, first.dy);
        expect(second.dx, greaterThan(first.dx));
      } else {
        expect(second.dy, greaterThan(first.dy));
      }
      if (scale > 1) return;
      expect(
        tester.semantics.simulatedAccessibilityTraversal().map((n) => n.label),
        containsAllInOrder([
          contains('CS-0100'),
          contains('CS-0099'),
          contains('CS-0098'),
        ]),
      );
      if (paired) {
        for (var i = 0; i < 12; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          if (Focus.of(tester.element(find.text('CS-0100'))).hasFocus) break;
        }
        for (final receipt in ['CS-0100', 'CS-0099', 'CS-0098']) {
          expect(Focus.of(tester.element(find.text(receipt))).hasFocus, isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
        }
      }
      final oldest = find.byKey(const Key('sale-CS-0001'));
      await tester.scrollUntilVisible(
        oldest,
        550,
        scrollable: find
            .ancestor(of: cards.first, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      expect(cards.evaluate().length, lessThan(20));
      expect(find.text('CS-0100'), findsNothing);
      expect(find.text('Contoh'), findsNWidgets(3));
      (services.connectivity as FakeConnectivity).value = true;
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: oldest, matching: find.text('Tersinkron')),
        findsOneWidget,
      );
      final position = tester.getTopLeft(oldest);
      await tester.tap(
        find.descendant(
          of: oldest,
          matching: paired ? find.text('Tersinkron') : find.byType(AmountText),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Struk CS-0001'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(oldest), position);
    });
  }
}
