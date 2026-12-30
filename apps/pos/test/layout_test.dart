import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/domain/models.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:drift/native.dart';
import 'package:coffeeshop_pos/ui/history_screen.dart';
import 'package:coffeeshop_pos/ui/sync_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
        expect(
          tester.getCenter(find.byKey(const Key('nav-history'))).dx,
          lessThan(tester.getRect(find.byType(CustomScrollView)).left),
        );

        // Crossing the 480 dp height cutoff keeps the rail left of the menu.
        tester.view.physicalSize = const Size(915, 480);
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(find.byKey(const Key('nav-history'))).dx,
          lessThan(tester.getRect(find.byType(CustomScrollView)).left),
        );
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

      await tester.tap(find.byKey(const Key('nav-history')));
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
      await tester.tap(find.byKey(const Key('nav-demo')));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('tablet rail preserves space for the photo grid', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(839, 800);
    await tester.pumpWidget(CoffeeshopApp(services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();
    for (final (width, columns) in [(839, 2), (840, 2), (1024, 2), (1280, 3)]) {
      tester.view.physicalSize = Size(width.toDouble(), 800);
      await tester.pumpAndSettle();
      final menu = tester.getRect(find.byType(CustomScrollView));
      final nav = tester.getCenter(find.byKey(const Key('nav-history')));
      expect(nav.dx < menu.left, width >= 840);
      expect(menu.width, greaterThanOrEqualTo(400));
      final tiles = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('card-'),
      );
      final first = tester.getRect(tiles.first);
      expect(first.width, greaterThanOrEqualTo(168));
      expect(tester.getTopLeft(tiles.at(columns - 1)).dy, first.top);
      expect(
        tester.getTopLeft(tiles.at(columns)).dy,
        greaterThan(first.bottom),
      );
    }
  });

  // Issue 10: rotation swaps the shell layout (bottom bar, rail).
  // The menu position and the unpaid cart survive the round trip.
  testWidgets('rotation keeps cart and menu scroll, 200% text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final services = localServices(LocalDatabase(NativeDatabase.memory()));
    final catalog = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    double offset() => tester.state<ScrollableState>(catalog).position.pixels;

    await tester.pumpWidget(CoffeeshopApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('add-es-kopi-susu')),
      100,
      scrollable: catalog,
    );
    await tester.ensureVisible(find.byKey(const Key('add-es-kopi-susu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-cart')), findsOneWidget);

    tester.state<ScrollableState>(catalog).position.jumpTo(200);
    await tester.pump();
    expect(offset(), closeTo(200, 0.5));

    // Phone on its side: the bottom bar becomes a rail.
    tester.view.physicalSize = const Size(640, 360);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-cart')), findsOneWidget);
    expect(offset(), greaterThan(0));

    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-cart')), findsOneWidget);
    expect(offset(), closeTo(200, 0.5));
  });

  testWidgets('rotation keeps history scroll (tablet)', (tester) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = fakeServices(syncLatency: Duration.zero);
    addTearDown((services.store as DriftSaleStore).db.close);
    for (var i = 1; i <= 40; i++) {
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
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-history')));
    await tester.pumpAndSettle();

    final history = find
        .descendant(
          of: find.byType(HistoryScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    double offset() => tester.state<ScrollableState>(history).position.pixels;
    tester.state<ScrollableState>(history).position.jumpTo(200);
    await tester.pump();
    expect(offset(), closeTo(200, 0.5));

    // Tablet on its side: the bottom bar becomes the rail.
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(offset(), greaterThan(0));

    tester.view.physicalSize = const Size(800, 1280);
    await tester.pumpAndSettle();
    expect(offset(), closeTo(200, 0.5));
  });
}
