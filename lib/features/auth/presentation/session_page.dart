import 'package:flutter/material.dart';

class SessionPage extends StatelessWidget {
  const SessionPage({
    super.key,
    required this.onLogout,
    this.projectName,
    this.role,
    this.permissions,
  });

  final VoidCallback onLogout;
  final String? projectName;
  final String? role;
  final Set<String>? permissions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Control'),
      backgroundColor: Theme.of(context).colorScheme.primary,
      foregroundColor: Colors.white,
    ),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: Theme.of(context).colorScheme.primary,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Sesión iniciada',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (projectName != null) Text('Proyecto: $projectName'),
                  if (role != null) Text('Rol: $role'),
                  if (permissions != null)
                    Text('Permisos efectivos: ${permissions!.length}'),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: onLogout,
                    child: const Text('Cerrar sesión'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
