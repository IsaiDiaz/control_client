import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';

import '../../../core/app_error.dart';

class BaseImportRow {
  const BaseImportRow(this.row, this.status, this.reason);
  final int row;
  final String status;
  final String? reason;
}

class BaseImportResult {
  const BaseImportResult({
    required this.created,
    this.updated = 0,
    required this.omitted,
    required this.rows,
    this.message,
  });
  final int created, updated, omitted;
  final String? message;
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
  }) : _newClient = newClient ?? client.httpClientFactory;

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
        throw const ForbiddenError();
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
      final rawMessage = decoded['message'];
      final message = rawMessage is String && rawMessage.trim().isNotEmpty
          ? rawMessage
          : null;
      if (kDebugMode) {
        debugPrint(
          '[base] Import HTTP ${response.statusCode} '
          'bytes=${response.bodyBytes.length} hasMessage=${message != null}',
        );
      }
      if (response.statusCode != 200) {
        throw BaseImportException(
          message ?? 'No se pudo importar la BASE (HTTP ${response.statusCode}).',
          _rows(decoded['rows']),
        );
      }
      final result = BaseImportResult(
        message: message,
        created: decoded['created'] is num
            ? (decoded['created'] as num).toInt()
            : 0,
        updated: decoded['updated'] is int ? decoded['updated'] as int : 0,
        omitted: decoded['omitted'] is num
            ? (decoded['omitted'] as num).toInt()
            : 0,
        rows: _rows(decoded['rows']),
      );
      if (kDebugMode) {
        debugPrint(
          '[base] Import success created=${result.created} updated=${result.updated} omitted=${result.omitted}',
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
