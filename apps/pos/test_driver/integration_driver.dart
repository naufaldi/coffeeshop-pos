import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Saves screenshots to $SCREENSHOT_DIR (default build/screenshots).
Future<void> main() {
  final dir = Platform.environment['SCREENSHOT_DIR'] ?? 'build/screenshots';
  return integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      final file = File('$dir/$name.png');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
