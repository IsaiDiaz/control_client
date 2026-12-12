import 'package:flutter/material.dart';

Future<bool?> showConfirmationDialog({
  required BuildContext context,
  required String title,
  required String content,
  required String confirmLabel,
  required String cancelLabel,
  bool confirmEnabled = true,
}) => showDialog<bool>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    backgroundColor: Theme.of(dialogContext).colorScheme.surface,
    elevation: 0,
    shape: Theme.of(dialogContext).cardTheme.shape,
    scrollable: true,
    title: Text(title),
    content: Text(content),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext, false),
        child: Text(
          cancelLabel,
          style: TextStyle(color: Theme.of(dialogContext).colorScheme.error),
        ),
      ),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed: confirmEnabled
            ? () => Navigator.pop(dialogContext, true)
            : null,
        child: Text(confirmLabel),
      ),
    ],
  ),
);
