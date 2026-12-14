/// The tablet's SQLite database (Drift) and the sale store on top of it.
library;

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
  IntColumn get cashTenderedIdr => integer()();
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

@DriftDatabase(tables: [Sales, SaleLines])
class LocalDatabase extends _$LocalDatabase {
  LocalDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );
}

/// Thrown by the demo's forced write failure, as a full disk would.
class SimulatedStorageFailure implements Exception {
  @override
  String toString() => 'Simulated storage failure';
}

class DriftSaleStore implements SaleStore {
  DriftSaleStore(this.db);

  final LocalDatabase db;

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
    return [for (final row in rows) _toSale(row, lines)];
  }

  Sale _toSale(SaleRow row, List<SaleLineRow> lines) => Sale(
    id: row.id,
    receiptNumber: row.receiptNumber,
    createdAt: row.createdAt,
    lines: [
      for (final l in lines)
        if (l.saleId == row.id)
          SaleLine(
            itemId: l.itemId,
            name: l.name,
            unitPriceIdr: l.unitPriceIdr,
            quantity: l.quantity,
          ),
    ],
    cashTenderedIdr: row.cashTenderedIdr,
    syncState: row.syncState,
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
    required int cashTenderedIdr,
  }) => db.transaction(() async {
    if (await _find(id) case final committed?) return committed;
    final maxSeq = db.sales.receiptSeq.max();
    final last = await (db.selectOnly(
      db.sales,
    )..addColumns([maxSeq])).map((r) => r.read(maxSeq)).getSingle();
    final seq = (last ?? 0) + 1;
    final sale = Sale(
      id: id,
      receiptNumber: 'CS-${seq.toString().padLeft(4, '0')}',
      createdAt: createdAt,
      lines: lines,
      cashTenderedIdr: cashTenderedIdr,
    );
    await db
        .into(db.sales)
        .insert(
          SalesCompanion.insert(
            id: id,
            receiptSeq: seq,
            receiptNumber: sale.receiptNumber,
            createdAt: createdAt,
            cashTenderedIdr: cashTenderedIdr,
            syncState: SyncState.savedOnDevice,
          ),
        );
    _maybeFail();
    await db.batch((batch) {
      batch.insertAll(db.saleLines, [
        for (final (i, line) in lines.indexed)
          SaleLinesCompanion.insert(
            saleId: id,
            position: i,
            itemId: line.itemId,
            name: line.name,
            unitPriceIdr: line.unitPriceIdr,
            quantity: line.quantity,
          ),
      ]);
    });
    return sale;
  });

  @override
  Future<void> updateSyncState(String saleId, SyncState state) =>
      (db.update(db.sales)..where((s) => s.id.equals(saleId))).write(
        SalesCompanion(syncState: Value(state)),
      );

  @override
  Future<void> reset() => db.transaction(() async {
    await db.delete(db.saleLines).go();
    _maybeFail();
    await db.delete(db.sales).go();
  });
}
