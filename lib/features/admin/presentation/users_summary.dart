import 'package:flutter/material.dart';

import '../application/users_controller.dart';

class UsersSummary extends StatelessWidget {
  const UsersSummary({super.key, required this.state});
  final UsersState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('users-summary'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final count = (constraints.maxWidth / 170).floor().clamp(1, 7);
            final width = constraints.maxWidth / count;
            return Wrap(
              children: [
                for (final role in state.orderedRoles)
                  SizedBox(
                    key: ValueKey('summary-role-${role.id}'),
                    width: width,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        children: [
                          Text(
                            role.getStringValue('nombre_rol').toUpperCase(),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelMedium,
                          ),
                          Text(
                            '${state.roleCounts[role.id]}',
                            style: theme.textTheme.titleLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
                SizedBox(
                  width: width,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        const Text('Total'),
                        Text(
                          '${state.projectUsers.length}',
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
