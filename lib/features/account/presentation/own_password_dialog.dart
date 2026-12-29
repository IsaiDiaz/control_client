import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/account_fields.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../application/account_controller.dart';

class OwnPasswordDialog extends StatefulWidget {
  const OwnPasswordDialog({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final AccountController controller;

  /// Termina la sesión y cierra este diálogo. También se llama cuando una nueva
  /// verificación de acceso cerró el diálogo antes de que llegara la respuesta.
  final VoidCallback onChanged;

  static Future<void> open(
    BuildContext context, {
    required SessionKey session,
    required VoidCallback onLogout,
  }) {
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context, rootNavigator: true);
    return showDialog<void>(
      context: context,
      builder: (_) => OwnPasswordDialog(
        controller: container.read(accountProvider(session)),
        onChanged: () {
          if (container.read(currentSessionProvider) != session) return;
          // El login es la primera ruta: cualquier página encima lo taparía.
          navigator.popUntil((route) => route.isFirst);
          onLogout();
        },
      ),
    );
  }

  @override
  State<OwnPasswordDialog> createState() => _OwnPasswordDialogState();
}

class _OwnPasswordDialogState extends State<OwnPasswordDialog> {
  final current = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool saving = false;
  AppFeedback? feedback;

  @override
  void dispose() {
    for (final field in [current, password, confirm]) {
      field.clear();
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget input(String label, TextEditingController field) => TextField(
      controller: field,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      maxLength: maxPasswordLength,
      enabled: !saving,
      decoration: InputDecoration(labelText: label),
    );
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      scrollable: true,
      title: const Text('Cambiar mi contraseña'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            input('Contraseña actual', current),
            const SizedBox(height: 16),
            input('Nueva contraseña', password),
            const SizedBox(height: 16),
            input('Confirmar contraseña', confirm),
            FeedbackBand(
              feedback,
              onDismiss: () => setState(() => feedback = null),
              padding: 8,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: ActionStyles.cancel,
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: saving ? null : _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    setState(() {
      saving = true;
      feedback = null;
    });
    try {
      await widget.controller.changeOwnPassword(
        current: current.text,
        password: password.text,
        confirm: confirm.text,
      );
      widget.onChanged();
    } catch (e) {
      if (mounted) {
        setState(
          () => feedback = AppFeedback.failure(
            e,
            notApplied: 'No se cambió la contraseña.',
            uncertain:
                'No se pudo confirmar el cambio. Comprueba si la nueva contraseña funciona antes de cambiarla otra vez.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
