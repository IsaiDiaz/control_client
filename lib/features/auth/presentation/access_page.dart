import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../admin/presentation/admin_page.dart';
import '../application/access_controller.dart';
import 'session_page.dart';

class AccessPage extends ConsumerStatefulWidget {
  const AccessPage({super.key, required this.session, required this.onLogout});
  final SessionKey session;
  final VoidCallback onLogout;
  @override
  ConsumerState<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends ConsumerState<AccessPage> {
  late final ProviderSubscription<AccessState> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = ref.listenManual(accessProvider(widget.session), (_, next) {
      // Unknown/disconnected is not a verified revocation.
      if (mounted &&
          (next.principalAdministrator == false &&
                  widget.session.admittedAdmin ||
              next.known &&
                  !next.allows(
                    ref.read(platformProvider),
                    widget.session.admittedAdmin,
                  ))) {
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
    final blocked = !access.allows(
      ref.watch(platformProvider),
      widget.session.admittedAdmin,
    );
    final admin = access.administrator && widget.session.admittedAdmin;
    return Column(
      children: [
        // Always reserved: refreshing must not shift or cover the workspace.
        Material(
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                if (access.refreshing && snapshot != null)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: MosaicLoader(),
                  ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      access.error ?? (blocked ? 'Verificando acceso…' : ''),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (blocked) ...[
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
          ),
        ),
        Expanded(
          child: snapshot == null
              ? const Center(child: MosaicLoader())
              : ExcludeFocus(
                  excluding: blocked,
                  child: AbsorbPointer(
                    absorbing: blocked,
                    child: admin
                        ? AdminPage(
                            session: widget.session,
                            onLogout: widget.onLogout,
                          )
                        : SessionPage(
                            projectName: snapshot.project?.getStringValue(
                              'nombre_proyecto',
                            ),
                            role: snapshot.role.getStringValue('nombre_rol'),
                            permissions: access.known
                                ? snapshot.permissions
                                : null,
                            onLogout: widget.onLogout,
                          ),
                  ),
                ),
        ),
      ],
    );
  }
}
