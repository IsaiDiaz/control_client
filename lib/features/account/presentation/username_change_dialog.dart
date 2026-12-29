import 'package:flutter/material.dart';

import '../../../shared/data/models.dart';
import '../../../shared/widgets/confirmation_dialog.dart';

/// El nombre de usuario escrito en [draft]; nulo si está vacío o no cambia.
String? changedUsername(User user, Map<String, String> draft) {
  final username = draft['nombre_usuario']?.trim() ?? '';
  return username.isEmpty || username == user.username ? null : username;
}

/// Cierra la sesión tras cambiar los datos de acceso propios. El login es la
/// primera ruta: cualquier página encima lo taparía.
void closePagesAndLogout(NavigatorState navigator, VoidCallback? onLogout) {
  navigator.popUntil((route) => route.isFirst);
  onLogout?.call();
}

/// Guardar un nombre de usuario propio distinto termina la sesión: se pregunta
/// antes de enviarlo.
Future<bool> confirmUsernameChange(
  BuildContext context,
  String username,
) async =>
    await showConfirmationDialog(
      context: context,
      title: 'Cambiar nombre de usuario',
      content:
          'Al guardar un nombre de usuario distinto se cerrará tu sesión. '
          'Tendrás que entrar de nuevo como «$username».',
      cancelLabel: 'Cancelar',
      confirmLabel: 'Guardar y cerrar sesión',
    ) ==
    true;
