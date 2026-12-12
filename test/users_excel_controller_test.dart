import 'dart:async';
import 'dart:typed_data';

import 'package:control_client/features/admin/application/users_excel_controller.dart';
import 'package:control_client/features/admin/data/users_excel_exception.dart';
import 'package:control_client/features/admin/data/users_import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'uncertain imports give recovery guidance without technical details',
    () {
      for (final code in [0, 409, 500]) {
        final message = importErrorMessage(
          UsersExcelException(code, 'HTTP private'),
        );
        expect(message, isNot(matches(RegExp('HTTP|private|clave|API'))));
        expect(
          message,
          contains(code == 409 ? 'podría seguir' : 'No se pudo confirmar'),
        );
      }
      expect(
        importErrorMessage(const UsersExcelException(409, 'another file')),
        'Este intento corresponde a otro archivo. Comprueba qué usuarios se crearon y consulta al administrador.',
      );
    },
  );

  test(
    'retry keeps the same import attempt and closes progress each time',
    () async {
      final controller = UsersExcelController()
        ..setPendingImport((
          bytes: Uint8List.fromList([1]),
          filename: 'users.xlsx',
          key: 'same-key',
        ));
      final keys = <String>[];
      var progressOpenCount = 0;
      var progressCloseCount = 0;
      var asks = 0;

      await controller.uploadImport(
        isActive: () => true,
        upload: (attempt) async {
          keys.add(attempt.key);
          if (keys.length == 1) throw const UsersExcelException(500, 'failed');
          return ImportResult(
            id: 'journal',
            estado: 'completed',
            created: 0,
            errors: 0,
            rows: const [],
          );
        },
        askRetry: (_, retryable) async {
          expect(retryable, isTrue);
          asks++;
          return true;
        },
        openProgress: () => progressOpenCount++,
        closeProgress: () => progressCloseCount++,
        onSuccess: (_) async {},
        onChanged: () {},
      );

      expect(keys, ['same-key', 'same-key']);
      expect(asks, 1);
      expect(progressOpenCount, 2);
      expect(progressCloseCount, 2);
      expect(controller.pendingImport, isNull);
      expect(controller.importUncertain, isFalse);
      expect(controller.busy, isFalse);
      expect(controller.progressOpen, isFalse);
    },
  );

  test(
    'a conflict for another file is not retryable and retains the attempt',
    () async {
      final controller = UsersExcelController()
        ..setPendingImport((
          bytes: Uint8List.fromList([1]),
          filename: 'users.xlsx',
          key: 'same-key',
        ));
      var retryable = true;

      await controller.uploadImport(
        isActive: () => true,
        upload: (_) async =>
            throw const UsersExcelException(409, 'another file'),
        askRetry: (_, canRetry) async {
          retryable = canRetry;
          return false;
        },
        openProgress: () {},
        closeProgress: () {},
        onSuccess: (_) async {},
        onChanged: () {},
      );

      expect(retryable, isFalse);
      expect(controller.pendingImport?.key, 'same-key');
      expect(controller.importUncertain, isTrue);
      expect(controller.busy, isFalse);
    },
  );

  test('export and import share an exclusive busy lock', () async {
    final controller = UsersExcelController();
    final pending = Completer<void>();
    var changed = 0;
    final exporting = controller.export(
      isActive: () => true,
      perform: () async {
        await pending.future;
        return true;
      },
      onChanged: () => changed++,
    );

    expect(controller.exporting, isTrue);
    controller.setPendingImport((
      bytes: Uint8List.fromList([1]),
      filename: 'users.xlsx',
      key: 'key',
    ));
    await controller.uploadImport(
      isActive: () => true,
      upload: (_) async => throw StateError('must not run'),
      askRetry: (_, _) async => false,
      openProgress: () {},
      closeProgress: () {},
      onSuccess: (_) async {},
      onChanged: () => changed++,
    );
    expect(controller.importing, isFalse);

    pending.complete();
    expect(await exporting, isTrue);
    expect(controller.busy, isFalse);
    expect(changed, 2);
  });
}
