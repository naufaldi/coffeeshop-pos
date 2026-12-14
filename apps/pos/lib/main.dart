import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'services/fake_services.dart';
import 'services/local_store.dart';

void main() {
  runApp(
    CoffeeshopApp(
      services: localServices(
        LocalDatabase(driftDatabase(name: 'coffeeshop_pos')),
      ),
    ),
  );
}
