import 'package:control_client/features/admin/application/admin_controller.dart';
import 'package:control_client/features/admin/data/base_import_service.dart';
import 'package:control_client/features/admin/presentation/base_import_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('groups 63001 consecutive Excel errors without losing endpoints', () {
    final rows = List.generate(
      63001,
      (i) => BaseImportRow(i + 4, 'error', 'P vacía.'),
    );
    expect(AdminController.importDetails(rows), ['Filas 4 a 63004: P vacía.']);
  });

  test('keeps gaps, distinct reasons and statuses separate', () {
    const rows = [
      BaseImportRow(3, 'error', 'P vacía.'),
      BaseImportRow(5, 'error', 'P vacía.'),
      BaseImportRow(6, 'error', 'Otro.'),
      BaseImportRow(7, 'omitted', 'Otro.'),
      BaseImportRow(8, 'omitted', 'Otro.'),
      BaseImportRow(9, 'updated', null),
    ];
    const errors = ['Fila 3: P vacía.', 'Fila 5: P vacía.', 'Fila 6: Otro.'];
    expect(AdminController.importDetails(rows, successMode: 'agregar'), errors);
    expect(
      AdminController.importDetails(rows, successMode: 'completar_recintos'),
      [...errors, 'Filas 7 a 8: Otro.'],
    );
  });

  testWidgets('alternating errors scroll lazily and close at large text', (
    tester,
  ) async {
    final details = AdminController.importDetails(
      List.generate(
        63001,
        (i) => BaseImportRow(i + 3, 'error', i.isEven ? 'P vacía.' : 'Otro.'),
      ),
    );
    expect(details, hasLength(63001));
    expect(details.last, 'Fila 63003: P vacía.');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.6),
                ),
                child: BaseImportDialog(
                  failed: true,
                  summary: 'Validación rechazada.',
                  details: details,
                ),
              ),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Validación rechazada.'), findsOneWidget);
    expect(find.text(details.first), findsOneWidget);
    expect(find.byType(Text).evaluate().length, lessThan(100));
    await tester.fling(find.byType(ListView), const Offset(0, -300), 5000);
    await tester.pumpAndSettle();
    expect(find.text(details.first), findsNothing);
    expect(find.textContaining('Fila '), findsWidgets);
    expect(find.byType(Text).evaluate().length, lessThan(100));
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(BaseImportDialog), findsNothing);
  });
}
