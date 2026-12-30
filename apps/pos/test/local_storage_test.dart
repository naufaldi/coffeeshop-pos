import 'dart:async';
import 'dart:io';

import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/register/register_controller.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/fixture.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rakit_ui/rakit_ui.dart';

class _DelayedCatalog extends BundledCatalog {
  final retry = Completer<void>();
  int attempts = 0;

  @override
  Future<CatalogFixture> load() async {
    if (++attempts == 1) throw const FormatException('Invalid catalog');
    await retry.future;
    return super.load();
  }
}

/// Milestone one on the shipped wiring: Drift on a real SQLite file,
/// local-only. "Restart" closes the database and opens a fresh app on the
/// same file, as a force-stop and relaunch would.
void main() {
  late File dbFile;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('pos-db');
    dbFile = File('${dir.path}/coffeeshop_pos.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  /// Opens the app on [dbFile] and starts as guest.
  Future<RegisterServices> launch(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = LocalDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    final services = localServices(db);
    // A new app, not the previous one's state with new services.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();
    return services;
  }

  Future<void> restart(WidgetTester tester, RegisterServices services) async {
    await tester.pumpWidget(const SizedBox());
    await (services.store as DriftSaleStore).db.close();
  }

  Future<void> addItems(WidgetTester tester, List<String> ids) async {
    final menu = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final id in ids) {
      final tile = find.byKey(Key('add-$id'));
      // The menu keeps its scroll position between sales.
      await tester.drag(menu, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(tile, 100, scrollable: menu);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
  }

  Future<void> payCash(WidgetTester tester, String amountKey) async {
    await tester.tap(find.byKey(const Key('pay-cash')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(amountKey)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
  }

  Future<void> openHistory(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('nav-history')));
    await tester.pumpAndSettle();
  }

  testWidgets('a failed catalog can be retried once while offline', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = LocalDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    final catalog = _DelayedCatalog();
    final services = RegisterServices(
      catalog: catalog,
      store: DriftSaleStore(db),
      sync: null,
      connectivity: FakeConnectivity(),
      newSaleId: randomSaleId,
      clock: DateTime.now,
    );
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await tester.pump();
    expect(find.text('Kasir belum bisa dibuka'), findsOneWidget);
    expect(find.text('Coba Coffeeshop'), findsNothing);
    final retry = find.text('Coba lagi');
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(find.byType(PaymentSpinner), findsOneWidget);
    expect(retry, findsNothing);
    catalog.retry.complete();
    await tester.pumpAndSettle();
    expect(catalog.attempts, 2);
    expect(find.text('Coba Coffeeshop'), findsOneWidget);
  });

  testWidgets(
    'unreadable history blocks launch until the original receipt opens',
    (tester) async {
      final services = await launch(tester);
      await addItems(tester, ['es-kopi-susu']);
      await payCash(tester, 'cash-exact');
      await restart(tester, services);

      final db = LocalDatabase(NativeDatabase(dbFile));
      addTearDown(db.close);
      await db.customStatement(
        'CREATE TEMP VIEW sales AS SELECT * FROM unavailable',
      );
      await tester.pumpWidget(CoffeeshopApp(services: localServices(db)));
      Future<void> expectBlocked() async {
        await tester.pumpAndSettle();
        expect(find.text('Kasir belum bisa dibuka'), findsOneWidget);
        expect(find.text('Coba Coffeeshop'), findsNothing);
      }

      await expectBlocked();
      await tester.tap(find.text('Coba lagi'));
      await expectBlocked();
      await db.customStatement('DROP VIEW temp.sales');
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coba Coffeeshop'));
      await tester.pumpAndSettle();
      await openHistory(tester);
      final receipt = find.byKey(const Key('sale-CS-0001'));
      expect(receipt, findsOneWidget);
      await tester.tap(receipt);
      await tester.pumpAndSettle();
      expect(find.text('Struk CS-0001'), findsOneWidget);
      expect(find.text('1× Es Kopi Susu'), findsOneWidget);
      expect(find.text('Rp18.000'), findsWidgets);
    },
  );

  for (final phone in [false, true]) {
    testWidgets(
      'pending cash save: ${phone ? 'phone system Back and retry' : 'tablet Back and another coffee'}',
      (tester) async {
        final services = await launch(
          tester,
          size: phone ? const Size(390, 844) : const Size(1280, 800),
        );
        final store = services.store as DriftSaleStore;
        await addItems(tester, ['es-kopi-susu']);
        Future<void> tap(String key) async {
          await tester.tap(find.byKey(Key(key)));
          await tester.pumpAndSettle();
        }

        if (phone) await tap('open-cart');
        await tap('pay-cash');
        await tap('cash-exact');

        final release = Completer<void>();
        final lock = store.db.transaction(() => release.future);
        store.failNextWrite = phone;
        final save = find.byKey(const Key('save-sale'));
        await tester.tap(save);
        await tester.tap(save);
        if (phone) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.pump();
          await tester.tap(find.byType(BackButton));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final coffee = find.byKey(const Key('add-es-kopi-susu'));
        if (coffee.hitTestable().evaluate().isNotEmpty) {
          await tester.tap(coffee);
          await tester.pump();
        }
        final checkoutVisible = save.evaluate().isNotEmpty;
        if (checkoutVisible) {
          await tester.tap(find.byKey(const Key('cash-50000')));
          await tester.pump();
        }
        release.complete();
        await lock;
        await tester.pumpAndSettle();

        expect(
          checkoutVisible,
          isTrue,
          reason: 'Back must not expose the cart',
        );
        if (phone) {
          expect(find.text('Gagal menyimpan'), findsOneWidget);
          expect(await store.loadAll(), isEmpty);
          expect(
            tester.widget<AmountText>(find.byKey(const Key('change'))).money,
            const Money.idr(0),
          );
          await tap('cash-50000');
          await tap('save-sale');
        }
        expect(find.text('Struk CS-0001'), findsOneWidget);
        expect(find.text('1× Es Kopi Susu'), findsOneWidget);
        final sale = (await store.loadAll()).single;
        expect(sale.lines.single.itemId, 'es-kopi-susu');
        expect(sale.lines.single.quantity, 1);
        expect(sale.totalIdr, 18000);
        expect(sale.cashTenderedIdr, phone ? 50000 : 18000);
        await tap('new-sale');
        await tap('add-es-kopi-susu');
        expect(
          find.byKey(Key(phone ? 'open-cart' : 'pay-cash')),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('a failed save follows the unchanged order, not a correction', (
    tester,
  ) async {
    final services = await launch(tester);
    final store = services.store as DriftSaleStore;
    final error = find.text('Gagal menyimpan');
    await addItems(tester, ['es-kopi-susu', 'es-kopi-susu']);
    store.failNextWrite = true;
    await payCash(tester, 'cash-exact');
    expect(error, findsOneWidget);

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final back = find.byType(BackButton);
    final checkout = find.byKey(const Key('pay-cash'));
    await tap(back);
    await tap(checkout);
    expect(find.text('2× Es Kopi Susu'), findsOneWidget);
    expect(error, findsOneWidget);

    await tap(back);
    await tap(find.byKey(const Key('ticket-dec-es-kopi-susu')));
    await tap(checkout);
    expect(find.text('1× Es Kopi Susu'), findsOneWidget);
    expect(error, findsNothing);

    store.failNextWrite = true;
    await tap(find.byKey(const Key('cash-exact')));
    final save = find.byKey(const Key('save-sale'));
    await tap(save);
    expect(error, findsOneWidget);
    expect(await store.loadAll(), isEmpty);
    await tap(save);
    expect(find.text('Struk CS-0001'), findsOneWidget);
    final sale = (await store.loadAll()).single;
    expect(sale.lines.single.quantity, 1);
    expect(sale.totalIdr, 18000);
  });

  test('adding, removing a line and clearing retire failed attempts', () async {
    final db = LocalDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    final services = localServices(db);
    final register = RegisterController(services);
    addTearDown(register.dispose);
    await register.load();
    register.add('es-kopi-susu');

    Future<void> failSave() async {
      (services.store as DriftSaleStore).failNextWrite = true;
      expect(await register.checkoutCash(50000), isNull);
      expect(register.saveError, isNotNull);
    }

    await failSave();
    register.add('es-kopi-susu');
    expect(register.quantityOf('es-kopi-susu'), 2);
    expect(register.saveError, isNull);
    register.add('roti-bakar-cokelat');
    expect(register.saveError, isNull);
    await failSave();
    register.decrement('roti-bakar-cokelat');
    expect(register.cartLines.single.itemId, 'es-kopi-susu');
    expect(register.saveError, isNull);
    await failSave();
    register.clearCart();
    expect(register.cartLines, isEmpty);
    expect(register.saveError, isNull);
  });

  testWidgets('a cash receipt survives a restart; the open order does not', (
    tester,
  ) async {
    var services = await launch(tester);
    expect(find.text('Rp18.000'), findsWidgets, reason: 'menu from fixture');
    await addItems(tester, [
      'es-kopi-susu',
      'es-kopi-susu',
      'roti-bakar-cokelat',
    ]);
    await tester.tap(find.byKey(const Key('pay-cash')));
    await tester.pumpAndSettle();
    expect(find.text('Rp48.000'), findsWidgets);

    await tester.enterText(
      find.descendant(
        of: find.byType(PaymentCurrencyField),
        matching: find.byType(TextField),
      ),
      '40000',
    );
    await tester.pumpAndSettle();
    expect(find.text('Uang kurang Rp8.000'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PaymentButton>(find.byKey(const Key('save-sale')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('cash-50000')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(find.text('Struk CS-0001'), findsOneWidget);
    expect(find.text('Tersimpan di perangkat'), findsWidgets);
    expect(find.text('Tersinkron'), findsNothing);

    // An unfinished order is left in the cart when the app dies.
    await tester.tap(find.byKey(const Key('new-sale')));
    await tester.pumpAndSettle();
    await addItems(tester, ['americano']);
    await restart(tester, services);

    services = await launch(tester);
    expect(find.text('Belum ada pesanan'), findsOneWidget);
    await openHistory(tester);
    await tester.tap(find.byKey(const Key('sale-CS-0001')));
    await tester.pumpAndSettle();
    expect(find.text('Struk CS-0001'), findsOneWidget);
    expect(find.text('2× Es Kopi Susu'), findsOneWidget);
    expect(find.text('1× Roti Bakar Cokelat'), findsOneWidget);
    final amounts = [
      for (final a in tester.widgetList<AmountText>(find.byType(AmountText)))
        a.money,
    ];
    expect(amounts, containsAll(const [Money.idr(50000), Money.idr(2000)]));
    expect(find.text('Tersinkron'), findsNothing);

    // Numbering continues from the stored sales.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nav-menu')));
    await tester.pumpAndSettle();
    await addItems(tester, ['kopi-tubruk']);
    await payCash(tester, 'cash-exact');
    expect(find.text('Struk CS-0002'), findsOneWidget);
  });

  testWidgets('reset: cancel and a failed reset change nothing; confirm '
      'clears the tablet for good', (tester) async {
    var services = await launch(tester);
    await addItems(tester, ['es-teh-manis']);
    await payCash(tester, 'cash-exact');
    await tester.tap(find.byKey(const Key('new-sale')));
    await tester.pumpAndSettle();
    await addItems(tester, ['cappuccino']);

    Future<void> tapReset() async {
      await tester.tap(find.byKey(const Key('nav-demo')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('reset-demo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reset-demo')));
      // The button spins while its dialog is open, so it never settles.
      await tester.pump(const Duration(milliseconds: 500));
    }

    await tapReset();
    expect(find.textContaining('1 penjualan yang tercatat'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    await openHistory(tester);
    expect(find.byKey(const Key('sale-CS-0001')), findsOneWidget);

    (services.store as DriftSaleStore).failNextWrite = true;
    await tapReset();
    await tester.tap(find.text('Hapus dan reset'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.text('Reset gagal. Penjualan di tablet ini tidak berubah.'),
      findsOneWidget,
    );
    expect(find.text('Reset demo?'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    final stored = await services.store.loadAll();
    expect(
      [for (final s in stored) (s.receiptNumber, s.totalIdr)],
      [('CS-0001', 8000)],
    );
    await openHistory(tester);
    // Lines and all: the total comes from the stored lines.
    expect(
      find.descendant(
        of: find.byKey(const Key('sale-CS-0001')),
        matching: find.text('Rp8.000'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('nav-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada pesanan'), findsNothing, reason: 'order kept');

    (services.store as DriftSaleStore).failNextWrite = true;
    await tapReset();
    await tester.tap(find.text('Hapus dan reset'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Reset gagal.'), findsOneWidget);
    await tester.tap(find.text('Hapus dan reset'));
    await tester.pumpAndSettle();
    expect(find.text('Belum ada pesanan'), findsOneWidget);
    await openHistory(tester);
    expect(find.byKey(const Key('sale-CS-0001')), findsNothing);
    expect(find.byKey(const Key('sale-CONTOH-01')), findsOneWidget);

    await restart(tester, services);
    services = await launch(tester);
    await openHistory(tester);
    expect(find.byKey(const Key('sale-CS-0001')), findsNothing);
    expect(find.byKey(const Key('sale-CONTOH-03')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-menu')));
    await tester.pumpAndSettle();
    await addItems(tester, ['pisang-goreng']);
    await payCash(tester, 'cash-exact');
    expect(find.text('Struk CS-0001'), findsOneWidget);
  });

  test('a failed write leaves no partial sale; a retry and a double tap '
      'record one sale', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final db = LocalDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);
    final services = localServices(db);
    final store = services.store as DriftSaleStore;
    final register = RegisterController(services);
    addTearDown(register.dispose);
    await register.load();
    register
      ..add('es-kopi-susu')
      ..add('roti-bakar-cokelat');

    store.failNextWrite = true;
    expect(await register.checkoutCash(50000), isNull);
    expect(register.saveError, isNotNull);
    expect(register.cartCount, 2);
    expect(await db.select(db.sales).get(), isEmpty);
    expect(await db.select(db.saleLines).get(), isEmpty);

    final taps = await Future.wait([
      register.checkoutCash(50000),
      register.checkoutCash(50000),
    ]);
    final sale = taps.nonNulls.single;
    expect(sale.receiptNumber, 'CS-0001');
    expect(sale.totalIdr, 30000);
    expect(await db.select(db.sales).get(), hasLength(1));
    expect(await db.select(db.saleLines).get(), hasLength(2));

    // A save repeated after its commit, whatever it carries, returns the
    // committed sale.
    final again = await store.save(
      id: sale.id,
      createdAt: DateTime(2030),
      lines: const [],
      cashTenderedIdr: 1,
    );
    expect(again.receiptNumber, 'CS-0001');
    expect(again.cashTenderedIdr, 50000);
    expect(again.lines, hasLength(2));
    expect(await db.select(db.sales).get(), hasLength(1));
  });
}
