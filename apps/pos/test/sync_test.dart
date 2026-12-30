import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coffeeshop_pos/domain/models.dart';
import 'package:coffeeshop_pos/register/register_controller.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:coffeeshop_pos/services/sync_client.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated_migrations/schema.dart';
import 'generated_migrations/schema_v1.dart' as v1;
import 'generated_migrations/schema_v2.dart' as v2;

/// The fake server, with switches for the failures the scripts need.
class _Server extends FakeSyncGateway {
  _Server() : super(latency: Duration.zero);

  /// Store the batch, then lose the reply, as a dropped connection would.
  bool dropReplies = false;
  SyncFailure? failAttach;
  SyncFailure? failUpload;

  /// Holds each upload until completed, to land a reply after a reset.
  Completer<void>? gate;
  int uploads = 0;

  /// Bootstrap IDs that reached the server, in order.
  final attachIds = <String>[];

  /// Commit the sandbox, then lose the reply.
  bool dropAttachReply = false;

  /// Hold the attach until completed, to reset while it is out.
  Completer<void>? attachGate;
  Completer<void>? attachStarted;

  /// Refuse bootstrap IDs older than the server window, like the Worker.
  bool enforceWindow = false;
  DateTime Function()? serverClock;

  /// The reset's revoke does not reach the server, as when offline.
  bool failRevoke = false;

  @override
  Future<void> revoke({
    required String capability,
    required String sandboxId,
  }) async {
    if (failRevoke) throw const SyncFailure('network', retryable: true);
    return super.revoke(capability: capability, sandboxId: sandboxId);
  }

  @override
  Future<String> attach({
    required String capability,
    required String bootstrapId,
    required String visitId,
  }) async {
    if (failAttach case final f?) throw f;
    if (!(attachStarted?.isCompleted ?? true)) attachStarted!.complete();
    await attachGate?.future;
    attachIds.add(bootstrapId);
    if (enforceWindow) {
      final ms = int.parse(
        bootstrapId.replaceAll('-', '').substring(0, 12),
        radix: 16,
      );
      if (serverClock!().millisecondsSinceEpoch - ms > 600000) {
        throw const SyncFailure('bootstrap_expired', retryable: false);
      }
    }
    final sandbox = await super.attach(
      capability: capability,
      bootstrapId: bootstrapId,
      visitId: visitId,
    );
    if (dropAttachReply) {
      throw const SyncFailure('network', retryable: true);
    }
    return sandbox;
  }

  @override
  Future<List<UploadResult>> upload({
    required String capability,
    required String sandboxId,
    required String visitId,
    required List<String> payloads,
  }) async {
    uploads++;
    if (failUpload case final failure?) throw failure;
    await gate?.future;
    final results = await super.upload(
      capability: capability,
      sandboxId: sandboxId,
      visitId: visitId,
      payloads: payloads,
    );
    if (dropReplies) throw const SyncFailure('network', retryable: true);
    return results;
  }
}

class _FaultyVault extends MemoryCapabilityVault {
  String? unreadable;
  String? undeletable;
  bool failWrites = false;

  /// Holds the first write until completed, so a test can act while the
  /// first visit is still being created.
  Completer<void>? firstWriteGate;
  Completer<void>? writeStarted;
  bool _writeGated = false;

  @override
  Future<void> write(String visitId, String capability) async {
    if (firstWriteGate case final gate? when !_writeGated) {
      _writeGated = true;
      if (!(writeStarted?.isCompleted ?? true)) writeStarted!.complete();
      await gate.future;
    }
    if (failWrites) throw StateError('write failed');
    return super.write(visitId, capability);
  }

  @override
  Future<String?> read(String visitId) async {
    if (visitId == unreadable) throw StateError('read failed');
    return super.read(visitId);
  }

  @override
  Future<void> delete(String visitId) async {
    if (visitId == undeletable) throw StateError('delete failed');
    await super.delete(visitId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late File dbFile;
  late _Server server;
  late MemoryCapabilityVault vault;
  late FakeConnectivity connection;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('pos-sync');
    dbFile = File('${dir.path}/coffeeshop_pos.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));
    server = _Server();
    vault = MemoryCapabilityVault();
    connection = FakeConnectivity();
  });

  /// A fresh app process on [dbFile]: new database handle and controller,
  /// same server, secure storage and network.
  Future<(RegisterController, LocalDatabase)> launch() async {
    final db = LocalDatabase(NativeDatabase(dbFile));
    final register = RegisterController(
      syncedServices(
        db,
        gateway: server,
        vault: vault,
        connectivity: connection,
      ),
    );
    await register.load();
    register.enterAsGuest();
    return (register, db);
  }

  Future<void> close(RegisterController register, LocalDatabase db) async {
    register.dispose();
    await db.close();
  }

  Future<Sale> ringUp(RegisterController register) async {
    register
      ..add('es-kopi-susu')
      ..add('es-kopi-susu')
      ..add('roti-bakar-cokelat');
    expect(await register.checkoutCash(40000), isNull);
    return (await register.checkoutCash(50000))!;
  }

  /// Waits until the sync pass that a trigger started has finished.
  Future<void> settle(RegisterController r) async {
    do {
      await pumpEventQueue();
    } while (r.syncing);
  }

  CloudSync cloud(RegisterController r) => r.services.sync!;
  DriftSaleStore store(RegisterController r) => cloud(r).store;

  test(
    'rapid adds and invalid cash cannot create an incompatible sale',
    () async {
      final (register, db) = await launch();
      addTearDown(() => close(register, db));
      for (var i = 0; i < 100; i++) {
        register.add('es-kopi-susu');
      }
      expect(register.cartCount, 99);
      expect(await register.checkoutCash(100000001), isNull);
      expect(register.cartCount, 99);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.uploadQueue).get(), isEmpty);
      final sale = (await register.checkoutCash(1782000))!;
      expect(sale.lines.single.quantity, 99);
      expect(sale.changeIdr, 0);
    },
  );

  test('direct writes reject out-of-range lines and cash atomically', () async {
    final (register, db) = await launch();
    addTearDown(() => close(register, db));
    for (final (quantity, cash) in [(100, 1800000), (1, 100000001)]) {
      await expectLater(
        store(register).save(
          id: 'invalid-sale-0001',
          createdAt: DateTime.utc(2026, 12, 1),
          lines: [
            SaleLine(
              itemId: 'es-kopi-susu',
              name: 'Es Kopi Susu',
              unitPriceIdr: 18000,
              quantity: quantity,
            ),
          ],
          cashTenderedIdr: cash,
        ),
        throwsArgumentError,
      );
    }
    expect(await db.select(db.sales).get(), isEmpty);
    expect(await db.select(db.saleLines).get(), isEmpty);
    expect(await db.select(db.uploadQueue).get(), isEmpty);
  });

  test('an expired upload stops the visit and keeps its receipt', () async {
    final (register, db) = await launch();
    addTearDown(() => close(register, db));
    final sale = await ringUp(register);
    server.failUpload = const SyncFailure('sandbox_expired', retryable: false);
    connection.value = true;
    await settle(register);
    expect(register.syncIssue, 'sandbox_expired');
    server.failUpload = null;
    await register.syncNow();
    expect(server.uploads, 1);
    expect(register.saleById(sale.id)!.syncState, SyncState.savedOnDevice);
    expect((await store(register).nextUploads(10)).single.saleId, sale.id);
  });

  test('offline with sync on: the receipt and one upload entry commit '
      'together and survive a restart unchanged', () async {
    var (register, db) = await launch();
    store(register).failNextWrite = true;
    register.add('es-teh-manis');
    expect(await register.checkoutCash(10000), isNull);
    expect(await db.select(db.sales).get(), isEmpty);
    expect(await db.select(db.uploadQueue).get(), isEmpty);
    register.clearCart();

    register
      ..add('es-kopi-susu')
      ..add('es-kopi-susu')
      ..add('roti-bakar-cokelat');
    final taps = await Future.wait([
      register.checkoutCash(50000),
      register.checkoutCash(50000),
    ]);
    final sale = taps.nonNulls.single;
    expect(sale.receiptNumber, 'CS-0001');
    final queued = await db.select(db.uploadQueue).get();
    expect(queued, hasLength(1));
    final payload = jsonDecode(queued.single.payload) as Map;
    expect(payload['saleId'], sale.id);
    expect(
      [payload['totalIdr'], payload['cashTenderedIdr'], payload['changeIdr']],
      [48000, 50000, 2000],
    );
    expect(server.uploads, 0, reason: 'offline: no network call');
    await close(register, db);

    (register, db) = await launch();
    final after = await db.select(db.uploadQueue).get();
    expect(after.single.payload, queued.single.payload);
    final reloaded = register.saleById(sale.id)!;
    expect(reloaded.receiptNumber, 'CS-0001');
    expect(reloaded.syncState, SyncState.savedOnDevice);
    expect(
      DateTime.parse(payload['createdAt'] as String),
      reloaded.createdAt.toUtc(),
      reason: 'the queued time is the stored receipt time',
    );
    await close(register, db);
  });

  test(
    'the server stores a sale but the reply is lost; a second sale '
    'saves during the outage; after a restart both are stored once',
    () async {
      var (register, db) = await launch();
      final first = await ringUp(register);
      server.dropReplies = true;
      connection.value = true;
      await settle(register);
      expect(server.accepted.keys, [first.id], reason: 'the server committed');
      expect(register.saleById(first.id)!.syncState, SyncState.savedOnDevice);

      connection.value = false;
      register.add('kopi-tubruk');
      final second = (await register.checkoutCash(20000))!;
      expect(second.receiptNumber, 'CS-0002');
      final sentFirst = server.accepted[first.id];
      await close(register, db);

      server.dropReplies = false;
      (register, db) = await launch();
      connection.value = true;
      await settle(register);
      expect(server.accepted.keys, unorderedEquals([first.id, second.id]));
      expect(server.accepted[first.id], sentFirst, reason: 'same payload');
      expect(register.saleById(first.id)!.receiptNumber, 'CS-0001');
      expect(register.saleById(first.id)!.syncState, SyncState.synced);
      expect(register.saleById(second.id)!.syncState, SyncState.synced);
      expect(await db.select(db.uploadQueue).get(), isEmpty);
      await close(register, db);
    },
  );

  test(
    'reloaded receipts keep their own lines, amounts and sync issues',
    () async {
      const coffee = SaleLine(
        itemId: 'es-kopi-susu',
        name: 'Es Kopi Susu',
        unitPriceIdr: 18000,
        quantity: 2,
      );
      const toast = SaleLine(
        itemId: 'roti-bakar-cokelat',
        name: 'Roti Bakar Cokelat',
        unitPriceIdr: 12000,
        quantity: 1,
      );
      const tea = SaleLine(
        itemId: 'es-teh-manis',
        name: 'Es Teh Manis',
        unitPriceIdr: 8000,
        quantity: 3,
      );
      final db = LocalDatabase(NativeDatabase(dbFile));
      final receipts = DriftSaleStore(db, queueUploads: true);
      try {
        await receipts.ensureVisit(
          const VisitRow(generation: 1, visitId: 'visit'),
        );
        // The clock moves backwards; history still follows receipt sequence.
        await receipts.save(
          id: 'z-first',
          createdAt: DateTime.utc(2026, 12, 2),
          lines: const [toast, coffee],
          cashTenderedIdr: 50000,
        );
        await receipts.save(
          id: 'a-second',
          createdAt: DateTime.utc(2026, 12, 1),
          lines: const [tea, toast],
          cashTenderedIdr: 40000,
        );
        await receipts.applyResults(1, refused: {'z-first': 'conflict'});
      } finally {
        await db.close();
      }

      final reopened = LocalDatabase(NativeDatabase(dbFile));
      addTearDown(reopened.close);
      final history = await DriftSaleStore(reopened).loadAll();
      expect(
        [
          for (final sale in history)
            (
              sale.receiptNumber,
              sale.totalIdr,
              sale.changeIdr,
              sale.syncState,
              sale.syncIssue,
            ),
        ],
        [
          ('CS-0002', 36000, 4000, SyncState.savedOnDevice, null),
          ('CS-0001', 48000, 2000, SyncState.needsAttention, 'conflict'),
        ],
      );
      expect(
        [
          for (final sale in history)
            [for (final line in sale.lines) (line.itemId, line.quantity)],
        ],
        [
          [('es-teh-manis', 3), ('roti-bakar-cokelat', 1)],
          [('roti-bakar-cokelat', 1), ('es-kopi-susu', 2)],
        ],
      );
    },
  );

  test('a refused sale and a refused visit are shown and never retried; '
      'cash keeps working', () async {
    var (register, db) = await launch();
    final sale = await ringUp(register);
    // Different content already stored under this sale ID.
    server.accepted[sale.id] = '{"other":true}';
    connection.value = true;
    await settle(register);
    final refused = register.saleById(sale.id)!;
    expect(refused.syncState, SyncState.needsAttention);
    expect(refused.syncIssue, 'conflict');
    expect(register.pendingSales, isEmpty);
    expect(register.refusedCount, 1);
    final uploads = server.uploads;
    await register.syncNow();
    expect(server.uploads, uploads);
    await close(register, db);

    await dbFile.delete();
    server.failAttach = const SyncFailure('unauthorized', retryable: false);
    (register, db) = await launch();
    await settle(register);
    expect(register.syncIssue, 'unauthorized');
    final next = await ringUp(register);
    expect(next.receiptNumber, 'CS-0001');
    await settle(register);
    await register.syncNow();
    expect(server.uploads, uploads, reason: 'a stopped visit sends nothing');
    expect(register.saleById(next.id)!.syncState, SyncState.savedOnDevice);
    await close(register, db);
  });

  for (final fault in ['read', 'delete']) {
    test('reset survives old credential $fault failure and restart', () async {
      final faulty = _FaultyVault();
      vault = faulty;
      var (register, db) = await launch();
      addTearDown(() => close(register, db));
      connection.value = true;
      await settle(register);
      connection.value = false;
      final old = (await store(register).activeVisit())!;
      final sale = await ringUp(register);
      register.add('americano');
      if (fault == 'read') {
        faulty.unreadable = old.visitId;
      } else {
        faulty.undeletable = old.visitId;
      }

      expect(await register.resetDemo(), isTrue);
      expect(register.saleById(sale.id), isNull);
      expect(register.cartCount, 0);
      await cloud(register).pendingRevoke;
      if (fault == 'read') {
        faulty.unreadable = null;
        expect(await vault.read(old.visitId), isNull);
      }
      await close(register, db);
      (register, db) = await launch();
      expect(register.saleById(sale.id), isNull);
      expect(await store(register).nextUploads(1), isEmpty);
      expect((await ringUp(register)).receiptNumber, 'CS-0001');
    });
  }

  test('a reply that lands after a confirmed reset cannot touch the new '
      'visit; after a restart the old queue is still gone', () async {
    var (register, db) = await launch();
    final old = await ringUp(register);
    connection.value = true;
    await settle(register); // attach, upload
    // The save starts the next upload, which the server holds.
    server.gate = Completer();
    register.add('americano');
    final inFlight = (await register.checkoutCash(20000))!;
    await pumpEventQueue();
    expect(server.uploads, 2, reason: 'the second batch is out');
    final oldVisit = (await store(register).activeVisit())!;

    // Reset without reaching the server: the old sandbox stays live, so the
    // held upload will be accepted there.
    server.failRevoke = true;
    expect(await register.resetDemo(), isTrue);
    await cloud(register).pendingRevoke;
    expect(server.revoked, isEmpty);
    expect(await vault.read(oldVisit.visitId), isNull);
    expect(await db.select(db.sales).get(), isEmpty);
    expect(await db.select(db.uploadQueue).get(), isEmpty);

    // The new visit's first sale; then the old reply arrives.
    connection.value = false;
    register.add('pisang-goreng');
    final fresh = (await register.checkoutCash(15000))!;
    expect(fresh.receiptNumber, 'CS-0001');
    server.gate!.complete();
    await settle(register);
    expect(server.accepted.keys, containsAll([old.id, inFlight.id]));
    expect(register.saleById(fresh.id)!.syncState, SyncState.savedOnDevice);
    expect(register.saleById(inFlight.id), isNull);
    final visit = (await store(register).activeVisit())!;
    expect(visit.generation, oldVisit.generation + 1);
    expect(visit.sandboxId, isNull);
    await close(register, db);

    (register, db) = await launch();
    final queue = await db.select(db.uploadQueue).get();
    expect([for (final u in queue) u.saleId], [fresh.id]);
    server.gate = null;
    connection.value = true;
    await settle(register);
    expect(register.saleById(fresh.id)!.syncState, SyncState.synced);
    await close(register, db);
  });

  test('after an online reset, the old visit\'s refusal does not stop the '
      'new visit', () async {
    final (register, db) = await launch();
    await ringUp(register);
    connection.value = true;
    await settle(register);
    server.gate = Completer();
    register.add('americano');
    await register.checkoutCash(20000);
    await pumpEventQueue();

    expect(await register.resetDemo(), isTrue);
    await cloud(register).pendingRevoke;
    expect(server.revoked, hasLength(1));
    // The held upload now meets a revoked sandbox.
    server.gate!.complete();
    await settle(register);
    expect(register.syncIssue, isNull);
    expect((await store(register).activeVisit())!.issue, isNull);

    server.gate = null;
    register.add('pisang-goreng');
    final fresh = (await register.checkoutCash(15000))!;
    await settle(register);
    expect(register.saleById(fresh.id)!.syncState, SyncState.synced);
    await close(register, db);
  });

  test('a local-only v1 database upgrades with its receipts unchanged and '
      'nothing claimed synced', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    final schema = await verifier.schemaAt(1);
    final old = v1.DatabaseAtV1(schema.newConnection());
    await old
        .into(old.sales)
        .insert(
          v1.SalesCompanion.insert(
            id: 'sale-from-v1-0001',
            receiptSeq: 1,
            receiptNumber: 'CS-0001',
            createdAt:
                DateTime.utc(2026, 12, 1, 9, 30).millisecondsSinceEpoch ~/ 1000,
            cashTenderedIdr: 50000,
            syncState: SyncState.savedOnDevice.index,
          ),
        );
    await old
        .into(old.saleLines)
        .insert(
          v1.SaleLinesCompanion.insert(
            saleId: 'sale-from-v1-0001',
            position: 0,
            itemId: 'es-kopi-susu',
            name: 'Es Kopi Susu',
            unitPriceIdr: 18000,
            quantity: 2,
          ),
        );
    await old.close();

    final db = LocalDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 3);
    final stored = await DriftSaleStore(db).loadAll();
    expect(
      [
        for (final s in stored)
          (s.receiptNumber, s.totalIdr, s.changeIdr, s.syncState),
      ],
      [('CS-0001', 36000, 14000, SyncState.savedOnDevice)],
    );
    expect(await db.select(db.uploadQueue).get(), isEmpty);

    // Turning sync on adopts the kept receipt into the queue.
    final sync = CloudSync(
      gateway: server,
      vault: vault,
      store: DriftSaleStore(db, queueUploads: true),
    );
    expect(await sync.run(), SyncRunResult.done);
    expect(server.accepted.keys, ['sale-from-v1-0001']);
  });

  test(
    'v2 upgrades without replacing a pending cash payload or its lines',
    () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      final schema = await verifier.schemaAt(2);
      final old = v2.DatabaseAtV2(schema.newConnection());
      const id = 'sale-from-v2-0001';
      const frozen =
          '{"saleId":"sale-from-v2-0001", "cashTenderedIdr":20000,"changeIdr":2000}';
      await old.customStatement(
        "INSERT INTO sales VALUES (?, 1, 'CS-0001', 1700000000, 20000, 0)",
        [id],
      );
      await old.customStatement(
        "INSERT INTO sale_lines VALUES (?, 0, 'es-kopi-susu', 'Es Kopi Susu', 18000, 1)",
        [id],
      );
      await old.customStatement(
        'INSERT INTO upload_queue VALUES (?, ?, NULL)',
        [id, frozen],
      );
      await old.close();
      final db = LocalDatabase(schema.newConnection());
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 3);
      final store = DriftSaleStore(db, queueUploads: true);
      final sale = (await store.loadAll()).single;
      expect((sale.id, sale.totalIdr, sale.changeIdr), (id, 18000, 2000));
      expect((await store.nextUploads(1)).single.payload, frozen);
    },
  );

  test('offline launch creates the visit durably for later sync', () async {
    var (register, db) = await launch();
    final visit = (await store(register).activeVisit())!;
    expect(visit.generation, 1);
    expect(visit.bootstrapId, isNull);
    expect(visit.sandboxId, isNull);
    expect(vault.secrets.keys, [visit.visitId]);
    expect(vault.secrets[visit.visitId], hasLength(43));
    expect(server.attachIds, isEmpty);
    expect(server.uploads, 0, reason: 'offline: no network call');
    final sale = await ringUp(register);
    final capability = vault.secrets[visit.visitId];
    await close(register, db);

    (register, db) = await launch();
    final reopened = (await store(register).activeVisit())!;
    expect(reopened.visitId, visit.visitId);
    expect(vault.secrets, {visit.visitId: capability});
    expect(register.saleById(sale.id)!.syncState, SyncState.savedOnDevice);
    connection.value = true;
    await settle(register);
    expect(register.saleById(sale.id)!.syncState, SyncState.synced);
    expect(server.attachIds, hasLength(1));
    expect(server.accepted.keys, [sale.id]);
    await close(register, db);
  });

  test('a vault failure at launch leaves the register usable and the '
      'visit is created on a later run', () async {
    final faulty = _FaultyVault()..failWrites = true;
    vault = faulty;
    var (register, db) = await launch();
    expect(register.startup, RegisterStartup.ready);
    expect(await store(register).activeVisit(), isNull);
    final sale = await ringUp(register);

    faulty.failWrites = false;
    connection.value = true;
    await settle(register);
    expect(register.saleById(sale.id)!.syncState, SyncState.synced);
    expect(await store(register).activeVisit(), isNotNull);
    await close(register, db);
  });

  test('local-only launch creates no visit', () async {
    final db = LocalDatabase(NativeDatabase(dbFile));
    final register = RegisterController(localServices(db));
    addTearDown(() => close(register, db));
    await register.load();
    register.enterAsGuest();
    register.add('es-kopi-susu');
    expect(await register.checkoutCash(20000), isNotNull);
    expect(await db.select(db.visits).get(), isEmpty);
  });

  test('an expired first attach stops, then the tap renews and syncs '
      'each sale once', () async {
    var now = DateTime.utc(2026, 12, 30, 1);
    server
      ..enforceWindow = true
      ..serverClock = () {
        return now;
      }
      ..failAttach = const SyncFailure('network', retryable: true);
    Future<(RegisterController, LocalDatabase)> launchClocked() async {
      final db = LocalDatabase(NativeDatabase(dbFile));
      final register = RegisterController(
        syncedServices(
          db,
          gateway: server,
          vault: vault,
          connectivity: connection,
          clock: () => now,
        ),
      );
      await register.load();
      register.enterAsGuest();
      return (register, db);
    }

    var (register, db) = await launchClocked();
    connection.value = true;
    await settle(register);
    connection.value = false;
    final attempted = (await store(register).activeVisit())!;
    expect(attempted.bootstrapId, isNotNull, reason: 'persisted before');
    expect(server.attachIds, isEmpty, reason: 'the server was unreachable');
    final cash = await ringUp(register);
    register.add('es-kopi-susu');
    final qr = (await register.confirmQr())!;
    final frozen = [
      for (final u in await store(register).nextUploads(10)) u.payload,
    ];
    expect(frozen, hasLength(2));

    server.failAttach = null;
    now = now.add(const Duration(minutes: 11));
    connection.value = true;
    await settle(register);
    expect(register.syncIssue, 'bootstrap_expired');
    expect(server.attachIds, [attempted.bootstrapId]);
    expect([
      for (final u in await store(register).nextUploads(10)) u.payload,
    ], frozen);
    await close(register, db);

    (register, db) = await launchClocked();
    await settle(register);
    expect(register.syncIssue, 'bootstrap_expired');
    expect(server.attachIds, hasLength(1), reason: 'no automatic retry');
    await Future.wait([register.renewAttach(), register.renewAttach()]);
    await settle(register);
    expect(register.syncIssue, isNull);
    final renewed = (await store(register).activeVisit())!;
    expect(renewed.visitId, attempted.visitId);
    expect(renewed.generation, attempted.generation);
    expect(renewed.bootstrapId, isNot(attempted.bootstrapId));
    expect(server.attachIds, [attempted.bootstrapId, renewed.bootstrapId]);
    expect(server.accepted, {cash.id: frozen[0], qr.id: frozen[1]});
    expect(register.saleById(cash.id)!.syncState, SyncState.synced);
    expect(register.saleById(qr.id)!.syncState, SyncState.synced);
    await close(register, db);
  });

  test('renewal refuses attached visits, other stop reasons and stale '
      'generations', () async {
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final direct = DriftSaleStore(db, queueUploads: true);
    final cloud = CloudSync(gateway: server, vault: vault, store: direct);
    Future<void> seed(VisitRow visit) async {
      await direct.reset(nextVisit: visit);
      final before = (await direct.activeVisit())!;
      expect(await cloud.renewAttach(), isFalse);
      expect(await direct.activeVisit(), before);
    }

    VisitRow base({String? sandboxId, String? issue}) => VisitRow(
      generation: 1,
      visitId: 'visit',
      bootstrapId: 'boot',
      sandboxId: sandboxId,
      issue: issue,
    );
    await seed(base(sandboxId: 'sb'));
    await seed(base(sandboxId: 'sb', issue: 'sandbox_expired'));
    await seed(base(sandboxId: 'sb', issue: 'sandbox_revoked'));
    await seed(base(sandboxId: 'sb', issue: 'unauthorized'));
    await seed(base(sandboxId: 'sb', issue: 'bootstrap_expired'));

    // The one renewable state: refused bootstrap, never attached.
    await direct.reset(nextVisit: base(issue: 'bootstrap_expired'));
    expect(await cloud.renewAttach(), isTrue);
    final renewed = (await direct.activeVisit())!;
    expect(renewed.visitId, 'visit');
    expect(renewed.generation, 1);
    expect(renewed.bootstrapId, isNull);
    expect(renewed.issue, isNull);
    expect(await cloud.renewAttach(), isFalse, reason: 'already renewed');

    // A replaced visit keeps its own stop reason.
    await direct.reset(
      nextVisit: const VisitRow(
        generation: 2,
        visitId: 'next',
        issue: 'sandbox_expired',
      ),
    );
    expect(await cloud.renewAttach(), isFalse);
    expect((await direct.activeVisit())!.generation, 2);
  });

  test('a lost attach reply retries the same bootstrap ID to the same '
      'sandbox', () async {
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final direct = DriftSaleStore(db, queueUploads: true);
    final cloud = CloudSync(gateway: server, vault: vault, store: direct);
    server.dropAttachReply = true;
    expect(await cloud.run(), SyncRunResult.retry);
    final midway = (await direct.activeVisit())!;
    expect(midway.sandboxId, isNull);
    expect(midway.bootstrapId, isNotNull);

    server.dropAttachReply = false;
    expect(await cloud.run(), SyncRunResult.done);
    final after = (await direct.activeVisit())!;
    expect(after.sandboxId, 'sandbox-${midway.bootstrapId}');
    expect(server.attachIds, [midway.bootstrapId, midway.bootstrapId]);
  });

  test('a throttled attach keeps its bootstrap ID and shows no stop', () async {
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final direct = DriftSaleStore(db, queueUploads: true);
    final cloud = CloudSync(gateway: server, vault: vault, store: direct);
    server.failAttach = const SyncFailure(
      'throttled',
      retryable: true,
      retryAfter: Duration(hours: 1),
    );
    expect(await cloud.run(), SyncRunResult.retry);
    expect(cloud.retryAfter, const Duration(hours: 1));
    final refused = (await direct.activeVisit())!;
    expect(refused.bootstrapId, isNotNull);
    expect(refused.issue, isNull);
    expect(await cloud.visitIssue(), isNull);

    server.failAttach = null;
    expect(await cloud.run(), SyncRunResult.done);
    expect(
      (await direct.activeVisit())!.bootstrapId,
      refused.bootstrapId,
      reason: 'the same ID is retried after the throttle',
    );
  });

  test(
    'reset during first visit creation cannot keep the old sandbox',
    () async {
      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final slowVault = _FaultyVault()
        ..firstWriteGate = Completer<void>()
        ..writeStarted = Completer<void>();
      final direct = DriftSaleStore(db, queueUploads: true);
      final cloud = CloudSync(gateway: server, vault: slowVault, store: direct);
      server
        ..attachGate = Completer<void>()
        ..attachStarted = Completer<void>();
      final run = cloud.run();
      // Creation is inside its vault write; no visit row exists yet.
      await slowVault.writeStarted!.future.timeout(const Duration(seconds: 5));
      final resetting = cloud.reset();
      // Give the reset its chance to read the (missing) visit.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      slowVault.firstWriteGate!.complete();
      await resetting;
      await cloud.pendingRevoke;
      await server.attachStarted!.future.timeout(const Duration(seconds: 5));
      server.attachGate!.complete();

      expect(await run, SyncRunResult.superseded);
      final visit = (await direct.activeVisit())!;
      expect(visit.generation, 2);
      expect(visit.sandboxId, isNull);
      expect(visit.bootstrapId, isNull);
      expect(slowVault.secrets.keys, [visit.visitId]);

      expect(await cloud.run(), SyncRunResult.done);
      expect((await direct.activeVisit())!.sandboxId, isNotNull);
      expect(slowVault.secrets.keys, [visit.visitId]);
    },
  );

  Future<void> advance(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  testWidgets('a temporary failure is retried after a capped backoff, not '
      'in a loop', (tester) async {
    server.dropReplies = true;
    final register = RegisterController(
      syncedServices(
        LocalDatabase(NativeDatabase.memory()),
        gateway: server,
        vault: vault,
        connectivity: connection,
      ),
    );
    addTearDown(register.dispose);
    await register.load();
    register.enterAsGuest();
    await ringUp(register);
    connection.value = true;
    await advance(tester);
    expect(server.uploads, 1);
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.uploads, 1, reason: 'no immediate retry');
    // The first wait is 0.5–2.5 s and every wait is at least 0.5 s, so by
    // 2.5 s there was at least one retry and at most five, never a loop.
    await tester.pump(const Duration(milliseconds: 2100));
    expect(
      server.uploads,
      inInclusiveRange(2, 5),
      reason: 'retried within the first backoff, without looping',
    );
    server.dropReplies = false;
    await tester.pump(const Duration(seconds: 10));
    expect(register.pendingSales, isEmpty);
    final calls = server.uploads;
    await tester.pump(const Duration(minutes: 5));
    expect(server.uploads, calls, reason: 'no polling once drained');
  });
}
