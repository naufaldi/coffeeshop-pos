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

  testWidgets('a two-digit count leaves the toast flavor readable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(840, 960);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(CoffeeshopApp(services: fakeServices()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-guest')));
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('card-roti-bakar-cokelat'));
    final toast = find.byKey(const Key('add-roti-bakar-cokelat'));
    await tester.scrollUntilVisible(
      toast,
      100,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(toast);
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await tester.tap(toast);
      await tester.pumpAndSettle();
    }
    expect(
      find.descendant(of: card, matching: find.text('10')),
      findsOneWidget,
    );
    final name = find.descendant(
      of: card,
      matching: find.text('Roti Bakar Cokelat'),
    );
    expect(
      tester.renderObject<RenderParagraph>(name).didExceedMaxLines,
      isFalse,
    );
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

      final coffeeCard = find.byKey(const Key('card-es-kopi-susu'));
      final add = find.byKey(const Key('add-es-kopi-susu'));
      expect(tester.getSize(add).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: coffeeCard, matching: find.text('1')),
        findsOneWidget,
      );

      for (final (id, price) in [
        ('es-kopi-susu', 'Rp18.000'),
        ('cappuccino', 'Rp25.000'),
      ]) {
        final card = find.byKey(Key('card-$id'));
        await tester.scrollUntilVisible(
          card,
          120,
          scrollable: find
              .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        final amount = find.descendant(
          of: card,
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
