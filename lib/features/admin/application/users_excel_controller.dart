import 'dart:typed_data';

import '../data/users_excel_exception.dart';
import '../data/users_import_service.dart';

typedef PendingUsersImport = ({Uint8List bytes, String filename, String key});

/// Coordinates the in-memory import attempt and exclusive import/export work.
class UsersExcelController {
  bool exporting = false;
  bool importing = false;
  bool progressOpen = false;
  bool importUncertain = false;
  PendingUsersImport? pendingImport;

  bool get busy => exporting || importing;

  void setPendingImport(PendingUsersImport attempt) {
    pendingImport = attempt;
  }

  Future<void> uploadImport({
    required bool Function() isActive,
    required Future<ImportResult> Function(PendingUsersImport attempt) upload,
    required Future<bool?> Function(UsersExcelException error, bool retryable)
    askRetry,
    required void Function() openProgress,
    required void Function() closeProgress,
    required Future<void> Function(ImportResult result) onSuccess,
    required void Function() onChanged,
  }) async {
    if (busy || pendingImport == null || !isActive()) return;
    importing = true;
    onChanged();
    try {
      while (true) {
        final attempt = pendingImport;
        if (attempt == null || !isActive()) return;
        try {
          progressOpen = true;
          openProgress();
          final result = await upload(attempt);
          if (!isActive()) return;
          closeProgress();
          progressOpen = false;
          pendingImport = null;
          importUncertain = false;
          await onSuccess(result);
          return;
        } on UsersExcelException catch (error) {
          if (!isActive()) return;
          closeProgress();
          progressOpen = false;
          final retryable = isImportRetryable(error);
          importUncertain =
              importUncertain || retryable || error.statusCode == 409;
          final retry = await askRetry(error, retryable);
          if (!isActive() || retry != true) {
            if (!importUncertain) pendingImport = null;
            return;
          }
        } catch (_) {
          if (!isActive()) return;
          closeProgress();
          progressOpen = false;
          importUncertain = true;
          final retry = await askRetry(const UsersExcelException(0, ''), true);
          if (!isActive() || retry != true) return;
        }
      }
    } finally {
      if (isActive()) {
        importing = false;
        onChanged();
      }
    }
  }

  Future<T?> export<T>({
    required bool Function() isActive,
    required Future<T> Function() perform,
    required void Function() onChanged,
  }) async {
    if (busy || !isActive()) return null;
    exporting = true;
    onChanged();
    try {
      return await perform();
    } finally {
      if (isActive()) {
        exporting = false;
        onChanged();
      }
    }
  }
}

bool isImportRetryable(UsersExcelException error) {
  final otherFile =
      error.statusCode == 409 && error.message.contains('another file');
  return (!otherFile && error.statusCode == 409) ||
      error.statusCode == 0 ||
      error.statusCode == 429 ||
      error.statusCode >= 500;
}

String importErrorMessage(UsersExcelException error) =>
    switch (error.statusCode) {
      0 => error.message == 'Respuesta inválida del servidor.' ? error.message : 'No se pudo conectar con el servidor. Revisa la conexión e inténtalo de nuevo.',
      400 => 'El archivo no es válido o supera 1000 filas.',
      401 => 'La sesión venció. Vuelve a iniciar sesión.',
      403 => 'No tienes permisos de administrador.',
      409 =>
        error.message.contains('another file')
            ? 'La clave de importación ya se usó con otro archivo.'
            : 'La importación puede estar en curso o requerir recuperación manual; su resultado no está confirmado.',
      429 => 'Ya hay una importación en curso. Inténtalo más tarde.',
      >= 500 => 'La importación se interrumpió. Reintenta con la misma clave; si persiste, requiere recuperación manual.',
      _ => 'No se pudo importar el archivo.',
    };

String exportErrorMessage(
  UsersExcelException error,
) => switch (error.statusCode) {
  0 when error.message == 'Respuesta inválida del servidor.' =>
    'El servidor devolvió una respuesta inválida para la exportación.',
  400 => 'No hay usuarios para exportar o el alcance no es válido.',
  401 => 'La sesión venció. Vuelve a iniciar sesión.',
  403 => 'No tienes permisos de administrador.',
  409 => 'No se pudo exportar en este momento. Reinténtalo.',
  >= 500 => 'El servidor no pudo generar o entregar la exportación.',
  _ => 'No se pudo exportar la lista. Revisa la conexión e inténtalo de nuevo.',
};
