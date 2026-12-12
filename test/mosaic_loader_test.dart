import 'package:control_client/shared/widgets/mosaic_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host({bool reduced = false, bool accessible = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduced,
      accessibleNavigation: accessible,
    ),
    child: const Scaffold(
      body: Center(child: SizedBox(width: 66, child: MosaicLoader())),
    ),
  ),
);
List<Transform> transforms(WidgetTester tester) => tester
    .widgetList<Transform>(
      find.descendant(
        of: find.byType(MosaicLoader),
        matching: find.byType(Transform),
      ),
    )
    .toList();

final squares = find.descendant(
  of: find.byType(MosaicLoader),
  matching: find.byType(Container),
);

List<Color> fills(WidgetTester tester) => tester
    .widgetList<Container>(squares)
    .map((c) => (c.decoration! as BoxDecoration).color!)
    .toList();

const blue = Color(0xFF24569A);
const yellow = Color(0xFFAD8200);
const red = Color(0xFFC43B42);

void main() {
  for (final background in [
    Colors.white,
    const Color(0xFFF5F3ED),
    const Color(0xFF202A32),
    const Color(0xFF24569A),
  ]) {
    testWidgets('borderless squares contrast throughout wave on $background', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(scaffoldBackgroundColor: background),
          home: const Scaffold(body: Center(child: MosaicLoader())),
        ),
      );
      final base = background.computeLuminance() + .05;
      expect(squares, findsNWidgets(3));
      for (var frame = 0; frame <= 75; frame++) {
        for (final square in tester.widgetList<Container>(squares)) {
          final decoration = square.decoration! as BoxDecoration;
          expect(decoration.border, isNull);
          final fill = decoration.color!.computeLuminance() + .05;
          final contrast = fill > base ? fill / base : base / fill;
          expect(contrast, greaterThanOrEqualTo(3));
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('overlay blocks taps and focus only while active', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var taps = 0;
    Widget page(bool active) => MaterialApp(
      theme: ThemeData(
        colorScheme: const ColorScheme.light(surface: Color(0xFF202A32)),
      ),
      home: MosaicOverlay(
        active: active,
        message: 'Importando',
        child: Scaffold(
          body: TextButton(
            focusNode: focus,
            onPressed: () => taps++,
            child: const Text('Acción'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(page(false));
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.pumpWidget(page(true));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
    expect(focus.canRequestFocus, isFalse);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byType(MosaicLoader), findsOneWidget);
    const lightBlue = Color(0xFF83CAFF);
    const gold = Color(0xFFE6BD36);
    const lightRed = Color(0xFFFF9696);
    expect(fills(tester), [lightBlue, gold, lightRed]);
    await tester.pump(const Duration(milliseconds: 400));
    expect(fills(tester), [lightRed, lightBlue, gold]);
    expect(find.text('Importando'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.text('Acción')));
    expect(taps, 0);
    await tester.pumpWidget(page(false));
    expect(focus.canRequestFocus, isTrue);
    expect(find.byType(MosaicLoader), findsNothing);
    await tester.tap(find.text('Acción'));
    expect(taps, 1);
    await tester.pumpWidget(page(true));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scales down without overflow in a narrow control', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 32, child: MosaicLoader())),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getSize(find.byType(MosaicLoader)).width, 32);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('three equal squares in one compact row with loading semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host());
    expect(squares, findsNWidgets(3));
    expect(fills(tester), [blue, yellow, red]);
    expect(mosaicColors, isNot(contains(const Color(0xFF24569A))));
    for (final square in squares.evaluate()) {
      expect(tester.getSize(find.byWidget(square.widget)), const Size(12, 12));
    }
    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(tester.getSize(find.byType(MosaicLoader)), const Size(66, 28));
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wave rotates right every 400 ms without pausing at 1200 ms', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    const sequence = [
      [blue, yellow, red],
      [red, blue, yellow],
      [yellow, red, blue],
    ];
    for (var step = 0; step < 4; step++) {
      final current = sequence[step % 3];
      final next = sequence[(step + 1) % 3];
      expect(fills(tester), current);
      await tester.pump(const Duration(milliseconds: 200));
      final offsets = transforms(tester).map((t) => t.transform.storage[13]);
      expect(offsets.where((y) => y < 0), hasLength(1));
      expect(offsets.elementAt(step % 3), closeTo(-6, .1));
      expect(fills(tester), isNot(current));
      expect(fills(tester), isNot(next));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fills(tester), next);
    }
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  for (final accessible in [false, true]) {
    testWidgets(
      'reduced motion/accessibility is static accessible=$accessible',
      (tester) async {
        await tester.pumpWidget(
          host(reduced: !accessible, accessible: accessible),
        );
        await tester.pump(const Duration(seconds: 2));
        expect(fills(tester), [blue, yellow, red]);
        expect(
          transforms(tester).every((t) => t.transform.storage[13] == 0),
          true,
        );
        expect(tester.binding.hasScheduledFrame, false);
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'changing motion preferences cancels pending wave and dispose is clean',
    (tester) async {
      await tester.pumpWidget(host());
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpWidget(host(reduced: true));
      await tester.pump(const Duration(seconds: 2));
      expect(
        transforms(tester).every((t) => t.transform.storage[13] == 0),
        true,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    },
  );
}
