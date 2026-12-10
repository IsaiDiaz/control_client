import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:control_client/features/admin/data/user_service.dart';
import 'package:control_client/features/admin/data/users_excel_exception.dart';
import 'package:control_client/features/admin/data/users_export_service.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  final requests = <http.Request>[];
  final fileBytes = Uint8List.fromList([1, 2, 3, 4]);
  late PocketBase client;
  late UsersExportService exporter;
  http.Request? exportRequest;
  http.Response Function(http.Request)? onExport;
  http.Response Function(http.Request)? onDownload;

  setUp(() {
    requests.clear();
    exportRequest = null;
    onExport = null;
    onDownload = null;
    client = PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient((request) async {
        requests.add(request);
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
        if (path.endsWith('/api/control/usuarios/exportaciones')) {
          exportRequest = request;
          return (onExport ?? _exportOk)(request);
        }
        if (path.endsWith('/api/files/token')) {
          return http.Response(jsonEncode({'token': 'file-token'}), 200);
        }
        if (path.contains('/api/files/archivos/')) {
          return (onDownload ?? _downloadOk)(request);
        }
        return http.Response('{}', 404);
      }),
    );
    client.authStore.save(_validToken, RecordModel({'id': 'self'}));
    exporter = UsersExportService(UserService(client));
  });

  test('all scope downloads and saves the protected file', () async {
    final dir = await Directory.systemTemp.createTemp('export-test-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/Lista_Usuarios.xlsx';
    expect(
      await exporter.export(chooseLocation: () async => FileSaveLocation(path)),
      isTrue,
    );
    expect(await File(path).readAsBytes(), fileBytes);
    expect(jsonDecode(exportRequest!.body), {'scope': 'all'});
    expect(exportRequest!.headers['Authorization'], 'Bearer $_validToken');
    final token = requests.singleWhere(
      (r) => r.url.path.endsWith('/api/files/token'),
    );
    expect(token.headers['Authorization'], 'Bearer $_validToken');
    final download = requests.singleWhere(
      (r) => r.url.path.contains('/api/files/archivos/'),
    );
    expect(download.method, 'GET');
    expect(download.url.path, '/api/files/archivos/rec/Lista_Usuarios.xlsx');
    expect(download.url.queryParameters['token'], 'file-token');
  });

  test('project scope sends the exact body', () async {
    final dir = await Directory.systemTemp.createTemp('export-test-');
    addTearDown(() => dir.delete(recursive: true));
    await exporter.export(
      projectId: 'project-1',
      chooseLocation: () async =>
          FileSaveLocation('${dir.path}/Lista_Usuarios.xlsx'),
    );
    expect(jsonDecode(exportRequest!.body), {
      'scope': 'project',
      'projectId': 'project-1',
    });
  });

  test('cancellation writes no file', () async {
    final dir = await Directory.systemTemp.createTemp('export-test-');
    addTearDown(() => dir.delete(recursive: true));
    expect(await exporter.export(chooseLocation: () async => null), isFalse);
    expect(dir.listSync(), isEmpty);
  });

  test('an existing destination is never overwritten', () async {
    final dir = await Directory.systemTemp.createTemp('export-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/Lista_Usuarios.xlsx');
    await file.writeAsString('existing');
    await expectLater(
      exporter.export(chooseLocation: () async => FileSaveLocation(file.path)),
      throwsA(isA<UsersExportSaveException>()),
    );
    expect(await file.readAsString(), 'existing');
    expect(dir.listSync().length, 1);
  });

  test('selector failure is distinguished from a network error', () async {
    await expectLater(
      exporter.export(chooseLocation: () async => throw StateError('selector')),
      throwsA(isA<UsersExportSaveException>().having(
        (e) => e.message,
        'message',
        'No se pudo abrir el selector de destino.',
      )),
    );
  });

  test('unwritable destination reports a save error', () async {
    final dir = await Directory.systemTemp.createTemp('export-test-');
    addTearDown(() => dir.delete(recursive: true));
    await expectLater(
      exporter.export(
        chooseLocation: () async =>
            FileSaveLocation('${dir.path}/missing/report.xlsx'),
      ),
      throwsA(isA<UsersExportSaveException>().having(
        (e) => e.message,
        'message',
        contains('No se pudo crear el archivo'),
      )),
    );
  });

  test('403 from the export endpoint is reported with its status', () async {
    onExport = (_) => http.Response(
      jsonEncode({'status': 403, 'message': 'Administrator required.'}),
      403,
    );
    await expectLater(
      exporter.export(chooseLocation: () async => null),
      throwsA(
        isA<UsersExcelException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', 'Administrator required.'),
      ),
    );
  });

  test('500 from the file download is reported with its status', () async {
    onDownload = (_) => http.Response(
      jsonEncode({'status': 500, 'message': 'File unavailable.'}),
      500,
    );
    await expectLater(
      exporter.export(chooseLocation: () async => null),
      throwsA(
        isA<UsersExcelException>()
            .having((e) => e.statusCode, 'statusCode', 500)
            .having((e) => e.message, 'message', 'File unavailable.'),
      ),
    );
  });

  test('an empty download body is an invalid response', () async {
    onDownload = (_) => http.Response.bytes([], 200);
    await expectLater(
      exporter.export(chooseLocation: () async => null),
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
}

final _validToken = () {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600}),
    ),
  );
  return 'header.$payload.signature';
}();

http.Response _exportOk(http.Request request) => http.Response(
  jsonEncode({'id': 'rec', 'archivo': 'Lista_Usuarios.xlsx'}),
  200,
);

http.Response _downloadOk(http.Request request) => http.Response.bytes(
  [1, 2, 3, 4],
  200,
  headers: {'content-type': 'application/octet-stream'},
);
