import 'package:flutter/material.dart';

class BaseImportDialog extends StatelessWidget {
  const BaseImportDialog({
    super.key,
    required this.summary,
    required this.details,
    this.failed = false,
  });

  final String summary;
  final List<String> details;
  final bool failed;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      failed ? 'Revisar importación de BASE' : 'Resultado de importación',
      style: failed
          ? Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: Theme.of(context).colorScheme.error)
          : null,
    ),
    content: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: SizedBox(
        width: 560,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: details.length + 1,
          itemBuilder: (_, index) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              index == 0 ? summary : details[index - 1],
              style: index == 0
                  ? Theme.of(context).textTheme.titleMedium
                  : null,
            ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: () => Navigator.pop(context),
        child: const Text('Cerrar'),
      ),
    ],
  );
}
