// Runs the tablet's sync code against the real Worker on local D1.
// Skipped unless an API is given:
//
//   (cd services/api && pnpm db:migrate:local && pnpm dev)
//   flutter test test/live_sync_test.dart \
//     --dart-define=LIVE_SYNC_API=http://127.0.0.1:8787/v1
//
// A proxy in front of the Worker drops or holds replies after the Worker has
// answered, so the server has committed what the tablet never hears about.
// The test prints its sale IDs so D1 can be checked afterwards.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:coffeeshop_pos/domain/models.dart';
import 'package:coffeeshop_pos/register/register_controller.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:coffeeshop_pos/services/sync_client.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const _api = String.fromEnvironment('LIVE_SYNC_API');

/// Forwards to the Worker. [dropNextSync] closes the connection after the
/// Worker answered a sync; [holdSync] keeps sync replies until completed.
class _Proxy {
  _Proxy(this.upstream);

  final Uri upstream;
  late final HttpServer _server;
  final _client = HttpClient();
  bool dropNextSync = false;
  bool dropNextAttach = false;
  int attachRequests = 0;
  Completer<void>? holdSync;
  int syncRequests = 0;

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/v1/');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> _handle(HttpRequest request) async {
    final body = await request.fold<List<int>>([], (a, b) => a..addAll(b));
    final path = request.uri.path.replaceFirst('/v1/', '');
    final out = await _client.openUrl(request.method, upstream.resolve(path));
    request.headers.forEach((name, values) {
      if (name == 'host' || name == 'content-length') return;
      for (final v in values) {
        out.headers.add(name, v);
      }
    });
    out.add(body);
    final reply = await out.close();
    final replyBody = await reply.fold<List<int>>([], (a, b) => a..addAll(b));
    final isSync = path.endsWith('sales:sync');
    if (path == 'sandboxes' && request.method == 'POST') {
      attachRequests++;
      if (dropNextAttach) {
        dropNextAttach = false;
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
    }
    if (isSync) {
      syncRequests++;
      await holdSync?.future;
      if (dropNextSync) {
        dropNextSync = false;
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
    }
    request.response.statusCode = reply.statusCode;
    reply.headers.forEach((name, values) {
      if (name == 'content-length' ||
          name == 'transfer-encoding' ||
          name == 'content-encoding') {
        return;
      }
      for (final v in values) {
        request.response.headers.add(name, v);
      }
    });
    request.response.add(replyBody);
    await request.response.close();
  }

  Future<void> close() async {
    await _server.close(force: true);
    _client.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding fakes HTTP; this test talks to the real Worker.
  HttpOverrides.global = null;

  late File dbFile;
  late _Proxy proxy;
  late MemoryCapabilityVault vault;
  late FakeConnectivity connection;

  setUp(() async {
    final dir = Directory.systemTemp.createTempSync('pos-live');
    dbFile = File('${dir.path}/coffeeshop_pos.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));
    proxy = _Proxy(Uri.parse(_api.endsWith('/') ? _api : '$_api/'));
    await proxy.start();
    addTearDown(proxy.close);
    vault = MemoryCapabilityVault();
    connection = FakeConnectivity();
  });

  /// A fresh app process on [dbFile] with the real HTTP gateway.
  Future<(RegisterController, LocalDatabase)> launch() async {
    final db = LocalDatabase(NativeDatabase(dbFile));
    final register = RegisterController(
      syncedServices(
        db,
        gateway: HttpSyncGateway(proxy.base),
        vault: vault,
        connectivity: connection,
      ),
    );
    await register.load();
    register.enterAsGuest();
    return (register, db);
  }

  Future<void> close(RegisterController r, LocalDatabase db) async {
    r.dispose();
    await db.close();
  }

  Future<void> settle(RegisterController r) async {
    for (var i = 0; i < 400; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      if (!r.syncing) return;
    }
    fail('sync did not finish');
  }

  Future<Sale> sell(RegisterController r, List<String> items, int cash) async {
    for (final id in items) {
      r.add(id);
    }
    return (await r.checkoutCash(cash))!;
  }

  DriftSaleStore store(RegisterController r) => r.services.sync!.store;

  test('mixed offline receipts survive restart and a lost ACK', () async {
    var (r, db) = await launch();
    final cash = await sell(r, ['es-kopi-susu'], 20000);
    r.add('es-kopi-susu');
    final qr = (await r.confirmQr())!;
    final frozen = await store(r).nextUploads(10);
    expect(frozen.map((u) => u.saleId), [cash.id, qr.id]);
    final payload = jsonDecode(frozen.last.payload) as Map;
    expect(payload['method'], 'qr');
    expect(payload['confirmation'], 'cashier');
    expect(payload.containsKey('changeIdr'), isFalse);
    expect(payload.containsKey('cashTenderedIdr'), isFalse);
    await close(r, db);
    (r, db) = await launch();
    expect(r.saleById(cash.id)!.changeIdr, 2000);
    expect(r.saleById(qr.id)!.changeIdr, isNull);
    proxy.dropNextSync = true;
    connection.value = true;
    await settle(r);
    expect(await store(r).nextUploads(10), frozen);
    await r.syncNow();
    await settle(r);
    expect(await store(r).nextUploads(10), isEmpty);
    expect(proxy.syncRequests, 2);
    for (final sale in [cash, qr]) {
      expect(r.saleById(sale.id)!.syncState, SyncState.synced);
    }
    final visit = (await store(r).activeVisit())!;
    stdout.writeln(
      'LIVE mixed sandbox=${visit.sandboxId} cash=${cash.id} qr=${qr.id}',
    );
    await close(r, db);
  }, skip: _api.isEmpty);

  test(
    'legacy invalid receipts do not strand a later sale after restart',
    () async {
      var (register, db) = await launch();
      connection.value = true;
      await settle(register);
      connection.value = false;
      final visit = (await store(register).activeVisit())!;
      final bulk = await sell(register, ['es-kopi-susu'], 1800000);
      final cash = await sell(register, ['es-kopi-susu'], 18000);
      // Restore an older install's receipts, frozen uploads and stopped visit.
      await db.customStatement(
        'UPDATE sale_lines SET quantity = 100 WHERE sale_id = ?',
        [bulk.id],
      );
      await db.customStatement(
        'UPDATE sales SET cash_tendered_idr = 100000001 WHERE id = ?',
        [cash.id],
      );
      await db.customStatement(
        '''
      UPDATE upload_queue SET payload = json_set(payload,
        '\$.lines[0].quantity', 100, '\$.totalIdr', 1800000, '\$.changeIdr', 0)
      WHERE sale_id = ?
    ''',
        [bulk.id],
      );
      await db.customStatement(
        '''
      UPDATE upload_queue SET payload = json_set(payload,
        '\$.cashTenderedIdr', 100000001, '\$.changeIdr', 99982001)
      WHERE sale_id = ?
    ''',
        [cash.id],
      );
      await db.customStatement("UPDATE visits SET issue = 'invalid_body'");
      final originals = await db.select(db.uploadQueue).get();
      await close(register, db);

      (register, db) = await launch();
      final valid = await sell(
        register,
        List.filled(99, 'es-kopi-susu'),
        100000000,
      );
      connection.value = true;
      await settle(register);
      expect(register.syncIssue, isNull);
      expect(register.saleById(valid.id)!.syncState, SyncState.synced);
      final requests = proxy.syncRequests;
      await close(register, db);

      (register, db) = await launch();
      await settle(register);
      expect(
        proxy.syncRequests,
        requests,
        reason: 'no retry of refused receipts',
      );
      expect((await store(register).activeVisit())!.sandboxId, visit.sandboxId);
      expect(register.saleById(valid.id)!.syncState, SyncState.synced);
      expect(register.saleById(bulk.id)!.lines.single.quantity, 100);
      expect(register.saleById(cash.id)!.cashTenderedIdr, 100000001);
      final retained = await db.select(db.uploadQueue).get();
      expect(retained, hasLength(2));
      for (final original in originals) {
        final receipt = register.saleById(original.saleId)!;
        expect(receipt.syncState, SyncState.needsAttention);
        expect(receipt.syncIssue, 'invalid_body');
        expect(
          retained.singleWhere((u) => u.saleId == original.saleId).payload,
          original.payload,
        );
      }
      // ignore: avoid_print
      print(
        'LIVE legacy sandbox=${visit.sandboxId} valid=${valid.id} invalid=${bulk.id},${cash.id}',
      );
      await close(register, db);
    },
    skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false,
  );

  test('lost reply, second sale offline, restart, retry: one server copy each, '
      'same local receipts, synced', () async {
    var (register, db) = await launch();
    final first = await sell(register, [
      'es-kopi-susu',
      'es-kopi-susu',
      'roti-bakar-cokelat',
    ], 50000);
    expect(first.totalIdr, 48000);

    proxy.dropNextSync = true;
    connection.value = true;
    await settle(register);
    expect(proxy.syncRequests, 1, reason: 'the Worker got the batch');
    expect(register.saleById(first.id)!.syncState, SyncState.savedOnDevice);

    connection.value = false;
    final second = await sell(register, ['kopi-tubruk'], 20000);
    expect(second.receiptNumber, 'CS-0002');
    final visit = (await store(register).activeVisit())!;
    await close(register, db);

    (register, db) = await launch();
    connection.value = true;
    await settle(register);
    expect(register.saleById(first.id)!.receiptNumber, 'CS-0001');
    expect(register.saleById(first.id)!.syncState, SyncState.synced);
    expect(register.saleById(second.id)!.syncState, SyncState.synced);
    expect(await db.select(db.uploadQueue).get(), isEmpty);

    // Another visit's credential cannot read or write this sandbox.
    final gateway = HttpSyncGateway(proxy.base);
    final stranger = newCapability(Random.secure());
    await expectLater(
      gateway.upload(
        capability: stranger,
        sandboxId: visit.sandboxId!,
        visitId: visit.visitId,
        payloads: [jsonEncode(salePayload(first, first.createdAt.toUtc()))],
      ),
      throwsA(
        isA<SyncFailure>()
            .having((f) => f.code, 'code', 'unauthorized')
            .having((f) => f.retryable, 'retryable', false),
      ),
    );
    // ignore: avoid_print
    print(
      'LIVE lost-reply sandbox=${visit.sandboxId} '
      'sales=${first.id},${second.id}',
    );
    await close(register, db);
  }, skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false);

  test(
    'a rolled-back reset retains the offline queue until a successful retry',
    () async {
      var (register, db) = await launch();
      addTearDown(() => close(register, db));
      connection.value = true;
      await settle(register);
      connection.value = false;
      final old = (await store(register).activeVisit())!;
      final sale = await sell(register, ['americano'], 20000);
      register.add('cappuccino');
      store(register).failNextWrite = true;
      expect(await register.resetDemo(), isFalse);
      expect(register.quantityOf('cappuccino'), 1);
      expect(await store(register).activeVisit(), old);
      expect((await store(register).loadAll()).single.id, sale.id);
      expect((await store(register).nextUploads(1)).single.saleId, sale.id);
      expect(await register.resetDemo(), isTrue);
      await register.services.sync!.pendingRevoke;
      await close(register, db);
      (register, db) = await launch();
      expect(register.saleById(sale.id), isNull);
      expect(await store(register).nextUploads(1), isEmpty);
      final fresh = await sell(register, ['pisang-goreng'], 15000);
      connection.value = true;
      await settle(register);
      expect(register.saleById(fresh.id)!.syncState, SyncState.synced);
      expect(
        (await store(register).activeVisit())!.sandboxId,
        isNot(old.sandboxId),
      );
    },
    skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false,
  );

  test(
    'a reply that lands after a confirmed reset cannot touch the new visit',
    () async {
      final (register, db) = await launch();
      await sell(register, ['americano'], 20000);
      connection.value = true;
      await settle(register);

      proxy.holdSync = Completer();
      final held = await sell(register, ['cappuccino'], 30000);
      for (var i = 0; i < 200 && proxy.syncRequests < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(proxy.syncRequests, 2, reason: 'the second batch is out');
      final old = (await store(register).activeVisit())!;

      expect(await register.resetDemo(), isTrue);
      await register.services.sync!.pendingRevoke;
      expect(await db.select(db.uploadQueue).get(), isEmpty);
      connection.value = false;
      final fresh = await sell(register, ['pisang-goreng'], 15000);
      expect(fresh.receiptNumber, 'CS-0001');

      proxy.holdSync!.complete();
      proxy.holdSync = null;
      await settle(register);
      expect(register.saleById(held.id), isNull);
      expect(register.saleById(fresh.id)!.syncState, SyncState.savedOnDevice);
      expect(register.syncIssue, isNull);

      connection.value = true;
      await settle(register);
      expect(register.saleById(fresh.id)!.syncState, SyncState.synced);
      final now = (await store(register).activeVisit())!;
      expect(now.generation, old.generation + 1);
      expect(now.sandboxId, isNot(old.sandboxId));

      // The old sandbox is revoked; its capability gets nothing more.
      await expectLater(
        HttpSyncGateway(proxy.base).attach(
          capability: (await vault.read(now.visitId))!,
          bootstrapId: old.bootstrapId!,
          visitId: now.visitId,
        ),
        throwsA(isA<SyncFailure>()),
      );
      // ignore: avoid_print
      print(
        'LIVE reset old=${old.sandboxId} new=${now.sandboxId} '
        'held=${held.id} fresh=${fresh.id}',
      );
      await close(register, db);
    },
    skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false,
  );

  test(
    'offline launch creates the visit; restart keeps it and syncs once',
    () async {
      var (register, db) = await launch();
      final created = (await store(register).activeVisit())!;
      expect(created.bootstrapId, isNull);
      expect(created.sandboxId, isNull);
      expect(proxy.attachRequests, 0, reason: 'offline: nothing was sent');
      final sale = await sell(register, ['es-kopi-susu'], 20000);
      await close(register, db);

      (register, db) = await launch();
      expect((await store(register).activeVisit())!.visitId, created.visitId);
      connection.value = true;
      await settle(register);
      expect(register.saleById(sale.id)!.syncState, SyncState.synced);
      final visit = (await store(register).activeVisit())!;
      expect(visit.sandboxId, isNotNull);
      // ignore: avoid_print
      print(
        'LIVE offline-launch visit=${visit.visitId} '
        'sandbox=${visit.sandboxId} sale=${sale.id}',
      );
      await close(register, db);
    },
    skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false,
  );

  test(
    'a lost attach reply retries the same bootstrap ID to one sandbox',
    () async {
      final (register, db) = await launch();
      addTearDown(() => close(register, db));
      final sale = await sell(register, ['americano'], 20000);
      proxy.dropNextAttach = true;
      connection.value = true;
      await settle(register);
      expect(proxy.attachRequests, 1, reason: 'the Worker committed it');
      final midway = (await store(register).activeVisit())!;
      expect(midway.sandboxId, isNull);
      expect(midway.bootstrapId, isNotNull);

      await register.syncNow();
      await settle(register);
      expect(proxy.attachRequests, 2);
      final visit = (await store(register).activeVisit())!;
      expect(visit.bootstrapId, midway.bootstrapId);
      expect(visit.sandboxId, isNotNull);
      expect(register.saleById(sale.id)!.syncState, SyncState.synced);
      // ignore: avoid_print
      print('LIVE lost-attach sandbox=${visit.sandboxId} sale=${sale.id}');
    },
    skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false,
  );

  test('an expired first attach recovers on tap without losing or '
      'duplicating sales', () async {
    // First launch against an unreachable server, with the device clock
    // 11 minutes behind: the bootstrap ID is persisted, then ages out.
    final deadDb = LocalDatabase(NativeDatabase(dbFile));
    final dead = RegisterController(
      syncedServices(
        deadDb,
        gateway: HttpSyncGateway(Uri.parse('http://127.0.0.1:1/v1')),
        vault: vault,
        connectivity: connection,
        clock: () => DateTime.now().subtract(const Duration(minutes: 11)),
      ),
    );
    await dead.load();
    dead.enterAsGuest();
    connection.value = true;
    await settle(dead);
    connection.value = false;
    final attempted = (await store(dead).activeVisit())!;
    expect(attempted.bootstrapId, isNotNull, reason: 'persisted before');
    expect(attempted.sandboxId, isNull);
    final cash = await sell(dead, ['es-kopi-susu'], 20000);
    dead.add('es-kopi-susu');
    final qr = (await dead.confirmQr())!;
    final frozen = [
      for (final u in await store(dead).nextUploads(10)) u.payload,
    ];
    await close(dead, deadDb);

    var (register, db) = await launch();
    connection.value = true;
    await settle(register);
    expect(register.syncIssue, 'bootstrap_expired');
    expect([
      for (final u in await store(register).nextUploads(10)) u.payload,
    ], frozen);

    await register.renewAttach();
    await settle(register);
    expect(register.syncIssue, isNull);
    final renewed = (await store(register).activeVisit())!;
    expect(renewed.visitId, attempted.visitId);
    expect(renewed.generation, attempted.generation);
    expect(renewed.bootstrapId, isNot(attempted.bootstrapId));
    expect(register.saleById(cash.id)!.syncState, SyncState.synced);
    expect(register.saleById(qr.id)!.syncState, SyncState.synced);
    expect(await store(register).nextUploads(10), isEmpty);

    expect(await register.resetDemo(), isTrue);
    await register.services.sync!.pendingRevoke;
    final fresh = await sell(register, ['pisang-goreng'], 15000);
    await settle(register);
    expect(register.saleById(fresh.id)!.syncState, SyncState.synced);
    final replaced = (await store(register).activeVisit())!;
    expect(replaced.sandboxId, isNot(renewed.sandboxId));
    // ignore: avoid_print
    print(
      'LIVE expired-attach old=${renewed.sandboxId} '
      'new=${replaced.sandboxId} cash=${cash.id} qr=${qr.id} '
      'fresh=${fresh.id}',
    );
    await close(register, db);
  }, skip: _api.isEmpty ? 'set --dart-define=LIVE_SYNC_API' : false);
}
