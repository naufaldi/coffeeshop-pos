/// Test sync against the Worker in `services/api`: the guest visit, the
/// upload queue drain, and the device adapters behind the ports in
/// [services.dart].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart' as plugin;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'local_store.dart';
import 'services.dart';

/// How one [CloudSync.run] ended.
enum SyncRunResult {
  /// Every queued sale the server has not refused is acknowledged.
  done,

  /// A temporary failure; try again later with the same IDs and payloads.
  retry,

  /// The visit cannot sync (denied, expired, revoked); receipts stay local.
  stopped,

  /// A reset replaced the visit mid-run; nothing was applied to the new one.
  superseded,
}

/// Owns the tablet's guest visit and drains the upload queue into it. The
/// store decides what is current: every write names the visit generation it
/// belongs to, so a reply that arrives after a reset changes nothing.
class CloudSync {
  CloudSync({
    required this.gateway,
    required this.vault,
    required this.store,
    this.batchSize = 10,
    DateTime Function()? clock,
    Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final SyncGateway gateway;
  final CapabilityVault vault;
  final DriftSaleStore store;
  final int batchSize;
  final DateTime Function() _clock;
  final Random _random;

  /// The revoke a reset started for the old visit, if any; tests await it.
  Future<void>? pendingRevoke;

  /// The server's retry hint from the last [SyncRunResult.retry].
  Duration? retryAfter;

  /// Why the visit stopped syncing, or null while it can sync.
  Future<String?> visitIssue() async {
    final visit = await store.activeVisit();
    return visit == null || _recoverable(visit) ? null : visit.issue;
  }

  bool _recoverable(VisitRow visit) =>
      visit.sandboxId != null && _payloadErrors.contains(visit.issue);

  Future<VisitRow>? _creating;

  /// The current visit, creating it on first use. Concurrent callers share
  /// one creation, so a reset cannot race it and reuse its generation.
  Future<VisitRow> ensureVisit() =>
      _creating ??= _visit().whenComplete(() => _creating = null);

  /// Grants a never-attached visit whose bootstrap ID the server refused
  /// as expired a fresh one. The visit ID, capability and generation stay,
  /// so queued sales keep their identity.
  Future<bool> renewAttach() async {
    final visit = await store.activeVisit();
    return visit != null && await store.renewAttach(visit.generation);
  }

  Future<VisitRow> _visit() async {
    if (await store.activeVisit() case final visit?) return visit;
    final visit = VisitRow(generation: 1, visitId: _hex(16));
    // The secret goes in first: a visit row without its capability could
    // never attach.
    await vault.write(visit.visitId, newCapability(_random));
    return store.ensureVisit(visit);
  }

  /// Attaches the visit if needed, then uploads queued sales in bounded,
  /// serialized batches until the queue is drained or a request fails.
  Future<SyncRunResult> run() async {
    final visit = await ensureVisit();
    final generation = visit.generation;
    if (visit.issue != null) {
      if (!_recoverable(visit)) {
        return SyncRunResult.stopped;
      }
      if (!await store.updateVisit(
        generation,
        const VisitsCompanion(issue: Value(null)),
      )) {
        return SyncRunResult.superseded;
      }
    }
    final capability = await vault.read(visit.visitId);
    if (capability == null) {
      return await _stop(generation, 'capability_missing');
    }
    retryAfter = null;
    try {
      var sandboxId = visit.sandboxId;
      if (sandboxId == null) {
        // Persisted before the first attempt, so a lost reply is resolved by
        // retrying the same ID instead of creating a second sandbox.
        final bootstrapId = visit.bootstrapId ?? uuidV7(_clock(), _random);
        if (visit.bootstrapId == null &&
            !await store.updateVisit(
              generation,
              VisitsCompanion(bootstrapId: Value(bootstrapId)),
            )) {
          return SyncRunResult.superseded;
        }
        sandboxId = await gateway.attach(
          capability: capability,
          bootstrapId: bootstrapId,
          visitId: visit.visitId,
        );
        if (!await store.updateVisit(
          generation,
          VisitsCompanion(sandboxId: Value(sandboxId)),
        )) {
          return SyncRunResult.superseded;
        }
      }
      var singlesLeft = 0;
      while (true) {
        if ((await store.activeVisit())?.generation != generation) {
          return SyncRunResult.superseded;
        }
        final batch = await store.nextUploads(singlesLeft > 0 ? 1 : batchSize);
        if (batch.isEmpty) return SyncRunResult.done;
        List<UploadResult> results;
        try {
          results = await gateway.upload(
            capability: capability,
            sandboxId: sandboxId,
            visitId: visit.visitId,
            payloads: [for (final u in batch) u.payload],
          );
        } on SyncFailure catch (failure) {
          if (failure.retryable || !_payloadErrors.contains(failure.code)) {
            rethrow;
          }
          if (batch.length > 1) {
            singlesLeft = batch.length;
            continue;
          }
          results = [UploadResult.refused(batch.single.saleId, failure.code)];
        }
        if (singlesLeft > 0) singlesLeft--;
        // One result per sale, in order; anything else is not an answer to
        // this batch, and nothing in it is acknowledged.
        if (results.length != batch.length ||
            [
              for (final (i, r) in results.indexed) r.saleId == batch[i].saleId,
            ].contains(false)) {
          throw const SyncFailure('bad_reply', retryable: true);
        }
        await store.applyResults(
          generation,
          accepted: {
            for (final r in results)
              if (r.issue == null) r.saleId,
          },
          refused: {for (final r in results) r.saleId: ?r.issue},
        );
      }
    } on SyncFailure catch (failure) {
      if (failure.retryable) {
        retryAfter = failure.retryAfter;
        return SyncRunResult.retry;
      }
      return await _stop(generation, failure.code);
    }
  }

  static const _payloadErrors = {
    'invalid_body',
    'malformed_json',
    'payload_too_large',
  };

  Future<SyncRunResult> _stop(int generation, String issue) async =>
      await store.updateVisit(generation, VisitsCompanion(issue: Value(issue)))
      ? SyncRunResult.stopped
      : SyncRunResult.superseded;

  /// Deletes the visit's sales and queued uploads and starts a new visit
  /// generation, in one local transaction; then revokes the old sandbox if
  /// the server can be reached, or leaves it to expire.
  Future<void> reset() async {
    final old = await ensureVisit();
    final next = VisitRow(generation: old.generation + 1, visitId: _hex(16));
    await vault.write(next.visitId, newCapability(_random));
    try {
      await store.reset(nextVisit: next);
    } catch (_) {
      await _discardCapability(next.visitId);
      rethrow;
    }
    pendingRevoke = _retire(old);
  }

  Future<void> _retire(VisitRow old) async {
    try {
      final sandboxId = old.sandboxId;
      if (sandboxId == null) return;
      final capability = await vault.read(old.visitId);
      if (capability != null) {
        await gateway.revoke(capability: capability, sandboxId: sandboxId);
      }
    } catch (_) {
      // If the vault or server is unavailable, the sandbox expires within 24 hours.
    } finally {
      await _discardCapability(old.visitId);
    }
  }

  Future<void> _discardCapability(String visitId) async {
    try {
      await vault.delete(visitId);
    } catch (_) {}
  }

  String _hex(int bytes) => [
    for (var i = 0; i < bytes; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// A 256-bit guest capability: base64url without padding, 43 characters.
String newCapability(Random random) => base64Url
    .encode([for (var i = 0; i < 32; i++) random.nextInt(256)])
    .replaceAll('=', '');

/// A UUIDv7: [now] in its first 48 bits, so the server can bound how old a
/// first-time bootstrap ID may be.
String uuidV7(DateTime now, Random random) {
  final ms = now.millisecondsSinceEpoch;
  final b = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  for (var i = 0; i < 6; i++) {
    b[i] = (ms ~/ pow(2, 8 * (5 - i))) & 0xff;
  }
  b[6] = 0x70 | (b[6] & 0x0f);
  b[8] = 0x80 | (b[8] & 0x3f);
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// The Worker's `/v1` JSON API over HTTP.
class HttpSyncGateway implements SyncGateway {
  HttpSyncGateway(
    Uri base, {
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : base = base.path.endsWith('/')
           ? base
           : base.replace(path: '${base.path}/'),
       _client = client ?? http.Client();

  final Uri base;
  final Duration timeout;
  final http.Client _client;

  Future<Object?> _send(
    String method,
    String path,
    String capability, [
    String? body,
  ]) async {
    final request = http.Request(method, base.resolve(path))
      ..headers['authorization'] = 'Bearer $capability';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = body;
    }
    final http.Response response;
    try {
      response = await () async {
        return http.Response.fromStream(await _client.send(request));
      }().timeout(timeout);
    } on TimeoutException {
      throw const SyncFailure('timeout', retryable: true);
    } on SocketException {
      throw const SyncFailure('network', retryable: true);
    } on http.ClientException {
      throw const SyncFailure('network', retryable: true);
    }
    final status = response.statusCode;
    Object? decoded;
    try {
      decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }
    if (status >= 200 && status < 300) return decoded;
    final code = decoded is Map && decoded['error'] is String
        ? decoded['error'] as String
        : 'http_$status';
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    throw SyncFailure(
      code,
      retryable: status == 429 || status >= 500,
      retryAfter: seconds == null ? null : Duration(seconds: seconds),
    );
  }

  @override
  Future<String> attach({
    required String capability,
    required String bootstrapId,
    required String visitId,
  }) async {
    final reply = await _send(
      'POST',
      'sandboxes',
      capability,
      jsonEncode({
        'bootstrapId': bootstrapId,
        'visitId': visitId,
        'fixtureVersion': 1,
      }),
    );
    if (reply case {
      'sandboxId': final String id,
      'visitId': final v,
    } when v == visitId) {
      return id;
    }
    throw const SyncFailure('bad_reply', retryable: true);
  }

  @override
  Future<List<UploadResult>> upload({
    required String capability,
    required String sandboxId,
    required String visitId,
    required List<String> payloads,
  }) async {
    // The frozen payloads go out verbatim, so a retry is byte-identical.
    final body =
        '{"visitId":${jsonEncode(visitId)},"sales":[${payloads.join(',')}]}';
    final reply = await _send(
      'POST',
      'sandboxes/${Uri.encodeComponent(sandboxId)}/sales:sync',
      capability,
      body,
    );
    // Only a reply for this visit's sandbox counts as an acknowledgement.
    if (reply case {
      'sandboxId': final s,
      'visitId': final v,
      'results': final List<Object?> results,
    } when s == sandboxId && v == visitId) {
      return [
        for (final r in results)
          switch (r) {
            {'saleId': final String id, 'status': 'accepted'} =>
              UploadResult.accepted(id),
            {'saleId': final String id, 'status': 'conflict'} =>
              UploadResult.refused(id, 'conflict'),
            {
              'saleId': final String id,
              'status': 'rejected',
              'reason': final String reason,
            } =>
              UploadResult.refused(id, reason),
            _ => throw const SyncFailure('bad_reply', retryable: true),
          },
      ];
    }
    throw const SyncFailure('bad_reply', retryable: true);
  }

  @override
  Future<void> revoke({
    required String capability,
    required String sandboxId,
  }) => _send(
    'DELETE',
    'sandboxes/${Uri.encodeComponent(sandboxId)}',
    capability,
  );
}

/// Android Keystore-backed storage for guest capabilities.
class SecureCapabilityVault implements CapabilityVault {
  const SecureCapabilityVault([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  String _key(String visitId) => 'guest-capability.$visitId';

  @override
  Future<String?> read(String visitId) => _storage.read(key: _key(visitId));

  @override
  Future<void> write(String visitId, String capability) =>
      _storage.write(key: _key(visitId), value: capability);

  @override
  Future<void> delete(String visitId) => _storage.delete(key: _key(visitId));
}

/// The device's network state from the platform.
class DeviceConnectivity extends ValueNotifier<bool> implements Connectivity {
  DeviceConnectivity([plugin.Connectivity? source]) : super(false) {
    final connectivity = source ?? plugin.Connectivity();
    _subscription = connectivity.onConnectivityChanged.listen(_update);
    unawaited(connectivity.checkConnectivity().then(_update, onError: (_) {}));
  }

  late final StreamSubscription<List<plugin.ConnectivityResult>> _subscription;

  void _update(List<plugin.ConnectivityResult> results) =>
      value = results.any((r) => r != plugin.ConnectivityResult.none);

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
