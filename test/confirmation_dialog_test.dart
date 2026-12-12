import 'package:control_client/shared/widgets/confirmation_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('accept returns true and cancel returns false in error color', (
    tester,
  ) async {
    const error = Color(0xffc43b42);
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: ColorScheme.light(error: error)),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showConfirmationDialog(
                  context: context,
                  title: 'Confirmar',
                  content: '¿Continuar?',
                  confirmLabel: 'Aceptar',
                  cancelLabel: 'Cancelar',
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    final cancel = tester.widget<TextButton>(find.widgetWithText(
      TextButton,
      'Cancelar',
    ));
    expect((cancel.child as Text).style!.color, error);
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('disabled confirmation cannot accept', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showConfirmationDialog(
                  context: context,
                  title: 'Confirmar',
                  content: '¿Continuar?',
                  confirmLabel: 'Aceptar',
                  cancelLabel: 'Cancelar',
                  confirmEnabled: false,
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Aceptar'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Confirmar'), findsOneWidget);
    await tester.pump();
    expect(result, isNull);
    expect(find.text('Confirmar'), findsOneWidget);
  });
}
