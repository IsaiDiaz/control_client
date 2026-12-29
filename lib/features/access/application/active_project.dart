import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../shared/data/models.dart';
import '../../admin/application/admin_controller.dart';
import 'access_controller.dart';

/// El proyecto que usan las áreas de trabajo, derivado de su dueño: la
/// selección hecha en Proyectos para el administrador admitido, el snapshot de
/// acceso para los demás. Null cuando no hay ninguno.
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
