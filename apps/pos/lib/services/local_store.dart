/// The tablet's SQLite database (Drift) and the sale store on top of it.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/models.dart';
import 'services.dart';

part 'local_store.g.dart';

@DataClassName('SaleRow')
class Sales extends Table {
  TextColumn get id => text()();

  /// 1 for `CS-0001`; assigned inside the save transaction.
  IntColumn get receiptSeq => integer().unique()();
  TextColumn get receiptNumber => text().unique()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get cashTenderedIdr => integer().nullable()();
  IntColumn get syncState => intEnum<SyncState>()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A frozen line: name and price as they were when the cash was taken.
@DataClassName('SaleLineRow')
class SaleLines extends Table {
  TextColumn get saleId =>
      text().references(Sales, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  TextColumn get itemId => text()();
  TextColumn get name => text()();
  IntColumn get unitPriceIdr => integer()();
  IntColumn get quantity => integer()();

  @override
  Set<Column<Object>> get primaryKey => {saleId, position};
}

/// The tablet's guest visit for test sync: at most one row, replaced by a
/// confirmed reset. Its capability lives in secure storage, never here.
@DataClassName('VisitRow')
class Visits extends Table {
  /// Bumped by every reset; a reply for an older generation changes nothing.
  IntColumn get generation => integer()();
  TextColumn get visitId => text()();

  /// UUIDv7, stored before the first attach attempt and reused by retries.
  TextColumn get bootstrapId => text().nullable()();
  TextColumn get sandboxId => text().nullable()();

  /// The server's code once this visit can no longer sync, such as
  /// `sandbox_expired`. Receipts stay local until reset.
  TextColumn get issue => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {generation};
}

/// The stop reason for a first attach the server refused as too old. The
/// visit never attached, so it may be granted a fresh bootstrap ID.
const bootstrapExpiredIssue = 'bootstrap_expired';

/// A committed sale waiting for the server's acknowledgement. Written in the
/// sale's own transaction; deleted when the server accepts it.
@DataClassName('UploadRow')
class UploadQueue extends Table {
  TextColumn get saleId =>
      text().references(Sales, #id, onDelete: KeyAction.cascade)();

  /// The sale as sent, frozen at commit, so every retry is byte-identical.
  TextColumn get payload => text()();

  /// Set when the server refused this sale for good; it is not retried.
  TextColumn get issue => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {saleId};
}

@DriftDatabase(tables: [Sales, SaleLines, Visits, UploadQueue])
class LocalDatabase extends _$LocalDatabase {
  LocalDatabase(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      // v1 was local-only: its receipts stay as they were and are not
      // queued, since nothing ever promised to upload them.
      if (from < 2) {
        await m.createTable(visits);
        await m.createTable(uploadQueue);
      }
      if (from < 3) {
        await m.alterTable(TableMigration(sales));
      }
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );
}

/// Thrown by the demo's forced write failure, as a full disk would.
class SimulatedStorageFailure implements Exception {
  @override
  String toString() => 'Simulated storage failure';
}

class DriftSaleStore implements SaleStore {
  DriftSaleStore(this.db, {this.queueUploads = false});

  final LocalDatabase db;

  /// Test sync is on: every save also queues its frozen upload payload.
  final bool queueUploads;

  /// Demo switch: the next save or reset fails after its first write, so the
  /// rollback is real.
  bool failNextWrite = false;

  void _maybeFail() {
    if (!failNextWrite) return;
    failNextWrite = false;
    throw SimulatedStorageFailure();
  }

  @override
  Future<List<Sale>> loadAll() async {
    final rows = await (db.select(
      db.sales,
    )..orderBy([(s) => OrderingTerm.desc(s.receiptSeq)])).get();
    final lines = await (db.select(
      db.saleLines,
    )..orderBy([(l) => OrderingTerm.asc(l.position)])).get();
    final linesBySale = <String, List<SaleLineRow>>{};
    for (final line in lines) {
      (linesBySale[line.saleId] ??= []).add(line);
    }
    final issues = {
      for (final u in await db.select(db.uploadQueue).get())
        if (u.issue != null) u.saleId: u.issue,
    };
    return [
      for (final row in rows)
        _toSale(row, linesBySale[row.id] ?? const [], issues[row.id]),
    ];
  }

  Sale _toSale(SaleRow row, List<SaleLineRow> lines, [String? issue]) => Sale(
    id: row.id,
    receiptNumber: row.receiptNumber,
    createdAt: row.createdAt,
    lines: [
      for (final l in lines)
        SaleLine(
          itemId: l.itemId,
          name: l.name,
          unitPriceIdr: l.unitPriceIdr,
          quantity: l.quantity,
        ),
    ],
    cashTenderedIdr: row.cashTenderedIdr,
    syncState: row.syncState,
    syncIssue: issue,
  );

  Future<Sale?> _find(String id) async {
    final row = await (db.select(
      db.sales,
    )..where((s) => s.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final lines =
        await (db.select(db.saleLines)
              ..where((l) => l.saleId.equals(id))
              ..orderBy([(l) => OrderingTerm.asc(l.position)]))
            .get();
    return _toSale(row, lines);
  }

  @override
  Future<Sale> save({
    required String id,
    required DateTime createdAt,
    required List<SaleLine> lines,
    required int? cashTenderedIdr,
    Tender tender = Tender.cash,
  }) => db.transaction(() async {
    if (await _find(id) case final committed?) return committed;
    final snapshot = List<SaleLine>.unmodifiable(lines);
    if (snapshot.isEmpty || snapshot.length > maxSaleLines) {
      throw ArgumentError.value(snapshot.length, 'line count');
    }
    var total = 0;
    for (final line in snapshot) {
      RangeError.checkValueInInterval(line.quantity, 1, maxLineQuantity);
      RangeError.checkValueInInterval(line.unitPriceIdr, 0, maxAmountIdr);
      total += line.totalIdr;
    }
    RangeError.checkValueInInterval(total, 1, maxAmountIdr);
    if ((tender == Tender.cash) != (cashTenderedIdr != null)) {
      throw ArgumentError('Tender does not match cash amount');
    }
    if (cashTenderedIdr != null) {
      RangeError.checkValueInInterval(cashTenderedIdr, total, maxAmountIdr);
    }
    final maxSeq = db.sales.receiptSeq.max();
    final last = await (db.selectOnly(
      db.sales,
    )..addColumns([maxSeq])).map((r) => r.read(maxSeq)).getSingle();
    final seq = (last ?? 0) + 1;
    // Whole seconds, as SQLite stores it, so the receipt read back after a
    // restart and the queued payload carry the same time.
    final at = DateTime.fromMillisecondsSinceEpoch(
      createdAt.millisecondsSinceEpoch ~/ 1000 * 1000,
      isUtc: true,
    );
    final sale = Sale(
      id: id,
      receiptNumber: 'CS-${seq.toString().padLeft(4, '0')}',
      createdAt: at.toLocal(),
      lines: snapshot,
      cashTenderedIdr: cashTenderedIdr,
    );
    await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            id: id,
            receiptSeq: seq,
            receiptNumber: sale.receiptNumber,
            createdAt: at,
            cashTenderedIdr: Value(cashTenderedIdr),
            syncState: SyncState.savedOnDevice,
          ),
        );
    _maybeFail();
    await db.batch((batch) {
      batch.insertAll(db.saleLines, [
        for (final (i, line) in sale.lines.indexed)
          SaleLinesCompanion.insert(
            saleId: id,
            position: i,
            itemId: line.itemId,
            name: line.name,
            unitPriceIdr: line.unitPriceIdr,
            quantity: line.quantity,
          ),
      ]);
      if (queueUploads) {
        batch.insert(
          db.uploadQueue,
          UploadQueueCompanion.insert(
            saleId: id,
            payload: jsonEncode(salePayload(sale, at)),
          ),
        );
      }
    });
    return sale;
  });

  @override
  Future<void> updateSyncState(String saleId, SyncState state) =>
      (db.update(db.sales)..where((s) => s.id.equals(saleId))).write(
        SalesCompanion(syncState: Value(state)),
      );

  /// Deletes every sale, line and queued upload, and replaces the visit with
  /// [nextVisit] when given, all in one transaction.
  @override
  Future<void> reset({VisitRow? nextVisit}) => db.transaction(() async {
    await db.delete(db.uploadQueue).go();
    await db.delete(db.saleLines).go();
    _maybeFail();
    await db.delete(db.sales).go();
    await db.delete(db.visits).go();
    if (nextVisit != null) await db.into(db.visits).insert(nextVisit);
  });

  // Test sync: the visit and the upload queue.

  Future<VisitRow?> activeVisit() => db.select(db.visits).getSingleOrNull();

  /// Inserts [visit] unless a visit already exists; returns the active one.
  /// The first visit also queues receipts saved before sync was on, such as
  /// those kept from a local-only install, so nothing waits forever.
  Future<VisitRow> ensureVisit(VisitRow visit) => db.transaction(() async {
    if (await activeVisit() case final existing?) return existing;
    await db.into(db.visits).insert(visit);
    final queued = {
      for (final u in await db.select(db.uploadQueue).get()) u.saleId,
    };
    for (final sale in await loadAll()) {
      if (sale.syncState == SyncState.synced || queued.contains(sale.id)) {
        continue;
      }
      final at = sale.createdAt.toUtc();
      await db
          .into(db.uploadQueue)
          .insert(
            UploadQueueCompanion.insert(
              saleId: sale.id,
              payload: jsonEncode(salePayload(sale, at)),
            ),
          );
    }
    return visit;
  });

  /// Updates the visit of [generation] only; false when a reset replaced it.
  Future<bool> updateVisit(int generation, VisitsCompanion changes) async =>
      await (db.update(
        db.visits,
      )..where((v) => v.generation.equals(generation))).write(changes) >
      0;

  /// Clears a refused bootstrap ID so the next attach mints a new one for
  /// the same visit. Only a visit that never attached may change: it has
  /// sent no sale, so nothing can duplicate. False when the generation was
  /// replaced or the visit is attached or stopped for another reason.
  Future<bool> renewAttach(int generation) async =>
      await (db.update(db.visits)..where(
            (v) =>
                v.generation.equals(generation) &
                v.sandboxId.isNull() &
                v.issue.equals(bootstrapExpiredIssue),
          ))
          .write(
            const VisitsCompanion(bootstrapId: Value(null), issue: Value(null)),
          ) >
      0;

  /// The oldest uploads the server has not refused, at most [limit].
  Future<List<UploadRow>> nextUploads(int limit) {
    final query =
        db.select(db.uploadQueue).join([
            innerJoin(db.sales, db.sales.id.equalsExp(db.uploadQueue.saleId)),
          ])
          ..where(db.uploadQueue.issue.isNull())
          ..orderBy([OrderingTerm.asc(db.sales.receiptSeq)])
          ..limit(limit);
    return query.map((r) => r.readTable(db.uploadQueue)).get();
  }

  /// Applies the server's per-sale results for a batch sent by [generation].
  /// Does nothing when a reset has replaced that visit since, so a late
  /// reply cannot touch the new visit.
  Future<void> applyResults(
    int generation, {
    Set<String> accepted = const {},
    Map<String, String> refused = const {},
  }) => db.transaction(() async {
    if ((await activeVisit())?.generation != generation) return;
    for (final id in accepted) {
      final queued = await (db.delete(
        db.uploadQueue,
      )..where((u) => u.saleId.equals(id))).go();
      if (queued > 0) await updateSyncState(id, SyncState.synced);
    }
    for (final MapEntry(key: id, value: issue) in refused.entries) {
      final queued =
          await (db.update(db.uploadQueue)..where((u) => u.saleId.equals(id)))
              .write(UploadQueueCompanion(issue: Value(issue)));
      if (queued > 0) await updateSyncState(id, SyncState.needsAttention);
    }
  });
}

/// The sale as the Worker's `sales:sync` expects it.
Map<String, Object> salePayload(Sale sale, DateTime createdAtUtc) => {
  'saleId': sale.id,
  'receiptNumber': sale.receiptNumber,
  'createdAt': createdAtUtc.toIso8601String(),
  'lines': [
    for (final l in sale.lines)
      {
        'itemId': l.itemId,
        'name': l.name,
        'quantity': l.quantity,
        'unitPriceIdr': l.unitPriceIdr,
      },
  ],
  'totalIdr': sale.totalIdr,
  if (sale.cashTenderedIdr case final cash?) ...{
    'cashTenderedIdr': cash,
    'changeIdr': sale.changeIdr!,
  } else ...{
    'method': 'qr',
    'confirmation': 'cashier',
  },
};
