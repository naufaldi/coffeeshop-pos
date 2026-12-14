/// Wiring for the register, plus the simulated connection and sync gateway
/// that stand in for the Worker client until it lands.
library;

import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/models.dart';
import 'fixture.dart';
import 'local_store.dart';
import 'services.dart';

class BundledCatalog implements CatalogSource {
  const BundledCatalog();

  @override
  Future<CatalogFixture> load() async => CatalogFixture.parse(
    await rootBundle.loadString(catalogAsset, cache: false),
  );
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

/// The app as shipped in milestone one: sales in the tablet's SQLite
/// database, no sync.
RegisterServices localServices(
  LocalDatabase db, {
  DateTime Function() clock = DateTime.now,
}) => RegisterServices(
  catalog: const BundledCatalog(),
  store: DriftSaleStore(db),
  sync: null,
  connectivity: FakeConnectivity(),
  newSaleId: randomSaleId,
  clock: clock,
);

/// A throwaway in-memory database with the simulated sync gateway, for
/// tests of the sync flow that lands with the Worker client.
RegisterServices fakeServices({
  Duration syncLatency = const Duration(milliseconds: 1200),
  DateTime Function() clock = DateTime.now,
}) => RegisterServices(
  catalog: const BundledCatalog(),
  store: DriftSaleStore(LocalDatabase(NativeDatabase.memory())),
  sync: FakeSyncGateway(latency: syncLatency),
  connectivity: FakeConnectivity(),
  newSaleId: randomSaleId,
  clock: clock,
);
