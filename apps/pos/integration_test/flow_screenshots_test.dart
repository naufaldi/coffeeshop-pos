// Walks the guest flow on a device and saves one screenshot per step.
//
//   flutter drive --driver=test_driver/integration_driver.dart \
//     --target=integration_test/flow_screenshots_test.dart \
//     --dart-define=CAPTURE_DEVICE=phone -d <serial>
import 'dart:ui' as ui;

import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/ui/sync_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const device = String.fromEnvironment('CAPTURE_DEVICE', defaultValue: 'phone');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> shot(WidgetTester tester, String step) async {
    await tester.pumpAndSettle();
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final size = view.flutterView.physicalSize;
    final image = await layer.toImage(Offset.zero & size, pixelRatio: 1);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final report = binding.reportData ??= <String, dynamic>{};
      ((report['screenshots'] ??= <Object>[]) as List).add(<String, Object>{
        'screenshotName': '${device}_$step',
        'bytes': data!.buffer.asUint8List().toList(),
      });
    } finally {
      image.dispose();
    }
  }

  testWidgets('guest flow screenshots', (tester) async {
    final services = fakeServices(
      syncLatency: const Duration(milliseconds: 600),
    );
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await shot(tester, '01_launch');

    await tester.tap(find.byKey(const Key('start-guest')));
    await shot(tester, '02_menu');

    final menu = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final id in ['es-kopi-susu', 'es-kopi-susu', 'roti-bakar-cokelat']) {
      await tester.scrollUntilVisible(
        find.byKey(Key('add-$id')),
        120,
        scrollable: menu,
      );
      await tester.tap(find.byKey(Key('add-$id')));
      await tester.pump();
    }
    await shot(tester, '03_menu_with_order');

    final phone = find.byKey(const Key('open-cart')).evaluate().isNotEmpty;
    if (phone) {
      await tester.tap(find.byKey(const Key('open-cart')));
      await shot(tester, '04_cart');
    }

    await tester.tap(find.byKey(const Key('pay-cash')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '40000');
    await shot(tester, '05_checkout_short_cash');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.byKey(const Key('cash-50000')));
    await shot(tester, '06_checkout_change');

    await tester.tap(find.byKey(const Key('save-sale')));
    await shot(tester, '07_receipt_saved_on_device');

    await tester.tap(find.byKey(const Key('new-sale')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riwayat').last);
    await shot(tester, '08_history_offline');

    await tester.tap(find.byKey(const Key('sync-status')));
    await shot(tester, '09_sync_sheet_offline');

    (services.connectivity as FakeConnectivity).value = true;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await shot(tester, '10_sync_sheet_synced');

    Navigator.of(tester.element(find.byType(SyncSheet))).pop();
    await shot(tester, '11_history_synced');

    await tester.tap(find.byKey(const Key('sale-CS-0001')));
    await shot(tester, '12_receipt_synced');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Demo').last);
    await shot(tester, '13_demo_controls');
  });
}
