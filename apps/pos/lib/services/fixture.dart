/// The versioned Coffeeshop catalog fixture: the fictional menu and its
/// illustrative history. The app bundles a copy of `fixtures/catalog.v1.json`
/// as an asset. Synthetic data only.
library;

import 'dart:convert';

import '../domain/models.dart';

const catalogAsset = 'assets/catalog.v1.json';

class CatalogFixture {
  CatalogFixture._(this.version, this.items, this._examples);

  factory CatalogFixture.parse(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final items = [
      for (final item in _objects(data['items']))
        CatalogItem(
          id: item['id'] as String,
          name: item['name'] as String,
          priceIdr: item['priceIdr'] as int,
          category: MenuCategory.values.singleWhere(
            (c) => c.id == item['category'],
          ),
          description: item['description'] as String?,
        ),
    ];
    return CatalogFixture._(
      data['version'] as int,
      items,
      _objects(data['exampleHistory']),
    );
  }

  final int version;
  final List<CatalogItem> items;
  final List<Map<String, dynamic>> _examples;

  /// Labelled example receipts so History is never empty on a first visit,
  /// dated relative to [now]. They live in the fixture, not on the device.
  List<Sale> exampleHistory(DateTime now) {
    final byId = {for (final item in items) item.id: item};
    return [
      for (final example in _examples)
        Sale(
          id: example['id'] as String,
          receiptNumber: example['receiptNumber'] as String,
          createdAt: now.subtract(
            Duration(minutes: example['minutesAgo'] as int),
          ),
          lines: [
            for (final line in _objects(example['lines']))
              SaleLine(
                itemId: line['itemId'] as String,
                name: byId[line['itemId']]!.name,
                unitPriceIdr: byId[line['itemId']]!.priceIdr,
                quantity: line['quantity'] as int,
              ),
          ],
          cashTenderedIdr: example['cashTenderedIdr'] as int,
          isExample: true,
        ),
    ];
  }
}

/// A JSON array of objects. A non-array throws here; a non-object element
/// throws when it is read.
List<Map<String, dynamic>> _objects(Object? json) =>
    (json as List<dynamic>).cast<Map<String, dynamic>>();
