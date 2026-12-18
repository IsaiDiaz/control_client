import '../data/base_import_service.dart';

const baseUnconfirmed =
    'No se pudo confirmar la importación. Comprueba las butacas del proyecto antes de continuar.';

String baseFailureMessage(BaseImportException failure) =>
    switch (failure.message) {
      'Revisa la columna P.' => 'Revisa la columna P.',
      'No se encontró el proyecto.' =>
        'No se encontró el proyecto. Recarga la lista.',
      'Se requiere una cuenta administradora.' =>
        'Necesitas una cuenta administradora.',
      'El archivo XLSX no es válido o no contiene datos.' ||
      'El envío del archivo no es válido.' ||
      'No se pudo leer el archivo.' ||
      'Selecciona un archivo Excel XLSX.' =>
        'Selecciona un archivo Excel XLSX válido con datos.',
      'Para cargar la BASE, el proyecto debe estar vacío.' => 'El proyecto ya tiene butacas. Usa «Agregar butacas» para conservarlas y añadir las nuevas.',
      'El proyecto se está reiniciando. Inténtalo de nuevo.' =>
        'Espera a que termine el reinicio y comprueba el proyecto.',
      'La BASE contiene errores de validación.' =>
        'Corrige las filas indicadas en el archivo.',
      'No se pudo importar la BASE (HTTP 413).' =>
        'El archivo es demasiado grande. Usa un archivo de menos de 100 MB.',
      _ => baseUnconfirmed,
    };

/// Never display arbitrary server diagnostics or raw field names.
String? baseDetail(String? reason) {
  if (reason == null) return null;
  if (const {
    'Ya tiene recinto.',
    'Falta recinto.',
    'Fila vacía.',
    'Falta un campo obligatorio.',
    'Número de butaca no válido.',
    'Aplicador no válido.',
    'Número de butaca duplicado en el archivo.',
    'Número de butaca duplicado en el proyecto.',
    'La butaca ya existe; se omitió.',
    'La butaca nueva pertenece a un turno con bloques.',
    'La butaca no existe en el proyecto.',
    'La butaca ya tiene recinto.',
    'Recinto vacío.',
  }.contains(reason)) {
    return reason;
  }
  if (reason ==
      'El servidor exige un recinto (columna P) para guardar la butaca.') {
    return 'Completa el recinto en la columna P.';
  }
  final match = RegExp(
    r'^No se pudo guardar (butaca|departamento|especialidad|tipo|recinto)\.(?: Campo: ([a-z_]+)\.)?$',
  ).firstMatch(reason);
  if (match == null) return null;
  final field = const {
    'numero_butaca': 'número de butaca',
    'carnet_identidad': 'CI',
    'nombre_completo': 'nombre completo',
    'nombre_departamento': 'departamento',
    'nombre_especialidad': 'especialidad',
    'nombre_tipo': 'tipo',
    'nombre_recinto': 'recinto',
    'departamento': 'departamento',
    'especialidad': 'especialidad',
    'proyecto': 'proyecto',
    'supervisor': 'supervisor',
    'aplicador': 'aplicador',
    'tipo': 'tipo',
    'recinto': 'recinto',
  }[match.group(2)];
  return 'No se pudo guardar. Revisa: ${field ?? match.group(1)}.';
}
