import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/domain/models.dart';
import 'package:coffeeshop_pos/register/register_controller.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

Future<void> _ringUpP2Order(
  WidgetTester tester, {
  List<String> products = const [
    'es-kopi-susu',
    'es-kopi-susu',
    'roti-bakar-cokelat',
  ],
}) async {
  for (final id in products) {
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

// Reveal the last chip horizontally without scrolling the catalog back up.
Future<void> _selectFood(WidgetTester tester) async {
  final strip = find.byKey(const Key('categories'));
  final food = find.byKey(const Key('category-food'));
  expect(strip.hitTestable(at: Alignment.centerLeft), findsOneWidget);
  final swipeStart = tester.getTopLeft(strip) + const Offset(280, 24);
  for (var i = 0; i < 4 && food.hitTestable().evaluate().isEmpty; i++) {
    await tester.dragFrom(swipeStart, const Offset(-240, 0));
    await tester.pumpAndSettle();
  }
  expect(food.hitTestable(), findsOneWidget);
  await tester.tap(food);
  await tester.pumpAndSettle();
  expect(
    tester.getSemantics(food),
    isSemantics(isChecked: true, label: 'Makanan'),
  );
}

void main() {
  testWidgets(
    'QR requires a fresh manual check; back and failed saves commit nothing',
    (tester) async {
      final services = await _launch(tester, const Size(360, 800));
      final store = services.store as DriftSaleStore;
      addTearDown(store.db.close);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await _ringUpP2Order(tester, products: ['es-kopi-susu']);
      await tap(find.byKey(const Key('open-cart')));
      final save = find.byKey(const Key('save-sale'));
      for (var attempt = 0; attempt < 2; attempt++) {
        await tap(find.byKey(const Key('pay-cash')));
        expect(find.text('QR'), findsOneWidget);
        await tap(find.text('QR'));
        expect(find.text('Contoh • Bukan untuk pembayaran'), findsOneWidget);
        expect(tester.widget<PaymentButton>(save).onPressed, isNull);
        await tap(find.byKey(const Key('qr-checked')));
        if (attempt == 0) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else {
          store.failNextWrite = true;
          await tap(save);
          expect(find.text('Gagal menyimpan'), findsOneWidget);
        }
        expect(await store.loadAll(), isEmpty);
        expect(await store.nextUploads(10), isEmpty);
      }
      await tester.tap(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('QR manual'), findsOneWidget);
      expect(find.text('Kembalian'), findsNothing);
      expect((await store.loadAll()).single.cashTenderedIdr, isNull);
      expect(
        (await store.nextUploads(10)).single.payload,
        contains('"confirmation":"cashier"'),
      );
    },
  );

  for (final phone in [true, false]) {
    testWidgets('clear unpaid order on ${phone ? 'phone' : 'tablet'}', (
      tester,
    ) async {
      final services = await _launch(
        tester,
        phone ? const Size(390, 844) : const Size(1280, 800),
      );
      final store = services.store as DriftSaleStore;
      addTearDown(store.db.close);
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> sell(String product) async {
        await _ringUpP2Order(tester, products: [product]);
        for (final key in [
          if (phone) 'open-cart',
          'pay-cash',
          'cash-exact',
          'save-sale',
        ]) {
          await tap(find.byKey(Key(key)));
        }
      }

      await sell('es-kopi-susu');
      final prior = (await store.loadAll()).single;
      final queued = (await store.nextUploads(2)).single;
      await tap(find.byKey(const Key('new-sale')));
      await _ringUpP2Order(tester);
      if (phone) await tap(find.byKey(const Key('open-cart')));

      final clear = find.byKey(const Key('clear-cart'));
      for (final dismiss in ['back', 'cancel', 'enter']) {
        expect(clear, findsOneWidget);
        await tap(clear);
        expect(find.text('Kosongkan pesanan?'), findsOneWidget);
        expect(find.textContaining('3 item senilai Rp48.000'), findsOneWidget);
        if (dismiss == 'back') {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else if (dismiss == 'enter') {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        } else {
          await tap(find.text('Batal'));
        }
        expect(find.text('Kosongkan pesanan?'), findsNothing);
        expect(find.text('Rp18.000 / gelas'), findsOneWidget);
        expect(find.text('Rp12.000 / porsi'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('es-kopi-susu')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('roti-bakar-cokelat')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(find.text('Rp48.000'), findsWidgets);
      }

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      await tap(clear);
      await tap(find.text('Hapus'));
      expect(find.text('Belum ada pesanan'), findsOneWidget);
      expect(clear, findsNothing);
      expect(find.byKey(const Key('pay-cash')), findsNothing);
      final saved = (await store.loadAll()).single;
      expect(saved.id, prior.id);
      expect(saved.totalIdr, 18000);
      expect(await store.nextUploads(2), [queued]);
      if (phone) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await sell('roti-bakar-cokelat');
      expect(find.text('Struk CS-0002'), findsOneWidget);
      expect((await store.loadAll()).first.totalIdr, 12000);
    });
  }

  for (final textScale in [1.0, 2.0]) {
    testWidgets('expired first attach: the sheet explains and the tap renews '
        '(text scale $textScale)', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final services = fakeServices(
        syncLatency: Duration.zero,
        clock: () => DateTime(2026, 12, 4, 9, 30),
      );
      final store = services.store as DriftSaleStore;
      addTearDown(store.db.close);
      await store.ensureVisit(
        const VisitRow(
          generation: 1,
          visitId: 'demo',
          bootstrapId: '01900000-0000-7000-8000-000000000000',
          issue: 'bootstrap_expired',
        ),
      );
      await services.sync!.vault.write(
        'demo',
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      );
      await store.save(
        id: 'waiting-sale',
        createdAt: DateTime.utc(2026, 12, 4, 9, 30),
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
      await tester.pumpWidget(CoffeeshopApp(services: services));
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const Key('start-guest')));
      await tap(find.byKey(const Key('sync-status')));
      expect(find.textContaining('kedaluwarsa'), findsOneWidget);
      expect(find.textContaining('bootstrap_expired'), findsNothing);
      final button = find.widgetWithText(PaymentButton, 'Sinkronkan sekarang');
      expect(
        tester.widget<PaymentButton>(button).onPressed,
        isNull,
        reason: 'offline: the tap cannot renew yet',
      );
      (services.connectivity as FakeConnectivity).value = true;
      await tester.pumpAndSettle();
      expect(tester.widget<PaymentButton>(button).onPressed, isNotNull);
      await tap(button);
      final visit = (await store.activeVisit())!;
      expect(visit.issue, isNull);
      expect(visit.bootstrapId, isNot('01900000-0000-7000-8000-000000000000'));
      expect(visit.sandboxId, isNotNull);
      expect((await store.loadAll()).single.syncState, SyncState.synced);
    });
  }

  testWidgets('a revoked visit keeps the old sheet text and a disabled button '
      'even online', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = fakeServices(syncLatency: Duration.zero);
    final store = services.store as DriftSaleStore;
    addTearDown(store.db.close);
    await store.ensureVisit(
      const VisitRow(
        generation: 1,
        visitId: 'demo',
        sandboxId: 'sb',
        issue: 'sandbox_revoked',
      ),
    );
    await tester.pumpWidget(CoffeeshopApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();
    (services.connectivity as FakeConnectivity).value = true;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sync-status')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Server menolak kunjungan ini (sandbox_revoked)'),
      findsOneWidget,
    );
    final button = find.widgetWithText(PaymentButton, 'Sinkronkan sekarang');
    expect(tester.widget<PaymentButton>(button).onPressed, isNull);
  });

  for (final (stopped, waiting) in [(false, 0), (false, 1), (true, 1)]) {
    testWidgets(
      'offline history separates refusals from $waiting ${stopped ? 'stopped' : 'waiting'} uploads',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final services = fakeServices();
        final store = services.store as DriftSaleStore;
        addTearDown(store.db.close);
        await store.ensureVisit(
          VisitRow(
            generation: 1,
            visitId: 'demo',
            issue: stopped ? 'sandbox_revoked' : null,
          ),
        );
        Future<void> save(String id) => store.save(
          id: id,
          createdAt: DateTime(2026, 12, 4, 9, 30),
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
        await save('refused');
        if (waiting > 0) {
          await save('accepted');
          await save('waiting');
        }
        await store.applyResults(
          1,
          accepted: {if (waiting > 0) 'accepted'},
          refused: {'refused': 'conflict'},
        );
        await tester.pumpWidget(CoffeeshopApp(services: services));
        await tester.pumpAndSettle();
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tap(find.byKey(const Key('start-guest')));
        await tap(find.text('Riwayat'));
        void counts(Finder surface) {
          expect(
            find.descendant(
              of: surface,
              matching: find.bySemanticsLabel(RegExp(r'Ditolak server\s+1')),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: surface,
              matching: find.bySemanticsLabel(
                RegExp(
                  stopped
                      ? r'Sinkronisasi berhenti\s+1'
                      : 'Menunggu sinkronisasi\\s+$waiting',
                ),
              ),
            ),
            findsOneWidget,
          );
        }

        counts(find.byType(PaymentPropertyList));
        await tap(find.byKey(const Key('sync-status')));
        counts(find.byType(PaymentSheet));
        if (waiting == 0) {
          expect(find.text('1 penjualan ditolak server'), findsOneWidget);
          expect(find.textContaining('tertunda'), findsNothing);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        Future<void> openReceipt(String number, double delta) async {
          final title = find.text(number);
          await tester.scrollUntilVisible(
            title,
            delta,
            scrollable: find
                .ancestor(
                  of: find.byType(PaymentRecordCard).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(title);
          await tester.pumpAndSettle();
        }

        await openReceipt('CS-0001', 200);
        expect(find.textContaining('tidak akan dikirim ulang'), findsOneWidget);
        if (waiting == 0) return;
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await openReceipt('CS-0002', -200);
        expect(
          find.text('Server sudah menerima penjualan ini.'),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await openReceipt('CS-0003', -200);
        if (!stopped) {
          expect(find.textContaining('dicoba lagi otomatis'), findsOneWidget);
          return;
        }
        expect(find.text('Sinkronisasi berhenti'), findsOneWidget);
        expect(find.textContaining('Struk tetap sah'), findsOneWidget);
        expect(find.textContaining('antrean'), findsNothing);
      },
    );
  }

  for (final sync in [false, true]) {
    testWidgets(
      'storage through reconnect: ${sync ? 'queued' : 'local only'}',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final services = sync
            ? fakeServices(syncLatency: _syncLatency)
            : localServices(LocalDatabase(NativeDatabase.memory()));
        addTearDown((services.store as DriftSaleStore).db.close);
        await tester.pumpWidget(CoffeeshopApp(services: services));
        await tester.pumpAndSettle();
        final storage = sync
            ? 'antrean sinkronisasi'
            : 'hanya di perangkat ini';
        expect(find.textContaining(storage), findsNWidgets(2));
        expect(find.textContaining('saat koneksi kembali'), findsNothing);

        Future<void> tap(String key) async {
          await tester.tap(find.byKey(Key(key)));
          await tester.pumpAndSettle();
        }

        await tap('start-guest');
        await tap('add-es-kopi-susu');
        await tap('pay-cash');
        expect(find.textContaining(storage), findsOneWidget);
        await tap('cash-exact');
        await tap('save-sale');
        expect(find.textContaining(storage), findsOneWidget);
        (services.connectivity as FakeConnectivity).value = true;
        await tester.pump();
        expect(find.text('Tersinkron'), findsNothing);
        if (sync) {
          await tester.pump(_syncLatency);
          await tester.pump(_syncLatency);
          await tester.pumpAndSettle();
          expect(find.text('Tersinkron'), findsOneWidget);
          expect(find.textContaining('Server sudah menerima'), findsOneWidget);
        } else {
          expect(find.textContaining(storage), findsOneWidget);
        }
        await tap('new-sale');
        await tap('sync-status');
        expect(
          find.text(sync ? 'Semua penjualan tersinkron' : 'Mode lokal'),
          findsOneWidget,
        );
        if (!sync) {
          expect(find.textContaining(storage), findsOneWidget);
          expect(find.text('Sinkronkan sekarang'), findsNothing);
        }
      },
    );
  }

  testWidgets('tile, add button and cart stop at 99 per product', (
    tester,
  ) async {
    await _launch(tester, const Size(1280, 800));
    final add = find.byKey(const Key('add-es-kopi-susu'));
    final register = RegisterScope.of(tester.element(add));
    for (var i = 0; i < 98; i++) {
      register.add('es-kopi-susu');
    }
    await tester.pumpAndSettle();
    final ticketPlus = find.byKey(const Key('ticket-inc-es-kopi-susu'));
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '99');
    for (final target in [add, ticketPlus]) {
      await tester.tap(target, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('cart-count'))).data,
        '99',
      );
    }
    await tester.tap(find.byKey(const Key('ticket-dec-es-kopi-susu')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '98');
    await tester.tap(ticketPlus);
    await tester.pumpAndSettle();
    final tubruk = find.byKey(const Key('add-kopi-tubruk'));
    await tester.scrollUntilVisible(
      tubruk,
      100,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(tubruk);
    await tester.pumpAndSettle();
    await tester.tap(tubruk);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('cart-count'))).data,
      '100',
    );
    expect(find.text('Rp1.792.000'), findsWidgets);
  });

  testWidgets('cash above the limit shows how to correct it before saving', (
    tester,
  ) async {
    final services = await _launch(tester, const Size(390, 844));
    for (final key in ['add-es-kopi-susu', 'open-cart', 'pay-cash']) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    final field = find.byType(TextField);
    await tester.enterText(field, '100000001');
    await tester.pumpAndSettle();
    expect(find.text('Nominal maksimum Rp100.000.000.'), findsOneWidget);
    expect(find.byKey(const Key('change')), findsNothing);
    final save = find.byKey(const Key('save-sale'));
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(await services.store.loadAll(), isEmpty);
    await tester.enterText(field, '100000000');
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Struk CS-0001'), findsOneWidget);
    expect((await services.store.loadAll()).single.cashTenderedIdr, 100000000);
  });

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
    // Attach the visit, then upload.
    await tester.pump(_syncLatency);
    await tester.pump(_syncLatency);
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    expect((services.sync!.gateway as FakeSyncGateway).accepted, hasLength(1));

    // The passive footer opens the same receipt as the title or amount.
    final footer = find.descendant(
      of: find.byKey(const Key('sale-CS-0001')),
      matching: find.byType(PaymentSyncBadge),
    );
    await tester.tap(footer);
    await tester.pumpAndSettle();
    expect(find.text('Struk CS-0001'), findsOneWidget);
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

    (services.store as DriftSaleStore).failNextWrite = true;
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(find.text('Gagal menyimpan'), findsOneWidget);
    expect(find.text('Struk CS-0001'), findsNothing);

    // Retry saves the same cart.
    await tester.tap(find.byKey(const Key('save-sale')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Struk CS-'), findsOneWidget);
  });

  testWidgets(
    'phone filters a scrolled menu at 200% text and keeps the order',
    (tester) async {
      final services = await _launch(tester, const Size(360, 800));
      addTearDown((services.store as DriftSaleStore).db.close);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      final coffee = find.byKey(const Key('add-es-kopi-susu'));
      await tester.tap(coffee);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
      await tester.pumpAndSettle();
      expect(coffee.hitTestable(), findsNothing);
      final catalog = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      final offset = catalog.pixels;
      await tester.tap(find.byKey(const Key('category-all')));
      await tester.pumpAndSettle();
      expect(catalog.pixels, offset);
      await _selectFood(tester);
      expect(catalog.pixels, 0);
      expect(coffee, findsNothing);
      final toast = find.byKey(const Key('add-roti-bakar-cokelat'));
      expect(toast.hitTestable(), findsOneWidget);
      await tester.tap(toast);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-cart')));
      await tester.pumpAndSettle();
      expect(find.text('Es Kopi Susu'), findsOneWidget);
      expect(find.text('Roti Bakar Cokelat'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tablet shows the menu and the cart together', (tester) async {
    await _launch(tester, const Size(1280, 800));
    await _ringUpP2Order(tester);
    expect(find.byKey(const Key('open-cart')), findsNothing);
    expect(find.byKey(const Key('pay-cash')), findsOneWidget);
    expect(find.text('Detail pesanan'), findsOneWidget);

    expect(find.text('Subtotal'), findsNothing);
    for (final id in ['es-kopi-susu', 'roti-bakar-cokelat']) {
      final photo = AssetImage('assets/menu/$id.webp');
      expect(
        find.descendant(
          of: find.byKey(ValueKey(id)),
          matching: find.image(photo),
        ),
        findsOneWidget,
      );
    }
    final toast = find.byKey(const Key('card-roti-bakar-cokelat'));
    final image = find.descendant(
      of: toast,
      matching: find.image(
        const AssetImage('assets/menu/roti-bakar-cokelat.webp'),
      ),
    );
    expect(tester.widget<Image>(image).fit, BoxFit.contain);
    await _selectFood(tester);
    expect(find.byKey(const Key('add-es-kopi-susu')), findsNothing);
    expect(
      find.byKey(const Key('add-roti-bakar-cokelat')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '3');

    // Per-line trash removes the line from the ticket.
    await tester.tap(find.byKey(const Key('remove-roti-bakar-cokelat')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '2');
    expect(find.text('Roti Bakar Cokelat'), findsOneWidget);
  });
}
