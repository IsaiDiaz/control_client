import 'package:flutter/material.dart';

import '../../admin/data/user_service.dart';

class OwnPasswordDialog extends StatefulWidget {
  const OwnPasswordDialog({
    super.key,
    required this.service,
    required this.onChanged,
  });

  final UserService service;
  final VoidCallback onChanged;

  @override
  State<OwnPasswordDialog> createState() => _OwnPasswordDialogState();
}

class _OwnPasswordDialogState extends State<OwnPasswordDialog> {
  final current = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool saving = false;
  String? error;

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
      scrollable: true,
      title: const Text('Cambiar mi contraseña'),
      content: SizedBox(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              input('Contraseña actual', current),
              input('Nueva contraseña', password),
              input('Confirmar contraseña', confirm),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text(
            'Cancelar',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        FilledButton(
          onPressed: saving ? null : _submit,
          child: const Text('Guardar'),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.service.changeOwnPassword(
        current: current.text,
        password: password.text,
        confirm: confirm.text,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onChanged();
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'No se pudo cambiar la contraseña. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
