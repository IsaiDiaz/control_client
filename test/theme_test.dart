import 'package:control_client/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'headlines and titles are bold without changing sizes or body/labels',
    () {
      final baseline = ThemeData(
        useMaterial3: true,
        fontFamily: 'Roboto',
      ).textTheme;
      final theme = appTheme.textTheme;
      final titles = [
        (theme.headlineLarge, baseline.headlineLarge),
        (theme.headlineMedium, baseline.headlineMedium),
        (theme.headlineSmall, baseline.headlineSmall),
        (theme.titleLarge, baseline.titleLarge),
        (theme.titleMedium, baseline.titleMedium),
        (theme.titleSmall, baseline.titleSmall),
      ];
      for (final (actual, original) in titles) {
        expect(actual!.fontWeight, FontWeight.bold);
        expect(actual.fontSize, original!.fontSize);
      }
      expect(theme.bodyLarge!.fontWeight, baseline.bodyLarge!.fontWeight);
      expect(theme.bodyMedium!.fontWeight, baseline.bodyMedium!.fontWeight);
      expect(theme.labelLarge!.fontWeight, baseline.labelLarge!.fontWeight);
    },
  );

  testWidgets('page app bar and dialog use shared bold title styles', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: Scaffold(
          appBar: AppBar(title: const Text('Título de página')),
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(
                  title: Text('Título de diálogo'),
                  content: Text('Cuerpo'),
                ),
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    expect(
      DefaultTextStyle.of(tester.element(find.text('Título de página')))
          .style
          .fontWeight,
      FontWeight.bold,
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(
      DefaultTextStyle.of(tester.element(find.text('Título de diálogo')))
          .style
          .fontWeight,
      FontWeight.bold,
    );
    expect(
      DefaultTextStyle.of(tester.element(find.text('Cuerpo'))).style.fontWeight,
      isNot(FontWeight.bold),
    );
  });
}
