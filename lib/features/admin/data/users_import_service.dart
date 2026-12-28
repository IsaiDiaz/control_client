import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'user_service.dart';
import 'users_excel_exception.dart';

/// Tamaño máximo aceptado por el servidor para el archivo de importación.
const maxImportBytes = 100 << 20;

/// Máximo de filas de datos que acepta el servidor.
const maxImportRows = 1000;

/// Encabezado que acepta el servidor, en orden; el mismo de [importTemplate].
const importColumns = [
  'NRO',
  'APELLIDO1',
  'APELLIDO2',
  'NOMBRE1',
  'NOMBRE2',
  'CI',
  'ROL',
];

const importTemplate = 'assets/Plantilla_Usuarios.xlsx';

class ImportRow {
  const ImportRow({
    required this.row,
    required this.status,
    this.reason,
    this.userId,
  });

  final int row;
  final String status;
  final String? reason, userId;

  bool get created => status == 'created';
}

class ImportResult {
  ImportResult({
    required this.id,
    required this.estado,
    required this.created,
    required this.errors,
    required List<ImportRow> rows,
  }) : rows = List.unmodifiable(rows);

  final String id, estado;
  final int created, errors;
  final List<ImportRow> rows;

  List<ImportRow> get failedRows =>
      rows.where((row) => row.status == 'error').toList();

  Set<String> get createdUserIds => {
    for (final row in rows)
      if (row.status == 'created' &&
          row.userId != null &&
          row.userId!.isNotEmpty)
        row.userId!,
  };
}

/// Sube un XLSX al endpoint del servidor y devuelve el journal de resultados.
class UsersImportService {
  UsersImportService(this.users, {http.Client Function()? newClient})
    : _newClient = newClient ?? (() => http.Client());

  final UserService users;
  final http.Client Function() _newClient;

  Uri _endpoint(String path) => Uri.parse(users.client.baseURL).resolve(path);

  static String newIdempotencyKey() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  Future<ImportResult> upload({
    required Uint8List bytes,
    required String filename,
    required String idempotencyKey,
  }) async {
    if (kDebugMode) debugPrint('[users] Import start');
    final client = _newClient();
    try {
      // Defensa local; el servidor vuelve a validar el rol administrador.
      await users.requireAdministrator();
      final request = http.MultipartRequest(
        'POST',
        _endpoint('/api/control/usuarios/importaciones'),
      );
      request.headers['Authorization'] =
          'Bearer ${users.client.authStore.token}';
      request.headers['Idempotency-Key'] = idempotencyKey;
      request.files.add(
        http.MultipartFile.fromBytes('archivo', bytes, filename: filename),
      );
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      if (response.statusCode != 200) {
        throw _rejection(response);
      }
      final result = _parse(response);
      if (kDebugMode) {
        debugPrint(
          '[users] Import success created=${result.created} errors=${result.errors}',
        );
      }
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[users] Import error type=${error.runtimeType}'
          '${error is UsersExcelException ? ' status=${error.statusCode}' : ''}',
        );
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  static ImportResult _parse(http.Response response) {
    final Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const UsersExcelException(0, 'Respuesta inválida del servidor.');
    }
    final resultado = body is Map ? body['resultado'] : null;
    final rows = resultado is Map ? resultado['rows'] : null;
    if (resultado is! Map || rows is! List) {
      throw const UsersExcelException(0, 'Respuesta inválida del servidor.');
    }
    final parsed = <ImportRow>[];
    for (final item in rows) {
      if (item is! Map || item['row'] is! num || item['status'] is! String) {
        continue;
      }
      parsed.add(
        ImportRow(
          row: (item['row'] as num).toInt(),
          status: item['status'] as String,
          reason:
              item['reason'] is String && (item['reason'] as String).isNotEmpty
              ? item['reason'] as String
              : null,
          userId:
              item['userId'] is String && (item['userId'] as String).isNotEmpty
              ? item['userId'] as String
              : null,
        ),
      );
    }
    return ImportResult(
      id: body is Map && body['id'] is String ? body['id'] as String : '',
      estado: body is Map && body['estado'] is String
          ? body['estado'] as String
          : '',
      created: resultado['created'] is int ? resultado['created'] as int : 0,
      errors: resultado['errors'] is int ? resultado['errors'] as int : 0,
      rows: parsed,
    );
  }

  static UsersExcelException _rejection(http.Response response) {
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      // Cuerpo no JSON: mensaje genérico.
    }
    final message = body is Map ? body['message'] : null;
    final data = body is Map ? body['data'] : null;
    final file = data is Map ? data['archivo'] : null;
    final code = file is Map ? file['code'] : null;
    final params = file is Map ? file['params'] : null;
    return UsersExcelException(
      response.statusCode,
      message is String && message.trim().isNotEmpty
          ? message
          : 'No se pudo importar el archivo (${response.statusCode}).',
      code: code is String ? code : null,
      params: params is Map ? params : const {},
    );
  }
}
