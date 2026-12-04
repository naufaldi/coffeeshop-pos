import 'dart:async';

import 'package:flutter/widgets.dart';

import '../domain/models.dart';
import '../services/services.dart';

enum RegisterSection { menu, history, demo }

/// Owns the visit: catalog, cart, saved sales and sync. Screens read it and
/// report intent; it talks to the services.
class RegisterController extends ChangeNotifier {
  RegisterController(this.services) {
    services.connectivity.addListener(_onConnectivityChanged);
  }

  final RegisterServices services;

  List<CatalogItem> catalog = const [];
  List<Sale> sales = const [];
  bool loaded = false;
  bool guestStarted = false;
  bool syncing = false;
  RegisterSection section = RegisterSection.menu;
  MenuCategory? category;

  /// Shown when the last save failed; the cart is kept.
  String? saveError;

  final Map<String, int> _cart = {};

  /// Allocated once per checkout so a retried save reuses the same sale ID.
  String? _pendingSaleId;

  /// Reserved with the first save attempt, so a failed save leaves no gap.
  String? _pendingReceiptNumber;

  /// Bumped by reset; a sync reply from an older generation is ignored.
  int _generation = 0;

  bool get online => services.connectivity.value;

  Future<void> load() async {
    catalog = await services.catalog.load();
    sales = await services.store.loadAll();
    loaded = true;
    notifyListeners();
  }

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
    category = value;
    notifyListeners();
  }

  List<CatalogItem> get visibleCatalog => category == null
      ? catalog
      : [
          for (final item in catalog)
            if (item.category == category) item,
        ];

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
    _cart[itemId] = quantityOf(itemId) + 1;
    _pendingSaleId = null;
    saveError = null;
    notifyListeners();
  }

  void decrement(String itemId) {
    final next = quantityOf(itemId) - 1;
    _pendingSaleId = null;
    if (next <= 0) {
      _cart.remove(itemId);
    } else {
      _cart[itemId] = next;
    }
    notifyListeners();
  }

  void clearCart() {
    _cart.clear();
    _pendingSaleId = null;
    _pendingReceiptNumber = null;
    notifyListeners();
  }

  // Checkout

  /// Records a cash sale on the device. Returns the saved sale, or null when
  /// the cart is empty, the cash is short or the local save failed; in every
  /// null case the cart stays as it was.
  Future<Sale?> checkoutCash(int cashIdr) async {
    final lines = cartLines;
    final total = cartTotalIdr;
    if (lines.isEmpty || cashIdr < total) return null;
    final sale = Sale(
      id: _pendingSaleId ??= services.newSaleId(),
      receiptNumber: _pendingReceiptNumber ??= await services.store
          .nextReceiptNumber(),
      createdAt: services.clock(),
      lines: lines,
      cashTenderedIdr: cashIdr,
    );
    try {
      await services.store.save(sale);
    } catch (_) {
      saveError =
          'Penjualan belum tersimpan di perangkat. Keranjang tetap ada, '
          'silakan coba lagi.';
      notifyListeners();
      return null;
    }
    saveError = null;
    _cart.clear();
    _pendingSaleId = null;
    _pendingReceiptNumber = null;
    sales = await services.store.loadAll();
    notifyListeners();
    unawaited(syncNow());
    return sale;
  }

  Sale? saleById(String id) => sales.where((s) => s.id == id).firstOrNull;

  // Sync

  List<Sale> get pendingSales => [
    for (final s in sales)
      if (!s.isExample && s.syncState != SyncState.synced) s,
  ];

  /// Uploads queued sales once. A failed or partial batch stays queued for
  /// the next reconnect or manual retry; backoff arrives with the real
  /// client.
  Future<void> syncNow() async {
    final pending = pendingSales;
    if (!online || syncing || pending.isEmpty) return;
    final generation = _generation;
    bool current() => generation == _generation;
    syncing = true;
    var acked = <String>{};
    try {
      for (final s in pending) {
        await services.store.updateSyncState(s.id, SyncState.syncing);
      }
      if (!current()) return;
      sales = await services.store.loadAll();
      notifyListeners();
      try {
        acked = await services.sync.upload(pending);
      } catch (_) {
        // Transient: the sales stay queued with the same IDs.
      }
      if (!current()) return; // reset while uploading: ignore the reply
      for (final s in pending) {
        await services.store.updateSyncState(
          s.id,
          acked.contains(s.id) ? SyncState.synced : SyncState.savedOnDevice,
        );
      }
      if (!current()) return;
      sales = await services.store.loadAll();
    } catch (_) {
      // A storage error leaves the sales queued; the next trigger retries.
    } finally {
      if (current()) {
        syncing = false;
        notifyListeners();
      }
    }
    // Sales saved during this upload go in a follow-up batch, but only after
    // a fully acknowledged batch, so a failing server is not hammered.
    final uploaded = {for (final s in pending) s.id};
    if (current() &&
        acked.containsAll(uploaded) &&
        pendingSales.any((s) => !uploaded.contains(s.id))) {
      unawaited(syncNow());
    }
  }

  void _onConnectivityChanged() {
    notifyListeners();
    unawaited(syncNow());
  }

  /// Deletes this visit's local sales and restores the fixture history.
  Future<void> resetDemo() async {
    _generation++;
    syncing = false;
    _cart.clear();
    _pendingSaleId = null;
    _pendingReceiptNumber = null;
    saveError = null;
    await services.store.reset();
    sales = await services.store.loadAll();
    section = RegisterSection.menu;
    notifyListeners();
  }

  @override
  void dispose() {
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
