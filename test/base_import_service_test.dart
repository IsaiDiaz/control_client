import 'dart:typed_data';

import 'package:control_client/core/app_error.dart';
import 'package:control_client/features/admin/data/base_import_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  test('uploads BASE to selected project and parses summary', () async {
    final client = PocketBase('https://example.test');
    client.authStore.save('token', RecordModel({'id': 'admin'}));
    final service = BaseImportService(
      client,
      canWrite: () => true,
      newClient: () => MockClient((request) async {
        expect(request.url.path, '/api/control/proyectos/project-1/base');
        expect(request.headers['Authorization'], 'Bearer token');
        expect(request.body, contains('name="modo"'));
        expect(request.body, contains('agregar'));
        expect(request.body, contains('base.xlsx'));
        return httpResponse(
          '{"created":2,"omitted":1,"rows":['
          '{"row":1,"status":"created"},'
          '{"row":2,"status":"omitted"}]}',
        );
      }),
    );

    final result = await service.upload(
      projectId: 'project-1',
      mode: 'agregar',
      bytes: Uint8List.fromList([1, 2, 3]),
      filename: 'base.xlsx',
    );

    expect(result.created, 2);
    expect(result.updated, 0);
    expect(result.omitted, 1);
    expect(result.rows.map((row) => row.status), ['created', 'omitted']);
  });

  test('completar_recintos sends authenticated XLSX and parses updates', () async {
    final client = PocketBase('https://example.test');
    client.authStore.save('token', RecordModel({'id': 'admin'}));
    final service = BaseImportService(
      client,
      newClient: () => MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/control/proyectos/p2/base');
        expect(request.headers['Authorization'], 'Bearer token');
        expect(request.body, contains('name="modo"\r\n\r\ncompletar_recintos'));
        expect(request.body, contains('name="archivo"; filename="base.xlsx"'));
        return httpResponse(
          '{"created":0,"updated":1,"omitted":1,"rows":['
          '{"row":2,"status":"updated"},'
          '{"row":3,"status":"omitted","reason":"Ya tiene recinto."}]}',
        );
      }),
    );
    final result = await service.upload(
      projectId: 'p2',
      mode: 'completar_recintos',
      bytes: Uint8List.fromList([1]),
      filename: 'base.xlsx',
    );
    expect(result.created, 0);
    expect(result.updated, 1);
    expect(result.omitted, 1);
    expect(result.rows.first.status, 'updated');
    expect(result.rows.last.reason, 'Ya tiene recinto.');
  });

  test('revoked access prevents completing recintos', () async {
    var sent = false;
    final service = BaseImportService(
      PocketBase('https://example.test'),
      canWrite: () => false,
      newClient: () => MockClient((_) async {
        sent = true;
        return httpResponse('{}');
      }),
    );
    await expectLater(
      service.upload(
        projectId: 'p2',
        mode: 'completar_recintos',
        bytes: Uint8List(1),
        filename: 'base.xlsx',
      ),
      throwsA(isA<ForbiddenError>()),
    );
    expect(sent, isFalse);
  });

  test('blank HTTP errors show status without leaking response data', () async {
    final service = BaseImportService(
      PocketBase('https://example.test'),
      newClient: () => MockClient(
        (_) async => httpResponse(
          '{"message":"  ","error":"private details"}',
          status: 413,
        ),
      ),
    );
    await expectLater(
      service.upload(
        projectId: 'p2',
        mode: 'completar_recintos',
        bytes: Uint8List(1),
        filename: 'base.xlsx',
      ),
      throwsA(
        isA<BaseImportException>().having(
          (error) => error.message,
          'message',
          'No se pudo importar la BASE (HTTP 413).',
        ),
      ),
    );
  });

  test('returns row errors from rejected imports', () async {
    final client = PocketBase('https://example.test');
    client.authStore.save('token', RecordModel({'id': 'admin'}));
    final service = BaseImportService(
      client,
      newClient: () => MockClient(
        (_) async => httpResponse(
          '{"message":"La BASE contiene errores de validación.","rows":['
          '{"row":4,"status":"error","reason":"Número de butaca duplicado en el archivo."}]}',
          status: 400,
        ),
      ),
    );

    await expectLater(
      service.upload(
        projectId: 'project-1',
        mode: 'cargar',
        bytes: Uint8List.fromList([1]),
        filename: 'base.xlsx',
      ),
      throwsA(
        isA<BaseImportException>()
            .having(
              (error) => error.message,
              'message',
              'La BASE contiene errores de validación.',
            )
            .having((error) => error.rows.single.row, 'row', 4)
            .having(
              (error) => error.rows.single.reason,
              'reason',
              'Número de butaca duplicado en el archivo.',
            ),
      ),
    );
  });
}

http.Response httpResponse(String body, {int status = 200}) =>
    http.Response(body, status, headers: {'content-type': 'application/json'});
