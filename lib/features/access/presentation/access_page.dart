import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../account/application/account_controller.dart';
import '../application/access_controller.dart';
import '../application/navigation_catalog.dart';
import '../../account/presentation/identity_dialog.dart';
import 'work_in_progress_page.dart';
import 'session_page.dart';

typedef AdminPageBuilder = Widget Function({
  required SessionKey session,
  required VoidCallback onLogout,
  required List<NavigationRoute> operationRoutes,
  required Set<String> adminPermissions,
  required ValueChanged<NavigationRoute> onNavigate,
  required Future<void> Function(String username) rememberUsername,
});

class AccessPage extends ConsumerStatefulWidget {
  const AccessPage({
    super.key,
    required this.session,
    required this.onLogout,
    required this.adminPageBuilder,
    required this.rememberUsername,
  });
  final SessionKey session;
  final VoidCallback onLogout;
  final AdminPageBuilder adminPageBuilder;
  final Future<void> Function(String username) rememberUsername;
  @override
  ConsumerState<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends ConsumerState<AccessPage> {
  late final ProviderSubscription<AccessState> _subscription;
  String? _activePermission;

  @override
  void initState() {
    super.initState();
    _subscription = ref.listenManual(accessProvider(widget.session), (
      previous,
      next,
    ) {
      final controller = ref.read(accessProvider(widget.session).notifier);
      final resetConfirmed =
          mounted &&
          next.known &&
          next.snapshot?.membership == null &&
          controller.takeResetSignal();
      if (resetConfirmed) {
        ref
            .read(noticeProvider.notifier)
            .success('El proyecto se reinició. Volviste a tu perfil.');
      }
      // Unknown/disconnected is not a verified revocation.
      if (mounted &&
          _activePermission != null &&
          next.known &&
          (next.snapshot?.permissionCodes.contains(_activePermission) != true ||
              !next.canNavigate(
                ref.read(platformProvider),
                widget.session.admittedAdmin,
              ))) {
        setState(() => _activePermission = null);
      }
      if (mounted &&
          (next.known &&
                  previous?.snapshot?.membership != null &&
                  next.snapshot?.membership == null ||
              next.principalAdministrator == false &&
                  widget.session.admittedAdmin ||
              next.known &&
                  !next.canNavigate(
                    ref.read(platformProvider),
                    widget.session.admittedAdmin,
                  ) ||
              resetConfirmed)) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    Future.microtask(() {
      if (mounted) ref.read(accessProvider(widget.session).notifier).start();
    });
  }

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessProvider(widget.session));
    final controller = ref.read(accessProvider(widget.session).notifier);
    final snapshot = access.snapshot;
    final blocked = !access.canNavigate(
      ref.watch(platformProvider),
      widget.session.admittedAdmin,
    );
    final admin =
        snapshot?.administrator == true &&
        widget.session.admittedAdmin &&
        adminRoutes.any(
          (route) =>
              snapshot?.permissionCodes.contains(route.permission) == true,
        ) &&
        (access.principalAdministrator != false || !access.known);
    final routes = snapshot != null && !snapshot.accountOnly
        ? authorizedRoutes([
            ...operationRoutes,
            if (admin) ...adminRoutes,
          ], snapshot.permissionCodes)
        : const <NavigationRoute>[];
    final profile = access.known
        ? () => showDialog<void>(
            context: context,
            builder: (_) {
              final current = snapshot!;
              final membership = current.membership;
              return IdentityDialog(
                controller: ref.read(accountProvider(widget.session)),
                user: current.user,
                roleDescription: membership == null ||
                        membership.getStringValue('rol').isEmpty
                    ? '${current.principalRole.getStringValue('nombre_rol')} (principal${membership == null ? '' : ', heredado'})'
                    : '${current.role.getStringValue('nombre_rol')} (membresía)',
                onLogout: widget.onLogout,
                rememberUsername: widget.rememberUsername,
                onSaved: (changed) {
                  if (changed) {
                    widget.onLogout();
                  } else {
                    controller.invalidate();
                  }
                },
              );
            },
          )
        : null;
    void navigate(NavigationRoute route) {
      final currentAccess = ref.read(accessProvider(widget.session));
      if (!mounted ||
          !currentAccess.canNavigate(
            ref.read(platformProvider),
            widget.session.admittedAdmin,
          ) ||
          currentAccess.snapshot?.permissionCodes.contains(route.permission) !=
              true) {
        return;
      }
      if (adminRoutes.any((item) => item.permission == route.permission)) {
        setState(() => _activePermission = null);
        return;
      }
      setState(() => _activePermission = route.permission);
    }
    final adminPage = snapshot != null && admin
        ? widget.adminPageBuilder(
            session: widget.session,
            onLogout: widget.onLogout,
            operationRoutes: authorizedRoutes(operationRoutes, snapshot.permissionCodes),
            adminPermissions: {
              for (final route in authorizedRoutes(adminRoutes, snapshot.permissionCodes))
                route.permission,
            },
            onNavigate: navigate,
            rememberUsername: widget.rememberUsername,
          )
        : null;
    return Stack(
      children: [
        if (adminPage != null)
          Positioned.fill(
            child: Offstage(
               offstage: _activePermission != null,
              child: ExcludeFocus(
                excluding: blocked,
                child: AbsorbPointer(absorbing: blocked, child: adminPage),
              ),
            ),
          ),
        Positioned.fill(
          child: _activePermission != null
                ? WorkInProgressPage(
                   title: operationRoutes
                       .firstWhere(
                         (route) => route.permission == _activePermission,
                       )
                       .title,
                   session: widget.session,
                   permission: _activePermission!,
                   routes: routes,
                   onNavigate: navigate,
                   onProfile: profile,
                   onLogout: widget.onLogout,
                 )
               : !access.known && snapshot == null
               ? Center(
                   child: Column(
                     mainAxisSize: MainAxisSize.min,
                     children: [
                       if (access.error == null) const MosaicLoader(),
                       if (access.error != null) ...[
                         Text(access.error!),
                         TextButton(
                           onPressed: controller.resync,
                           child: const Text('Reintentar'),
                         ),
                         TextButton(
                           onPressed: widget.onLogout,
                           child: const Text('Cerrar sesión'),
                         ),
                       ],
                     ],
                   ),
                 )
               : blocked && !admin
               ? Center(
                   child: Column(
                     mainAxisSize: MainAxisSize.min,
                     children: [
                       const Text(
                         'No se pudo confirmar el acceso a esta plataforma. Reintenta o cierra sesión.',
                         textAlign: TextAlign.center,
                       ),
                       TextButton(
                         onPressed: controller.resync,
                         child: const Text('Reintentar'),
                       ),
                       TextButton(
                         onPressed: widget.onLogout,
                         child: const Text('Cerrar sesión'),
                       ),
                     ],
                   ),
                 )
               : snapshot == null
               ? const Center(child: MosaicLoader())
               : ExcludeFocus(
                  excluding: blocked,
                  child: AbsorbPointer(
                    absorbing: blocked,
                       child: admin &&
                               access.principalAdministrator != false &&
                               adminRoutes.any((route) =>
                                    snapshot.permissionCodes.contains(route.permission))
                           ? const SizedBox.shrink()
                        : SessionPage(
                            user: snapshot.user,
                            accountOnly: snapshot.accountOnly,
                            assignedProjects: snapshot.assignedProjects,
                            onSelectProject:
                                access.known &&
                                    controller.canSelectProject &&
                                    snapshot.assignedProjects.isNotEmpty
                                ? controller.selectProject
                                : null,
                            projectName: snapshot.project?.getStringValue(
                              'nombre_proyecto',
                            ),
                            role: snapshot.role.getStringValue('nombre_rol'),
                            roleDescription: snapshot.membership == null
                                ? 'principal'
                                : snapshot.membership!.getStringValue('rol').isEmpty
                                ? 'heredado'
                                : 'membresía',
                            permissions: access.known && !snapshot.accountOnly
                                ? snapshot.permissions
                                : null,
                            routes: routes,
                            onNavigate: navigate,
                            onLogout: widget.onLogout,
                            onProfile: profile,
                          ),
                  ),
                ),
        ),
        if (snapshot != null &&
            (access.refreshing || access.error != null || blocked && !access.known))
          Positioned(
            top: 8,
            right: 8,
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Admin shows its own progress below this recovery panel.
                          if (access.refreshing &&
                              (adminPage == null || _activePermission != null))
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: MosaicLoader(),
                            ),
                          Flexible(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                access.error ?? 'Verificando acceso…',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (blocked)
                        Wrap(
                          alignment: WrapAlignment.end,
                          children: [
                            TextButton(
                              onPressed: controller.resync,
                              child: const Text('Reintentar'),
                            ),
                            TextButton(
                              onPressed: widget.onLogout,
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
      ],
    );
  }
}
