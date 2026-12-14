import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'services/fake_services.dart';
import 'services/local_store.dart';
import 'services/sync_client.dart';

/// The Worker's `/v1` base URL for test sync, such as
/// `http://10.0.2.2:8787/v1` for local Wrangler from the emulator. Empty by
/// default: the app runs local-only and claims nothing is synced.
const syncApiUrl = String.fromEnvironment('SYNC_API_URL');

void main() {
  // DeviceConnectivity and secure storage talk to platform plugins as soon
  // as they are built, which needs the binding first.
  WidgetsFlutterBinding.ensureInitialized();
  final db = LocalDatabase(driftDatabase(name: 'coffeeshop_pos'));
  runApp(
    CoffeeshopApp(
      services: syncApiUrl.isEmpty
          ? localServices(db)
          : syncedServices(
              db,
              gateway: HttpSyncGateway(Uri.parse(syncApiUrl)),
              vault: const SecureCapabilityVault(),
              connectivity: DeviceConnectivity(),
            ),
    ),
  );
}
