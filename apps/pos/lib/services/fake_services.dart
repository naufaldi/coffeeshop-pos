/// In-memory fakes for the UI slice. Nothing here persists across a process
/// restart; Drift storage and the Worker sync client replace these later.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';

import '../domain/models.dart';
import 'fixture.dart';
import 'services.dart';

class BundledCatalog implements CatalogSource {
  const BundledCatalog();

  @override
  Future<List<CatalogItem>> load() async => coffeeshopCatalog;
}

class InMemorySaleStore implements SaleStore {
  InMemorySaleStore({required this.clock}) {
    _sales = exampleHistory(clock());
  }

  final DateTime Function() clock;
  late List<Sale> _sales;
  int _receiptCounter = 0;

  /// Demo switch: the next [save] throws, as a full disk would.
  bool failNextSave = false;

  @override
  Future<List<Sale>> loadAll() async =>
      [..._sales]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<void> save(Sale sale) async {
    if (failNextSave) {
      failNextSave = false;
      throw StateError('Simulated storage failure');
    }
    // Same ID saved twice is one sale, as the real outbox requires.
    _sales = [
      for (final s in _sales)
        if (s.id != sale.id) s,
      sale,
    ];
  }

  @override
  Future<void> updateSyncState(String saleId, SyncState state) async {
    _sales = [
      for (final s in _sales) s.id == saleId ? s.copyWith(syncState: state) : s,
    ];
  }

  @override
  Future<void> reset() async {
    _receiptCounter = 0;
    _sales = exampleHistory(clock());
  }

  @override
  Future<String> nextReceiptNumber() async =>
      'CS-${(++_receiptCounter).toString().padLeft(4, '0')}';
}

/// Acknowledges every sale after [latency]. Keeps the IDs it accepted, so a
/// replay of the same sale is acknowledged without a second server receipt.
class FakeSyncGateway implements SyncGateway {
  FakeSyncGateway({this.latency = const Duration(milliseconds: 1200)});

  final Duration latency;
  final Set<String> accepted = {};

  @override
  Future<Set<String>> upload(List<Sale> sales) async {
    await Future<void>.delayed(latency);
    final ids = {for (final s in sales) s.id};
    accepted.addAll(ids);
    return ids;
  }
}

/// A connection the demo can switch on and off. Starts offline, like a cold
/// install in airplane mode.
class FakeConnectivity extends ValueNotifier<bool> implements Connectivity {
  FakeConnectivity({bool online = false}) : super(online);
}

String randomSaleId() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

RegisterServices fakeServices({
  Duration syncLatency = const Duration(milliseconds: 1200),
  DateTime Function() clock = DateTime.now,
}) => RegisterServices(
  catalog: const BundledCatalog(),
  store: InMemorySaleStore(clock: clock),
  sync: FakeSyncGateway(latency: syncLatency),
  connectivity: FakeConnectivity(),
  newSaleId: randomSaleId,
  clock: clock,
);
