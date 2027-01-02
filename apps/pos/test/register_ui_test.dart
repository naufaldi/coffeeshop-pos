import 'package:coffeeshop_pos/app.dart';
import 'package:coffeeshop_pos/register/register_controller.dart';
import 'package:coffeeshop_pos/services/fake_services.dart';
import 'package:coffeeshop_pos/services/local_store.dart';
import 'package:coffeeshop_pos/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openRegister(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: disableAnimations);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final services = fakeServices(syncLatency: Duration.zero);
  addTearDown((services.store as DriftSaleStore).db.close);
  await tester.pumpWidget(CoffeeshopApp(services: services));
  await tester.pumpAndSettle();
  final start = find.byKey(const Key('start-guest'));
  await tester.ensureVisible(start);
  await tester.pumpAndSettle();
  await tester.tap(start);
  await tester.pumpAndSettle();
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  testWidgets(
    'search combines with category, handles metacharacters and resets',
    (tester) async {
      await _openRegister(tester);
      final searchInput = find.descendant(
        of: find.byKey(const Key('menu-search')),
        matching: find.byType(TextField),
      );

      // Search + category combine (trimmed, casefolded literal substring).
      await tester.tap(find.byKey(const Key('category-food')));
      await tester.pumpAndSettle();
      await tester.enterText(searchInput, '  ROTI  ');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('card-roti-bakar-cokelat')), findsOneWidget);
      expect(find.byKey(const Key('card-roti-bakar-keju')), findsOneWidget);
      expect(find.byKey(const Key('card-pisang-goreng')), findsNothing);
      expect(find.byKey(const Key('card-es-kopi-susu')), findsNothing);

      // Regex / SQL metacharacters stay literal and never throw.
      for (final raw in ['.*', '[a-z]+', '(es|kopi)', "' OR 1=1 --", '%']) {
        await tester.enterText(searchInput, raw);
        await tester.pumpAndSettle();
        expect(find.text('Menu tidak ditemukan'), findsOneWidget);
        expect(find.byKey(const Key('reset-filters')), findsOneWidget);
      }

      // Reset restores all items and clears both category and search.
      await tester.tap(find.byKey(const Key('reset-filters')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('card-es-kopi-susu')), findsOneWidget);
      expect(find.text('Menu tidak ditemukan'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('card-roti-bakar-cokelat')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(const Key('card-roti-bakar-cokelat')), findsOneWidget);
    },
  );

  testWidgets(
    'card stepper swaps, respects bounds and trash removes whole line',
    (tester) async {
      await _openRegister(tester);

      // 0 -> + Tambah -> inline stepper -> decrement to 0 -> + Tambah.
      await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stepper-es-kopi-susu')), findsOneWidget);
      await tester.tap(find.byKey(const Key('dec-es-kopi-susu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stepper-es-kopi-susu')), findsNothing);

      // Multi-quantity line removed in one tap via ticket trash button.
      await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('cart-count'))).data,
        '3',
      );

      await tester.tap(find.byKey(const Key('remove-es-kopi-susu')));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada pesanan'), findsOneWidget);
      expect(find.byKey(const Key('stepper-es-kopi-susu')), findsNothing);

      // Bounds at 99.
      final register = RegisterScope.of(
        tester.element(find.byKey(const Key('add-es-kopi-susu'))),
      );
      for (var i = 0; i < 105; i++) {
        register.add('es-kopi-susu');
      }
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('cart-count'))).data,
        '99',
      );
    },
  );

  testWidgets('reduced motion and 200% text keep 48dp labeled targets', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _openRegister(
      tester,
      size: const Size(1280, 800),
      textScale: 2.0,
      disableAnimations: true,
    );
    await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('category-coffee')));
    await tester.pumpAndSettle();

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    // Rotate to portrait tablet and back: cart and controls stay intact.
    tester.view.physicalSize = const Size(800, 1280);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '1');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '1');
    semantics.dispose();
  });

  testWidgets('add button semantics node announces product name and price', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _openRegister(tester);

    final node = tester.getSemantics(find.byKey(const Key('add-es-kopi-susu')));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(node.label, contains('Es Kopi Susu'));
    expect(node.label, contains('Rp18.000'));
    semantics.dispose();
  });

  for (final (label, start, rotated) in [
    (
      'tablet portrait to landscape',
      const Size(800, 1280),
      const Size(1280, 800),
    ),
    ('phone portrait to landscape', const Size(390, 844), const Size(844, 390)),
  ]) {
    testWidgets('rotation keeps search focus and text ($label)', (
      tester,
    ) async {
      await _openRegister(tester, size: start);
      final searchInput = find.descendant(
        of: find.byKey(const Key('menu-search')),
        matching: find.byType(TextField),
      );
      await tester.tap(searchInput);
      await tester.pumpAndSettle();
      await tester.enterText(searchInput, 'roti');
      await tester.pumpAndSettle();
      expect(
        tester
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode
            .hasFocus,
        isTrue,
      );

      tester.view.physicalSize = rotated;
      await tester.pumpAndSettle();
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(editable.textEditingValue.text, 'roti');
    });
  }

  testWidgets('keyboard focus survives Tambah <-> stepper swaps', (
    tester,
  ) async {
    await _openRegister(tester);
    final addFinder = find.byKey(const Key('add-es-kopi-susu'));

    // Focus "+ Tambah" and activate with Enter -> stepper "+" keeps focus.
    Focus.of(
      tester.element(
        find.descendant(of: addFinder, matching: find.byType(Icon)).first,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stepper-es-kopi-susu')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '1');

    // Second Enter increments again without re-focusing.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '2');

    // Focus "-" and decrement back to 0 -> "+ Tambah" regains focus.
    final decFinder = find.byKey(const Key('dec-es-kopi-susu'));
    Focus.of(
      tester.element(
        find.descendant(of: decFinder, matching: find.byType(Icon)).first,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '1');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stepper-es-kopi-susu')), findsNothing);
    expect(find.text('Belum ada pesanan'), findsOneWidget);

    // Enter on "+ Tambah" immediately adds 1 again.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('cart-count'))).data, '1');
  });

  testWidgets('search resets scroll and clear button restores full catalog', (
    tester,
  ) async {
    await _openRegister(tester, size: const Size(800, 1280));
    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(scrollable).position.jumpTo(180);
    await tester.pump();
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );

    final searchInput = find.descendant(
      of: find.byKey(const Key('menu-search')),
      matching: find.byType(TextField),
    );
    await tester.enterText(searchInput, 'kopi');
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
    expect(find.byKey(const Key('card-roti-bakar-cokelat')), findsNothing);

    final clearBtn = find.descendant(
      of: find.byKey(const Key('menu-search')),
      matching: find.byType(IconButton),
    );
    expect(clearBtn, findsOneWidget);
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<EditableTextState>(find.byType(EditableText))
          .textEditingValue
          .text,
      isEmpty,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('card-roti-bakar-cokelat')),
      200,
      scrollable: scrollable,
    );
    expect(find.byKey(const Key('card-roti-bakar-cokelat')), findsOneWidget);
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets(
      'empty ticket stays overflow-free at 1024x600 with keyboard (${(scale * 100).round()}%)',
      (tester) async {
        await _openRegister(
          tester,
          size: const Size(1024, 600),
          textScale: scale,
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        expect(find.text('Belum ada pesanan'), findsOneWidget);
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
      },
    );
  }

  testWidgets(
    'narrow phone hides order bar and stays overflow-free with keyboard open',
    (tester) async {
      await _openRegister(tester, size: const Size(320, 568), textScale: 2.0);
      await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('open-cart')), findsOneWidget);

      tester.view.viewInsets = const FakeViewPadding(bottom: 239);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('open-cart')), findsNothing);
      expect(tester.takeException(), isNull);

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('open-cart')), findsOneWidget);
    },
  );

  testWidgets('dark rail draws visible white focus outline on keyboard focus', (
    tester,
  ) async {
    await _openRegister(tester);
    final historyNav = find.byKey(const Key('nav-history'));
    final inkWell = tester.widget<InkWell>(
      find.descendant(of: historyNav, matching: find.byType(InkWell)),
    );
    expect(inkWell.focusColor, isNotNull);

    Focus.of(
      tester.element(
        find.descendant(of: historyNav, matching: find.byType(Icon)).first,
      ),
    ).requestFocus();
    await tester.pumpAndSettle();

    final focusedOutline = find.descendant(
      of: historyNav,
      matching: find.byWidgetPredicate((w) {
        if (w is! DecoratedBox) return false;
        final d = w.decoration;
        if (d is! BoxDecoration) return false;
        final b = d.border;
        return b is Border && b.top.color == Palette.railIconActive;
      }),
    );
    expect(focusedOutline, findsOneWidget);
  });

  testWidgets('split tablet exposes a single live region per item quantity', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _openRegister(tester);
    await tester.tap(find.byKey(const Key('add-es-kopi-susu')));
    await tester.pumpAndSettle();

    final root = tester.binding.renderViews.first.debugSemantics!;
    final liveNodes = <SemanticsNode>[];
    void visit(SemanticsNode node) {
      if (node.flagsCollection.isLiveRegion &&
          node.label.contains('Es Kopi Susu')) {
        liveNodes.add(node);
      }
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(root);
    expect(liveNodes, hasLength(1));
    semantics.dispose();
  });

  testWidgets(
    '1280x800 tablet shows 2 complete rows above gesture inset and light status bar inset',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 32, bottom: 24);
      addTearDown(tester.view.reset);

      final services = fakeServices(syncLatency: Duration.zero);
      addTearDown((services.store as DriftSaleStore).db.close);
      await tester.pumpWidget(CoffeeshopApp(services: services));
      await tester.pumpAndSettle();

      // Launch screen dark brand panel starts below the top status bar inset.
      final launchRail = find.byWidgetPredicate(
        (w) => w is Material && w.color == Palette.rail,
      );
      expect(launchRail, findsOneWidget);
      expect(tester.getTopLeft(launchRail).dy, greaterThanOrEqualTo(32));

      await tester.tap(find.byKey(const Key('start-guest')));
      await tester.pumpAndSettle();

      // Register dark rail starts below the top status bar inset.
      final registerRail = find.byWidgetPredicate(
        (w) => w is Material && w.color == Palette.rail,
      );
      expect(registerRail, findsOneWidget);
      expect(tester.getTopLeft(registerRail).dy, greaterThanOrEqualTo(32));

      // All 6 first-two-row cards in Galeri visual order and their action
      // buttons sit above the 24 dp gesture inset.
      const firstSix = [
        'es-kopi-susu',
        'roti-bakar-cokelat',
        'matcha-latte',
        'cappuccino',
        'es-teh-lemon',
        'pisang-goreng',
      ];
      final rects = <Rect>[];
      for (final id in firstSix) {
        final addRect = tester.getRect(find.byKey(Key('add-$id')));
        expect(
          addRect.bottom,
          lessThanOrEqualTo(800 - 24),
          reason: 'Action button for $id should stay above the gesture inset',
        );
        expect(addRect.height, greaterThanOrEqualTo(48));
        rects.add(tester.getRect(find.byKey(Key('card-$id'))));
      }
      // Row 1: 0, 1, 2 left-to-right; Row 2: 3, 4, 5 left-to-right below row 1.
      expect(rects[0].top, closeTo(rects[1].top, 0.5));
      expect(rects[1].top, closeTo(rects[2].top, 0.5));
      expect(rects[0].left, lessThan(rects[1].left));
      expect(rects[1].left, lessThan(rects[2].left));
      expect(rects[3].top, greaterThan(rects[0].bottom));
      expect(rects[3].top, closeTo(rects[4].top, 0.5));
      expect(rects[4].top, closeTo(rects[5].top, 0.5));
      expect(rects[3].left, lessThan(rects[4].left));
      expect(rects[4].left, lessThan(rects[5].left));
    },
  );

  testWidgets(
    'Galeri grows photos and card whitespace on taller tablets while preserving fixture order',
    (tester) async {
      await _openRegister(tester, size: const Size(1280, 800));
      tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 32, bottom: 24);
      await tester.pumpAndSettle();

      // Fixture catalog order stays untouched even though Galeri displays featured items first.
      final register = RegisterScope.of(
        tester.element(find.byKey(const Key('card-es-kopi-susu'))),
      );
      expect(register.catalog.take(3).map((i) => i.id).toList(), [
        'es-kopi-susu',
        'kopi-tubruk',
        'americano',
      ]);

      final coffeeCard = find.byKey(const Key('card-es-kopi-susu'));
      final coffeeImg = find.descendant(
        of: coffeeCard,
        matching: find.byType(Image),
      );
      final compactCardH = tester.getSize(coffeeCard).height;
      final compactImgH = tester.getSize(coffeeImg).height;

      // Taller tablet (1280x1024) grows photo height and vertical card whitespace.
      tester.view.physicalSize = const Size(1280, 1024);
      await tester.pumpAndSettle();
      final tallCardH = tester.getSize(coffeeCard).height;
      final tallImgH = tester.getSize(coffeeImg).height;
      expect(tallImgH, greaterThan(compactImgH + 20));
      expect(tallCardH, greaterThan(compactCardH + 20));
    },
  );

  testWidgets(
    'Galeri floating ticket uses larger white-framed thumbnail, pinned header and fixed Bayar',
    (tester) async {
      await _openRegister(tester, size: const Size(1280, 800));
      for (final id in [
        'es-kopi-susu',
        'roti-bakar-cokelat',
        'matcha-latte',
        'cappuccino',
        'es-teh-lemon',
        'pisang-goreng',
      ]) {
        await tester.tap(find.byKey(Key('add-$id')));
        await tester.pumpAndSettle();
      }

      // Wide split ticket: 68 dp white surface thumbnail with outline hairline.
      final thumbFinder = find.byKey(const Key('ticket-thumb-es-kopi-susu'));
      expect(tester.getSize(thumbFinder), const Size(68, 68));
      final photo = find.descendant(
        of: thumbFinder,
        matching: find.byType(Image),
      );
      // Keep the opaque photo clear of the rounded border.
      expect(tester.getRect(photo), tester.getRect(thumbFinder).deflate(5));
      final thumbDecoration =
          tester.widget<Container>(thumbFinder).decoration! as BoxDecoration;
      expect(thumbDecoration.color, Palette.surface);
      expect((thumbDecoration.border! as Border).top.color, Palette.outline);

      // Pinned Detail pesanan header and fixed Bayar stay put while scrolling lines.
      final headerBefore = tester.getRect(find.text('Detail pesanan'));
      final payBefore = tester.getRect(find.byKey(const Key('pay-cash')));
      final ticketList = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      tester.state<ScrollableState>(ticketList).position.jumpTo(120);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Detail pesanan')), headerBefore);
      expect(tester.getRect(find.byKey(const Key('pay-cash'))), payBefore);

      // Portrait tablet (800x1280) steps down to 56 dp thumbnail cleanly.
      tester.view.physicalSize = const Size(800, 1280);
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(ticketList).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.getSize(thumbFinder), const Size(56, 56));
    },
  );
}
