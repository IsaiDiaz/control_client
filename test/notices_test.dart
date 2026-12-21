import 'package:control_client/core/notices.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Cambios guardados.'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Cambios guardados.'), findsNothing);
    },
  );

  // The package cuts a title at two lines; the description holds up to six
  // (`maxDescriptionLines`). This text needs about five lines in the test font
  // (one 14 px square per glyph), more than a title would show.
  testWidgets('a long notice is shown whole, without an ellipsis', (
    tester,
  ) async {
    final text = 'Aviso largo ${'xxxx ' * 10}fin.';
    await tester.pumpWidget(
      ProviderScope(
        child: ToastificationWrapper(
          child: MaterialApp(
            builder: (context, child) => NoticeHost(child: child!),
            home: Consumer(
              builder: (context, ref, child) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      ref.read(noticeProvider.notifier).success(text),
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
    final shown = find.text(text);
    expect(shown, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: shown, matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.size.height, greaterThan(2 * 17));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
