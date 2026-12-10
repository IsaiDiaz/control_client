import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'user_service.dart';
import 'users_excel_exception.dart';

class UsersExportSaveException implements Exception {
  const UsersExportSaveException(this.message);
  final String message;
}

/// Descarga el XLSX que genera el servidor y lo guarda con el diálogo del sistema.
class UsersExportService {
  UsersExportService(this.users);

  final UserService users;

  static Uri _endpoint(String baseURL, String path) =>
      Uri.parse(baseURL).resolve(path);

  /// Devuelve false si el usuario cancela el diálogo de guardar.
  Future<bool> export({
    String? projectId,
    Future<FileSaveLocation?> Function()? chooseLocation,
  }) async {
    if (kDebugMode) debugPrint('[users] Export start');
    final client = users.client.httpClientFactory();
    try {
      await users.requireAdministrator();
      final base = users.client.baseURL;
      final auth = <String, String>{
        'Authorization': 'Bearer ${users.client.authStore.token}',
      };
      final target = await client.post(
        _endpoint(base, '/api/control/usuarios/exportaciones'),
        headers: {...auth, 'Content-Type': 'application/json'},
        body: jsonEncode(
          projectId == null
              ? {'scope': 'all'}
              : {'scope': 'project', 'projectId': projectId},
        ),
      );
      if (target.statusCode != 200) {
        throw UsersExcelException(target.statusCode, _serverMessage(target));
      }
      final export = _object(target);
      final recordId = export['id'];
      final archived = export['archivo'];
      if (recordId is! String ||
          recordId.isEmpty ||
          archived is! String ||
          archived.isEmpty) {
        throw const UsersExcelException(0, 'Respuesta inválida del servidor.');
      }
      final tokenResponse = await client.post(
        _endpoint(base, '/api/files/token'),
        headers: auth,
      );
      if (tokenResponse.statusCode != 200) {
        throw UsersExcelException(
          tokenResponse.statusCode,
          _serverMessage(tokenResponse),
        );
      }
      final token = _object(tokenResponse)['token'];
      if (token is! String || token.isEmpty) {
        throw const UsersExcelException(0, 'Respuesta inválida del servidor.');
      }
      final download = await client.get(
        _endpoint(
          base,
          '/api/files/archivos/${Uri.encodeComponent(recordId)}'
          '/${Uri.encodeComponent(archived)}',
        ).replace(queryParameters: {'token': token}),
      );
      if (download.statusCode != 200 || download.bodyBytes.isEmpty) {
        throw UsersExcelException(
          download.statusCode == 200 ? 0 : download.statusCode,
          download.statusCode == 200
              ? 'Respuesta inválida del servidor.'
              : _serverMessage(download),
        );
      }
      final saved = await save(
        download.bodyBytes,
        suggestedName: archived,
        chooseLocation: chooseLocation,
      );
      if (kDebugMode) debugPrint('[users] Export success saved=$saved');
      return saved;
    } catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[users] Export error type=${error.runtimeType}'
          '${error is UsersExcelException ? ' status=${error.statusCode}' : ''}',
        );
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<bool> save(
    Uint8List bytes, {
    String suggestedName = 'Lista_Usuarios.xlsx',
    Future<FileSaveLocation?> Function()? chooseLocation,
  }) async {
    await users.requireAdministrator();
    final FileSaveLocation? location;
    try {
      location = await (chooseLocation ??
          () => getSaveLocation(
            suggestedName: suggestedName,
            acceptedTypeGroups: [
              const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
            ],
          ))();
    } catch (_) {
      throw const UsersExportSaveException(
        'No se pudo abrir el selector de destino.',
      );
    }
    if (location == null) return false;
    await users.requireAdministrator();
    final file = File(location.path);
    // Creación exclusiva: nunca reemplaza un archivo existente.
    try {
      await file.create(exclusive: true);
    } on FileSystemException {
      throw const UsersExportSaveException(
        'No se pudo crear el archivo. Puede que ya exista o que no tengas permiso para guardar en ese destino.',
      );
    }
    try {
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      // No dejar un reporte truncado si falla la escritura.
      if (await file.exists()) {
        await file.delete();
      }
      throw const UsersExportSaveException(
        'No se pudo escribir el archivo en el destino seleccionado.',
      );
    }
    return true;
  }

  static Map<Object?, Object?> _object(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map) return body;
    } catch (_) {
      // Se informa como respuesta inválida.
    }
    throw const UsersExcelException(0, 'Respuesta inválida del servidor.');
  }

  static String _serverMessage(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final message = body is Map ? body['message'] : null;
      if (message is String && message.trim().isNotEmpty) return message;
    } catch (_) {
      // Cuerpo no JSON: mensaje genérico.
    }
    return 'No se pudo exportar la lista (${response.statusCode}).';
  }
}
