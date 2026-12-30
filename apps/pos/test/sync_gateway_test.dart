import 'dart:convert';
import 'dart:math';

import 'package:coffeeshop_pos/services/services.dart';
import 'package:coffeeshop_pos/services/sync_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final capability = newCapability(Random(7));

  HttpSyncGateway gatewayFor(http.Response Function(http.Request) handler) =>
      HttpSyncGateway(
        Uri.parse('http://api.test/v1'),
        client: MockClient((request) async => handler(request)),
      );

  Future<SyncFailure> attachFailure(HttpSyncGateway gateway) async {
    try {
      await gateway.attach(
        capability: capability,
        bootstrapId: '01900000-0000-7000-8000-000000000000',
        visitId: 'visit-1',
      );
    } on SyncFailure catch (failure) {
      return failure;
    }
    fail('attach should have thrown a SyncFailure');
  }

  test(
    'a daily-cap throttle stays retryable with its long Retry-After',
    () async {
      // The server throttles a new sandbox once the UTC day cap is reached and
      // asks for a retry at UTC midnight; the visit must not stop permanently.
      final gateway = gatewayFor(
        (_) => http.Response(
          jsonEncode({'error': 'throttled'}),
          429,
          headers: {'retry-after': '75600'},
        ),
      );

      final failure = await attachFailure(gateway);

      expect(failure.code, 'throttled');
      expect(failure.retryable, isTrue);
      expect(failure.retryAfter, const Duration(seconds: 75600));
    },
  );

  test('a temporary throttle stays retryable and honors Retry-After', () async {
    final gateway = gatewayFor(
      (_) => http.Response(
        jsonEncode({'error': 'throttled'}),
        429,
        headers: {'retry-after': '30'},
      ),
    );

    final failure = await attachFailure(gateway);

    expect(failure.code, 'throttled');
    expect(failure.retryable, isTrue);
    expect(failure.retryAfter, const Duration(seconds: 30));
  });

  test(
    'a per-sale quota rejection is a permanent refusal for that sale only',
    () async {
      const sandboxId = 'sandbox-1';
      const visitId = 'visit-1';
      final gateway = gatewayFor(
        (_) => http.Response(
          jsonEncode({
            'sandboxId': sandboxId,
            'visitId': visitId,
            'results': [
              {'saleId': 'sale-1', 'status': 'accepted'},
              {
                'saleId': 'sale-2',
                'status': 'rejected',
                'reason': 'quota_exceeded',
              },
            ],
          }),
          200,
        ),
      );

      final results = await gateway.upload(
        capability: capability,
        sandboxId: sandboxId,
        visitId: visitId,
        payloads: const ['{}', '{}'],
      );

      expect(results[0].issue, isNull);
      expect(results[1].issue, 'quota_exceeded');
    },
  );

  test('an unavailable reply stays retryable', () async {
    final gateway = gatewayFor(
      (_) => http.Response(jsonEncode({'error': 'unavailable'}), 503),
    );

    final failure = await attachFailure(gateway);

    expect(failure.code, 'unavailable');
    expect(failure.retryable, isTrue);
  });
}
