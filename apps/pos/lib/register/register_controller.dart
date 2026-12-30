import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../domain/models.dart';
import '../services/local_store.dart';
import '../services/services.dart';
import '../services/sync_client.dart';

enum RegisterSection { menu, history, demo }

enum RegisterStartup { idle, loading, failed, ready }

/// Owns the visit: catalog, cart, saved sales and sync. Screens read it and
/// report intent; it talks to the services.
class RegisterController extends ChangeNotifier {
  RegisterController(this.services) {
    services.connectivity.addListener(_onConnectivityChanged);
    if (services.sync != null) {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(syncNow()));
    }
  }

  final RegisterServices services;

  List<CatalogItem> catalog = const [];
  List<Sale> sales = const [];
  RegisterStartup _startup = RegisterStartup.idle;
  RegisterStartup get startup => _startup;
  bool guestStarted = false;
  bool syncing = false;

  /// Checkout is waiting for the local result; repeated saves are ignored.
  bool saving = false;
  RegisterSection section = RegisterSection.menu;
  MenuCategory? category;
  String searchQuery = '';

  /// Bumped whenever the category or literal search query changes, so the
  /// menu list can jump back to the top while retapping the active category
  /// keeps the scroll position.
  int catalogFilterRevision = 0;

  /// Shown when the last save failed; the cart is kept.
  String? saveError;

  final Map<String, int> _cart = {};

  /// Allocated once per checkout so a retried save reuses the same sale ID.
  String? _pendingSaleId;

  /// The fixture's labelled example receipts, shown after recorded sales.
  List<Sale> _examples = const [];

  bool get online => services.connectivity.value;

  /// False in local-only mode, where nothing is uploaded or called synced.
  bool get syncEnabled => services.sync != null;

  Future<void> load() async {
    if (_startup == RegisterStartup.loading ||
        _startup == RegisterStartup.ready) {
      return;
    }
    _startup = RegisterStartup.loading;
    notifyListeners();
    try {
      final fixture = await services.catalog.load();
      final examples = fixture.exampleHistory(services.clock());
      final recorded = await services.store.loadAll();
      syncIssue = await services.sync?.visitIssue();
      catalog = fixture.items;
      _examples = examples;
      sales = [...recorded, ...examples];
      _startup = RegisterStartup.ready;
    } catch (_) {
      _startup = RegisterStartup.failed;
    }
    if (hasListeners) notifyListeners();
    if (_startup == RegisterStartup.ready) {
      // The visit exists from the first launch, online or not; a storage
      // failure here never blocks the register and retries on the next run.
      try {
        await services.sync?.ensureVisit();
      } catch (_) {}
    }
  }

  Future<void> _reloadSales() async {
    sales = _showSyncing([...await services.store.loadAll(), ..._examples]);
  }

  /// While a batch is out, queued sales read as syncing; the store keeps
  /// them as saved on the device until the server acknowledges them.
  List<Sale> _showSyncing(List<Sale> list) => [
    for (final s in list)
      syncing && !s.isExample && s.syncState == SyncState.savedOnDevice
          ? s.copyWith(syncState: SyncState.syncing)
          : s,
  ];

  void enterAsGuest() {
    guestStarted = true;
    notifyListeners();
    unawaited(syncNow());
  }

  void showSection(RegisterSection value) {
    section = value;
    notifyListeners();
  }

  void filter(MenuCategory? value) {
    if (category == value) return;
    category = value;
    catalogFilterRevision++;
    notifyListeners();
  }

  void setSearchQuery(String value) {
    if (searchQuery == value) return;
    searchQuery = value;
    catalogFilterRevision++;
    notifyListeners();
  }

  void clearFilters() {
    if (category == null && searchQuery.isEmpty) return;
    category = null;
    searchQuery = '';
    catalogFilterRevision++;
    notifyListeners();
  }

  List<CatalogItem> get visibleCatalog {
    final normalized = searchQuery.trim().toLowerCase();
    if (category == null && normalized.isEmpty) return catalog;
    return [
      for (final item in catalog)
        if ((category == null || item.category == category) &&
            (normalized.isEmpty ||
                item.name.toLowerCase().contains(normalized)))
          item,
    ];
  }

  // Cart

  int quantityOf(String itemId) => _cart[itemId] ?? 0;

  List<SaleLine> get cartLines => [
    for (final MapEntry(key: id, value: qty) in _cart.entries)
      if (catalog.where((i) => i.id == id).firstOrNull case final item?)
        SaleLine(
          itemId: id,
          name: item.name,
          unitPriceIdr: item.priceIdr,
          quantity: qty,
        ),
  ];

  int get cartTotalIdr => cartLines.fold(0, (sum, l) => sum + l.totalIdr);
  int get cartCount => _cart.values.fold(0, (sum, q) => sum + q);

  void add(String itemId) {
    if (saving || quantityOf(itemId) >= maxLineQuantity) return;
    _cart[itemId] = quantityOf(itemId) + 1;
    _cartChanged();
  }

  void decrement(String itemId) {
    if (saving) return;
    final next = quantityOf(itemId) - 1;
    if (next < 0) return;
    if (next == 0) {
      _cart.remove(itemId);
    } else {
      _cart[itemId] = next;
    }
    _cartChanged();
  }

  void removeLine(String itemId) {
    if (saving || !_cart.containsKey(itemId)) return;
    _cart.remove(itemId);
    _cartChanged();
  }

  void clearCart() {
    if (saving || _cart.isEmpty) return;
    _cart.clear();
    _cartChanged();
  }

  void _cartChanged() {
    _pendingSaleId = null;
    saveError = null;
    notifyListeners();
  }

  // Checkout

  /// Records a cash sale on the device. Returns the saved sale, or null when
  /// the cart is empty, cash is out of range or the local save failed; in every
  /// null case the cart stays as it was.
  Future<Sale?> checkoutCash(int cashIdr) => _checkout(Tender.cash, cashIdr);

  Future<Sale?> confirmQr() => _checkout(Tender.manualQr, null);

  Future<Sale?> _checkout(Tender tender, int? cashIdr) async {
    final lines = cartLines;
    final total = cartTotalIdr;
    if (saving ||
        lines.isEmpty ||
        (cashIdr != null && (cashIdr < total || cashIdr > maxAmountIdr))) {
      return null;
    }
    saving = true;
    saveError = null;
    notifyListeners();
    final Sale sale;
    try {
      sale = await services.store.save(
        id: _pendingSaleId ??= services.newSaleId(),
        createdAt: services.clock(),
        lines: lines,
        tender: tender,
        cashTenderedIdr: cashIdr,
      );
    } catch (_) {
      saving = false;
      saveError =
          'Penjualan belum tersimpan di perangkat. Keranjang tetap ada, '
          'silakan coba lagi.';
      notifyListeners();
      return null;
    }
    // The sale is committed; history catches up on the next read if this
    // one fails.
    try {
      await _reloadSales();
    } catch (_) {
      sales = [sale, ...sales];
    }
    _cart.clear();
    _pendingSaleId = null;
    saving = false;
    notifyListeners();
    unawaited(syncNow());
    return sale;
  }

  Sale? saleById(String id) => sales.where((s) => s.id == id).firstOrNull;

  // Sync

  /// Saved on this tablet and waiting for the server; refused sales are
  /// counted in [refusedCount] instead, since retrying cannot help them.
  List<Sale> get pendingSales => [
    for (final s in sales)
      if (!s.isExample &&
          (s.syncState == SyncState.savedOnDevice ||
              s.syncState == SyncState.syncing))
        s,
  ];

  int get refusedCount => sales
      .where((s) => !s.isExample && s.syncState == SyncState.needsAttention)
      .length;

  /// Why this visit stopped syncing (denied, expired, revoked), or null.
  /// Cash keeps working; receipts stay on the tablet until reset.
  String? syncIssue;

  /// The first attach was refused as expired; the cashier may ask for a
  /// fresh bootstrap ID for the same visit.
  bool get attachExpired => syncIssue == bootstrapExpiredIssue;

  /// Whether the sync sheet's button may renew the attach right now.
  bool get canRenewAttach => attachExpired && online && !syncing;

  Timer? _retryTimer;
  int _failures = 0;
  final Random _jitter = Random();
  AppLifecycleListener? _lifecycle;

  /// Capped exponential backoff with full jitter: up to 2 s, 4 s, … 60 s.
  Duration _backoff() {
    final cap = min(60000, 2000 * pow(2, min(_failures - 1, 5)).toInt());
    return Duration(milliseconds: 500 + _jitter.nextInt(cap));
  }

  /// Runs one sync pass: attaches the visit if needed and uploads the queue
  /// in bounded batches. Triggered by guest start, a save, reconnect,
  /// returning to the foreground and **Sinkronkan sekarang**; a temporary
  /// failure schedules one retry with backoff. Never blocks checkout.
  Future<void> syncNow() async {
    final cloud = services.sync;
    if (cloud == null ||
        !guestStarted ||
        !online ||
        syncing ||
        syncIssue != null) {
      return;
    }
    _retryTimer?.cancel();
    syncing = true;
    sales = _showSyncing(sales);
    notifyListeners();
    SyncRunResult result;
    try {
      result = await cloud.run();
    } catch (_) {
      // A storage error: everything stays queued for the next trigger.
      result = SyncRunResult.retry;
    }
    syncing = false;
    switch (result) {
      case SyncRunResult.done || SyncRunResult.stopped:
        _failures = 0;
      case SyncRunResult.retry:
        _failures++;
        final wait = cloud.retryAfter ?? _backoff();
        _retryTimer = Timer(wait, () => unawaited(syncNow()));
      case SyncRunResult.superseded:
        break;
    }
    try {
      syncIssue = await cloud.visitIssue();
      await _reloadSales();
    } catch (_) {}
    notifyListeners();
    // A sale saved while the batch was out goes up right away.
    if (result == SyncRunResult.done && pendingSales.isNotEmpty) {
      unawaited(syncNow());
    }
  }

  void _onConnectivityChanged() {
    notifyListeners();
    if (online) {
      _failures = 0;
      unawaited(syncNow());
    }
  }

  /// Cashier-requested recovery from an expired first attach: mint a new
  /// bootstrap ID for the same visit, then sync. No automatic trigger
  /// renews; a storage error leaves the stopped state as it was.
  Future<void> renewAttach() async {
    final cloud = services.sync;
    if (cloud == null || !canRenewAttach) return;
    try {
      if (!await cloud.renewAttach()) return;
      syncIssue = await cloud.visitIssue();
    } catch (_) {
      return;
    }
    notifyListeners();
    await syncNow();
  }

  /// Deletes the sales recorded on this tablet, their queued uploads and the
  /// current order, and starts a fresh visit with the fixture's example
  /// history. A reply for the old visit can no longer change anything.
  /// Returns false, changing nothing, when the delete fails.
  Future<bool> resetDemo() async {
    try {
      if (services.sync case final cloud?) {
        await cloud.reset();
      } else {
        await services.store.reset();
      }
    } catch (_) {
      return false;
    }
    _retryTimer?.cancel();
    _failures = 0;
    syncIssue = null;
    _cart.clear();
    _pendingSaleId = null;
    saveError = null;
    sales = _examples;
    section = RegisterSection.menu;
    category = null;
    searchQuery = '';
    catalogFilterRevision++;
    notifyListeners();
    unawaited(syncNow());
    return true;
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _lifecycle?.dispose();
    services.connectivity.removeListener(_onConnectivityChanged);
    super.dispose();
  }
}

/// Makes the controller available to every route and sheet.
class RegisterScope extends InheritedNotifier<RegisterController> {
  const RegisterScope({
    super.key,
    required RegisterController controller,
    required super.child,
  }) : super(notifier: controller);

  static RegisterController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RegisterScope>()!.notifier!;
}
