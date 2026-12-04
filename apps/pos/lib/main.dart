import 'package:flutter/material.dart';

import 'app.dart';
import 'services/fake_services.dart';

void main() {
  runApp(CoffeeshopApp(services: fakeServices()));
}
