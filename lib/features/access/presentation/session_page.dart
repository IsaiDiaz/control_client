import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

import '../application/navigation_catalog.dart';
import 'navigation_menu.dart';

class SessionPage extends StatelessWidget {
  const SessionPage({
    super.key,
    required this.onLogout,
    this.projectName,
    this.role,
    this.roleDescription,
    this.permissions,
    this.user,
    this.accountOnly = false,
    this.onProfile,
    this.assignedProjects = const [],
    this.onSelectProject,
    this.routes = const [],
    this.onNavigate,
    this.selectedPermission,
  });

  final VoidCallback onLogout;
  final String? projectName;
  final String? role;
  final String? roleDescription;
  final Set<String>? permissions;
  final RecordModel? user;
  final bool accountOnly;
  final VoidCallback? onProfile;
  final List<RecordModel> assignedProjects;
  final ValueChanged<String>? onSelectProject;
  final List<NavigationRoute> routes;
  final ValueChanged<NavigationRoute>? onNavigate;
  final String? selectedPermission;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onNavigate != null
          ? Builder(
              builder: (context) => IconButton(
                tooltip: 'Navegación',
                icon: const Icon(Icons.menu),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            )
          : null,
      title: const Text('Control'),
      backgroundColor: Theme.of(context).colorScheme.primary,
      foregroundColor: Colors.white,
      actions: [
        if (onProfile != null)
          IconButton(
            tooltip: 'Mi perfil',
            onPressed: onProfile,
            icon: const Icon(Icons.account_circle_outlined),
          ),
        IconButton(
          tooltip: 'Cerrar sesión',
          onPressed: onLogout,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    drawer: onNavigate != null
        ? Drawer(
            child: NavigationMenu(
              routes: routes,
              selectedPermission: selectedPermission,
              onSelected: onNavigate!,
            ),
          )
        : null,
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    color: Theme.of(context).colorScheme.primary,
                    size: 48,
                  ),
                  Text(
                    'Sesión iniciada',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (projectName != null) Text('Proyecto: $projectName'),
                  if (role != null)
                    Text(
                      'Rol: $role${roleDescription == null ? '' : ' ($roleDescription)'}',
                    ),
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
                        OutlinedButton(
                          onPressed: () => onSelectProject!(project.id),
                          child: Text(
                            project.getStringValue('nombre_proyecto'),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
