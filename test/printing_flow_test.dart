import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/features/printing/presentation/printing_page.dart';
import 'package:control_client/features/printing/presentation/printing_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'printing_test.dart' show Fixture;

void main() {
  testWidgets('un paso por fila y alternativas autorizadas sin duplicados', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final f = Fixture();
    const steps = [
      'Asignar personal',
      'Asignar laptop',
      'Marcar Generado',
      'Seleccionar impresora',
      'Finalizar trabajo',
      'Cerrar bloque',
    ];
    f.questions = [
      for (var i = 0; i <= steps.length; i++)
        {
          ...f.block('PREGUNTAS', closed: i == steps.length),
          'id': 'q$i',
          'primera': 100 * i + 1,
          'ultima': 100 * i + 100,
          if (i > 0) 'personal': 'me',
          if (i < 2) 'laptop': '',
          if (i < 3) ...{'generado': '', 'generado_por': ''},
          if (i >= 3) 'inicio': '2026-12-01T00:00:00Z',
          if (i >= 4) 'impresora': 2,
          if (i >= 5) ...{'fin': '2026-12-01T00:01:00Z', 'fin_por': 'me'},
        },
    ];
    await tester.binding.setSurfaceSize(const Size(1366, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: appTheme,
          home: Scaffold(body: PrintingPage(service: f.service, active: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preguntas'));
    await tester.pumpAndSettle();
    for (var i = 0; i <= steps.length; i++) {
      final row = find.byKey(ValueKey('q$i'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      expect(tester.widget(row), isA<PrintingRow>());
      final buttons = find.descendant(
        of: row,
        matching: find.byType(FilledButton),
      );
      final menu = find.descendant(
        of: row,
        matching: find.text('Más acciones'),
      );
      if (i == steps.length) {
        expect(buttons, findsNothing);
        expect(menu, findsNothing);
        continue;
      }
      expect(buttons, findsOneWidget);
      expect(
        find.descendant(of: buttons, matching: find.text(steps[i])),
        findsOneWidget,
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final labels = find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.byType(Text),
      );
      expect(tester.widgetList<Text>(labels).map((text) => text.data), [
        if (i == 0) 'Asignar laptop',
        if (i >= 2) ...['Cambiar laptop', 'Retirar laptop'],
        if (i >= 4) 'Cambiar impresora',
        if (i == 3) 'Finalizar trabajo',
        if (i < 5) 'Cerrar bloque',
      ]);
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();
    }
    expect(f.posts, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
