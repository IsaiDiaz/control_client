import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/widgets/coming_soon.dart';
import '../../../shared/widgets/logout_button.dart';
import '../application/access_controller.dart';
import '../application/active_project.dart';
import '../application/navigation_catalog.dart';
import '../../printing/data/printing_service.dart';
import '../../printing/presentation/printing_page.dart';
import 'navigation_menu.dart';
import 'project_selector.dart';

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
  });
  final String title;
  final SessionKey session;
  final String permission;
  final List<NavigationRoute> routes;
  final ValueChanged<NavigationRoute> onNavigate;
  final VoidCallback? onProfile;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessProvider(session));
    final platform = ref.watch(platformProvider);
    final blocked =
        !access.canNavigate(platform, session.admittedAdmin) ||
        access.snapshot?.accountOnly != false ||
        access.snapshot?.permissionCodes.contains(permission) != true;
    final waiting =
        !access.administrator && access.snapshot?.projectHasBase == false;
    final printing = permission == 'PANTALLA_IMPRESION';
    final active = ref.watch(activeProjectProvider(session));
    final project = active?.id;
    final showProject = !blocked && (session.admittedAdmin || active != null);
    return Scaffold(
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Navegación',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        toolbarHeight: MediaQuery.textScalerOf(context).scale(32).clamp(56, 96),
        title: Row(
          children: [
            if (showProject) ...[
              Flexible(
                child: session.admittedAdmin
                    ? ProjectSelector(session: session)
                    : Tooltip(
                        message: active!.name,
                        child: Text(
                          active.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ),
              const Text(' · '),
            ],
            Flexible(
              flex: 2,
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Mi perfil',
            onPressed: onProfile,
            icon: const Icon(Icons.account_circle_outlined),
          ),
          LogoutButton(
            user: () => ref.read(accessProvider(session)).snapshot?.user,
            onLogout: onLogout,
          ),
        ],
      ),
      drawer: Drawer(
        child: NavigationMenu(
          routes: routes,
          selectedPermission: permission,
          onSelected: blocked ? (_) {} : onNavigate,
        ),
      ),
      body: waiting
          ? const Center(
              child: Text(
                'El proyecto aún no ha iniciado.',
                textAlign: TextAlign.center,
              ),
            )
          : AbsorbPointer(
              key: const Key('operation-content'),
              absorbing: blocked,
              child: printing && project != null && access.snapshot != null
                  ? PrintingPage(
                      key: ValueKey((
                        session,
                        project,
                        access.snapshot!.membership?.id,
                        access.snapshot!.role.id,
                        access.snapshot!.role.name,
                      )),
                      session: session,
                      active: !blocked,
                      service: PrintingService(
                        ref
                            .watch(accessServiceProvider(session))
                            .separateChannel(),
                        project,
                        access.snapshot!.user.id,
                      ),
                    )
                  : printing
                  ? const Center(child: Text('No hay un proyecto activo.'))
                  : const ComingSoon(),
            ),
    );
  }
}
