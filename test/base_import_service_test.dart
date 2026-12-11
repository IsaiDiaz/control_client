import 'dart:typed_data';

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
    expect(result.omitted, 1);
    expect(result.rows.map((row) => row.status), ['created', 'omitted']);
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
