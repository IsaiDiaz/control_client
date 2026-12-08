import 'package:control_client/core/notices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toastification/toastification.dart';

void main() {
  testWidgets(
    'success toast appears and closes without keeping sensitive state',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: ToastificationWrapper(
            child: MaterialApp(
              builder: (context, child) => NoticeHost(child: child!),
              home: Consumer(
                builder: (context, ref, child) => Scaffold(
                  body: TextButton(
                    onPressed: () => ref
                        .read(noticeProvider.notifier)
                        .success('Cambios guardados.'),
                    child: const Text('Guardar'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Cambios guardados.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Cambios guardados.'), findsNothing);
    },
  );
}
