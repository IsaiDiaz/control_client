import 'dart:convert';
import 'dart:typed_data';

import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/data/users_excel_exception.dart';
import 'package:control_client/features/admin/data/users_import_service.dart';
import 'package:control_client/features/admin/presentation/import_result_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  final adminRequests = <http.Request>[];
  final uploadRequests = <http.Request>[];
  late UsersImportService service;
  http.Response Function(http.Request request) onUpload = _success;

  setUp(() {
    adminRequests.clear();
    uploadRequests.clear();
    onUpload = _success;
    final client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        adminRequests.add(request);
        final path = request.url.path;
        if (path.endsWith('/usuario/records/self')) {
          return http.Response(jsonEncode({'id': 'self', 'rol': 'admin'}), 200);
        }
        if (path.endsWith('/rol/records/admin')) {
          return http.Response(
            jsonEncode({'id': 'admin', 'nombre_rol': 'ADMINISTRADOR'}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    client.authStore.save(_validToken, RecordModel({'id': 'self'}));
    service = UsersImportService(
      UserService(client),
      newClient: () => MockClient((request) async {
        uploadRequests.add(request);
        return onUpload(request);
      }),
    );
  });

  test('uploads multipart and parses created, errors and rows', () async {
    final result = await service.upload(
      bytes: Uint8List.fromList([1, 2, 3]),
      filename: 'lista.xlsx',
      idempotencyKey: 'key-1',
    );

    final request = uploadRequests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/api/control/usuarios/importaciones');
    expect(request.headers['Authorization'], 'Bearer $_validToken');
    expect(request.headers['Idempotency-Key'], 'key-1');
    expect(
      request.headers['content-type'],
      startsWith('multipart/form-data; boundary='),
    );
    final body = latin1.decode(request.bodyBytes);
    expect(body, contains('name="archivo"'));
    expect(body, contains('filename="lista.xlsx"'));

    expect(result.id, 'journal-1');
    expect(result.estado, 'completed');
    expect(result.created, 2);
    expect(result.errors, 1);
    expect(result.rows, hasLength(3));
    expect(result.createdUserIds, {'user-2', 'user-4'});
    expect(result.failedRows.single.row, 3);
    expect(result.failedRows.single.reason, 'CI already exists.');
  });

  for (final code in [400, 403, 409, 429, 500]) {
    test('server $code becomes UsersExcelException with its message', () async {
      onUpload = (_) => http.Response(
        jsonEncode({'status': code, 'message': 'server-$code'}),
        code,
      );
      await expectLater(
        service.upload(
          bytes: Uint8List.fromList([1]),
          filename: 'lista.xlsx',
          idempotencyKey: 'key-1',
        ),
        throwsA(
          isA<UsersExcelException>()
              .having((e) => e.statusCode, 'statusCode', code)
              .having((e) => e.message, 'message', 'server-$code'),
        ),
      );
      expect(uploadRequests, hasLength(1));
    });
  }

  test('a 200 without resultado or rows is invalid', () async {
    onUpload = (_) => http.Response(
      jsonEncode({'id': 'journal-1', 'estado': 'completed'}),
      200,
    );
    await expectLater(
      service.upload(
        bytes: Uint8List.fromList([1]),
        filename: 'lista.xlsx',
        idempotencyKey: 'key-1',
      ),
      throwsA(
        isA<UsersExcelException>()
            .having((e) => e.statusCode, 'statusCode', 0)
            .having(
              (e) => e.message,
              'message',
              'Respuesta inválida del servidor.',
            ),
      ),
    );
  });

  test('a 200 without rows in resultado is invalid', () async {
    onUpload = (_) => http.Response(
      jsonEncode({'id': 'journal-1', 'estado': 'completed', 'resultado': {}}),
      200,
    );
    await expectLater(
      service.upload(
        bytes: Uint8List.fromList([1]),
        filename: 'lista.xlsx',
        idempotencyKey: 'key-1',
      ),
      throwsUsersExcelException(0, 'Respuesta inválida del servidor.'),
    );
  });

  test('unknown row diagnostics never reach the user', () {
    expect(
      importReason('SQL: private'),
      'No se pudo importar esta fila. Revisa los datos.',
    );
    expect(importReason('CI already exists.'), 'El CI ya existe.');
  });

  test('the CI password reason uses the range sent by the server', () {
    expect(
      importReason(
        'CI cannot be used as initial password (6–71 characters required).',
      ),
      'El CI no puede usarse como contraseña inicial (6–71 caracteres).',
    );
    expect(
      importReason(
        'CI cannot be used as initial password (6-71 characters required).',
      ),
      'El CI no puede usarse como contraseña inicial (6–71 caracteres).',
    );
    expect(
      importReason('CI cannot be used as initial password.'),
      'El CI no puede usarse como contraseña inicial. Revisa la longitud permitida.',
    );
  });

  test('idempotency keys are 32 hex characters and distinct', () {
    final first = UsersImportService.newIdempotencyKey();
    final second = UsersImportService.newIdempotencyKey();
    expect(first, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(second, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(first, isNot(second));
  });

  test('the client limit matches the server limit', () {
    expect(maxImportBytes, 100 << 20);
  });
}

final _validToken = () {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600}),
    ),
  );
  return 'header.$payload.signature';
}();

Matcher throwsUsersExcelException(int status, String message) => throwsA(
  isA<UsersExcelException>()
      .having((e) => e.statusCode, 'statusCode', status)
      .having((e) => e.message, 'message', message),
);

http.Response _success(http.Request request) => http.Response(
  jsonEncode({
    'id': 'journal-1',
    'estado': 'completed',
    'resultado': {
      'created': 2,
      'errors': 1,
      'rows': [
        {'row': 2, 'status': 'created', 'userId': 'user-2'},
        {'row': 3, 'status': 'error', 'reason': 'CI already exists.'},
        {'row': 4, 'status': 'created', 'userId': 'user-4'},
      ],
    },
  }),
  200,
);
