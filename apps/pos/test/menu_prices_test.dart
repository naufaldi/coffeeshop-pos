import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = FontLoader(fontFamily);
    for (final weight in ['Regular', 'SemiBold', 'Bold', 'ExtraBold']) {
      fonts.addFont(rootBundle.load('assets/fonts/$fontFamily-$weight.ttf'));
    }
    await fonts.load();
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(411, 914), 1.0),
    (const Size(800, 1280), 1.0),
    (const Size(360, 640), 1.4),
    (const Size(411, 914), 2.0),
    (const Size(840, 1100), 2.0),
  ]) {
    testWidgets('cashier can read prices and add coffee at $size × $scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(CoffeeshopApp(services: fakeServices()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('start-guest')));
      await tester.pumpAndSettle();

      final coffee = find.byKey(const Key('add-es-kopi-susu'));
      final add = find.descendant(
        of: coffee,
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(add).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: coffee, matching: find.text('1')),
        findsOneWidget,
      );

      for (final (id, price) in [
        ('es-kopi-susu', 'Rp18.000'),
        ('cappuccino', 'Rp25.000'),
      ]) {
        final amount = find.descendant(
          of: find.byKey(Key('add-$id')),
          matching: find.text(price, findRichText: true),
        );
        await tester.ensureVisible(amount);
        await tester.pumpAndSettle();
        final text = tester.renderObject<RenderParagraph>(amount);
        final fontSize = text.textScaler.scale(text.text.style!.fontSize!);
        final painted =
            text.localToGlobal(Offset(0, fontSize)) -
            text.localToGlobal(Offset.zero);
        expect(painted.dy, greaterThanOrEqualTo(13 * scale), reason: price);
        expect(text.didExceedMaxLines, isFalse);
      }
    });
  }
}
