import 'package:flutter/material.dart';

import '../application/users_controller.dart';
import 'users_directory.dart';

/// Resumen de todas las membresías en la ficha, independiente del filtro de tabla.
class UserMembershipsSummary extends StatelessWidget {
  const UserMembershipsSummary({super.key, required this.state});

  final UsersState state;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (state.memberships.isEmpty) const Text('Sin proyectos asignados'),
      for (final m in state.memberships)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  state.projects
                          .where((p) => p.id == m.getStringValue('proyecto'))
                          .map((p) => p.getStringValue('nombre_proyecto'))
                          .where((name) => name.isNotEmpty)
                          .firstOrNull ??
                      '—',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text('Rol: ${state.membershipRoleLabel(m)}'),
                membershipStateBadge(
                  context,
                  stateLabel(m.data['disponible'], yes: 'LIBRE', no: 'OCUPADO'),
                  m.data['disponible'] == false,
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
