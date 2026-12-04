/// Ports the register depends on. This UI slice wires in-memory fakes
/// ([fake_services.dart]); Drift storage, the Worker sync client and Clerk
/// plug in behind the same interfaces later.
library;

import 'package:flutter/foundation.dart';

import '../domain/models.dart';

/// The bundled, versioned catalog fixture. Never a network call.
abstract interface class CatalogSource {
  Future<List<CatalogItem>> load();
}

/// Device storage for sales. [save] must commit the sale, its receipt and its
/// outbox entry together; the UI shows a receipt only after it completes.
abstract interface class SaleStore {
  Future<List<Sale>> loadAll();
  Future<void> save(Sale sale);
  Future<void> updateSyncState(String saleId, SyncState state);

  /// Deletes this visit's local data and restores the fixture history.
  Future<void> reset();

  /// The next receipt number for this visit, such as `CS-0001`.
  Future<String> nextReceiptNumber();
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
  final SyncGateway sync;
  final Connectivity connectivity;
  final SaleIdFactory newSaleId;
  final DateTime Function() clock;
}
