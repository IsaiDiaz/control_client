import 'package:flutter/material.dart';

class AccessRecovery extends StatelessWidget {
  const AccessRecovery({
    super.key,
    required this.message,
    required this.retry,
    required this.logout,
  });

  final String message;
  final VoidCallback retry;
  final VoidCallback logout;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 24,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(message, textAlign: TextAlign.center),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 16,
                  children: [
                    FilledButton(
                      onPressed: retry,
                      child: const Text('Reintentar'),
                    ),
                    TextButton(
                      onPressed: logout,
                      child: const Text('Cerrar sesión'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
