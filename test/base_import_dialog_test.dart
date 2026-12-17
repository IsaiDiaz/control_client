import 'package:control_client/features/admin/application/admin_controller.dart';
import 'package:control_client/features/admin/application/base_import_messages.dart';
import 'package:control_client/features/admin/data/base_import_service.dart';
import 'package:control_client/features/admin/presentation/base_import_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'technical messages are hidden without losing row or field guidance',
    () {
      const failure = BaseImportException('HTTP 500: private', [
        BaseImportRow(
          4,
          'error',
          'No se pudo guardar butaca. Campo: carnet_identidad.',
        ),
        BaseImportRow(5, 'error', 'SQL private'),
        BaseImportRow(
          6,
          'error',
          'El servidor exige un recinto (columna P) para guardar la butaca.',
        ),
      ]);
      expect(baseFailureMessage(failure), baseUnconfirmed);
      expect(
        AdminController.importDetails(failure.rows, message: failure.message),
        [
          'Fila 4: No se pudo guardar. Revisa: CI.',
          'Fila 5: Revisa los datos de esta fila.',
          'Fila 6: Completa el recinto en la columna P.',
        ],
      );
    },
  );

  test('groups 63001 consecutive Excel errors without losing endpoints', () {
    final rows = List.generate(
      63001,
      (i) => BaseImportRow(i + 4, 'error', 'Recinto vacío.'),
    );
    expect(AdminController.importDetails(rows), [
      'Filas 4 a 63004: Recinto vacío.',
    ]);
  });

  test('keeps gaps, distinct reasons and statuses separate', () {
    const rows = [
      BaseImportRow(3, 'error', 'Recinto vacío.'),
      BaseImportRow(5, 'error', 'Recinto vacío.'),
      BaseImportRow(6, 'error', 'Fila vacía.'),
      BaseImportRow(7, 'omitted', 'Fila vacía.'),
      BaseImportRow(8, 'omitted', 'Fila vacía.'),
      BaseImportRow(9, 'updated', null),
    ];
    const errors = [
      'Fila 3: Recinto vacío.',
      'Fila 5: Recinto vacío.',
      'Fila 6: Fila vacía.',
    ];
    expect(AdminController.importDetails(rows, successMode: 'agregar'), [
      ...errors,
      'Filas 7 a 8: Fila vacía.',
    ]);
    expect(
      AdminController.importDetails(rows, successMode: 'completar_recintos'),
      [...errors, 'Filas 7 a 8: Fila vacía.'],
    );
  });

  testWidgets('alternating errors scroll lazily and close at large text', (
    tester,
  ) async {
    final details = AdminController.importDetails(
      List.generate(
        63001,
        (i) => BaseImportRow(
          i + 3,
          'error',
          i.isEven ? 'Recinto vacío.' : 'Fila vacía.',
        ),
      ),
    );
    expect(details, hasLength(63001));
    expect(details.last, 'Fila 63003: Recinto vacío.');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.6)),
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
