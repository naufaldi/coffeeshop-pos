import 'dart:io';

import 'package:coffeeshop_pos/services/fixture.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
}
