import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:drift/native.dart';
import 'package:coffeeshop_pos/ui/sync_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

/// PRD P6: every step of the flow stays usable on phone and tablet, in both
/// orientations, at 200% text. A layout overflow fails the test.
void main() {
  // A tap that lands on nothing means the control was hidden: fail.
  WidgetController.hitTestWarningShouldBeFatal = true;

  const cases = {
    'phone portrait 200%': (Size(360, 640), 2.0),
    'phone landscape': (Size(640, 360), 1.0),
    'phone landscape 200%': (Size(640, 360), 2.0),
    // A current phone on its side is wider than the tablet breakpoint.
    'wide phone landscape': (Size(915, 412), 1.0),
    'wide phone landscape 200%': (Size(915, 412), 2.0),
    'phone portrait 140%': (Size(360, 640), 1.4),
    'tablet landscape 200%': (Size(1280, 800), 2.0),
    'tablet portrait': (Size(800, 1280), 1.0),
  };

  for (final MapEntry(key: name, value: (size, scale)) in cases.entries) {
    testWidgets('flow fits: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      // The app as it ships: Drift storage, local-only.
      final services = localServices(LocalDatabase(NativeDatabase.memory()));

      Future<void> tap(Key key) async {
        await tester.ensureVisible(find.byKey(key));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(key));
        await tester.pumpAndSettle();
      }

      Future<void> addItem(String id) async {
        await tester.scrollUntilVisible(
          find.byKey(Key('add-$id')),
          100,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(find.byKey(Key('add-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('add-$id')));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(CoffeeshopApp(services: services));
      await tester.pumpAndSettle();
      await tap(const Key('start-guest'));
      if (name == 'wide phone landscape') {
        tester.view.physicalSize = const Size(915, 479);
        await tester.pumpAndSettle();
        expect(find.byType(NavSidebar), findsNothing);
        expect(find.widgetWithText(AppBar, 'Coffeeshop'), findsOneWidget);

        // At the exact cutoff the full sidebar returns and carries the brand.
        tester.view.physicalSize = const Size(915, 480);
        await tester.pumpAndSettle();
        expect(find.byType(NavSidebar), findsOneWidget);
        expect(find.widgetWithText(AppBar, 'Kasir'), findsOneWidget);
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
      }
      await addItem('es-kopi-susu');
      await addItem('es-kopi-susu');
      await addItem('roti-bakar-cokelat');
      // PRD P6: on any phone the cart is its own step, also on its side.
      if (size.height < 500) {
        expect(find.byKey(const Key('open-cart')), findsOneWidget);
      }
      if (find.byKey(const Key('open-cart')).evaluate().isNotEmpty) {
        await tap(const Key('open-cart'));
      }
      await tap(const Key('pay-cash'));
      final fifty = find.byKey(const Key('cash-50000'));
      await tester.ensureVisible(fifty);
      await tester.pumpAndSettle();
      await tester.tap(fifty);
      await tester.pumpAndSettle();
      await tap(const Key('save-sale'));
      expect(find.text('Struk CS-0001'), findsOneWidget);
      await tap(const Key('new-sale'));

      await tester.tap(find.text('Riwayat').last);
      await tester.pumpAndSettle();
      // The whole card opens the receipt, including its amount.
      final amount = find.descendant(
        of: find.byKey(const Key('sale-CS-0001')),
        matching: find.text('Rp48.000'),
      );
      await tester.ensureVisible(amount);
      await tester.pumpAndSettle();
      await tester.tap(amount);
      await tester.pumpAndSettle();
      expect(find.text('Struk CS-0001'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(const Key('sync-status'));
      expect(find.byType(SyncSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(SyncSheet))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Demo').last);
      await tester.pumpAndSettle();
    });
  }
}
