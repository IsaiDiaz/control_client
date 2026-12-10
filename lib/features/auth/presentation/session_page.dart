import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

class SessionPage extends StatelessWidget {
  const SessionPage({
    super.key,
    required this.onLogout,
    this.projectName,
    this.role,
    this.permissions,
    this.user,
    this.accountOnly = false,
    this.onProfile,
    this.assignedProjects = const [],
    this.onSelectProject,
  });

  final VoidCallback onLogout;
  final String? projectName;
  final String? role;
  final Set<String>? permissions;
  final RecordModel? user;
  final bool accountOnly;
  final VoidCallback? onProfile;
  final List<RecordModel> assignedProjects;
  final ValueChanged<String>? onSelectProject;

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
                  if (!accountOnly && role != null) Text('Rol: $role'),
                  if (!accountOnly && permissions != null)
                    Text('Permisos efectivos: ${permissions!.length}'),
                  if (user != null) ...[
                    Text(
                      'Nombre: ${[user!.getStringValue('primer_nombre'), user!.getStringValue('segundo_nombre'), user!.getStringValue('primer_apellido'), user!.getStringValue('segundo_apellido')].where((s) => s.isNotEmpty).join(' ')}',
                    ),
                    Text('CI: ${user!.getStringValue('carnet_identidad')}'),
                    Text('Usuario: ${user!.getStringValue('nombre_usuario')}'),
                    if (accountOnly) const Text('Solo perfil personal.'),
                    if (accountOnly && assignedProjects.isNotEmpty)
                      Text(
                        'Proyectos asignados: ${assignedProjects.map((p) => p.getStringValue('nombre_proyecto')).join(', ')}',
                      ),
                    if (onSelectProject != null)
                      for (final project in assignedProjects)
                        TextButton(
                          onPressed: () => onSelectProject!(project.id),
                          child: Text(
                            project.getStringValue('nombre_proyecto'),
                          ),
                        ),
                    if (onProfile != null)
                      TextButton(
                        onPressed: onProfile,
                        child: const Text('Editar mi perfil'),
                      ),
                  ],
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
