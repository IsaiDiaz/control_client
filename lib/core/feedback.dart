import 'app_error.dart';

enum FeedbackKind { success, error, uncertain }

/// Un resultado para mostrar: qué tipo es y su texto completo.
class AppFeedback {
  const AppFeedback.success(this.text) : kind = FeedbackKind.success;
  const AppFeedback.error(this.text) : kind = FeedbackKind.error;
  const AppFeedback.uncertain(this.text) : kind = FeedbackKind.uncertain;

  /// Fallo de una acción. El llamador solo dice qué no se hizo y, si el
  /// resultado es incierto, qué comprobar; el porqué sale de [appErrorReason].
  factory AppFeedback.failure(
    Object error, {
    required String notApplied,
    String? uncertain,
  }) {
    if (error is AppError && error.definite) {
      return AppFeedback.error('$notApplied ${appErrorReason(error)}');
    }
    return AppFeedback.uncertain(uncertain ?? defaultUncertain);
  }

  static const defaultUncertain =
      'No se pudo confirmar el resultado. Comprueba el estado antes de '
      'repetir la acción.';

  final FeedbackKind kind;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is AppFeedback && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => 'AppFeedback(${kind.name}, $text)';
}

/// Único lugar que convierte una clase de error en palabras.
String appErrorReason(AppError error) => switch (error) {
  ForbiddenError() => 'Tu acceso no está verificado o no tienes permiso.',
  StaleError() => 'Los datos cambiaron o ya no existen. Recarga y revisa.',
  ValidationError(:final message, :final fields) =>
    message ??
        fields.entries.map((e) => fieldReason(e.key, e.value)).nonNulls.firstOrNull ??
        'El servidor rechazó los datos. Revísalos.',
  UnconfirmedError() => 'No hubo respuesta definitiva del servidor.',
};

/// Server rejections of one field (PocketBase field name and code) that the
/// client can name. Used for the band and for the field's own error text.
const _fieldReasons = {
  ('carnet_identidad', 'validation_not_unique'):
      'Ya existe una cuenta con este CI.',
  ('nombre_usuario', 'validation_not_unique'):
      'Ese nombre de usuario ya está en uso.',
};

String? fieldReason(String field, String code) => _fieldReasons[(field, code)];
