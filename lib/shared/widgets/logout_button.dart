import 'package:flutter/material.dart';

import '../data/models.dart';
import 'confirmation_dialog.dart';

/// App bar action that asks before logging out, naming who is signed in (H13).
class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key, required this.user, required this.onLogout});

  /// Read when tapped, so the dialog names whoever is signed in right then.
  /// Null while the account is not known yet; the question then names no one.
  final User? Function() user;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Cerrar sesión',
    onPressed: () async {
      final confirmed = await showConfirmationDialog(
        context: context,
        title: 'Cerrar sesión',
        content: '¿Cerrar la sesión${_who(user())}?',
        cancelLabel: 'Cancelar',
        confirmLabel: 'Cerrar sesión',
        destructive: true,
      );
      if (confirmed == true && context.mounted) onLogout();
    },
    icon: const Icon(Icons.logout),
  );
}

String _who(User? user) {
  if (user == null) return '';
  final name = user.displayName;
  if (name.isEmpty) return ' de ${user.username}';
  if (user.username.isEmpty) return ' de $name';
  return ' de $name (${user.username})';
}
