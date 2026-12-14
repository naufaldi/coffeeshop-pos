import 'package:coffeeshop_pos/domain/models.dart';
import 'package:coffeeshop_pos/register/register_controller.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/services/services.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingGateway implements SyncGateway {
  int calls = 0;

  @override
  Future<Set<String>> upload(List<Sale> sales) async {
    calls++;
    throw StateError('server unavailable');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a failing server gets one attempt and the sale stays queued', () async {
    final gateway = _FailingGateway();
    final connectivity = FakeConnectivity();
    final services = RegisterServices(
      catalog: const BundledCatalog(),
      store: DriftSaleStore(LocalDatabase(NativeDatabase.memory())),
      sync: gateway,
      connectivity: connectivity,
      newSaleId: randomSaleId,
      clock: DateTime.now,
    );
    final register = RegisterController(services);
    addTearDown(register.dispose);
    await register.load();
    register.add('es-kopi-susu');
    final sale = await register.checkoutCash(20000);
    expect(sale, isNotNull);

    connectivity.value = true;
    await pumpEventQueue();

    expect(gateway.calls, 1);
    expect(register.syncing, isFalse);
    expect(register.saleById(sale!.id)!.syncState, SyncState.savedOnDevice);
  });
}
