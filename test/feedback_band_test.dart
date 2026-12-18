import 'package:control_client/core/theme/app_theme.dart';
import 'package:control_client/shared/widgets/feedback_band.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpBand(
  WidgetTester tester,
  AppFeedback? feedback, {
  VoidCallback? onDismiss,
}) => tester.pumpWidget(
  MaterialApp(
    theme: appTheme,
    home: Scaffold(body: FeedbackBand(feedback, onDismiss: onDismiss)),
  ),
);

void main() {
  testWidgets('null renders nothing', (tester) async {
    await pumpBand(tester, null);
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('each kind shows its text and icon label', (tester) async {
    for (final (feedback, label) in [
      (const AppFeedback.success('Hecho del todo.'), 'Hecho'),
      (const AppFeedback.error('No se guardó.'), 'No aplicado'),
      (const AppFeedback.uncertain('Comprueba.'), 'Resultado por verificar'),
    ]) {
      await pumpBand(tester, feedback);
      await tester.pumpAndSettle();
      expect(find.text(feedback.text), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label),
        findsOneWidget,
      );
    }
  });

  testWidgets('X only for a dismissible non-uncertain band', (tester) async {
    var closed = 0;
    await pumpBand(
      tester,
      const AppFeedback.error('No se guardó.'),
      onDismiss: () => closed++,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cerrar aviso'));
    expect(closed, 1);

    await pumpBand(
      tester,
      const AppFeedback.uncertain('Comprueba.'),
      onDismiss: () => closed++,
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cerrar aviso'), findsNothing);

    await pumpBand(tester, const AppFeedback.error('No se guardó.'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cerrar aviso'), findsNothing);
  });
}
