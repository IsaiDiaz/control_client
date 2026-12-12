import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/app_providers.dart';
import '../application/access_controller.dart';
import '../application/navigation_catalog.dart';
import 'navigation_menu.dart';

class WorkInProgressPage extends ConsumerWidget {
  const WorkInProgressPage({
    super.key,
    required this.title,
    required this.session,
    required this.permission,
    required this.routes,
    required this.onNavigate,
    required this.onProfile,
    required this.onLogout,
    this.selectedPermission,
  });
  final String title;
  final SessionKey session;
  final String permission;
  final List<NavigationRoute> routes;
  final ValueChanged<NavigationRoute> onNavigate;
  final VoidCallback? onProfile;
  final VoidCallback onLogout;
  final String? selectedPermission;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessProvider(session));
    final platform = ref.watch(platformProvider);
    final blocked =
        !access.canNavigate(platform, session.admittedAdmin) ||
        access.snapshot?.accountOnly != false ||
        access.snapshot?.permissionCodes.contains(permission) != true;
    final waiting = !blocked && !access.allows(platform, session.admittedAdmin);
    return Scaffold(
    appBar: AppBar(
      leading: Builder(
        builder: (context) => IconButton(
          tooltip: 'Navegación',
          icon: const Icon(Icons.menu),
          onPressed: () => Scaffold.of(context).openDrawer(),
        ),
      ),
      title: Text(title),
      backgroundColor: Theme.of(context).colorScheme.primary,
      foregroundColor: Colors.white,
      actions: [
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
    drawer: Drawer(
      child: NavigationMenu(
        routes: routes,
        selectedPermission: selectedPermission ?? permission,
        onSelected: blocked ? (_) {} : onNavigate,
      ),
    ),
    body: Stack(
      children: [
        if (waiting)
          const Center(
            child: Text('El proyecto aún no ha iniciado.', textAlign: TextAlign.center),
          )
        else
          AbsorbPointer(
            absorbing: blocked,
            child: const Center(child: Text('Trabajo en progreso')),
          ),
        if (blocked)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  !access.known
                      ? access.error ?? 'Acceso desconocido. Reintenta.'
                      : 'El acceso a esta pantalla ya no está disponible.',
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: ref.read(accessProvider(session).notifier).resync,
                  child: const Text('Reintentar'),
                ),
                TextButton(
                  onPressed: onLogout,
                  child: const Text('Cerrar sesión'),
                ),
              ],
            ),
          ),
      ],
    ),
  );
  }
}
