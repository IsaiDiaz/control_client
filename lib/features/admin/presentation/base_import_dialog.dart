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
      failed ? 'No se pudo importar la BASE' : 'Resultado de importación',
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
          itemBuilder: (_, index) => Text(
            index == 0 ? summary : details[index - 1],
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
