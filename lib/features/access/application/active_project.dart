import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/data/models.dart';
import '../../admin/application/admin_controller.dart';
import 'access_controller.dart';

/// The project the work areas use, derived from its owner: the selection made
/// in Proyectos for the admitted administrator, the access snapshot for the
/// rest. Null when there is none.
final activeProjectProvider = Provider.autoDispose.family<Project?, SessionKey>(
  (ref, session) {
    if (!session.admittedAdmin) {
      return ref.watch(
        accessProvider(session).select((s) => s.snapshot?.project),
      );
    }
    final (id, projects) = ref.watch(
      adminProvider(session).select((s) => (s.selectedId, s.projects)),
    );
    if (id == null) return null;
    return projects.where((p) => p.id == id).firstOrNull ??
        Project(id: id, name: 'Proyecto no disponible');
  },
);
