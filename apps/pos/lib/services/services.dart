/// Ports the register depends on. The app stores sales in Drift
/// ([local_store.dart]) and runs local-only; the Worker sync client and Clerk
/// plug in behind the same interfaces later.
library;

import 'package:flutter/foundation.dart';

import '../domain/models.dart';
import 'fixture.dart';

/// The bundled, versioned catalog fixture. Never a network call.
abstract interface class CatalogSource {
  Future<CatalogFixture> load();
}

/// Device storage for the sales recorded on this tablet. Example history is
/// not stored here; it comes from the fixture.
abstract interface class SaleStore {
  /// Recorded sales, newest first.
  Future<List<Sale>> loadAll();

  /// Commits a sale, its receipt number and its frozen lines together and
  /// returns the committed sale. Saving an [id] that is already committed
  /// returns that sale unchanged, so a retry or a double tap records one
  /// sale. Throws, leaving nothing written, when the write fails.
  Future<Sale> save({
    required String id,
    required DateTime createdAt,
    required List<SaleLine> lines,
    required int cashTenderedIdr,
  });

  Future<void> updateSyncState(String saleId, SyncState state);

  /// Deletes every recorded sale in one write; on failure nothing is
  /// deleted.
  Future<void> reset();
}

/// Uploads saved sales by their stable IDs. Returns the IDs the server
/// acknowledged; an exact replay is acknowledged again, not duplicated.
abstract interface class SyncGateway {
  Future<Set<String>> upload(List<Sale> sales);
}

/// Whether the device can reach the cloud right now.
abstract interface class Connectivity implements ValueListenable<bool> {}

/// Generates stable sale IDs before the local commit.
typedef SaleIdFactory = String Function();

class RegisterServices {
  const RegisterServices({
    required this.catalog,
    required this.store,
    required this.sync,
    required this.connectivity,
    required this.newSaleId,
    required this.clock,
  });

  final CatalogSource catalog;
  final SaleStore store;

  /// Null in local-only mode: sales stay on the device and nothing claims to
  /// be synced.
  final SyncGateway? sync;
  final Connectivity connectivity;
  final SaleIdFactory newSaleId;
  final DateTime Function() clock;
}
