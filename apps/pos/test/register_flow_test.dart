import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

const _syncLatency = Duration(seconds: 1);

Future<RegisterServices> _launch(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = fakeServices(
    syncLatency: _syncLatency,
    clock: () => DateTime(2026, 12, 4, 9, 30),
  );
  await tester.pumpWidget(CoffeeshopApp(services: services));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('start-guest')));
  await tester.pumpAndSettle();
  return services;
}

Future<void> _ringUpP2Order(WidgetTester tester) async {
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
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('phone: offline cash sale, receipt, history, then sync', (
    tester,
  ) async {
    final services = await _launch(tester, const Size(390, 844));
    expect(find.text('Offline'), findsOneWidget);

    await _ringUpP2Order(tester);
    // The phone keeps the cart as a separate step.
    expect(find.byKey(const Key('pay-cash')), findsNothing);
    await tester.tap(find.byKey(const Key('open-cart')));
    await tester.pumpAndSettle();
    expect(find.text('Rp48.000'), findsWidgets);

    await tester.tap(find.byKey(const Key('pay-cash')));
    await tester.pumpAndSettle();

    // Short cash is rejected and nothing is saved.
    await tester.enterText(
      find.descendant(
        of: find.byType(PaymentCurrencyField),
        matching: find.byType(TextField),
      ),
      '40000',
    );
    await tester.pumpAndSettle();
    expect(find.text('Uang kurang Rp8.000'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save-sale')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Bayar tunai'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cash-50000')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AmountText>(find.byKey(const Key('change'))).money,
      const Money.idr(2000),
    );

    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(find.text('Struk CS-0001'), findsOneWidget);
    expect(find.text('Tersimpan di perangkat'), findsWidgets);

    await tester.tap(find.byKey(const Key('new-sale')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riwayat'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale-CS-0001')), findsOneWidget);
    expect(find.text('Offline · 1'), findsOneWidget);

    // Reconnect: the queued sale uploads once and is marked synced.
    (services.connectivity as FakeConnectivity).value = true;
    await tester.pump();
    expect(find.text('Sinkron…'), findsOneWidget);
    await tester.pump(_syncLatency);
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    expect((services.sync as FakeSyncGateway).accepted, hasLength(1));
    expect(find.byKey(const Key('sale-CS-0001')), findsOneWidget);
  });

  testWidgets('a failed local save keeps the cart and shows no receipt', (
    tester,
  ) async {
    final services = await _launch(tester, const Size(390, 844));
    await _ringUpP2Order(tester);
    await tester.tap(find.byKey(const Key('open-cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pay-cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cash-50000')));
    await tester.pumpAndSettle();

    (services.store as InMemorySaleStore).failNextSave = true;
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(find.text('Gagal menyimpan'), findsOneWidget);
    expect(find.text('Struk CS-0001'), findsNothing);

    // Retry saves the same cart.
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Struk CS-'), findsOneWidget);
  });

  testWidgets('tablet shows the menu and the cart together', (tester) async {
    await _launch(tester, const Size(1280, 800));
    await _ringUpP2Order(tester);
    expect(find.byKey(const Key('open-cart')), findsNothing);
    expect(find.byKey(const Key('pay-cash')), findsOneWidget);
    expect(find.text('Pesanan'), findsOneWidget);

    // A category chip filters the grid and says how many items it holds.
    // TODO(rakit#431): Rakit's chips take no per-chip key, so the
    // test finds the chip by its spoken label.
    final semantics = tester.ensureSemantics();
    // The taller tiles scrolled the chips away while ringing up.
    await tester.scrollUntilVisible(
      find.byKey(const Key('categories')),
      -100,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final food = find.descendant(
      of: find.byKey(const Key('categories')),
      matching: find.bySemanticsLabel('Makanan, 3 item'),
    );
    expect(food, findsOneWidget);
    await tester.ensureVisible(food);
    await tester.pumpAndSettle();
    await tester.tap(food);
    await tester.pumpAndSettle();
    semantics.dispose();
    expect(find.byKey(const Key('add-es-kopi-susu')), findsNothing);
    expect(find.byKey(const Key('add-roti-bakar-keju')), findsOneWidget);

    // At one, the stepper's minus is a delete that drops the line.
    await tester.tap(find.byTooltip('Hapus Roti Bakar Cokelat'));
    await tester.pumpAndSettle();
    expect(find.text('2 item'), findsOneWidget);
    expect(find.text('Roti Bakar Cokelat'), findsOneWidget);
  });
}
