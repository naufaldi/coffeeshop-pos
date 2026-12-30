// Walks the guest flow on a device and saves one screenshot per step.
//
//   flutter drive --driver=test_driver/integration_driver.dart \
//     --target=integration_test/flow_screenshots_test.dart \
//     --dart-define=CAPTURE_DEVICE=phone -d <serial>
//
// PACE_MS=<ms> holds each step on screen for a screen recording.
// ROTATE=true pauses after the order is rung up and prints ROTATE_NOW; the
// host then rotates the emulator (adb), the test checks the cart survived,
// prints ROTATE_BACK and waits for the original orientation.
// START_ROTATED=true waits after FLOW_START until the host has rotated the
// device, then runs the whole flow in that orientation.
import 'dart:ui' as ui;

import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/ui/sync_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

const device = String.fromEnvironment('CAPTURE_DEVICE', defaultValue: 'phone');
const paceMs = int.fromEnvironment('PACE_MS');
const rotate = bool.fromEnvironment('ROTATE');
const startRotated = bool.fromEnvironment('START_ROTATED');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (paceMs > 0) {
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  }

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
    await Future<void>.delayed(const Duration(milliseconds: paceMs));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> waitForOrientation(
    WidgetTester tester, {
    required bool landscape,
  }) async {
    for (var i = 0; i < 300; i++) {
      final size = tester.view.physicalSize;
      if ((size.width > size.height) == landscape) {
        await tester.pumpAndSettle();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
    }
    fail('The device did not rotate within 30 s');
  }

  testWidgets('guest flow screenshots', (tester) async {
    final services = fakeServices(
      syncLatency: const Duration(milliseconds: 1500),
    );
    // The host starts a screen recording on this marker.
    debugPrint('FLOW_START');
    if (startRotated) {
      // The host rotates the device on FLOW_START; run the flow rotated.
      final size = tester.view.physicalSize;
      await waitForOrientation(tester, landscape: size.width < size.height);
    }
    await Future<void>.delayed(const Duration(milliseconds: paceMs * 2));
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await shot(tester, '01_launch');

    await tap(tester, find.byKey(const Key('start-guest')));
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
      await tap(tester, find.byKey(Key('add-$id')));
      await Future<void>.delayed(const Duration(milliseconds: paceMs ~/ 2));
    }
    await shot(tester, '03_menu_with_order');

    if (rotate) {
      final startLandscape =
          tester.view.physicalSize.width > tester.view.physicalSize.height;
      debugPrint('ROTATE_NOW');
      await waitForOrientation(tester, landscape: !startLandscape);
      await shot(tester, '03b_rotated_cart_kept');
      // The cart survives the rotation: same three items, same total.
      expect(find.text('Rp48.000'), findsWidgets);
      final cartCount = find.byKey(const Key('cart-count'));
      expect(
        find.textContaining('(3)').evaluate().isNotEmpty ||
            (cartCount.evaluate().isNotEmpty &&
                tester.widget<Text>(cartCount).data == '3'),
        isTrue,
      );
      debugPrint('ROTATE_BACK');
      await waitForOrientation(tester, landscape: startLandscape);
      await shot(tester, '03c_rotated_back');
    }

    if (find.byKey(const Key('open-cart')).evaluate().isNotEmpty) {
      await tap(tester, find.byKey(const Key('open-cart')));
      await shot(tester, '04_cart');
    }

    await tap(tester, find.byKey(const Key('pay-cash')));
    await tester.enterText(find.byType(TextField), '40000');
    await shot(tester, '05_checkout_short_cash');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('cash-50000')));
    await shot(tester, '06_checkout_change');

    await tap(tester, find.byKey(const Key('save-sale')));
    await shot(tester, '07_receipt_saved_on_device');

    await tap(tester, find.byKey(const Key('new-sale')));
    await tap(tester, find.byKey(const Key('nav-history')));
    await shot(tester, '08_history_offline');

    await tap(tester, find.byKey(const Key('sync-status')));
    await shot(tester, '09_sync_sheet_offline');

    // Reconnect from the sheet's switch, as a person would.
    await tap(
      tester,
      find.descendant(
        of: find.byType(SyncSheet),
        matching: find.byType(PaymentSwitch),
      ),
    );
    await shot(tester, '10_sync_sheet_syncing');
    await tester.pump(const Duration(milliseconds: 1600));
    await shot(tester, '10b_sync_sheet_synced');

    Navigator.of(tester.element(find.byType(SyncSheet))).pop();
    await shot(tester, '11_history_synced');

    await tap(tester, find.byKey(const Key('sale-CS-0001')));
    await shot(tester, '12_receipt_synced');
    await tap(tester, find.byType(BackButton));

    await tap(tester, find.byKey(const Key('nav-demo')));
    await shot(tester, '13_demo_controls');
    debugPrint('FLOW_END');
  });
}
