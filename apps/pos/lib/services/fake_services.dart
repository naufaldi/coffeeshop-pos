/// Wiring for the register, plus the simulated connection and server used
/// by tests and the demo.
library;

import 'dart:convert';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'fixture.dart';
import 'local_store.dart';
import 'services.dart';
import 'sync_client.dart';

class BundledCatalog implements CatalogSource {
  const BundledCatalog();

  @override
  Future<CatalogFixture> load() async => CatalogFixture.parse(
    await rootBundle.loadString(catalogAsset, cache: false),
  );
}

/// An in-memory stand-in for the Worker: answers after [latency], keeps one
/// copy per sale ID, acknowledges an exact replay again and refuses
/// different content under a known ID as a conflict.
class FakeSyncGateway implements SyncGateway {
  FakeSyncGateway({this.latency = const Duration(milliseconds: 1200)});

  final Duration latency;

  /// Stored payloads by sale ID.
  final Map<String, String> accepted = {};
  final Set<String> revoked = {};

  @override
  Future<String> attach({
    required String capability,
    required String bootstrapId,
    required String visitId,
  }) async {
    await Future<void>.delayed(latency);
    return 'sandbox-$bootstrapId';
  }

  @override
  Future<List<UploadResult>> upload({
    required String capability,
    required String sandboxId,
    required String visitId,
    required List<String> payloads,
  }) async {
    await Future<void>.delayed(latency);
    if (revoked.contains(sandboxId)) {
      throw const SyncFailure('sandbox_revoked', retryable: false);
    }
    return [
      for (final payload in payloads)
        switch ((jsonDecode(payload) as Map)['saleId'] as String) {
          final id when (accepted[id] ??= payload) == payload =>
            UploadResult.accepted(id),
          final id => UploadResult.refused(id, 'conflict'),
        },
    ];
  }

  @override
  Future<void> revoke({
    required String capability,
    required String sandboxId,
  }) async => revoked.add(sandboxId);
}

/// Keeps capabilities in memory, for tests and the simulated demo.
class MemoryCapabilityVault implements CapabilityVault {
  final Map<String, String> secrets = {};

  @override
  Future<String?> read(String visitId) async => secrets[visitId];

  @override
  Future<void> write(String visitId, String capability) async =>
      secrets[visitId] = capability;

  @override
  Future<void> delete(String visitId) async => secrets.remove(visitId);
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

/// Test sync: sales in the tablet's database plus a persistent upload queue,
/// drained into [gateway] whenever [connectivity] is up.
RegisterServices syncedServices(
  LocalDatabase db, {
  required SyncGateway gateway,
  required CapabilityVault vault,
  required Connectivity connectivity,
  DateTime Function() clock = DateTime.now,
}) {
  final store = DriftSaleStore(db, queueUploads: true);
  return RegisterServices(
    catalog: const BundledCatalog(),
    store: store,
    sync: CloudSync(gateway: gateway, vault: vault, store: store, clock: clock),
    connectivity: connectivity,
    newSaleId: randomSaleId,
    clock: clock,
  );
}

/// A throwaway in-memory database with the simulated server and a
/// switchable connection, for tests of the sync flow.
RegisterServices fakeServices({
  Duration syncLatency = const Duration(milliseconds: 1200),
  DateTime Function() clock = DateTime.now,
}) => syncedServices(
  LocalDatabase(NativeDatabase.memory()),
  gateway: FakeSyncGateway(latency: syncLatency),
  vault: MemoryCapabilityVault(),
  connectivity: FakeConnectivity(),
  clock: clock,
);
