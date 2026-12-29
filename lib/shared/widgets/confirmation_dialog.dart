import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

Future<bool?> showConfirmationDialog({
  required BuildContext context,
  required String title,
  required String content,
  required String confirmLabel,
  required String cancelLabel,
  bool confirmEnabled = true,
  bool destructive = false,
}) => showDialog<bool>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    backgroundColor: Theme.of(dialogContext).colorScheme.surface,
    elevation: 0,
    shape: Theme.of(dialogContext).cardTheme.shape,
    scrollable: true,
    title: Text(title),
    content: SizedBox(width: 480, child: Text(content)),
    actions: [
      TextButton(
        style: ActionStyles.cancel,
        onPressed: () => Navigator.pop(dialogContext, false),
        child: Text(cancelLabel),
      ),
      FilledButton(
        style: (destructive
                ? ActionStyles.destructiveFilled
                : const ButtonStyle())
            .copyWith(minimumSize: const WidgetStatePropertyAll(Size(0, 48))),
        onPressed: confirmEnabled
            ? () => Navigator.pop(dialogContext, true)
            : null,
        child: Text(confirmLabel),
      ),
    ],
  ),
);

/// Pregunta antes de perder cambios. Falso también si la página se cerró
/// mientras tanto: un pop quitaría entonces la de abajo.
Future<bool> confirmDiscard(BuildContext context, String content) async =>
    await showConfirmationDialog(
          context: context,
          title: 'Salir sin guardar',
          content: content,
          cancelLabel: 'Seguir editando',
          confirmLabel: 'Salir sin guardar',
          destructive: true,
        ) ==
        true &&
    context.mounted &&
    (ModalRoute.of(context)?.isCurrent ?? false);
