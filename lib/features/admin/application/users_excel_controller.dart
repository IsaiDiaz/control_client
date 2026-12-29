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
      0 => 'No se pudo confirmar la importación. Comprueba la conexión y revisa la lista de usuarios.',
      400 => _rejectedFileMessage(error),
      401 => 'La sesión venció. Vuelve a iniciar sesión.',
      403 => 'No tienes permisos de administrador.',
      409 =>
        error.message.contains('another file')
            ? 'Este intento corresponde a otro archivo. Comprueba qué usuarios se crearon y consulta al administrador.'
            : 'La importación podría seguir en curso. Espera y comprueba el resultado. Si no aparece, consulta al administrador.',
      429 => 'Ya hay una importación en curso. Espera a que termine.',
      >= 500 => 'No se pudo confirmar la importación. Si no puedes recuperarla, pide al administrador que revise el resultado.',
      _ => 'No se pudo importar el archivo.',
    };

String _rejectedFileMessage(UsersExcelException error) =>
    switch (error.reason) {
      {
        'code': 'import_invalid_header',
        'params': {
          'column': final String column,
          'expected': final String expected,
        },
      } =>
        'El encabezado no es correcto: la columna $column debe ser «$expected». '
            'Corrígelo o usa la plantilla.',
      {'code': 'import_too_many_rows'} =>
        'El archivo supera el límite de $maxImportRows filas.',
      {'code': 'import_no_rows'} => 'El archivo no tiene filas para importar.',
      {'code': 'import_unreadable_file'} =>
        'No se pudo leer el archivo. Comprueba que sea un Excel .xlsx.',
      // Sin código: el servidor rechazó la solicitud antes de leer el libro
      // (clave del intento, subida mal formada o demasiado grande, archivo
      // faltante).
      _ => 'El archivo no es válido.',
    };

String exportErrorMessage(
  UsersExcelException error,
) => switch (error.statusCode) {
  0 when error.message == 'Respuesta inválida del servidor.' =>
    'No se recibió un archivo válido. Vuelve a exportar la lista.',
  400 => 'Comprueba el proyecto seleccionado y si hay usuarios para exportar.',
  401 => 'La sesión venció. Vuelve a iniciar sesión.',
  403 => 'No tienes permisos de administrador.',
  409 => 'No se pudo exportar en este momento. Reinténtalo.',
  >= 500 => 'No se pudo generar o descargar el archivo. Inténtalo más tarde.',
  _ => 'No se pudo exportar la lista. Revisa la conexión e inténtalo de nuevo.',
};
