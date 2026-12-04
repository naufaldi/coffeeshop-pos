/// Fixture v1: the fictional Coffeeshop menu and its illustrative history.
/// Prices are whole rupiah. Synthetic data only.
library;

import '../domain/models.dart';

const catalogFixtureVersion = 1;

const coffeeshopCatalog = <CatalogItem>[
  CatalogItem(
    id: 'es-kopi-susu',
    name: 'Es Kopi Susu',
    priceIdr: 18000,
    category: MenuCategory.coffee,
    description: 'Espresso, susu, gula aren',
  ),
  CatalogItem(
    id: 'kopi-tubruk',
    name: 'Kopi Tubruk',
    priceIdr: 10000,
    category: MenuCategory.coffee,
  ),
  CatalogItem(
    id: 'americano',
    name: 'Americano',
    priceIdr: 20000,
    category: MenuCategory.coffee,
  ),
  CatalogItem(
    id: 'cappuccino',
    name: 'Cappuccino',
    priceIdr: 25000,
    category: MenuCategory.coffee,
  ),
  CatalogItem(
    id: 'es-teh-manis',
    name: 'Es Teh Manis',
    priceIdr: 8000,
    category: MenuCategory.nonCoffee,
  ),
  CatalogItem(
    id: 'es-teh-lemon',
    name: 'Es Teh Lemon',
    priceIdr: 12000,
    category: MenuCategory.nonCoffee,
  ),
  CatalogItem(
    id: 'matcha-latte',
    name: 'Matcha Latte',
    priceIdr: 24000,
    category: MenuCategory.nonCoffee,
  ),
  CatalogItem(
    id: 'roti-bakar-cokelat',
    name: 'Roti Bakar Cokelat',
    priceIdr: 12000,
    category: MenuCategory.food,
  ),
  CatalogItem(
    id: 'roti-bakar-keju',
    name: 'Roti Bakar Keju',
    priceIdr: 15000,
    category: MenuCategory.food,
  ),
  CatalogItem(
    id: 'pisang-goreng',
    name: 'Pisang Goreng',
    priceIdr: 10000,
    category: MenuCategory.food,
  ),
];

/// Labelled example receipts so History is never empty on a first visit.
List<Sale> exampleHistory(DateTime now) => [
  Sale(
    id: 'example-3',
    receiptNumber: 'CONTOH-03',
    createdAt: now.subtract(const Duration(hours: 1, minutes: 12)),
    lines: const [
      SaleLine(
        itemId: 'cappuccino',
        name: 'Cappuccino',
        unitPriceIdr: 25000,
        quantity: 1,
      ),
      SaleLine(
        itemId: 'pisang-goreng',
        name: 'Pisang Goreng',
        unitPriceIdr: 10000,
        quantity: 1,
      ),
    ],
    cashTenderedIdr: 50000,
    syncState: SyncState.synced,
    isExample: true,
  ),
  Sale(
    id: 'example-2',
    receiptNumber: 'CONTOH-02',
    createdAt: now.subtract(const Duration(hours: 2, minutes: 40)),
    lines: const [
      SaleLine(
        itemId: 'es-teh-manis',
        name: 'Es Teh Manis',
        unitPriceIdr: 8000,
        quantity: 3,
      ),
    ],
    cashTenderedIdr: 25000,
    syncState: SyncState.synced,
    isExample: true,
  ),
  Sale(
    id: 'example-1',
    receiptNumber: 'CONTOH-01',
    createdAt: now.subtract(const Duration(hours: 4, minutes: 5)),
    lines: const [
      SaleLine(
        itemId: 'es-kopi-susu',
        name: 'Es Kopi Susu',
        unitPriceIdr: 18000,
        quantity: 2,
      ),
    ],
    cashTenderedIdr: 40000,
    syncState: SyncState.synced,
    isExample: true,
  ),
];
