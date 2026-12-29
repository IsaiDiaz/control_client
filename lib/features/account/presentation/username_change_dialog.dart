import 'package:flutter/material.dart';

import '../../../shared/widgets/confirmation_dialog.dart';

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
