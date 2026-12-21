import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

void main() {
  testWidgets('missing shop code blocks QR without blocking cash', (
    tester,
  ) async {
    final services = fakeServices();
    final store = services.store as DriftSaleStore;
    addTearDown(store.db.close);
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pay-cash')));
    await tester.pumpAndSettle();
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (_) async => null,
    );
    await tester.tap(find.text('QR'));
    await tester.pumpAndSettle();
    expect(find.text('QR toko belum tersedia'), findsOneWidget);
    expect(find.byKey(const Key('qr-checked')), findsNothing);
    final save = find.byKey(const Key('save-sale'));
    expect(tester.widget<PaymentButton>(save).onPressed, isNull);
    await tester.tap(find.text('Tunai'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cash-exact')));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect((await store.loadAll()).single.cashTenderedIdr, 18000);
  });
}
