import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';

class BaseImportRow {
  const BaseImportRow(this.row, this.status, this.reason);
  final int row;
  final String status;
  final String? reason;
}

class BaseImportResult {
  const BaseImportResult({
    required this.created,
    required this.omitted,
    required this.rows,
  });
  final int created, omitted;
  final List<BaseImportRow> rows;
}

class BaseImportException implements Exception {
  const BaseImportException(this.message, [this.rows = const []]);
  final String message;
  final List<BaseImportRow> rows;
}

class BaseImportService {
  BaseImportService(
    this.client, {
    this.canWrite,
    http.Client Function()? newClient,
  }) : _newClient = newClient ?? (() => http.Client());

  final PocketBase client;
  final bool Function()? canWrite;
  final http.Client Function() _newClient;

  Future<BaseImportResult> upload({
    required String projectId,
    required String mode,
    required Uint8List bytes,
    required String filename,
  }) async {
    if (kDebugMode) debugPrint('[base] Import start mode=$mode');
    final requestClient = _newClient();
    try {
      if (canWrite != null && !canWrite!()) {
        throw StateError('Access unknown or revoked');
      }
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(client.baseURL)
            .resolve('/api/control/proyectos/$projectId/base'),
      );
      request.headers['Authorization'] = 'Bearer ${client.authStore.token}';
      request.fields['modo'] = mode;
      request.files.add(
        http.MultipartFile.fromBytes('archivo', bytes, filename: filename),
      );
      final response = await http.Response.fromStream(
        await requestClient.send(request),
      );
      final decoded = _decode(response);
      if (response.statusCode != 200) {
        throw BaseImportException(
          decoded['message'] is String
              ? decoded['message'] as String
              : 'No se pudo importar la BASE (${response.statusCode}).',
          _rows(decoded['rows']),
        );
      }
      final result = BaseImportResult(
        created: decoded['created'] is num
            ? (decoded['created'] as num).toInt()
            : 0,
        omitted: decoded['omitted'] is num
            ? (decoded['omitted'] as num).toInt()
            : 0,
        rows: _rows(decoded['rows']),
      );
      if (kDebugMode) {
        debugPrint(
          '[base] Import success created=${result.created} omitted=${result.omitted}',
        );
      }
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[base] Import error type=${error.runtimeType}'
          '${error is BaseImportException ? ' rows=${error.rows.length}' : ''}',
        );
      }
      rethrow;
    } finally {
      requestClient.close();
    }
  }

  static Map<String, dynamic> _decode(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      return body is Map<String, dynamic> ? body : const {};
    } catch (_) {
      return const {};
    }
  }

  static List<BaseImportRow> _rows(Object? value) => [
    if (value is List)
      for (final row in value)
        if (row is Map && row['row'] is num && row['status'] is String)
          BaseImportRow(
            (row['row'] as num).toInt(),
            row['status'] as String,
            row['reason'] is String ? row['reason'] as String : null,
          ),
  ];
}
