import 'package:flutter/material.dart';

/// Placeholder for an area that is not built yet (H2). It says so in visible
/// text; access denials keep their own recovery card.
class ComingSoon extends StatelessWidget {
  const ComingSoon({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.block,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text('Próximamente', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Esta pantalla aún no está disponible en esta versión.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
