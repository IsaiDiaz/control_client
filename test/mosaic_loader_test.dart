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

void main() {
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
  testWidgets('four equal squares in one compact row with loading semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host());
    final squares = find.descendant(
      of: find.byType(MosaicLoader),
      matching: find.byType(Container),
    );
    expect(squares, findsNWidgets(4));
    final colors = tester
        .widgetList<Container>(squares)
        .map((c) => (c.decoration! as BoxDecoration).color)
        .toSet();
    expect(colors, {
      const Color(0xFF24569A),
      const Color(0xFFE6BD36),
      const Color(0xFFC43B42),
      const Color(0xFFF5F3ED),
    });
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

  testWidgets('wave phases and colors change then settle between waves', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final before = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(MosaicLoader),
            matching: find.byType(Container),
          ),
        )
        .map((c) => (c.decoration! as BoxDecoration).color)
        .toList();
    await tester.pump(const Duration(milliseconds: 250));
    final offsets = transforms(tester)
        .map((t) => t.transform.storage[13])
        .toList();
    expect(offsets.toSet().length, greaterThan(1));
    expect(offsets.any((y) => y < 0), true);
    final after = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(MosaicLoader),
            matching: find.byType(Container),
          ),
        )
        .map((c) => (c.decoration! as BoxDecoration).color)
        .toList();
    expect(after, isNot(before));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 250));
    expect(transforms(tester).any((t) => t.transform.storage[13] < 0), true);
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
