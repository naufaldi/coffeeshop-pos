import 'dart:io';

import 'package:coffeeshop_pos/services/fixture.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each menu item has a bundled photograph', () async {
    final fixture = CatalogFixture.parse(File(catalogAsset).readAsStringSync());
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    expect(
      manifest.listAssets(),
      containsAll([
        for (final item in fixture.items) 'assets/menu/${item.id}.webp',
      ]),
    );
  });

  test('the bundled catalog is byte-identical to fixtures/', () {
    expect(
      File(catalogAsset).readAsStringSync(),
      File('../../fixtures/catalog.v1.json').readAsStringSync(),
      reason: 'Copy fixtures/catalog.v1.json to apps/pos/assets/.',
    );
  });

  test('the fixture keeps the P2 prices and its examples add up', () {
    final fixture = CatalogFixture.parse(File(catalogAsset).readAsStringSync());
    final price = {for (final i in fixture.items) i.id: i.priceIdr};
    expect(fixture.version, 1);
    expect(price['es-kopi-susu'], 18000);
    expect(price['roti-bakar-cokelat'], 12000);
    final examples = fixture.exampleHistory(DateTime(2026, 12, 4, 12));
    expect(
      [for (final s in examples) s.receiptNumber],
      ['CONTOH-03', 'CONTOH-02', 'CONTOH-01'],
    );
    expect([for (final s in examples) s.totalIdr], [35000, 24000, 36000]);
    expect([for (final s in examples) s.isExample], everyElement(isTrue));
  });

  test('a malformed catalog is refused, so the register shows its load '
      'failure instead of a partial menu', () {
    expect(
      () => CatalogFixture.parse(
        '{"version": 1, "items": ["es-kopi-susu"], "exampleHistory": []}',
      ),
      throwsA(isA<Error>()),
    );
    final badLine = CatalogFixture.parse(
      '{"version": 1, "items": [], "exampleHistory": [{"id": "x", '
      '"receiptNumber": "CONTOH-01", "minutesAgo": 1, "lines": [3], '
      '"cashTenderedIdr": 0}]}',
    );
    expect(
      () => badLine.exampleHistory(DateTime(2026, 12, 4, 12)),
      throwsA(isA<Error>()),
    );
  });
}
