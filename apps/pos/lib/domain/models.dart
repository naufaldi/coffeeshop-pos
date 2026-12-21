/// Plain data for the register. Amounts are whole rupiah (`int`), never
/// doubles, so totals and change stay exact.
library;

/// Inclusive cash-sale limits in services/api/src/core/contract.ts.
const maxLineQuantity = 99;
const maxSaleLines = 20;
const maxAmountIdr = 100000000;

enum MenuCategory {
  coffee('coffee', 'Kopi'),
  nonCoffee('non-coffee', 'Non-kopi'),
  food('food', 'Makanan');

  const MenuCategory(this.id, this.label);

  /// The category's ID in the catalog fixture.
  final String id;
  final String label;
}

class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.name,
    required this.priceIdr,
    required this.category,
    this.description,
  }) : assert(priceIdr > 0);

  final String id;
  final String name;
  final int priceIdr;
  final MenuCategory category;
  final String? description;
}

/// One item and its quantity in the cart, or a frozen line on a saved sale.
class SaleLine {
  const SaleLine({
    required this.itemId,
    required this.name,
    required this.unitPriceIdr,
    required this.quantity,
  }) : assert(quantity > 0);

  final String itemId;
  final String name;
  final int unitPriceIdr;
  final int quantity;

  int get totalIdr => unitPriceIdr * quantity;
}

/// Where a saved sale stands with the cloud. Saving locally and syncing are
/// separate facts: a receipt is valid while it is only on this device.
enum SyncState {
  /// Committed on this device, waiting for a connection.
  savedOnDevice,

  /// An upload with this sale's stable ID is in flight. Shown while a batch
  /// is out; never stored.
  syncing,

  /// The server acknowledged this sale ID.
  synced,

  /// The server refused this sale for good (conflict or a validation
  /// reason). The receipt stays valid on the tablet; nothing retries it.
  needsAttention,
}

enum Tender { cash, manualQr }

class Sale {
  const Sale({
    required this.id,
    required this.receiptNumber,
    required this.createdAt,
    required this.lines,
    required this.cashTenderedIdr,
    this.syncState = SyncState.savedOnDevice,
    this.syncIssue,
    this.isExample = false,
  });

  /// Stable sale ID, allocated before the local commit and reused by retries.
  final String id;
  final String receiptNumber;
  final DateTime createdAt;
  final List<SaleLine> lines;
  final int? cashTenderedIdr;
  Tender get tender => cashTenderedIdr == null ? Tender.manualQr : Tender.cash;
  String get methodLabel => tender == Tender.cash ? 'Tunai' : 'QR manual';
  final SyncState syncState;

  /// The server's code when [syncState] is [SyncState.needsAttention], such
  /// as `conflict` or `price_mismatch`.
  final String? syncIssue;

  /// Bundled demo history, not a sale rung up in this visit.
  final bool isExample;

  int get totalIdr => lines.fold(0, (sum, line) => sum + line.totalIdr);
  int? get changeIdr =>
      cashTenderedIdr == null ? null : cashTenderedIdr! - totalIdr;
  int get itemCount => lines.fold(0, (sum, line) => sum + line.quantity);

  Sale copyWith({SyncState? syncState}) => Sale(
    id: id,
    receiptNumber: receiptNumber,
    createdAt: createdAt,
    lines: lines,
    cashTenderedIdr: cashTenderedIdr,
    syncState: syncState ?? this.syncState,
    syncIssue: syncIssue,
    isExample: isExample,
  );
}
