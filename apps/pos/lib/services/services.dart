/// Ports the register depends on. The app stores sales in Drift
/// ([local_store.dart]) and runs local-only unless test sync is configured
/// ([sync_client.dart]); Clerk plugs in behind the same interfaces later.
library;

import 'package:flutter/foundation.dart';

import '../domain/models.dart';
import 'fixture.dart';
import 'sync_client.dart';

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
    required int? cashTenderedIdr,
    Tender tender = Tender.cash,
  });

  Future<void> updateSyncState(String saleId, SyncState state);

  /// Deletes every recorded sale in one write; on failure nothing is
  /// deleted.
  Future<void> reset();
}

/// The Worker's guest API (`services/api`). Whole-request failures throw
/// [SyncFailure].
abstract interface class SyncGateway {
  /// Attaches the local visit; returns the sandbox ID. Retrying the same
  /// [bootstrapId] returns the same sandbox.
  Future<String> attach({
    required String capability,
    required String bootstrapId,
    required String visitId,
  });

  /// Sends frozen sale payloads; one result per payload, in order.
  Future<List<UploadResult>> upload({
    required String capability,
    required String sandboxId,
    required String visitId,
    required List<String> payloads,
  });

  /// Revokes the sandbox; repeating it is harmless.
  Future<void> revoke({required String capability, required String sandboxId});
}

/// The server's answer for one sale: accepted (also for an exact replay), or
/// refused for good with [issue] such as `conflict` or `price_mismatch`.
class UploadResult {
  const UploadResult.accepted(this.saleId) : issue = null;
  const UploadResult.refused(this.saleId, String this.issue);

  final String saleId;
  final String? issue;
}

/// A whole request failed. [retryable] failures (no connection, timeout,
/// throttled, unavailable) are retried with the same IDs and payloads; the
/// rest stop sync for the visit or the sale and are shown.
class SyncFailure implements Exception {
  const SyncFailure(this.code, {required this.retryable, this.retryAfter});

  final String code;
  final bool retryable;
  final Duration? retryAfter;

  @override
  String toString() => 'SyncFailure($code)';
}

/// Secure storage for each visit's guest capability. Never SQLite.
abstract interface class CapabilityVault {
  Future<String?> read(String visitId);
  Future<void> write(String visitId, String capability);
  Future<void> delete(String visitId);
}

/// Whether the device has a network connection right now.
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
  final CloudSync? sync;
  final Connectivity connectivity;
  final SaleIdFactory newSaleId;
  final DateTime Function() clock;
}
